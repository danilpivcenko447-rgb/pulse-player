#include "integrationmanager.h"
#include "audioplayer.h"

#include <QDateTime>
#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QCryptographicHash>
#include <QUrlQuery>
#include <QSettings>
#include <QCoreApplication>
#include <QLoggingCategory>

Q_LOGGING_CATEGORY(lcIntegration, "integration.manager")

// Опкоды Discord IPC
namespace DiscordOpcode {
    constexpr int Handshake = 0;
    constexpr int Frame = 1;
    constexpr int Close = 2;
    constexpr int Ping = 3;
    constexpr int Pong = 4;
}

IntegrationManager::IntegrationManager(QObject *parent)
    : QObject(parent)
    , m_networkManager(new QNetworkAccessManager(this))
    , m_discordSocket(new QLocalSocket(this))
    , m_discordReconnectTimer(new QTimer(this))
{
    loadSettings();

    // Подключение сигналов локального сокета Discord IPC
    connect(m_discordSocket, &QLocalSocket::connected, this, &IntegrationManager::onDiscordSocketConnected);
    connect(m_discordSocket, &QLocalSocket::disconnected, this, &IntegrationManager::onDiscordSocketDisconnected);
    connect(m_discordSocket, &QLocalSocket::readyRead, this, &IntegrationManager::onDiscordSocketReadyRead);
#if QT_VERSION >= QT_VERSION_CHECK(6, 5, 0)
    connect(m_discordSocket, &QLocalSocket::errorOccurred, this, [this](QLocalSocket::LocalSocketError socketError) {
        Q_UNUSED(socketError)
        if (m_discordConnected) {
            m_discordConnected = false;
            m_discordHandshakeDone = false;
            m_discordStatus = QStringLiteral("Ошибка подключения");
            emit discordConnectedChanged();
            emit discordStatusChanged();
        }
    });
#endif

    // Таймер авто-переподключения Discord
    m_discordReconnectTimer->setInterval(3000); // каждые 15 сек при включенном режиме
    connect(m_discordReconnectTimer, &QTimer::timeout, this, &IntegrationManager::tryConnectDiscord);

    if (m_discordEnabled) {
        tryConnectDiscord();
        m_discordReconnectTimer->start();
    }
}

IntegrationManager::~IntegrationManager()
{
    if (m_discordSocket && m_discordSocket->isOpen()) {
        clearDiscordPresence();
        m_discordSocket->close();
    }
}

void IntegrationManager::loadSettings()
{
    QSettings settings;
    m_discordEnabled = settings.value(QStringLiteral("integrations/discordEnabled"), true).toBool();
    m_discordClientId = settings.value(QStringLiteral("integrations/discordClientId"), QStringLiteral("1565810525961588866")).toString();
    if (m_discordClientId.isEmpty() || m_discordClientId == QStringLiteral("1216091494637731940") || m_discordClientId == QStringLiteral("1344697479483887657")) {
        m_discordClientId = QStringLiteral("1565810525961588866");
    }
    m_discordShowFormat = settings.value(QStringLiteral("integrations/discordShowFormat"), true).toBool();

    m_lastfmEnabled = settings.value(QStringLiteral("integrations/lastfmEnabled"), false).toBool();
    m_lastfmApiKey = settings.value(QStringLiteral("integrations/lastfmApiKey"), QString()).toString();
    m_lastfmSecret = settings.value(QStringLiteral("integrations/lastfmSecret"), QString()).toString();
    m_lastfmSessionKey = settings.value(QStringLiteral("integrations/lastfmSessionKey"), QString()).toString();

    m_listenbrainzEnabled = settings.value(QStringLiteral("integrations/listenbrainzEnabled"), false).toBool();
    m_listenbrainzToken = settings.value(QStringLiteral("integrations/listenbrainzToken"), QString()).toString();

    if (m_lastfmEnabled && !m_lastfmSessionKey.isEmpty()) {
        m_lastfmStatus = QStringLiteral("Готов к скробблингу");
    }
    if (m_listenbrainzEnabled && !m_listenbrainzToken.isEmpty()) {
        m_listenbrainzStatus = QStringLiteral("Готов к скробблингу");
    }
}

void IntegrationManager::saveSettings()
{
    QSettings settings;
    settings.setValue(QStringLiteral("integrations/discordEnabled"), m_discordEnabled);
    settings.setValue(QStringLiteral("integrations/discordClientId"), m_discordClientId);
    settings.setValue(QStringLiteral("integrations/discordShowFormat"), m_discordShowFormat);

    settings.setValue(QStringLiteral("integrations/lastfmEnabled"), m_lastfmEnabled);
    settings.setValue(QStringLiteral("integrations/lastfmApiKey"), m_lastfmApiKey);
    settings.setValue(QStringLiteral("integrations/lastfmSecret"), m_lastfmSecret);
    settings.setValue(QStringLiteral("integrations/lastfmSessionKey"), m_lastfmSessionKey);

    settings.setValue(QStringLiteral("integrations/listenbrainzEnabled"), m_listenbrainzEnabled);
    settings.setValue(QStringLiteral("integrations/listenbrainzToken"), m_listenbrainzToken);
}

void IntegrationManager::setPlayer(AudioPlayer *player)
{
    if (m_player == player) return;

    if (m_player) {
        disconnect(m_player, nullptr, this, nullptr);
    }

    m_player = player;
    emit playerChanged();

    if (m_player) {
        connect(m_player, &AudioPlayer::currentFilePathChanged, this, &IntegrationManager::onTrackChanged);
        connect(m_player, &AudioPlayer::isPlayingChanged, this, &IntegrationManager::onPlaybackStateChanged);
        connect(m_player, &AudioPlayer::positionChanged, this, &IntegrationManager::onPositionChanged);
    }
}

void IntegrationManager::setDiscordEnabled(bool enabled)
{
    if (m_discordEnabled == enabled) return;
    m_discordEnabled = enabled;
    saveSettings();
    emit discordEnabledChanged();

    if (m_discordEnabled) {
        tryConnectDiscord();
        m_discordReconnectTimer->start();
    } else {
        m_discordReconnectTimer->stop();
        clearDiscordPresence();
        if (m_discordSocket->isOpen()) {
            m_discordSocket->close();
        }
        m_discordConnected = false;
        m_discordHandshakeDone = false;
        m_discordStatus = QStringLiteral("Отключено");
        emit discordConnectedChanged();
        emit discordStatusChanged();
    }
}

void IntegrationManager::setDiscordClientId(const QString &id)
{
    if (m_discordClientId == id) return;
    m_discordClientId = id;
    saveSettings();
    emit discordClientIdChanged();
    reconnectDiscord();
}

void IntegrationManager::setDiscordShowFormat(bool show)
{
    if (m_discordShowFormat == show) return;
    m_discordShowFormat = show;
    saveSettings();
    emit discordShowFormatChanged();
    updateDiscordPresence();
}

void IntegrationManager::reconnectDiscord()
{
    if (m_discordSocket->isOpen()) {
        m_discordSocket->close();
    }
    m_discordConnected = false;
    m_discordHandshakeDone = false;
    emit discordConnectedChanged();
    tryConnectDiscord();
}

void IntegrationManager::tryConnectDiscord()
{
    if (!m_discordEnabled) return;
    if (m_discordSocket->state() == QLocalSocket::ConnectedState || 
        m_discordSocket->state() == QLocalSocket::ConnectingState) {
        return;
    }

    m_discordStatus = QStringLiteral("Поиск клиента Discord...");
    emit discordStatusChanged();

    // Пробуем локальные пайпы Windows \\.\pipe\discord-ipc-0 ... 9
    for (int i = 0; i < 10; ++i) {
        const QString pipeName = QStringLiteral("discord-ipc-%1").arg(i);
        m_discordSocket->connectToServer(pipeName);
        if (m_discordSocket->waitForConnected(300)) {
            qCDebug(lcIntegration) << "Connected to Discord pipe:" << pipeName;
            return;
        }
    }

    m_discordStatus = QStringLiteral("Discord не запущен");
    emit discordStatusChanged();
}

void IntegrationManager::onDiscordSocketConnected()
{
    m_discordConnected = true;
    m_discordReconnectTimer->setInterval(15000);
    m_discordHandshakeDone = false;
    m_discordStatus = QStringLiteral("Рукопожатие...");
    emit discordConnectedChanged();
    emit discordStatusChanged();

    // Отправляем пакет Handshake (Opcode 0) с clientId
    QJsonObject handshakeObj;
    handshakeObj[QStringLiteral("v")] = 1;
    handshakeObj[QStringLiteral("client_id")] = m_discordClientId.trimmed();

    QJsonDocument doc(handshakeObj);
    sendDiscordPacket(DiscordOpcode::Handshake, doc.toJson(QJsonDocument::Compact));
}

void IntegrationManager::onDiscordSocketDisconnected()
{
    m_discordConnected = false;
    m_discordReconnectTimer->setInterval(3000);
    m_discordHandshakeDone = false;
    m_discordStatus = QStringLiteral("Соединение разорвано");
    emit discordConnectedChanged();
    emit discordStatusChanged();
}

void IntegrationManager::sendDiscordPacket(int opcode, const QByteArray &jsonData)
{
    if (!m_discordSocket || !m_discordSocket->isOpen()) return;

    // Discord IPC протокол:
    // [Int32 Little Endian: Opcode][Int32 Little Endian: Length][Payload JSON]
    const qint32 op = static_cast<qint32>(opcode);
    const qint32 len = static_cast<qint32>(jsonData.size());

    QByteArray packet;
    packet.resize(8 + len);
    char *ptr = packet.data();

    // Little-endian запись 32-битных интов
    ptr[0] = static_cast<char>(op & 0xFF);
    ptr[1] = static_cast<char>((op >> 8) & 0xFF);
    ptr[2] = static_cast<char>((op >> 16) & 0xFF);
    ptr[3] = static_cast<char>((op >> 24) & 0xFF);

    ptr[4] = static_cast<char>(len & 0xFF);
    ptr[5] = static_cast<char>((len >> 8) & 0xFF);
    ptr[6] = static_cast<char>((len >> 16) & 0xFF);
    ptr[7] = static_cast<char>((len >> 24) & 0xFF);

    memcpy(ptr + 8, jsonData.constData(), len);

    m_discordSocket->write(packet);
    m_discordSocket->flush();
}

void IntegrationManager::onDiscordSocketReadyRead()
{
    while (m_discordSocket->bytesAvailable() >= 8) {
        // Читаем заголовок
        char header[8];
        if (m_discordSocket->peek(header, 8) != 8) break;

        const quint32 op = static_cast<quint8>(header[0]) |
                          (static_cast<quint8>(header[1]) << 8) |
                          (static_cast<quint8>(header[2]) << 16) |
                          (static_cast<quint8>(header[3]) << 24);

        const quint32 len = static_cast<quint8>(header[4]) |
                           (static_cast<quint8>(header[5]) << 8) |
                           (static_cast<quint8>(header[6]) << 16) |
                           (static_cast<quint8>(header[7]) << 24);

        if (m_discordSocket->bytesAvailable() < 8 + len) {
            // Ждем прихода полного пакета
            break;
        }

        m_discordSocket->read(8); // считываем заголовок
        const QByteArray payload = m_discordSocket->read(len);

        QJsonParseError err;
        QJsonDocument doc = QJsonDocument::fromJson(payload, &err);
        if (err.error == QJsonParseError::NoError && doc.isObject()) {
            QJsonObject obj = doc.object();
            const QString evt = obj.value(QStringLiteral("evt")).toString();
            const QString cmd = obj.value(QStringLiteral("cmd")).toString();

            if (evt == QStringLiteral("READY")) {
                m_discordHandshakeDone = true;
                m_discordStatus = QStringLiteral("Активен (Discord RPC)");
                emit discordStatusChanged();
                updateDiscordPresence();
            } else if (op == DiscordOpcode::Ping) {
                sendDiscordPacket(DiscordOpcode::Pong, payload);
            }
        }
    }
}

void IntegrationManager::updateDiscordPresence()
{
    if (!m_discordConnected || !m_discordHandshakeDone || !m_player) return;

    if (!m_player->hasTrack() || !m_player->isPlaying()) {
        clearDiscordPresence();
        return;
    }

    const QString trackTitle = m_player->trackTitle().trimmed().isEmpty() ? QStringLiteral("Без названия") : m_player->trackTitle();
    const QString trackArtist = m_player->artist().trimmed().isEmpty() ? QStringLiteral("Неизвестный исполнитель") : m_player->artist();
    const QString albumName = m_player->album();

    QJsonObject activity;
    // Details: Название трека
    activity[QStringLiteral("details")] = trackTitle;

    // State: Исполнитель (и альбом, если есть)
    QString stateStr = trackArtist;
    if (!albumName.isEmpty()) {
        stateStr += QStringLiteral(" — ") + albumName;
    }
    activity[QStringLiteral("state")] = stateStr;

    // Timestamps: время начала и конца для синхронного таймкода в профиле Discord
    const qint64 curPosSec = m_player->position() / 1000;
    const qint64 durSec = m_player->duration() / 1000;
    const qint64 nowSec = QDateTime::currentDateTimeUtc().toSecsSinceEpoch();

    QJsonObject timestamps;
    timestamps[QStringLiteral("start")] = nowSec - curPosSec;
    if (durSec > 0) {
        timestamps[QStringLiteral("end")] = nowSec - curPosSec + durSec;
    }
    activity[QStringLiteral("timestamps")] = timestamps;

    // Assets: логотип приложения и плашка формата (Lossless/Hi-Res/FLAC)
    QJsonObject assets;
    assets[QStringLiteral("large_image")] = QStringLiteral("app_logo");
    assets[QStringLiteral("large_text")] = QStringLiteral("Pulse");

    if (m_discordShowFormat) {
        QString formatText;
        if (m_player->isHiRes()) formatText = QStringLiteral("Hi-Res Lossless • ");
        else if (m_player->isLossless()) formatText = QStringLiteral("Lossless • ");
        formatText += m_player->audioCodec().toUpper();
        if (m_player->sampleRate() > 0) {
            formatText += QStringLiteral(" %1 kHz").arg(m_player->sampleRate() / 1000.0, 0, 'f', 1);
        }
        assets[QStringLiteral("small_image")] = m_player->isLossless() ? QStringLiteral("badge_lossless") : QStringLiteral("badge_audio");
        assets[QStringLiteral("small_text")] = formatText;
    }
    activity[QStringLiteral("assets")] = assets;

    // Упаковываем команду SET_ACTIVITY
    QJsonObject args;
    args[QStringLiteral("pid")] = static_cast<qint64>(QCoreApplication::applicationPid());
    args[QStringLiteral("activity")] = activity;

    QJsonObject root;
    root[QStringLiteral("cmd")] = QStringLiteral("SET_ACTIVITY");
    root[QStringLiteral("args")] = args;
    root[QStringLiteral("nonce")] = QString::number(++m_discordNonce);

    sendDiscordPacket(DiscordOpcode::Frame, QJsonDocument(root).toJson(QJsonDocument::Compact));
}

void IntegrationManager::clearDiscordPresence()
{
    if (!m_discordConnected || !m_discordHandshakeDone) return;

    QJsonObject args;
    args[QStringLiteral("pid")] = static_cast<qint64>(QCoreApplication::applicationPid());
    args[QStringLiteral("activity")] = QJsonValue(QJsonValue::Null);

    QJsonObject root;
    root[QStringLiteral("cmd")] = QStringLiteral("SET_ACTIVITY");
    root[QStringLiteral("args")] = args;
    root[QStringLiteral("nonce")] = QString::number(++m_discordNonce);

    sendDiscordPacket(DiscordOpcode::Frame, QJsonDocument(root).toJson(QJsonDocument::Compact));
}

// ----------------- Обработка событий плеера -----------------

void IntegrationManager::onTrackChanged()
{
    m_nowPlayingSentForCurrentTrack = false;
    m_scrobbleSentForCurrentTrack = false;
    m_currentTrackStartSec = QDateTime::currentDateTimeUtc().toSecsSinceEpoch();

    if (m_player) {
        m_currentTrackDurationMs = m_player->duration();
        m_lastScrobbledFilePath = m_player->currentFilePath();
    }

    updateDiscordPresence();
    sendLastfmNowPlaying();
    sendListenbrainzNowPlaying();
}

void IntegrationManager::onPlaybackStateChanged()
{
    updateDiscordPresence();
}

void IntegrationManager::onPositionChanged(qint64 position)
{
    if (!m_player || m_currentTrackDurationMs <= 15000) return; // Слишком короткие звуки (<15с) не скробблим

    // Правило скробблинга Last.fm / ListenBrainz:
    // Трек считается прослушанным, если проиграно > 50% длительности ИЛИ > 4 минут (240 сек)
    if (!m_scrobbleSentForCurrentTrack && m_player->isPlaying()) {
        const qint64 halfDuration = m_currentTrackDurationMs / 2;
        const qint64 fourMinutes = 240000;

        if (position >= halfDuration || position >= fourMinutes) {
            m_scrobbleSentForCurrentTrack = true;
            sendLastfmScrobble();
            sendListenbrainzScrobble();
        }
    }
}

// ----------------- Last.fm Scrobbler -----------------

void IntegrationManager::setLastfmEnabled(bool enabled)
{
    if (m_lastfmEnabled == enabled) return;
    m_lastfmEnabled = enabled;
    saveSettings();
    emit lastfmEnabledChanged();
}

void IntegrationManager::setLastfmApiKey(const QString &key)
{
    if (m_lastfmApiKey == key) return;
    m_lastfmApiKey = key.trimmed();
    saveSettings();
    emit lastfmApiKeyChanged();
}

void IntegrationManager::setLastfmSecret(const QString &secret)
{
    if (m_lastfmSecret == secret) return;
    m_lastfmSecret = secret.trimmed();
    saveSettings();
    emit lastfmSecretChanged();
}

void IntegrationManager::setLastfmSessionKey(const QString &sk)
{
    if (m_lastfmSessionKey == sk) return;
    m_lastfmSessionKey = sk.trimmed();
    saveSettings();
    emit lastfmSessionKeyChanged();
    m_lastfmStatus = m_lastfmSessionKey.isEmpty() ? QStringLiteral("Ключ сессии не задан") : QStringLiteral("Готов к скробблингу");
    emit lastfmStatusChanged();
}

QString IntegrationManager::generateLastfmSignature(const QMap<QString, QString> &params, const QString &secret)
{
    // Алгоритм подписи AudioScrobbler API 2.0:
    // Параметры сортируются по алфавиту ключей (QMap сортирует ключи автоматически)
    // Собирается строка key1value1key2value2... + secret
    // Вычисляется MD5 хеш в нижнем регистре
    QString raw;
    for (auto it = params.constBegin(); it != params.constEnd(); ++it) {
        if (it.key() == QStringLiteral("format") || it.key() == QStringLiteral("callback")) continue;
        raw += it.key();
        raw += it.value();
    }
    raw += secret;

    return QString::fromLatin1(QCryptographicHash::hash(raw.toUtf8(), QCryptographicHash::Md5).toHex());
}

void IntegrationManager::sendLastfmNowPlaying()
{
    if (!m_lastfmEnabled || m_lastfmApiKey.isEmpty() || m_lastfmSecret.isEmpty() || m_lastfmSessionKey.isEmpty() || !m_player) {
        return;
    }
    if (m_player->trackTitle().trimmed().isEmpty() || m_player->artist().trimmed().isEmpty()) return;

    QMap<QString, QString> params;
    params[QStringLiteral("method")] = QStringLiteral("track.updateNowPlaying");
    params[QStringLiteral("artist")] = m_player->artist();
    params[QStringLiteral("track")] = m_player->trackTitle();
    if (!m_player->album().isEmpty()) {
        params[QStringLiteral("album")] = m_player->album();
    }
    params[QStringLiteral("duration")] = QString::number(m_player->duration() / 1000);
    params[QStringLiteral("api_key")] = m_lastfmApiKey;
    params[QStringLiteral("sk")] = m_lastfmSessionKey;

    const QString apiSig = generateLastfmSignature(params, m_lastfmSecret);
    params[QStringLiteral("api_sig")] = apiSig;
    params[QStringLiteral("format")] = QStringLiteral("json");

    QUrlQuery query;
    for (auto it = params.constBegin(); it != params.constEnd(); ++it) {
        query.addQueryItem(it.key(), it.value());
    }

    QNetworkRequest request(QUrl(QStringLiteral("https://ws.audioscrobbler.com/2.0/")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/x-www-form-urlencoded"));

    QNetworkReply *reply = m_networkManager->post(request, query.toString(QUrl::FullyEncoded).toUtf8());
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        reply->deleteLater();
        if (reply->error() == QNetworkReply::NoError) {
            m_lastfmStatus = QStringLiteral("Now Playing отправлен");
            emit lastfmStatusChanged();
        } else {
            m_lastfmStatus = QStringLiteral("Ошибка: %1").arg(reply->errorString());
            emit lastfmStatusChanged();
        }
    });
}

void IntegrationManager::sendLastfmScrobble()
{
    if (!m_lastfmEnabled || m_lastfmApiKey.isEmpty() || m_lastfmSecret.isEmpty() || m_lastfmSessionKey.isEmpty() || !m_player) {
        return;
    }
    if (m_player->trackTitle().trimmed().isEmpty() || m_player->artist().trimmed().isEmpty()) return;

    QMap<QString, QString> params;
    params[QStringLiteral("method")] = QStringLiteral("track.scrobble");
    params[QStringLiteral("artist")] = m_player->artist();
    params[QStringLiteral("track")] = m_player->trackTitle();
    if (!m_player->album().isEmpty()) {
        params[QStringLiteral("album")] = m_player->album();
    }
    params[QStringLiteral("timestamp")] = QString::number(m_currentTrackStartSec > 0 ? m_currentTrackStartSec : QDateTime::currentDateTimeUtc().toSecsSinceEpoch());
    params[QStringLiteral("api_key")] = m_lastfmApiKey;
    params[QStringLiteral("sk")] = m_lastfmSessionKey;

    const QString apiSig = generateLastfmSignature(params, m_lastfmSecret);
    params[QStringLiteral("api_sig")] = apiSig;
    params[QStringLiteral("format")] = QStringLiteral("json");

    QUrlQuery query;
    for (auto it = params.constBegin(); it != params.constEnd(); ++it) {
        query.addQueryItem(it.key(), it.value());
    }

    QNetworkRequest request(QUrl(QStringLiteral("https://ws.audioscrobbler.com/2.0/")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/x-www-form-urlencoded"));

    QNetworkReply *reply = m_networkManager->post(request, query.toString(QUrl::FullyEncoded).toUtf8());
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        reply->deleteLater();
        if (reply->error() == QNetworkReply::NoError) {
            m_lastfmStatus = QStringLiteral("Трек успешно заскробблен!");
            emit lastfmStatusChanged();
        }
    });
}

void IntegrationManager::testLastfmConnection()
{
    if (m_lastfmApiKey.isEmpty() || m_lastfmSecret.isEmpty() || m_lastfmSessionKey.isEmpty()) {
        m_lastfmStatus = QStringLiteral("Заполните API Key, Secret и Session Key");
        emit lastfmStatusChanged();
        return;
    }

    m_lastfmStatus = QStringLiteral("Проверка подключения...");
    emit lastfmStatusChanged();

    QMap<QString, QString> params;
    params[QStringLiteral("method")] = QStringLiteral("user.getInfo");
    params[QStringLiteral("api_key")] = m_lastfmApiKey;
    params[QStringLiteral("sk")] = m_lastfmSessionKey;

    const QString apiSig = generateLastfmSignature(params, m_lastfmSecret);
    params[QStringLiteral("api_sig")] = apiSig;
    params[QStringLiteral("format")] = QStringLiteral("json");

    QUrlQuery query;
    for (auto it = params.constBegin(); it != params.constEnd(); ++it) {
        query.addQueryItem(it.key(), it.value());
    }

    QNetworkRequest request(QUrl(QStringLiteral("https://ws.audioscrobbler.com/2.0/")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/x-www-form-urlencoded"));

    QNetworkReply *reply = m_networkManager->post(request, query.toString(QUrl::FullyEncoded).toUtf8());
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        reply->deleteLater();
        if (reply->error() == QNetworkReply::NoError) {
            const QByteArray data = reply->readAll();
            QJsonDocument doc = QJsonDocument::fromJson(data);
            const QString userName = doc.object().value(QStringLiteral("user")).toObject().value(QStringLiteral("name")).toString();
            m_lastfmStatus = userName.isEmpty() ? QStringLiteral("Подключено!") : QStringLiteral("Подключено: %1").arg(userName);
        } else {
            m_lastfmStatus = QStringLiteral("Ошибка авторизации Last.fm");
        }
        emit lastfmStatusChanged();
    });
}

// ----------------- ListenBrainz Scrobbler -----------------

void IntegrationManager::setListenbrainzEnabled(bool enabled)
{
    if (m_listenbrainzEnabled == enabled) return;
    m_listenbrainzEnabled = enabled;
    saveSettings();
    emit listenbrainzEnabledChanged();
}

void IntegrationManager::setListenbrainzToken(const QString &token)
{
    if (m_listenbrainzToken == token) return;
    m_listenbrainzToken = token.trimmed();
    saveSettings();
    emit listenbrainzTokenChanged();
    m_listenbrainzStatus = m_listenbrainzToken.isEmpty() ? QStringLiteral("Токен не задан") : QStringLiteral("Готов к скробблингу");
    emit listenbrainzStatusChanged();
}

void IntegrationManager::sendListenbrainzNowPlaying()
{
    if (!m_listenbrainzEnabled || m_listenbrainzToken.isEmpty() || !m_player) return;
    if (m_player->trackTitle().trimmed().isEmpty() || m_player->artist().trimmed().isEmpty()) return;

    QJsonObject trackMeta;
    trackMeta[QStringLiteral("artist_name")] = m_player->artist();
    trackMeta[QStringLiteral("track_name")] = m_player->trackTitle();
    if (!m_player->album().isEmpty()) {
        trackMeta[QStringLiteral("release_name")] = m_player->album();
    }

    QJsonObject payloadObj;
    payloadObj[QStringLiteral("track_metadata")] = trackMeta;

    QJsonArray payloadArray;
    payloadArray.append(payloadObj);

    QJsonObject root;
    root[QStringLiteral("listen_type")] = QStringLiteral("playing_now");
    root[QStringLiteral("payload")] = payloadArray;

    QNetworkRequest request(QUrl(QStringLiteral("https://api.listenbrainz.org/1/submit-listens")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    request.setRawHeader("Authorization", QStringLiteral("Token %1").arg(m_listenbrainzToken).toUtf8());

    QNetworkReply *reply = m_networkManager->post(request, QJsonDocument(root).toJson(QJsonDocument::Compact));
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        reply->deleteLater();
        if (reply->error() == QNetworkReply::NoError) {
            m_listenbrainzStatus = QStringLiteral("Playing Now отправлен");
            emit listenbrainzStatusChanged();
        } else {
            m_listenbrainzStatus = QStringLiteral("Ошибка отправки: %1").arg(reply->errorString());
            emit listenbrainzStatusChanged();
        }
    });
}

void IntegrationManager::sendListenbrainzScrobble()
{
    if (!m_listenbrainzEnabled || m_listenbrainzToken.isEmpty() || !m_player) return;
    if (m_player->trackTitle().trimmed().isEmpty() || m_player->artist().trimmed().isEmpty()) return;

    QJsonObject trackMeta;
    trackMeta[QStringLiteral("artist_name")] = m_player->artist();
    trackMeta[QStringLiteral("track_name")] = m_player->trackTitle();
    if (!m_player->album().isEmpty()) {
        trackMeta[QStringLiteral("release_name")] = m_player->album();
    }

    QJsonObject payloadObj;
    payloadObj[QStringLiteral("listened_at")] = m_currentTrackStartSec > 0 ? m_currentTrackStartSec : QDateTime::currentDateTimeUtc().toSecsSinceEpoch();
    payloadObj[QStringLiteral("track_metadata")] = trackMeta;

    QJsonArray payloadArray;
    payloadArray.append(payloadObj);

    QJsonObject root;
    root[QStringLiteral("listen_type")] = QStringLiteral("single");
    root[QStringLiteral("payload")] = payloadArray;

    QNetworkRequest request(QUrl(QStringLiteral("https://api.listenbrainz.org/1/submit-listens")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    request.setRawHeader("Authorization", QStringLiteral("Token %1").arg(m_listenbrainzToken).toUtf8());

    QNetworkReply *reply = m_networkManager->post(request, QJsonDocument(root).toJson(QJsonDocument::Compact));
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        reply->deleteLater();
        if (reply->error() == QNetworkReply::NoError) {
            m_listenbrainzStatus = QStringLiteral("Трек успешно заскробблен!");
            emit listenbrainzStatusChanged();
        }
    });
}

void IntegrationManager::testListenbrainzConnection()
{
    if (m_listenbrainzToken.isEmpty()) {
        m_listenbrainzStatus = QStringLiteral("Укажите User Token");
        emit listenbrainzStatusChanged();
        return;
    }

    m_listenbrainzStatus = QStringLiteral("Проверка токена...");
    emit listenbrainzStatusChanged();

    QNetworkRequest request(QUrl(QStringLiteral("https://api.listenbrainz.org/1/validate-token")));
    request.setRawHeader("Authorization", QStringLiteral("Token %1").arg(m_listenbrainzToken).toUtf8());

    QNetworkReply *reply = m_networkManager->get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        reply->deleteLater();
        if (reply->error() == QNetworkReply::NoError) {
            const QByteArray data = reply->readAll();
            QJsonDocument doc = QJsonDocument::fromJson(data);
            const bool valid = doc.object().value(QStringLiteral("valid")).toBool();
            const QString userName = doc.object().value(QStringLiteral("user_name")).toString();
            if (valid) {
                m_listenbrainzStatus = userName.isEmpty() ? QStringLiteral("Токен подтверждён!") : QStringLiteral("Подключено: %1").arg(userName);
            } else {
                m_listenbrainzStatus = QStringLiteral("Недействительный токен");
            }
        } else {
            m_listenbrainzStatus = QStringLiteral("Ошибка проверки токена");
        }
        emit listenbrainzStatusChanged();
    });
}
