#include "spotifymanager.h"
#include "databasemanager.h"
#include "audioplayer.h"
#include <QSettings>
#include <QDesktopServices>
#include <QUrlQuery>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QCryptographicHash>
#include <QRandomGenerator>
#include <QTcpSocket>
#include <QRegularExpression>
#include <QGuiApplication>
#include <QClipboard>
#include <QStandardPaths>
#include <QDir>
#include <QFileInfo>
#include <QCoreApplication>
#include <QThreadPool>
#include <QRunnable>
#include <QPointer>
#include <QNetworkProxy>
#include <QNetworkProxyFactory>
#include <QProcessEnvironment>
#include <QDebug>

// Заголовочные файлы TagLib для записи метаданных и обложек
#include <tag.h>
#include <fileref.h>
#include <mp4file.h>
#include <mp4tag.h>
#include <mp4item.h>
#include <mp4coverart.h>
#include <mpegfile.h>
#include <id3v2tag.h>
#include <attachedpictureframe.h>
#include <flacfile.h>
#include <flacpicture.h>

/**
 * @brief Встраивает метаданные (название, исполнитель, альбом) и обложку прямо в аудиофайл через TagLib.
 */
static void writeTagsAndCoverToFile(const QString &filePath, const QString &title, const QString &artist, const QString &album, const QString &coverPath)
{
    if (filePath.isEmpty() || !QFile::exists(filePath)) {
        return;
    }

    const std::wstring widePath = QDir::toNativeSeparators(filePath).toStdWString();
    TagLib::FileName fileName(widePath.c_str());
    const QString ext = QFileInfo(filePath).suffix().toLower();

    QByteArray coverBytes;
    if (!coverPath.isEmpty() && QFile::exists(coverPath)) {
        QFile cf(coverPath);
        if (cf.open(QIODevice::ReadOnly)) {
            coverBytes = cf.readAll();
        }
    }

    try {
        if (ext == QStringLiteral("m4a") || ext == QStringLiteral("mp4")) {
            TagLib::MP4::File mp4File(fileName);
            if (mp4File.isValid() && mp4File.tag()) {
                auto *t = mp4File.tag();
                if (!title.trimmed().isEmpty()) {
                    t->setTitle(TagLib::String(title.trimmed().toStdWString()));
                }
                if (!artist.trimmed().isEmpty()) {
                    t->setArtist(TagLib::String(artist.trimmed().toStdWString()));
                }
                if (!album.trimmed().isEmpty()) {
                    t->setAlbum(TagLib::String(album.trimmed().toStdWString()));
                }
                if (!coverBytes.isEmpty()) {
                    TagLib::MP4::CoverArtList covers;
                    covers.append(TagLib::MP4::CoverArt(TagLib::MP4::CoverArt::JPEG, TagLib::ByteVector(coverBytes.constData(), coverBytes.size())));
                    t->setItem("covr", TagLib::MP4::Item(covers));
                }
                mp4File.save();
            }
        } else if (ext == QStringLiteral("mp3")) {
            TagLib::MPEG::File mpegFile(fileName);
            if (mpegFile.isValid()) {
                TagLib::ID3v2::Tag *tag = mpegFile.ID3v2Tag(true);
                if (tag) {
                    if (!title.trimmed().isEmpty()) {
                        tag->setTitle(TagLib::String(title.trimmed().toStdWString()));
                    }
                    if (!artist.trimmed().isEmpty()) {
                        tag->setArtist(TagLib::String(artist.trimmed().toStdWString()));
                    }
                    if (!album.trimmed().isEmpty()) {
                        tag->setAlbum(TagLib::String(album.trimmed().toStdWString()));
                    }
                    if (!coverBytes.isEmpty()) {
                        tag->removeFrames("APIC");
                        auto *picFrame = new TagLib::ID3v2::AttachedPictureFrame();
                        picFrame->setMimeType("image/jpeg");
                        picFrame->setType(TagLib::ID3v2::AttachedPictureFrame::FrontCover);
                        picFrame->setPicture(TagLib::ByteVector(coverBytes.constData(), coverBytes.size()));
                        tag->addFrame(picFrame);
                    }
                    mpegFile.save();
                }
            }
        } else if (ext == QStringLiteral("flac")) {
            TagLib::FLAC::File flacFile(fileName);
            if (flacFile.isValid()) {
                auto *t = flacFile.tag();
                if (t) {
                    if (!title.trimmed().isEmpty()) t->setTitle(TagLib::String(title.trimmed().toStdWString()));
                    if (!artist.trimmed().isEmpty()) t->setArtist(TagLib::String(artist.trimmed().toStdWString()));
                    if (!album.trimmed().isEmpty()) t->setAlbum(TagLib::String(album.trimmed().toStdWString()));
                }
                if (!coverBytes.isEmpty()) {
                    flacFile.removePictures();
                    auto *pic = new TagLib::FLAC::Picture();
                    pic->setData(TagLib::ByteVector(coverBytes.constData(), coverBytes.size()));
                    pic->setType(TagLib::FLAC::Picture::FrontCover);
                    pic->setMimeType("image/jpeg");
                    flacFile.addPicture(pic);
                }
                flacFile.save();
            }
        } else {
            TagLib::FileRef fileRef(fileName);
            if (!fileRef.isNull() && fileRef.tag()) {
                if (!title.trimmed().isEmpty()) fileRef.tag()->setTitle(TagLib::String(title.trimmed().toStdWString()));
                if (!artist.trimmed().isEmpty()) fileRef.tag()->setArtist(TagLib::String(artist.trimmed().toStdWString()));
                if (!album.trimmed().isEmpty()) fileRef.tag()->setAlbum(TagLib::String(album.trimmed().toStdWString()));
                fileRef.save();
            }
        }
    } catch (...) {
        // Защита от повреждённых файлов
    }
}

static QString resolvePythonPath()
{
    const QString userHome = QDir::homePath();
    const QStringList specificCandidates = {
        userHome + QStringLiteral("/AppData/Local/Programs/Python/Python314/python.exe"),
        userHome + QStringLiteral("/AppData/Local/Programs/Python/Python313/python.exe"),
        userHome + QStringLiteral("/AppData/Local/Programs/Python/Python312/python.exe"),
        userHome + QStringLiteral("/AppData/Local/Programs/Python/Python311/python.exe"),
        userHome + QStringLiteral("/AppData/Local/Programs/Python/Python310/python.exe"),
        userHome + QStringLiteral("/AppData/Local/Programs/Python/Python39/python.exe"),
        QStringLiteral("C:/Python314/python.exe"),
        QStringLiteral("C:/Python313/python.exe"),
        QStringLiteral("C:/Python312/python.exe"),
        QStringLiteral("C:/Python311/python.exe"),
        QStringLiteral("C:/Python310/python.exe"),
    };
    for (const QString &candidate : specificCandidates) {
        if (QFileInfo::exists(candidate)) {
            return candidate;
        }
    }

    const QString fromPath = QStandardPaths::findExecutable(QStringLiteral("python"));
    if (!fromPath.isEmpty() && !fromPath.contains(QStringLiteral("WindowsApps"), Qt::CaseInsensitive)) {
        return fromPath;
    }

    const QString pyLauncher = QStandardPaths::findExecutable(QStringLiteral("py"));
    if (!pyLauncher.isEmpty()) {
        return pyLauncher;
    }

    // Возвращаем пустую строку, если реальный Python не установлен (чтобы не запускать заглушку Microsoft Store)
    return QString();
}

static QString resolveYtDlpPath()
{
    const QStringList localCandidates = {
        QCoreApplication::applicationDirPath() + QStringLiteral("/yt-dlp.exe"),
        QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + QStringLiteral("/yt-dlp.exe"),
        QStringLiteral("C:/dev/player/yt-dlp.exe"),
    };
    for (const QString &cand : localCandidates) {
        if (QFileInfo::exists(cand)) {
            return cand;
        }
    }
    return QStandardPaths::findExecutable(QStringLiteral("yt-dlp"));
}

static QString sanitizeDownloadBaseName(const QString &artist, const QString &title)
{
    QString raw = QStringLiteral("%1 - %2").arg(artist.trimmed(), title.trimmed());
    raw.replace(QChar(0x00A0), QLatin1Char(' '));
    static const QRegularExpression badChars(QStringLiteral("[<>:\"/\\\\|?*]"));
    raw.replace(badChars, QStringLiteral("_"));
    raw = raw.trimmed();
    while (raw.endsWith(QLatin1Char('.'))) raw.chop(1);
    return raw.isEmpty() ? QStringLiteral("track") : raw;
}

// Формирует сетевой запрос к Spotify Web API с общими заголовками
static QNetworkRequest makeSpotifyApiRequest(const QUrl &url, const QString &accessToken)
{
    QNetworkRequest request(url);
    request.setRawHeader("Authorization", QStringLiteral("Bearer %1").arg(accessToken).toUtf8());
    request.setRawHeader("Accept", "application/json");
    request.setRawHeader("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36");
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    return request;
}

// Извлекает человекочитаемое описание ошибки Spotify Web API и логирует HTTP-код в pulse_debug.log
static QString extractSpotifyApiError(QNetworkReply *reply, int &outHttpCode, QString &outPlainBody)
{
    outHttpCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const QByteArray errData = reply->readAll();
    outPlainBody = QString::fromUtf8(errData).trimmed();

    QString detailedMsg;
    const QJsonDocument errDoc = QJsonDocument::fromJson(errData);
    if (errDoc.isObject()) {
        const QJsonObject obj = errDoc.object();
        if (obj.contains(QStringLiteral("error"))) {
            const QJsonValue errVal = obj.value(QStringLiteral("error"));
            if (errVal.isObject()) {
                detailedMsg = errVal.toObject().value(QStringLiteral("message")).toString();
            } else if (errVal.isString()) {
                detailedMsg = errVal.toString();
            }
        }
        if (detailedMsg.isEmpty() && obj.contains(QStringLiteral("error_description"))) {
            detailedMsg = obj.value(QStringLiteral("error_description")).toString();
        }
    } else if (!outPlainBody.isEmpty() && !outPlainBody.startsWith(QLatin1Char('<'))) {
        detailedMsg = outPlainBody.left(240);
    }

    qWarning().noquote() << QStringLiteral("[Spotify] HTTP %1 | %2 | %3 | %4")
                            .arg(outHttpCode)
                            .arg(reply->url().toString(),
                                 detailedMsg.isEmpty() ? reply->errorString() : detailedMsg,
                                 outPlainBody.left(200));
    return detailedMsg;
}

static QString formatSpotify403Message(const QString &detailedMsg, const QString &plainBody)
{
    if (plainBody.contains(QStringLiteral("unavailable in this country"), Qt::CaseInsensitive) ||
        detailedMsg.contains(QStringLiteral("unavailable in this country"), Qt::CaseInsensitive)) {
        return QObject::tr("Spotify (403): Spotify Web API заблокирован для вашего IP-региона (unavailable in this country). Zapret обходит только DPI в браузере и не меняет IP — включите VPN (TUN) или системный прокси.");
    }
    if (plainBody.contains(QStringLiteral("premium subscription required"), Qt::CaseInsensitive) ||
        detailedMsg.contains(QStringLiteral("premium subscription required"), Qt::CaseInsensitive)) {
        return QObject::tr("Spotify (403): для работы Web API требуется активная подписка Premium у владельца Client ID.");
    }
    if (plainBody.contains(QStringLiteral("not registered"), Qt::CaseInsensitive) ||
        detailedMsg.contains(QStringLiteral("not registered"), Qt::CaseInsensitive)) {
        return QObject::tr("Spotify (403): ваш аккаунт не добавлен в это приложение Spotify (Development Mode).\n"
                           "Как подключиться:\n"
                           "1. Откройте https://developer.spotify.com/dashboard и нажмите «Create app».\n"
                           "2. Выберите «Web API» и укажите Redirect URI: http://127.0.0.1:8888/callback\n"
                           "3. Скопируйте свой Client ID и вставьте его в настройки Spotify в Pulse (или попросите владельца Client ID добавить ваш email в User Management).");
    }
    if (!detailedMsg.isEmpty()) {
        return QObject::tr("Spotify (403): %1").arg(detailedMsg);
    }
    return QObject::tr("Spotify (403 Forbidden): доступ к API отклонён (проверьте регион IP / VPN или права в Developer Dashboard).");
}

static SpotifyManager *s_spotifyInstance = nullptr;

SpotifyManager *SpotifyManager::instance()
{
    return s_spotifyInstance;
}

SpotifyManager::SpotifyManager(QObject *parent)
    : QObject(parent)
{
    s_spotifyInstance = this;
    // Загружаем сохранённый Client ID или используем зафиксированный пользователем
    QSettings s;
    m_clientId = s.value(QStringLiteral("spotify/client_id"), QStringLiteral("4f17310add3e460884e40db5275fb92c")).toString();
    if (m_clientId.isEmpty() || m_clientId == QStringLiteral("23c683cba63945c2be620c3886f4a8dc")) {
        m_clientId = QStringLiteral("4f17310add3e460884e40db5275fb92c");
        s.setValue(QStringLiteral("spotify/client_id"), m_clientId);
    }

    connect(&m_redirectServer, &QTcpServer::newConnection, this, &SpotifyManager::onNewHttpConnection);

    m_downloadProcess = new QProcess(this);
    m_downloadProcess->setProcessChannelMode(QProcess::SeparateChannels);
    connect(m_downloadProcess, &QProcess::finished, this, &SpotifyManager::onDownloadProcessFinished);
    connect(m_downloadProcess, &QProcess::errorOccurred, this, &SpotifyManager::onDownloadProcessError);
    connect(m_downloadProcess, &QProcess::readyReadStandardOutput, this, [this]() {
        const QByteArray chunk = m_downloadProcess->readAllStandardOutput();
        m_downloadStdout.append(chunk);
        const QString out = QString::fromUtf8(chunk);
        const QStringList lines = out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            const QString trimmed = line.trimmed();
            if (trimmed.startsWith(QStringLiteral("PROGRESS:"))) {
                bool ok = false;
                double p = trimmed.mid(9).toDouble(&ok);
                if (ok && m_totalDownloadCount > 0) {
                    qreal overall = ((qreal)(m_currentDownloadIndex - 1) + p) / (qreal)m_totalDownloadCount;
                    setDownloadProgress(overall);
                }
            }
        }
    });

    // Загружаем и применяем настройки прокси до старта фоновых сетевых запросов Spotify
    loadProxySettings();

    // Подгружаем дисковый кэш прямых аудиопотоков (~/.pulse_stream_cache.json) в RAM,
    // чтобы недавние треки (до 4 часов) стартовали за 0 мс без запуска Python
    const QString streamCachePath = QDir::homePath() + QStringLiteral("/.pulse_stream_cache.json");
    QFile cacheFile(streamCachePath);
    if (cacheFile.open(QIODevice::ReadOnly)) {
        const QJsonDocument cacheDoc = QJsonDocument::fromJson(cacheFile.readAll());
        cacheFile.close();
        if (cacheDoc.isObject()) {
            const qint64 nowSec = QDateTime::currentSecsSinceEpoch();
            const QJsonObject rootObj = cacheDoc.object();
            for (auto it = rootObj.constBegin(); it != rootObj.constEnd(); ++it) {
                const QJsonObject entry = it.value().toObject();
                const qint64 ts = static_cast<qint64>(entry.value(QStringLiteral("timestamp")).toDouble());
                const QString sUrl = entry.value(QStringLiteral("streamUrl")).toString();
                if (!sUrl.isEmpty() && ts > 0 && (nowSec - ts) < 14400) {
                    const QString leftPart = it.key().section(QStringLiteral(" | "), 0, 0);
                    const int sepIdx = leftPart.indexOf(QStringLiteral(" - "));
                    if (sepIdx > 0) {
                        const QString cArtist = leftPart.left(sepIdx);
                        const QString cTitle = leftPart.mid(sepIdx + 3);
                        m_resolvedStreamUrls.insert(makeTrackKey(cArtist, cTitle), sUrl);
                    }
                }
            }
        }
    }
    loadProxySettings();

    // Автоматическая проверка сохранённой сессии при старте
    loadTokens();
}

SpotifyManager::~SpotifyManager()
{
    if (s_spotifyInstance == this) {
        s_spotifyInstance = nullptr;
    }
    if (m_downloadProcess && m_downloadProcess->state() != QProcess::NotRunning) {
        m_downloadProcess->kill();
    }
    if (m_redirectServer.isListening()) {
        m_redirectServer.close();
    }
}

void SpotifyManager::setClientId(const QString &id)
{
    const QString trimmed = id.trimmed();
    if (m_clientId != trimmed) {
        m_clientId = trimmed;
        QSettings s;
        s.setValue(QStringLiteral("spotify/client_id"), m_clientId);
        emit clientIdChanged();
        if (m_isAuthenticating) {
            cancelLogin();
        }
    }
}

QVariantMap SpotifyManager::userProfile() const
{
    QVariantMap map;
    map[QStringLiteral("displayName")] = !m_userName.isEmpty() ? m_userName : tr("Пользователь Spotify");
    map[QStringLiteral("email")] = m_userEmail;
    map[QStringLiteral("avatarUrl")] = m_userAvatar;
    map[QStringLiteral("isPremium")] = m_isPremium;
    return map;
}

void SpotifyManager::cancelLogin()
{
    if (m_redirectServer.isListening()) {
        m_redirectServer.close();
    }
    setAuthenticating(false);
    setStatus(tr("Авторизация отменена"));
}

void SpotifyManager::setStatus(const QString &msg)
{
    if (m_statusMessage != msg) {
        m_statusMessage = msg;
        emit statusMessageChanged();
    }
}

void SpotifyManager::setAuthenticating(bool auth)
{
    if (m_isAuthenticating != auth) {
        m_isAuthenticating = auth;
        emit authenticatingChanged();
    }
}

void SpotifyManager::setConnected(bool conn)
{
    if (m_isConnected != conn) {
        m_isConnected = conn;
        emit connectedChanged();
    }
}

void SpotifyManager::generatePkceCodes()
{
    // Генерация криптографически надёжного code_verifier (32 байта -> 43 символа base64url)
    QByteArray randomBytes(32, 0);
    for (int i = 0; i < randomBytes.size(); ++i) {
        randomBytes[i] = static_cast<char>(QRandomGenerator::global()->bounded(256));
    }
    m_codeVerifier = QString::fromLatin1(randomBytes.toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals));

    // Вычисление SHA-256 хеша для code_challenge
    const QByteArray hash = QCryptographicHash::hash(m_codeVerifier.toUtf8(), QCryptographicHash::Sha256);
    m_codeChallenge = QString::fromLatin1(hash.toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals));
}

void SpotifyManager::startLogin()
{
    if (m_clientId.isEmpty()) {
        setStatus(tr("Укажите Client ID Spotify в настройках"));
        emit loginFailed(m_statusMessage);
        return;
    }

    setAuthenticating(true);
    setStatus(tr("Ожидание авторизации в браузере..."));

    // Подготовка PKCE ключей
    generatePkceCodes();

    // Запуск локального легковесного HTTP-сервера для перехвата ответа от Spotify
    if (m_redirectServer.isListening()) {
        m_redirectServer.close();
    }

    if (!m_redirectServer.listen(QHostAddress::LocalHost, REDIRECT_PORT)) {
        setAuthenticating(false);
        setStatus(tr("Не удалось открыть порт %1 для ответа Spotify").arg(REDIRECT_PORT));
        emit loginFailed(m_statusMessage);
        return;
    }

    // Формирование ссылки авторизации Spotify OAuth 2.0 PKCE
    const QString redirectUri = QStringLiteral("http://127.0.0.1:%1/callback").arg(REDIRECT_PORT);
    const QString scopes = QStringLiteral("user-read-private user-read-email playlist-read-private playlist-read-collaborative user-library-read user-library-modify");

    QUrl authUrl(QStringLiteral("https://accounts.spotify.com/authorize"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("client_id"), m_clientId);
    query.addQueryItem(QStringLiteral("response_type"), QStringLiteral("code"));
    query.addQueryItem(QStringLiteral("redirect_uri"), redirectUri);
    query.addQueryItem(QStringLiteral("code_challenge_method"), QStringLiteral("S256"));
    query.addQueryItem(QStringLiteral("code_challenge"), m_codeChallenge);
    query.addQueryItem(QStringLiteral("scope"), scopes);
    query.addQueryItem(QStringLiteral("show_dialog"), QStringLiteral("true"));
    authUrl.setQuery(query);

    // Открытие браузера по умолчанию
    QDesktopServices::openUrl(authUrl);
}

void SpotifyManager::onNewHttpConnection()
{
    QTcpSocket *socket = m_redirectServer.nextPendingConnection();
    if (!socket) return;

    connect(socket, &QTcpSocket::readyRead, this, [this, socket]() {
        const QByteArray req = socket->readAll();
        const QString reqStr = QString::fromUtf8(req);

        // Парсим строку запроса вида: GET /callback?code=AQD... HTTP/1.1
        const int getIdx = reqStr.indexOf(QStringLiteral("GET /callback?"));
        QString authCode;
        QString authError;

        if (getIdx != -1) {
            const int endIdx = reqStr.indexOf(QStringLiteral(" HTTP/"), getIdx);
            if (endIdx != -1) {
                const QString queryStr = reqStr.mid(getIdx + 14, endIdx - (getIdx + 14));
                const QUrlQuery q(queryStr);
                authCode = q.queryItemValue(QStringLiteral("code"));
                authError = q.queryItemValue(QStringLiteral("error"));
            }
        }

        // Отправляем красивый ответ в браузер
        QByteArray resp;
        resp += "HTTP/1.1 200 OK\r\n";
        resp += "Content-Type: text/html; charset=utf-8\r\n";
        resp += "Connection: close\r\n\r\n";

        if (!authCode.isEmpty()) {
            resp += "<!DOCTYPE html><html><head><meta charset='utf-8'><title>Pulse — Spotify</title>"
                    "<style>body{background:#121218;color:#fff;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;"
                    "display:flex;align-items:center;justify-content:center;height:100vh;margin:0;}"
                    ".card{background:rgba(255,255,255,0.06);border:1px solid rgba(255,255,255,0.15);padding:40px 48px;border-radius:24px;text-align:center;max-width:400px;box-shadow:0 12px 40px rgba(0,0,0,0.6);backdrop-filter:blur(20px);}"
                    "h1{color:#1db954;margin:0 0 12px;font-size:24px;}p{color:#ccc;margin:0;font-size:15px;line-height:1.5;}</style></head>"
                    "<body><div class='card'><h1>Успешно подключено!</h1><p>Spotify теперь синхронизирован с плеером <b>Pulse</b>.<br>Эту вкладку браузера можно закрыть.</p></div></body></html>";
        } else {
            resp += "<!DOCTYPE html><html><head><meta charset='utf-8'><title>Pulse — Ошибка</title>"
                    "<style>body{background:#121218;color:#fff;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;"
                    "display:flex;align-items:center;justify-content:center;height:100vh;margin:0;}"
                    ".card{background:rgba(255,255,255,0.06);border:1px solid rgba(255,255,255,0.15);padding:40px 48px;border-radius:24px;text-align:center;max-width:400px;box-shadow:0 12px 40px rgba(0,0,0,0.6);}"
                    "h1{color:#e74c3c;margin:0 0 12px;font-size:24px;}p{color:#ccc;margin:0;font-size:15px;line-height:1.5;}</style></head>"
                    "<body><div class='card'><h1>Вход отменён</h1><p>Авторизация через Spotify была отклонена.<br>Вы можете закрыть эту вкладку.</p></div></body></html>";
        }

        socket->write(resp);
        socket->flush();
        socket->disconnectFromHost();

        // Останавливаем локальный сервер
        m_redirectServer.close();

        if (!authCode.isEmpty()) {
            setStatus(tr("Получение токенов доступа..."));
            exchangeCodeForTokens(authCode);
        } else {
            setAuthenticating(false);
            setStatus(tr("Вход в Spotify был отменён: %1").arg(authError.isEmpty() ? tr("Отклонено пользователем") : authError));
            emit loginFailed(m_statusMessage);
        }
    });
}

void SpotifyManager::exchangeCodeForTokens(const QString &code)
{
    const QString redirectUri = QStringLiteral("http://127.0.0.1:%1/callback").arg(REDIRECT_PORT);

    QNetworkRequest request(QUrl(QStringLiteral("https://accounts.spotify.com/api/token")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/x-www-form-urlencoded"));

    QUrlQuery body;
    body.addQueryItem(QStringLiteral("grant_type"), QStringLiteral("authorization_code"));
    body.addQueryItem(QStringLiteral("code"), code);
    body.addQueryItem(QStringLiteral("redirect_uri"), redirectUri);
    body.addQueryItem(QStringLiteral("client_id"), m_clientId);
    body.addQueryItem(QStringLiteral("code_verifier"), m_codeVerifier);

    QNetworkReply *reply = m_nam.post(request, body.toString(QUrl::FullyEncoded).toUtf8());
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        onTokenReplyFinished(reply);
    });
}

void SpotifyManager::onTokenReplyFinished(QNetworkReply *reply)
{
    reply->deleteLater();
    setAuthenticating(false);

    if (reply->error() != QNetworkReply::NoError) {
        const QString err = reply->errorString();
        setStatus(tr("Ошибка получения токена: %1").arg(err));
        emit loginFailed(m_statusMessage);
        return;
    }

    const QByteArray data = reply->readAll();
    const QJsonDocument doc = QJsonDocument::fromJson(data);
    if (!doc.isObject()) {
        setStatus(tr("Некорректный ответ от серверов Spotify"));
        emit loginFailed(m_statusMessage);
        return;
    }

    const QJsonObject obj = doc.object();
    m_accessToken = obj.value(QStringLiteral("access_token")).toString();
    m_refreshToken = obj.value(QStringLiteral("refresh_token")).toString();
    const int expiresIn = obj.value(QStringLiteral("expires_in")).toInt(3600);
    m_tokenExpiry = QDateTime::currentDateTime().addSecs(expiresIn - 60);

    saveTokens();
    setStatus(tr("Авторизация успешна. Загрузка профиля..."));

    // Загружаем профиль пользователя и любимые треки
    fetchUserProfile();
    fetchLikedSongs();
}

void SpotifyManager::refreshAccessToken()
{
    if (m_refreshToken.isEmpty() || m_clientId.isEmpty()) {
        logout();
        return;
    }

    QNetworkRequest request(QUrl(QStringLiteral("https://accounts.spotify.com/api/token")));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/x-www-form-urlencoded"));

    QUrlQuery body;
    body.addQueryItem(QStringLiteral("grant_type"), QStringLiteral("refresh_token"));
    body.addQueryItem(QStringLiteral("refresh_token"), m_refreshToken);
    body.addQueryItem(QStringLiteral("client_id"), m_clientId);

    QNetworkReply *reply = m_nam.post(request, body.toString(QUrl::FullyEncoded).toUtf8());
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        onRefreshTokenFinished(reply);
    });
}

void SpotifyManager::onRefreshTokenFinished(QNetworkReply *reply)
{
    reply->deleteLater();

    if (reply->error() != QNetworkReply::NoError) {
        int httpCode = 0;
        QString plainBody;
        const QString detailedMsg = extractSpotifyApiError(reply, httpCode, plainBody);
        if (httpCode == 403) {
            setStatus(formatSpotify403Message(detailedMsg, plainBody));
            emit loginFailed(m_statusMessage);
        } else if (httpCode == 400 || httpCode == 401) {
            // Сбрасываем сессию только если refresh_token действительно отозван или недействителен
            logout();
        } else {
            setStatus(tr("Не удалось обновить токен Spotify: %1").arg(detailedMsg.isEmpty() ? reply->errorString() : detailedMsg));
        }
        return;
    }

    const QByteArray data = reply->readAll();
    const QJsonDocument doc = QJsonDocument::fromJson(data);
    if (doc.isObject()) {
        const QJsonObject obj = doc.object();
        m_accessToken = obj.value(QStringLiteral("access_token")).toString();
        if (obj.contains(QStringLiteral("refresh_token"))) {
            m_refreshToken = obj.value(QStringLiteral("refresh_token")).toString();
        }
        const int expiresIn = obj.value(QStringLiteral("expires_in")).toInt(3600);
        m_tokenExpiry = QDateTime::currentDateTime().addSecs(expiresIn - 60);
        saveTokens();

        if (!m_isConnected || m_userName.isEmpty()) {
            fetchUserProfile();
        }
        fetchLikedSongs();

        if (!m_pendingSearchQuery.isEmpty()) {
            const QString pending = m_pendingSearchQuery;
            m_pendingSearchQuery.clear();
            searchSpotify(pending);
        }

        if (m_pendingRecommendations) {
            m_pendingRecommendations = false;
            fetchRecommendations();
        }
    }
}

void SpotifyManager::fetchUserProfile()
{
    if (m_accessToken.isEmpty()) return;

    // Если токен истёк — обновляем перед запросом
    if (QDateTime::currentDateTime() >= m_tokenExpiry && !m_refreshToken.isEmpty()) {
        refreshAccessToken();
        return;
    }

    const QNetworkRequest request = makeSpotifyApiRequest(QUrl(QStringLiteral("https://api.spotify.com/v1/me")), m_accessToken);

    QNetworkReply *reply = m_nam.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        onProfileReplyFinished(reply);
    });
}

void SpotifyManager::onProfileReplyFinished(QNetworkReply *reply)
{
    reply->deleteLater();

    int httpCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();

    if (reply->error() != QNetworkReply::NoError || httpCode >= 400) {
        // Если 401 — пробуем обновить токен
        if (httpCode == 401) {
            refreshAccessToken();
            return;
        }

        QString plainBody;
        const QString detailedMsg = extractSpotifyApiError(reply, httpCode, plainBody);

        if (httpCode == 403) {
            setStatus(formatSpotify403Message(detailedMsg, plainBody));
            emit loginFailed(m_statusMessage);
        } else if (!detailedMsg.isEmpty()) {
            setStatus(tr("Ошибка Spotify (%1): %2").arg(httpCode).arg(detailedMsg));
            emit loginFailed(m_statusMessage);
        } else {
            setStatus(tr("Не удалось загрузить профиль: %1").arg(reply->errorString()));
            emit loginFailed(m_statusMessage);
        }
        return;
    }

    const QByteArray data = reply->readAll();
    const QJsonDocument doc = QJsonDocument::fromJson(data);
    if (doc.isObject()) {
        const QJsonObject obj = doc.object();
        m_userName = obj.value(QStringLiteral("display_name")).toString();
        m_userEmail = obj.value(QStringLiteral("email")).toString();
        m_isPremium = (obj.value(QStringLiteral("product")).toString() == QStringLiteral("premium"));

        const QJsonArray images = obj.value(QStringLiteral("images")).toArray();
        if (!images.isEmpty()) {
            m_userAvatar = images.first().toObject().value(QStringLiteral("url")).toString();
        } else {
            m_userAvatar.clear();
        }

        setConnected(true);
        saveTokens();
        setStatus(tr("Подключено: %1%2").arg(m_userName, m_isPremium ? QStringLiteral(" (Premium)") : QString()));
        emit userChanged();
        emit loginSuccess();
    }
}

void SpotifyManager::saveTokens()
{
    QSettings s;
    s.setValue(QStringLiteral("spotify/access_token"), m_accessToken.toUtf8().toBase64());
    s.setValue(QStringLiteral("spotify/refresh_token"), m_refreshToken.toUtf8().toBase64());
    s.setValue(QStringLiteral("spotify/token_expiry"), m_tokenExpiry.toString(Qt::ISODate));
    s.setValue(QStringLiteral("spotify/user_name"), m_userName);
    s.setValue(QStringLiteral("spotify/user_email"), m_userEmail);
    s.setValue(QStringLiteral("spotify/user_avatar"), m_userAvatar);
    s.setValue(QStringLiteral("spotify/is_premium"), m_isPremium);
    s.setValue(QStringLiteral("spotify/liked_track_ids"), QStringList(m_likedTrackIds.values()));
    s.setValue(QStringLiteral("spotify/liked_track_keys"), QStringList(m_likedTrackKeys.values()));

    if (!m_likedTracks.isEmpty()) {
        QJsonArray likedArr;
        for (const auto &v : m_likedTracks) {
            likedArr.append(QJsonObject::fromVariantMap(v.toMap()));
        }
        s.setValue(QStringLiteral("spotify/cached_liked_tracks"), QString::fromUtf8(QJsonDocument(likedArr).toJson(QJsonDocument::Compact)));
    }
}

void SpotifyManager::loadTokens()
{
    QSettings s;
    const QByteArray encAccess = s.value(QStringLiteral("spotify/access_token")).toByteArray();
    const QByteArray encRefresh = s.value(QStringLiteral("spotify/refresh_token")).toByteArray();

    m_accessToken = QString::fromUtf8(QByteArray::fromBase64(encAccess));
    m_refreshToken = QString::fromUtf8(QByteArray::fromBase64(encRefresh));
    m_tokenExpiry = QDateTime::fromString(s.value(QStringLiteral("spotify/token_expiry")).toString(), Qt::ISODate);
    m_userName = s.value(QStringLiteral("spotify/user_name")).toString();
    m_userEmail = s.value(QStringLiteral("spotify/user_email")).toString();
    m_userAvatar = s.value(QStringLiteral("spotify/user_avatar")).toString();
    m_isPremium = s.value(QStringLiteral("spotify/is_premium"), false).toBool();

    const QStringList ids = s.value(QStringLiteral("spotify/liked_track_ids")).toStringList();
    const QStringList keys = s.value(QStringLiteral("spotify/liked_track_keys")).toStringList();
    m_likedTrackIds = QSet<QString>(ids.begin(), ids.end());
    m_likedTrackKeys = QSet<QString>(keys.begin(), keys.end());

    const QString likedJson = s.value(QStringLiteral("spotify/cached_liked_tracks")).toString();
    if (!likedJson.isEmpty()) {
        const QJsonDocument doc = QJsonDocument::fromJson(likedJson.toUtf8());
        if (doc.isArray()) {
            m_likedTracks.clear();
            const QJsonArray arr = doc.array();
            for (const auto &v : arr) {
                m_likedTracks.append(v.toObject().toVariantMap());
            }
            emit likedTracksChanged();
        }
    }

    if (!m_refreshToken.isEmpty()) {
        setConnected(true);
        emit userChanged();

        if (QDateTime::currentDateTime() >= m_tokenExpiry) {
            refreshAccessToken();
        } else {
            fetchUserProfile();
            fetchLikedSongs();
        }
    }
}

void SpotifyManager::clearTokens()
{
    QSettings s;
    s.remove(QStringLiteral("spotify/access_token"));
    s.remove(QStringLiteral("spotify/refresh_token"));
    s.remove(QStringLiteral("spotify/token_expiry"));
    s.remove(QStringLiteral("spotify/user_name"));
    s.remove(QStringLiteral("spotify/user_email"));
    s.remove(QStringLiteral("spotify/user_avatar"));
    s.remove(QStringLiteral("spotify/is_premium"));
    s.remove(QStringLiteral("spotify/liked_track_ids"));
    s.remove(QStringLiteral("spotify/liked_track_keys"));
    s.remove(QStringLiteral("spotify/cached_liked_tracks"));

    m_accessToken.clear();
    m_refreshToken.clear();
    m_tokenExpiry = QDateTime();
    m_userName.clear();
    m_userEmail.clear();
    m_userAvatar.clear();
    m_isPremium = false;
    m_likedTracks.clear();
    m_likedTrackIds.clear();
    m_likedTrackKeys.clear();
    emit likedTracksChanged();
}

void SpotifyManager::logout()
{
    clearTokens();
    setConnected(false);
    setAuthenticating(false);
    setStatus(tr("Spotify отключён"));
    emit userChanged();
}

void SpotifyManager::checkSavedSession()
{
    loadTokens();
}

void SpotifyManager::setLoadingPlaylists(bool loading)
{
    if (m_isLoadingPlaylists != loading) {
        m_isLoadingPlaylists = loading;
        emit loadingPlaylistsChanged();
    }
}

void SpotifyManager::setIsImporting(bool importing, const QString &statusText)
{
    bool changed = false;
    if (m_isImporting != importing) {
        m_isImporting = importing;
        emit isImportingChanged();
        changed = true;
    }
    if (!statusText.isEmpty() && m_importStatus != statusText) {
        m_importStatus = statusText;
        emit importStatusChanged();
        changed = true;
    }
    if (changed && !statusText.isEmpty()) {
        setStatus(statusText);
    }
}

void SpotifyManager::fetchPlaylists()
{
    if (!m_isConnected || m_accessToken.isEmpty()) {
        setStatus(tr("Для загрузки плейлистов необходимо войти в Spotify"));
        return;
    }

    if (QDateTime::currentDateTime() >= m_tokenExpiry) {
        refreshAccessToken();
        return;
    }

    setLoadingPlaylists(true);
    setStatus(tr("Загрузка плейлистов из Spotify..."));

    const QNetworkRequest request = makeSpotifyApiRequest(QUrl(QStringLiteral("https://api.spotify.com/v1/me/playlists?limit=50")), m_accessToken);

    QNetworkReply *reply = m_nam.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        onPlaylistsReplyFinished(reply);
    });
}

void SpotifyManager::onPlaylistsReplyFinished(QNetworkReply *reply)
{
    reply->deleteLater();
    setLoadingPlaylists(false);

    int httpCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();

    if (reply->error() != QNetworkReply::NoError || httpCode >= 400) {
        if (httpCode == 401) {
            refreshAccessToken();
            return;
        }

        QString plainBody;
        const QString detailedMsg = extractSpotifyApiError(reply, httpCode, plainBody);

        if (httpCode == 403) {
            setStatus(formatSpotify403Message(detailedMsg, plainBody));
        } else if (!detailedMsg.isEmpty()) {
            setStatus(tr("Ошибка Spotify (%1): %2").arg(httpCode).arg(detailedMsg));
        } else {
            setStatus(tr("Ошибка загрузки плейлистов: %1").arg(reply->errorString()));
        }
        return;
    }

    const QByteArray data = reply->readAll();
    const QJsonDocument doc = QJsonDocument::fromJson(data);
    if (!doc.isObject()) {
        setStatus(tr("Некорректный ответ от Spotify API"));
        return;
    }

    const QJsonArray items = doc.object().value(QStringLiteral("items")).toArray();
    QVariantList list;
    for (const auto &itemVal : items) {
        const QJsonObject item = itemVal.toObject();
        QVariantMap pl;
        pl[QStringLiteral("id")] = item.value(QStringLiteral("id")).toString();
        pl[QStringLiteral("name")] = item.value(QStringLiteral("name")).toString();
        pl[QStringLiteral("description")] = item.value(QStringLiteral("description")).toString();

        // Spotify API (февраль 2026+) использует поле items вместо tracks
        QJsonObject tracksObj = item.value(QStringLiteral("items")).toObject();
        if (tracksObj.isEmpty()) {
            tracksObj = item.value(QStringLiteral("tracks")).toObject();
        }
        const int totalCount = tracksObj.value(QStringLiteral("total")).toInt();
        pl[QStringLiteral("totalTracks")] = totalCount;
        pl[QStringLiteral("trackCount")] = totalCount;

        const QJsonObject ownerObj = item.value(QStringLiteral("owner")).toObject();
        pl[QStringLiteral("owner")] = ownerObj.value(QStringLiteral("display_name")).toString();

        pl[QStringLiteral("uri")] = item.value(QStringLiteral("uri")).toString();

        const QJsonObject extUrls = item.value(QStringLiteral("external_urls")).toObject();
        pl[QStringLiteral("externalUrl")] = extUrls.value(QStringLiteral("spotify")).toString();

        const QJsonArray images = item.value(QStringLiteral("images")).toArray();
        if (!images.isEmpty()) {
            pl[QStringLiteral("coverUrl")] = images.first().toObject().value(QStringLiteral("url")).toString();
        } else {
            pl[QStringLiteral("coverUrl")] = QString();
        }

        list.append(pl);
    }

    m_playlists = list;
    emit playlistsChanged();
    emit playlistsLoaded(list);
    setStatus(tr("Загружено %1 плейлистов из Spotify").arg(list.size()));
}

void SpotifyManager::fetchPlaylistTracks(const QString &playlistId)
{
    if (!m_isConnected || m_accessToken.isEmpty() || playlistId.isEmpty()) return;

    if (QDateTime::currentDateTime() >= m_tokenExpiry) {
        refreshAccessToken();
        return;
    }

    const QString url = QStringLiteral("https://api.spotify.com/v1/playlists/%1/tracks?limit=100&market=from_token").arg(playlistId);
    const QNetworkRequest request = makeSpotifyApiRequest(QUrl(url), m_accessToken);

    QNetworkReply *reply = m_nam.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, playlistId]() {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            int httpCode = 0;
            QString plainBody;
            const QString detailedMsg = extractSpotifyApiError(reply, httpCode, plainBody);
            if (httpCode == 403) {
                setStatus(formatSpotify403Message(detailedMsg, plainBody));
            }
            return;
        }

        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        if (!doc.isObject()) return;

        const QJsonArray items = doc.object().value(QStringLiteral("items")).toArray();
        QVariantList tracks;
        for (const auto &itemVal : items) {
            QJsonObject trackObj = itemVal.toObject().value(QStringLiteral("track")).toObject();
            if (trackObj.isEmpty()) {
                trackObj = itemVal.toObject().value(QStringLiteral("item")).toObject();
            }
            if (trackObj.isEmpty()) continue;

            QVariantMap t;
            t[QStringLiteral("id")] = trackObj.value(QStringLiteral("id")).toString();
            t[QStringLiteral("title")] = trackObj.value(QStringLiteral("name")).toString();

            const QJsonArray artists = trackObj.value(QStringLiteral("artists")).toArray();
            QStringList artistNames;
            for (const auto &art : artists) {
                artistNames.append(art.toObject().value(QStringLiteral("name")).toString());
            }
            t[QStringLiteral("artist")] = artistNames.join(QStringLiteral(", "));
            t[QStringLiteral("artists")] = QVariant::fromValue(artistNames);

            const QJsonObject albumObj = trackObj.value(QStringLiteral("album")).toObject();
            t[QStringLiteral("album")] = albumObj.value(QStringLiteral("name")).toString();
            t[QStringLiteral("albumId")] = albumObj.value(QStringLiteral("id")).toString();

            const QJsonArray albumImages = albumObj.value(QStringLiteral("images")).toArray();
            if (!albumImages.isEmpty()) {
                t[QStringLiteral("coverUrl")] = albumImages.first().toObject().value(QStringLiteral("url")).toString();
            } else {
                t[QStringLiteral("coverUrl")] = QString();
            }

            const int ms = trackObj.value(QStringLiteral("duration_ms")).toInt();
            t[QStringLiteral("durationMs")] = ms;
            const int totalSec = ms / 1000;
            t[QStringLiteral("durationText")] = QStringLiteral("%1:%2")
                .arg(totalSec / 60)
                .arg(totalSec % 60, 2, 10, QLatin1Char('0'));
            t[QStringLiteral("uri")] = trackObj.value(QStringLiteral("uri")).toString();

            tracks.append(t);
        }

        emit playlistTracksLoaded(playlistId, tracks);
    });
}

static QString normalizeForMatch(const QString &str)
{
    QString res = str.toLower();
    // Замена ё -> е для русского языка
    res.replace(QChar(0x0451), QChar(0x0435));
    // Очистка от (feat. ...), [feat. ...], (with ...), (prod. ...) - regex компилируется один раз
    static const QRegularExpression reFeat(QStringLiteral("\\((?:feat|with|prod|ft)\\b.*?\\)|\\[(?:feat|with|prod|ft)\\b.*?\\]"), QRegularExpression::CaseInsensitiveOption);
    res.remove(reFeat);
    // Очистка от саундтреков [From ...], (From ...)
    static const QRegularExpression reFrom(QStringLiteral("\\(from\\b.*?\\)|\\[from\\b.*?\\]"), QRegularExpression::CaseInsensitiveOption);
    res.remove(reFrom);
    // Очистка от ремастеров и версий (remaster...), (deluxe...), (bonus...), (radio edit...)
    static const QRegularExpression reRemaster(QStringLiteral("\\((?:remaster|deluxe|bonus|radio edit|official|audio).*?\\)|\\[(?:remaster|deluxe|bonus|radio edit|official|audio).*?\\]"), QRegularExpression::CaseInsensitiveOption);
    res.remove(reRemaster);
    // Очистка от спецсимволов и пунктуации
    static const QRegularExpression rePunct(QStringLiteral("[^\\p{L}\\p{N}\\s]"));
    res.remove(rePunct);
    const QString cleaned = res.simplified();
    // Для треков, чьё название состоит только из символов (например "?" у Outkast),
    // не обнуляем ключ поиска/сопоставления
    if (cleaned.isEmpty() && !str.trimmed().isEmpty()) {
        return str.trimmed().toLower();
    }
    return cleaned;
}

QString SpotifyManager::makeTrackKey(const QString &artist, const QString &title)
{
    return normalizeForMatch(artist) + QStringLiteral("|||") + normalizeForMatch(title);
}

void SpotifyManager::importParsedTracks(const QString &playlistName, const QVariantList &tracks)
{
    if (tracks.isEmpty()) {
        setIsImporting(false, tr("Список треков пуст"));
        emit playlistImportFailed(tr("В плейлисте нет треков для импорта"));
        return;
    }

    QString targetName = playlistName.trimmed();
    if (targetName.isEmpty()) {
        targetName = tr("Spotify Плейлист");
    }

    setIsImporting(true, tr("Сопоставление треков с медиатекой Pulse..."));

    // Создаём локальный плейлист в SQLite базе данных Pulse
    const int newPlaylistId = DatabaseManager::instance().createPlaylist(targetName, false);
    if (newPlaylistId <= 0) {
        setIsImporting(false, tr("Не удалось создать плейлист в Pulse"));
        emit playlistImportFailed(tr("Ошибка базы данных"));
        return;
    }

    // Собираем совпавшие ID треков из кэша или быстрого сопоставления
    QList<int> matchedTrackIds;
    for (const auto &trackVal : tracks) {
        const QVariantMap tMap = trackVal.toMap();
        const QString spotTitle = tMap.value(QStringLiteral("title")).toString();
        const QString spotArtist = tMap.value(QStringLiteral("artist")).toString();
        const QString key = makeTrackKey(spotArtist, spotTitle);
        int locId = m_matchedLocalTrackIds.value(key, -1);
        if (locId <= 0) {
            locId = findLocalTrackId(spotArtist, spotTitle);
            if (locId > 0) {
                m_matchedLocalTrackIds.insert(key, locId);
            }
        }
        if (locId > 0 && !matchedTrackIds.contains(locId)) {
            matchedTrackIds.append(locId);
        }
    }

    // Добавляем все совпавшие треки одним пакетом в рамках одной транзакции (без фризов и спама сигналов)
    if (!matchedTrackIds.isEmpty()) {
        DatabaseManager::instance().addTracksToPlaylist(newPlaylistId, matchedTrackIds);
    }

    const int matchedCount = matchedTrackIds.size();
    const int totalTracks = tracks.size();

    const QString resultMsg = tr("Импортирован плейлист «%1»: найдено %2 из %3 треков")
        .arg(targetName).arg(matchedCount).arg(totalTracks);
    setIsImporting(false, resultMsg);

    m_lastImportedPlaylistId = newPlaylistId;
    m_targetPlaylistId = newPlaylistId;
    m_targetPlaylistName = targetName;
    emit lastImportedPlaylistIdChanged();

    emit playlistImportFinished(newPlaylistId, matchedCount, totalTracks, targetName);
}

void SpotifyManager::importPlaylist(const QString &playlistId, const QString &customName)
{
    if (!m_isConnected || m_accessToken.isEmpty() || playlistId.isEmpty()) {
        emit playlistImportFailed(tr("Не удалось начать импорт: нет соединения"));
        return;
    }

    setIsImporting(true, tr("Получение треков плейлиста из Spotify..."));

    // Spotify Web API (февраль 2026+): /items вместо устаревшего /tracks
    const QString url = QStringLiteral("https://api.spotify.com/v1/playlists/%1/tracks?limit=100&market=from_token").arg(playlistId);
    const QNetworkRequest request = makeSpotifyApiRequest(QUrl(url), m_accessToken);

    QNetworkReply *reply = m_nam.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, playlistId, customName]() {
        onImportTracksReplyFinished(reply, playlistId, customName);
    });
}

void SpotifyManager::onImportTracksReplyFinished(QNetworkReply *reply, const QString &playlistId, const QString &customName)
{
    reply->deleteLater();

    if (reply->error() != QNetworkReply::NoError) {
        int httpCode = 0;
        QString plainBody;
        const QString detailedMsg = extractSpotifyApiError(reply, httpCode, plainBody);
        const QString errMsg = (httpCode == 403)
            ? formatSpotify403Message(detailedMsg, plainBody)
            : (!detailedMsg.isEmpty() ? detailedMsg : reply->errorString());
        setIsImporting(false, errMsg);
        emit playlistImportFailed(errMsg);
        return;
    }

    const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
    if (!doc.isObject()) {
        setIsImporting(false, tr("Некорректный ответ от Spotify API"));
        emit playlistImportFailed(tr("Некорректный JSON ответа"));
        return;
    }

    const QJsonArray items = doc.object().value(QStringLiteral("items")).toArray();
    if (items.isEmpty()) {
        setIsImporting(false, tr("Плейлист в Spotify пуст"));
        emit playlistImportFailed(tr("Плейлист пуст"));
        return;
    }

    // Определяем имя создаваемого плейлиста
    QString targetName = customName.trimmed();
    if (targetName.isEmpty()) {
        for (const auto &p : m_playlists) {
            const QVariantMap m = p.toMap();
            if (m.value(QStringLiteral("id")).toString() == playlistId) {
                targetName = m.value(QStringLiteral("name")).toString();
                break;
            }
        }
    }
    if (targetName.isEmpty()) {
        targetName = tr("Spotify Плейлист");
    }

    QVariantList parsedTracks;
    for (const auto &itemVal : items) {
        QJsonObject trackObj = itemVal.toObject().value(QStringLiteral("item")).toObject();
        if (trackObj.isEmpty()) {
            trackObj = itemVal.toObject().value(QStringLiteral("track")).toObject();
        }
        if (trackObj.isEmpty()) continue;

        const QString spotTitle = trackObj.value(QStringLiteral("name")).toString();
        const QJsonArray artists = trackObj.value(QStringLiteral("artists")).toArray();
        QString spotArtist;
        if (!artists.isEmpty()) {
            spotArtist = artists.first().toObject().value(QStringLiteral("name")).toString();
        }

        QVariantMap tMap;
        tMap[QStringLiteral("title")] = spotTitle;
        tMap[QStringLiteral("artist")] = spotArtist;
        tMap[QStringLiteral("durationMs")] = trackObj.value(QStringLiteral("duration_ms")).toInt();
        parsedTracks.append(tMap);
    }

    importParsedTracks(targetName, parsedTracks);
}

void SpotifyManager::openSpotifyUrl(const QString &urlOrUri)
{
    if (urlOrUri.isEmpty()) return;
    QDesktopServices::openUrl(QUrl(urlOrUri));
}

void SpotifyManager::copyToClipboard(const QString &text)
{
    if (auto *cb = QGuiApplication::clipboard()) {
        cb->setText(text);
        setStatus(tr("Скопировано в буфер обмена"));
    }
}

QString SpotifyManager::getClipboardText() const
{
    if (auto *cb = QGuiApplication::clipboard()) {
        return cb->text().trimmed();
    }
    return QString();
}

bool SpotifyManager::parseSpotifyUrl(const QString &urlOrId, QString &outType, QString &outId) const
{
    const QString trimmed = urlOrId.trimmed();
    if (trimmed.isEmpty()) return false;

    // Формат URI: spotify:playlist:37i9dQZF1DXcBWIGoYBM5M (или album, track, artist)
    if (trimmed.startsWith(QLatin1String("spotify:"), Qt::CaseInsensitive)) {
        const QStringList parts = trimmed.split(QLatin1Char(':'));
        if (parts.size() >= 3) {
            const QString t = parts[1].toLower();
            if (t == QLatin1String("playlist") || t == QLatin1String("album") ||
                t == QLatin1String("track") || t == QLatin1String("artist")) {
                outType = t;
                outId = parts[2];
                return !outId.isEmpty();
            }
        }
        return false;
    }

    // Формат URL: https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=...
    if (trimmed.startsWith(QLatin1String("http://"), Qt::CaseInsensitive) ||
        trimmed.startsWith(QLatin1String("https://"), Qt::CaseInsensitive)) {
        QUrl url(trimmed);
        if (!url.host().contains(QLatin1String("spotify.com"), Qt::CaseInsensitive)) {
            return false;
        }

        QString path = url.path();
        if (path.startsWith(QLatin1Char('/'))) {
            path = path.mid(1);
        }
        const QStringList parts = path.split(QLatin1Char('/'));
        if (parts.size() >= 2) {
            const QString t = parts[0].toLower();
            if (t == QLatin1String("playlist") || t == QLatin1String("album") ||
                t == QLatin1String("track") || t == QLatin1String("artist")) {
                outType = t;
                outId = parts[1];
                int qIdx = outId.indexOf(QLatin1Char('?'));
                if (qIdx != -1) {
                    outId = outId.left(qIdx);
                }
                return !outId.isEmpty();
            }
        }
        return false;
    }

    // Чистый 22-значный Spotify Base62 ID: [0-9A-Za-z]{22}
    static const QRegularExpression spotifyIdRegex(QStringLiteral("^[0-9A-Za-z]{22}$"));
    if (spotifyIdRegex.match(trimmed).hasMatch()) {
        outType = QStringLiteral("playlist");
        outId = trimmed;
        return true;
    }

    return false;
}

void SpotifyManager::setLoadingUrl(bool loading)
{
    if (m_isLoadingUrl != loading) {
        m_isLoadingUrl = loading;
        emit loadingUrlChanged();
    }
}

void SpotifyManager::clearUrlPreview()
{
    m_urlPlaylistInfo.clear();
    m_matchedLocalTrackIds.clear();
    m_matchedLocalTrackPaths.clear();
    emit urlPlaylistInfoChanged();
    setLoadingUrl(false);
}

void SpotifyManager::fetchPlaylistFromUrl(const QString &urlOrId)
{
    QString type, id;
    if (!parseSpotifyUrl(urlOrId, type, id)) {
        emit playlistUrlError(tr("Некорректная ссылка или ID Spotify"));
        return;
    }

    // Если подключён аккаунт Spotify — загружаем через официальный Web API
    // Это гарантирует полные обложки каждого трека, точные альбомы и детальные метаданные
    if (m_isConnected && !m_accessToken.isEmpty() && QDateTime::currentDateTime() < m_tokenExpiry) {
        if (type == QStringLiteral("playlist")) {
            openUserPlaylistById(id);
            return;
        } else if (type == QStringLiteral("album")) {
            openAlbumById(id);
            return;
        }
    }

    fetchPlaylistEmbed(type, id);
}

void SpotifyManager::fetchPlaylistEmbed(const QString &type,
                                        const QString &id,
                                        const QString &fallbackName,
                                        const QString &fallbackCover)
{
    setLoadingUrl(true);
    setStatus(tr("Загрузка публичной страницы Spotify..."));

    // Загружаем публичную embed-страницу плейлиста без авторизации и без Client ID
    const QString embedUrl = QStringLiteral("https://open.spotify.com/embed/%1/%2").arg(type, id);
    QNetworkRequest request((QUrl(embedUrl)));
    request.setRawHeader("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36");
    request.setRawHeader("Accept-Language", "en-US,en;q=0.9,ru;q=0.8");
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    request.setTransferTimeout(10000);

    QNetworkReply *reply = m_nam.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, type, id, fallbackName, fallbackCover]() {
        reply->deleteLater();
        setLoadingUrl(false);

        if (reply->error() != QNetworkReply::NoError) {
            if (type == QStringLiteral("playlist") && !fallbackName.trimmed().isEmpty()) {
                fetchDeezerPlaylistFallback(fallbackName, fallbackCover, id);
                return;
            }
            emit playlistUrlError(tr("Не удалось загрузить данные: %1").arg(reply->errorString()));
            return;
        }

        const QString html = QString::fromUtf8(reply->readAll());
        const QString startTag = QStringLiteral("<script id=\"__NEXT_DATA__\" type=\"application/json\">");
        const QString endTag = QStringLiteral("</script>");

        int startIdx = html.indexOf(startTag);
        if (startIdx == -1) {
            if (type == QStringLiteral("playlist") && !fallbackName.trimmed().isEmpty()) {
                fetchDeezerPlaylistFallback(fallbackName, fallbackCover, id);
                return;
            }
            emit playlistUrlError(tr("Не удалось найти метаданные плейлиста"));
            return;
        }

        startIdx += startTag.length();
        int endIdx = html.indexOf(endTag, startIdx);
        if (endIdx == -1) {
            if (type == QStringLiteral("playlist") && !fallbackName.trimmed().isEmpty()) {
                fetchDeezerPlaylistFallback(fallbackName, fallbackCover, id);
                return;
            }
            emit playlistUrlError(tr("Некорректный формат страницы Spotify"));
            return;
        }

        const QString jsonStr = html.mid(startIdx, endIdx - startIdx);
        const QJsonDocument doc = QJsonDocument::fromJson(jsonStr.toUtf8());
        if (!doc.isObject()) {
            if (type == QStringLiteral("playlist") && !fallbackName.trimmed().isEmpty()) {
                fetchDeezerPlaylistFallback(fallbackName, fallbackCover, id);
                return;
            }
            emit playlistUrlError(tr("Не удалось прочитать JSON плейлиста"));
            return;
        }

        const QJsonObject rootObj = doc.object();
        const QJsonObject entity = rootObj.value(QStringLiteral("props")).toObject()
                                          .value(QStringLiteral("pageProps")).toObject()
                                          .value(QStringLiteral("state")).toObject()
                                          .value(QStringLiteral("data")).toObject()
                                          .value(QStringLiteral("entity")).toObject();

        if (entity.isEmpty()) {
            if (type == QStringLiteral("playlist") && !fallbackName.trimmed().isEmpty()) {
                fetchDeezerPlaylistFallback(fallbackName, fallbackCover, id);
                return;
            }
            emit playlistUrlError(tr("Плейлист не найден или доступ ограничен"));
            return;
        }

        QString name = entity.value(QStringLiteral("name")).toString();
        if (name.isEmpty()) name = entity.value(QStringLiteral("title")).toString();
        if (name.isEmpty()) name = fallbackName;
        if (name.isEmpty()) name = tr("Spotify Плейлист");

        const QString owner = entity.value(QStringLiteral("subtitle")).toString();

        QString coverUrl = fallbackCover;
        const QJsonArray images = entity.value(QStringLiteral("visualIdentity")).toObject()
                                        .value(QStringLiteral("image")).toArray();
        if (!images.isEmpty()) {
            coverUrl = images.first().toObject().value(QStringLiteral("url")).toString();
            for (const auto &imgVal : images) {
                const QJsonObject imgObj = imgVal.toObject();
                int mw = imgObj.value(QStringLiteral("maxWidth")).toInt();
                if (mw >= 300) {
                    coverUrl = imgObj.value(QStringLiteral("url")).toString();
                    break;
                }
            }
        }
        if (coverUrl.isEmpty()) {
            const QJsonArray sources = entity.value(QStringLiteral("coverArt")).toObject()
                                             .value(QStringLiteral("sources")).toArray();
            if (!sources.isEmpty()) {
                coverUrl = sources.first().toObject().value(QStringLiteral("url")).toString();
            }
        }

        const QJsonArray trackList = entity.value(QStringLiteral("trackList")).toArray();
        QVariantList tracksVariantList;
        for (const auto &tVal : trackList) {
            const QJsonObject tObj = tVal.toObject();
            QVariantMap tMap;
            const QString trackUri = tObj.value(QStringLiteral("uri")).toString();
            tMap[QStringLiteral("id")] = !tObj.value(QStringLiteral("id")).toString().isEmpty()
                ? tObj.value(QStringLiteral("id")).toString()
                : trackUri.section(QLatin1Char(':'), -1);
            tMap[QStringLiteral("title")] = tObj.value(QStringLiteral("title")).toString();
            tMap[QStringLiteral("artist")] = tObj.value(QStringLiteral("subtitle")).toString();

            const int dur = tObj.value(QStringLiteral("duration")).toInt();
            tMap[QStringLiteral("durationMs")] = dur;
            const int totalSec = dur / 1000;
            tMap[QStringLiteral("durationText")] = QStringLiteral("%1:%2")
                .arg(totalSec / 60)
                .arg(totalSec % 60, 2, 10, QLatin1Char('0'));

            // Обложка трека (если есть индивидуальная в embed JSON или обложка альбома/плейлиста)
            QString trCover;
            const QJsonArray trImages = tObj.value(QStringLiteral("images")).toArray();
            if (!trImages.isEmpty()) {
                trCover = trImages.first().toObject().value(QStringLiteral("url")).toString();
            } else {
                const QJsonArray trSources = tObj.value(QStringLiteral("coverArt")).toObject().value(QStringLiteral("sources")).toArray();
                if (!trSources.isEmpty()) {
                    trCover = trSources.first().toObject().value(QStringLiteral("url")).toString();
                }
            }
            if (trCover.isEmpty()) {
                trCover = coverUrl;
            }
            tMap[QStringLiteral("coverUrl")] = trCover;

            if (type == QStringLiteral("album")) {
                tMap[QStringLiteral("album")] = name;
                tMap[QStringLiteral("albumId")] = id;
            } else {
                const QString trAlb = tObj.value(QStringLiteral("album")).toString();
                tMap[QStringLiteral("album")] = !trAlb.isEmpty() ? trAlb : name;
            }

            tMap[QStringLiteral("uri")] = trackUri;
            tMap[QStringLiteral("isPlayable")] = tObj.value(QStringLiteral("isPlayable")).toBool(true);
            tracksVariantList.append(tMap);
        }

        if (tracksVariantList.isEmpty() && type == QStringLiteral("playlist") && !name.trimmed().isEmpty()) {
            fetchDeezerPlaylistFallback(name, coverUrl, id);
            return;
        }

        QVariantMap info;
        info[QStringLiteral("id")] = id;
        info[QStringLiteral("type")] = type;
        info[QStringLiteral("name")] = name;
        info[QStringLiteral("owner")] = owner;
        info[QStringLiteral("coverUrl")] = coverUrl;
        info[QStringLiteral("trackCount")] = tracksVariantList.size();
        info[QStringLiteral("tracks")] = tracksVariantList;
        info[QStringLiteral("sourceUrl")] = QStringLiteral("https://open.spotify.com/%1/%2").arg(type, id);

        m_urlPlaylistInfo = info;
        emit urlPlaylistInfoChanged();
        checkPlaylistMatches();
        emit playlistUrlLoaded(info);
    });
}

void SpotifyManager::fetchDeezerPlaylistFallback(const QString &playlistName,
                                                 const QString &coverUrl,
                                                 const QString &spotifyId)
{
    const QString cleanName = playlistName.trimmed();
    if (cleanName.isEmpty()) {
        emit playlistUrlError(tr("Плейлист недоступен или пуст"));
        return;
    }

    setLoadingUrl(true);
    setStatus(tr("Загрузка треков подборки «%1»...").arg(cleanName));

    QUrl searchUrl(QStringLiteral("https://api.deezer.com/search/playlist"));
    QUrlQuery sq;
    sq.addQueryItem(QStringLiteral("q"), cleanName);
    sq.addQueryItem(QStringLiteral("limit"), QStringLiteral("5"));
    searchUrl.setQuery(sq);

    QNetworkRequest req(searchUrl);
    req.setRawHeader("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36");
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    req.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    req.setTransferTimeout(9000);

    QNetworkReply *reply = m_nam.get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, cleanName, coverUrl, spotifyId]() {
        reply->deleteLater();

        qint64 bestDzPlaylistId = 0;
        QString dzCover = coverUrl;
        if (reply->error() == QNetworkReply::NoError) {
            const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
            const QJsonArray data = doc.object().value(QStringLiteral("data")).toArray();
            for (const QJsonValue &val : data) {
                const QJsonObject plObj = val.toObject();
                const int nbTracks = plObj.value(QStringLiteral("nb_tracks")).toInt();
                const qint64 pid = plObj.value(QStringLiteral("id")).toInteger();
                if (pid > 0 && nbTracks > 0) {
                    bestDzPlaylistId = pid;
                    if (dzCover.isEmpty()) {
                        dzCover = plObj.value(QStringLiteral("picture_xl")).toString();
                        if (dzCover.isEmpty()) dzCover = plObj.value(QStringLiteral("picture_big")).toString();
                    }
                    break;
                }
            }
        }

        QUrl tracksUrl;
        if (bestDzPlaylistId > 0) {
            tracksUrl = QUrl(QStringLiteral("https://api.deezer.com/playlist/%1/tracks?limit=100").arg(bestDzPlaylistId));
        } else {
            tracksUrl = QUrl(QStringLiteral("https://api.deezer.com/search"));
            QUrlQuery tq;
            tq.addQueryItem(QStringLiteral("q"), cleanName);
            tq.addQueryItem(QStringLiteral("limit"), QStringLiteral("50"));
            tracksUrl.setQuery(tq);
        }

        QNetworkRequest trReq(tracksUrl);
        trReq.setRawHeader("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36");
        trReq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
        trReq.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
        trReq.setTransferTimeout(10000);

        QNetworkReply *trReply = m_nam.get(trReq);
        connect(trReply, &QNetworkReply::finished, this, [this, trReply, cleanName, dzCover, spotifyId]() {
            trReply->deleteLater();
            setLoadingUrl(false);

            if (trReply->error() != QNetworkReply::NoError) {
                setStatus(tr("Не удалось загрузить подборку «%1»").arg(cleanName));
                return;
            }

            const QJsonDocument doc = QJsonDocument::fromJson(trReply->readAll());
            const QJsonArray items = doc.object().value(QStringLiteral("data")).toArray();
            QVariantList tracks;
            for (const QJsonValue &val : items) {
                const QJsonObject tObj = val.toObject();
                const QString tTitle = tObj.value(QStringLiteral("title")).toString().trimmed();
                if (tTitle.isEmpty()) continue;

                const QString tArtist = tObj.value(QStringLiteral("artist")).toObject().value(QStringLiteral("name")).toString().trimmed();
                const QJsonObject albObj = tObj.value(QStringLiteral("album")).toObject();
                QString tCover = albObj.value(QStringLiteral("cover_xl")).toString();
                if (tCover.isEmpty()) tCover = albObj.value(QStringLiteral("cover_big")).toString();
                if (tCover.isEmpty()) tCover = albObj.value(QStringLiteral("cover_medium")).toString();
                if (tCover.isEmpty()) tCover = dzCover;

                QVariantMap t;
                t[QStringLiteral("id")] = QString::number(tObj.value(QStringLiteral("id")).toInteger());
                t[QStringLiteral("title")] = tTitle;
                t[QStringLiteral("artist")] = tArtist;
                t[QStringLiteral("artists")] = QVariant::fromValue(QStringList{tArtist});
                t[QStringLiteral("album")] = !albObj.value(QStringLiteral("title")).toString().isEmpty()
                    ? albObj.value(QStringLiteral("title")).toString()
                    : cleanName;
                t[QStringLiteral("coverUrl")] = tCover;

                const int ms = tObj.value(QStringLiteral("duration")).toInt() * 1000;
                t[QStringLiteral("durationMs")] = ms;
                const int totalSec = ms / 1000;
                t[QStringLiteral("durationText")] = QStringLiteral("%1:%2")
                    .arg(totalSec / 60)
                    .arg(totalSec % 60, 2, 10, QLatin1Char('0'));
                t[QStringLiteral("uri")] = tObj.value(QStringLiteral("link")).toString();
                t[QStringLiteral("isPlayable")] = true;
                tracks.append(t);
            }

            if (tracks.isEmpty()) {
                setStatus(tr("Плейлист «%1» ограничен Spotify API (алгоритмический микс недоступен сторонним клиентам)").arg(cleanName));
                return;
            }

            QVariantMap info;
            info[QStringLiteral("id")] = !spotifyId.isEmpty() ? spotifyId : QStringLiteral("mix_") + cleanName;
            info[QStringLiteral("type")] = QStringLiteral("playlist");
            info[QStringLiteral("name")] = cleanName;
            info[QStringLiteral("owner")] = QStringLiteral("Spotify / Каталог");
            info[QStringLiteral("coverUrl")] = dzCover;
            info[QStringLiteral("trackCount")] = tracks.size();
            info[QStringLiteral("tracks")] = tracks;
            info[QStringLiteral("sourceUrl")] = !spotifyId.isEmpty()
                ? (QStringLiteral("https://open.spotify.com/playlist/") + spotifyId)
                : QString();

            m_urlPlaylistInfo = info;
            emit urlPlaylistInfoChanged();
            checkPlaylistMatches();
            emit playlistUrlLoaded(info);
            setStatus(tr("Загружена подборка «%1» (%2 треков)").arg(cleanName).arg(tracks.size()));
        });
    });
}

void SpotifyManager::importPlaylistByUrl(const QString &urlOrId, const QString &customName)
{
    const QString trimmedInput = urlOrId.trimmed();
    // Если альбом/плейлист уже загружен в предпросмотр (в т.ч. из Deezer-дискографии), импортируем напрямую без повторного запроса
    if (!trimmedInput.isEmpty() &&
        m_urlPlaylistInfo.value(QStringLiteral("id")).toString() == trimmedInput &&
        m_urlPlaylistInfo.contains(QStringLiteral("tracks"))) {
        const QVariantList tracks = m_urlPlaylistInfo.value(QStringLiteral("tracks")).toList();
        QString targetName = customName.trimmed();
        if (targetName.isEmpty()) {
            targetName = m_urlPlaylistInfo.value(QStringLiteral("name")).toString();
        }
        importParsedTracks(targetName, tracks);
        return;
    }

    QString type, id;
    if (!parseSpotifyUrl(trimmedInput, type, id)) {
        emit playlistImportFailed(tr("Некорректная ссылка Spotify"));
        return;
    }

    // Если плейлист уже загружен в m_urlPlaylistInfo и совпадает по ID
    if (m_urlPlaylistInfo.value(QStringLiteral("id")).toString() == id &&
        m_urlPlaylistInfo.contains(QStringLiteral("tracks"))) {
        const QVariantList tracks = m_urlPlaylistInfo.value(QStringLiteral("tracks")).toList();
        QString targetName = customName.trimmed();
        if (targetName.isEmpty()) {
            targetName = m_urlPlaylistInfo.value(QStringLiteral("name")).toString();
        }
        importParsedTracks(targetName, tracks);
        return;
    }

    // Если еще не загружен — сначала загружаем embed-страницу, затем импортируем
    setIsImporting(true, tr("Загрузка плейлиста Spotify по ссылке..."));

    const QString embedUrl = QStringLiteral("https://open.spotify.com/embed/%1/%2").arg(type, id);
    QNetworkRequest request((QUrl(embedUrl)));
    request.setRawHeader("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36");
    request.setRawHeader("Accept-Language", "en-US,en;q=0.9,ru;q=0.8");
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);

    QNetworkReply *reply = m_nam.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, customName]() {
        reply->deleteLater();

        if (reply->error() != QNetworkReply::NoError) {
            setIsImporting(false, tr("Ошибка соединения"));
            emit playlistImportFailed(reply->errorString());
            return;
        }

        const QString html = QString::fromUtf8(reply->readAll());
        const QString startTag = QStringLiteral("<script id=\"__NEXT_DATA__\" type=\"application/json\">");
        const QString endTag = QStringLiteral("</script>");

        int startIdx = html.indexOf(startTag);
        if (startIdx == -1) {
            setIsImporting(false, tr("Не удалось разобрать страницу плейлиста"));
            emit playlistImportFailed(tr("Метаданные не найдены"));
            return;
        }

        startIdx += startTag.length();
        int endIdx = html.indexOf(endTag, startIdx);
        if (endIdx == -1) {
            setIsImporting(false, tr("Некорректный формат страницы"));
            emit playlistImportFailed(tr("Ошибка разметки"));
            return;
        }

        const QString jsonStr = html.mid(startIdx, endIdx - startIdx);
        const QJsonDocument doc = QJsonDocument::fromJson(jsonStr.toUtf8());
        if (!doc.isObject()) {
            setIsImporting(false, tr("Ошибка JSON данных"));
            emit playlistImportFailed(tr("Не удалось прочитать JSON"));
            return;
        }

        const QJsonObject entity = doc.object().value(QStringLiteral("props")).toObject()
                                              .value(QStringLiteral("pageProps")).toObject()
                                              .value(QStringLiteral("state")).toObject()
                                              .value(QStringLiteral("data")).toObject()
                                              .value(QStringLiteral("entity")).toObject();

        QString name = customName.trimmed();
        if (name.isEmpty()) {
            name = entity.value(QStringLiteral("name")).toString();
            if (name.isEmpty()) name = entity.value(QStringLiteral("title")).toString();
            if (name.isEmpty()) name = tr("Spotify Плейлист");
        }

        const QJsonArray trackList = entity.value(QStringLiteral("trackList")).toArray();
        QVariantList parsedTracks;
        for (const auto &tVal : trackList) {
            const QJsonObject tObj = tVal.toObject();
            QVariantMap tMap;
            tMap[QStringLiteral("title")] = tObj.value(QStringLiteral("title")).toString();
            tMap[QStringLiteral("artist")] = tObj.value(QStringLiteral("subtitle")).toString();
            tMap[QStringLiteral("durationMs")] = tObj.value(QStringLiteral("duration")).toInt();
            tMap[QStringLiteral("uri")] = tObj.value(QStringLiteral("uri")).toString();
            parsedTracks.append(tMap);
        }

        importParsedTracks(name, parsedTracks);
    });
}

void SpotifyManager::setDownloadProgress(qreal progress)
{
    if (!qFuzzyCompare(m_downloadProgress, progress)) {
        m_downloadProgress = progress;
        emit downloadProgressChanged();
    }
}

void SpotifyManager::setDownloadStatus(const QString &status)
{
    if (m_downloadStatus != status) {
        m_downloadStatus = status;
        emit downloadStatusChanged();
    }
}

class MatchWorker : public QRunnable {
public:
    MatchWorker(QPointer<SpotifyManager> mgr, const QVariantList &tracks)
        : m_mgr(mgr), m_tracks(tracks) {
        setAutoDelete(true);
    }

    void run() override {
        if (!m_mgr) return;

        struct NormalizedLocal {
            int id;
            QString filePath;
            QString normTitle;
            QString normArtist;
            qint64 durationMs;
        };

        const auto allLocal = DatabaseManager::instance().getAllTracks();
        QVector<NormalizedLocal> normLocal;
        normLocal.reserve(allLocal.size());
        for (const auto &loc : allLocal) {
            normLocal.append({
                loc.id,
                loc.filePath,
                normalizeForMatch(loc.title),
                normalizeForMatch(loc.artist),
                loc.durationMs
            });
        }

        int matched = 0;
        QList<QVariantMap> missing;
        QHash<QString, int> matchedIds;
        QHash<QString, QString> matchedPaths;

        for (const auto &tVal : m_tracks) {
            const QVariantMap tMap = tVal.toMap();
            const QString spotTitle = tMap.value(QStringLiteral("title")).toString();
            const QString spotArtist = tMap.value(QStringLiteral("artist")).toString();
            const int spotDurationMs = tMap.value(QStringLiteral("durationMs")).toInt();

            const QString normSpotTitle = normalizeForMatch(spotTitle);
            const QString normSpotArtist = normalizeForMatch(spotArtist);
            const QString trackKey = SpotifyManager::makeTrackKey(spotArtist, spotTitle);

            int bestLocalId = -1;
            QString bestLocalPath;
            int bestScore = 0;

            for (const auto &loc : normLocal) {
                if (loc.normTitle.isEmpty() || normSpotTitle.isEmpty()) continue;

                bool titleExact = (loc.normTitle == normSpotTitle);
                bool titleContains = false;
                if (!titleExact) {
                    if (loc.normTitle.contains(normSpotTitle) || normSpotTitle.contains(loc.normTitle)) {
                        int minLen = std::min(loc.normTitle.length(), normSpotTitle.length());
                        int maxLen = std::max(loc.normTitle.length(), normSpotTitle.length());
                        if (minLen >= 4 && minLen >= maxLen * 0.65) {
                            titleContains = true;
                        }
                    }
                }
                if (!titleExact && !titleContains) continue;

                bool artistMatch = false;
                if (loc.normArtist.isEmpty() || normSpotArtist.isEmpty()) {
                    artistMatch = true;
                } else {
                    artistMatch = (loc.normArtist == normSpotArtist ||
                                   loc.normArtist.contains(normSpotArtist) ||
                                   normSpotArtist.contains(loc.normArtist));
                }

                int score = 0;
                if (titleExact && artistMatch) score = 100;
                else if (titleExact) score = 75;
                else if (titleContains && artistMatch) score = 65;
                else if (titleContains) score = 40;

                if (spotDurationMs > 0 && loc.durationMs > 0 && std::abs(loc.durationMs - spotDurationMs) <= 5000) {
                    score += 15;
                }

                if (score > bestScore) {
                    bestScore = score;
                    bestLocalId = loc.id;
                    bestLocalPath = loc.filePath;
                    if (score >= 100) break;
                }
            }

            if (bestLocalId > 0 && bestScore >= 50) {
                matched++;
                matchedIds.insert(trackKey, bestLocalId);
                matchedPaths.insert(trackKey, bestLocalPath);
            } else {
                // Дополнительная автоматическая проверка: вдруг файл уже лежит на диске в Pulse/Spotify
                const QString downloadDir = QStandardPaths::writableLocation(QStandardPaths::MusicLocation) + QStringLiteral("/Pulse/Spotify");
                QString cleanArt = spotArtist;
                QString cleanTit = spotTitle;
                static const QRegularExpression reSanitize(QStringLiteral("[<>:\"/\\\\|?*]"));
                cleanArt.replace(reSanitize, QStringLiteral("_")).remove(QLatin1Char('.'));
                cleanArt = cleanArt.trimmed();
                cleanTit.replace(reSanitize, QStringLiteral("_")).remove(QLatin1Char('.'));
                cleanTit = cleanTit.trimmed();
                if (cleanArt.isEmpty()) cleanArt = QStringLiteral("track");
                if (cleanTit.isEmpty()) cleanTit = QStringLiteral("track");
                const QString baseCand = downloadDir + QLatin1Char('/') + cleanArt + QStringLiteral(" - ") + cleanTit;

                QString foundDiskPath;
                const QStringList exts = { QStringLiteral(".m4a"), QStringLiteral(".mp3"), QStringLiteral(".flac"), QStringLiteral(".webm"), QStringLiteral(".opus"), QStringLiteral(".ogg") };
                for (const QString &ext : exts) {
                    const QString cand = baseCand + ext;
                    if (QFileInfo::exists(cand) && QFileInfo(cand).size() > 20000) {
                        foundDiskPath = cand;
                        break;
                    }
                }

                // Если точного имени файла нет, проверяем все файлы в папке загрузок на вхождение нормализованного названия
                if (foundDiskPath.isEmpty() && QDir(downloadDir).exists()) {
                    const QFileInfoList files = QDir(downloadDir).entryInfoList(QDir::Files | QDir::NoDotAndDotDot);
                    for (const QFileInfo &fi : files) {
                        const QString fnNorm = normalizeForMatch(fi.completeBaseName());
                        if (!normSpotTitle.isEmpty() && fnNorm.contains(normSpotTitle) && fi.size() > 20000) {
                            foundDiskPath = fi.absoluteFilePath();
                            break;
                        }
                    }
                }

                if (!foundDiskPath.isEmpty()) {
                    TrackRecord tr;
                    tr.filePath = foundDiskPath;
                    tr.title = spotTitle;
                    tr.artist = spotArtist;
                    tr.album = QStringLiteral("Spotify");
                    tr.durationMs = spotDurationMs;
                    const QFileInfo fi(foundDiskPath);
                    tr.fileSize = fi.size();
                    tr.mtime = fi.lastModified().toSecsSinceEpoch();
                    const QString coverCand = fi.dir().filePath(fi.completeBaseName() + QStringLiteral("_cover.jpg"));
                    if (QFileInfo::exists(coverCand)) {
                        tr.coverCachePath = coverCand;
                    }
                    writeTagsAndCoverToFile(foundDiskPath, tr.title, tr.artist, tr.album, tr.coverCachePath);
                    int newId = DatabaseManager::instance().insertOrUpdateTrack(tr);
                    if (newId > 0) {
                        matched++;
                        matchedIds.insert(trackKey, newId);
                        matchedPaths.insert(trackKey, foundDiskPath);
                        continue;
                    }
                }

                missing.append(tMap);
            }
        }

        auto mgr = m_mgr;
        QMetaObject::invokeMethod(qApp, [mgr, matched, missing, matchedIds, matchedPaths]() {
            if (mgr) {
                mgr->onMatchWorkerFinished(matched, missing, matchedIds, matchedPaths);
            }
        });
    }

private:
    QPointer<SpotifyManager> m_mgr;
    QVariantList m_tracks;
};

void SpotifyManager::onMatchWorkerFinished(int matched, const QList<QVariantMap> &missing,
                                           const QHash<QString, int> &matchedIds,
                                           const QHash<QString, QString> &matchedPaths)
{
    m_matchedTracksCount = matched;
    m_missingTracksCount = missing.size();
    m_currentMissingTracks = missing;
    m_matchedLocalTrackIds = matchedIds;
    m_matchedLocalTrackPaths = matchedPaths;
    m_matchRevision++;
    emit matchRevisionChanged();
    emit matchedTracksChanged();
    emit missingTracksChanged();
}

void SpotifyManager::checkPlaylistMatches()
{
    const QVariantList tracks = m_urlPlaylistInfo.value(QStringLiteral("tracks")).toList();
    if (tracks.isEmpty()) {
        m_matchedTracksCount = 0;
        m_missingTracksCount = 0;
        m_currentMissingTracks.clear();
        m_matchedLocalTrackIds.clear();
        m_matchedLocalTrackPaths.clear();
        emit matchedTracksChanged();
        emit missingTracksChanged();
        return;
    }

    auto *worker = new MatchWorker(this, tracks);
    QThreadPool::globalInstance()->start(worker);
}

bool SpotifyManager::isTrackLocal(const QString &artist, const QString &title) const
{
    const QString key = makeTrackKey(artist, title);
    if (m_matchedLocalTrackIds.contains(key)) {
        return m_matchedLocalTrackIds.value(key) > 0;
    }
    return findLocalTrackId(artist, title) > 0;
}

int SpotifyManager::findLocalTrackId(const QString &artist, const QString &title) const
{
    const QString key = makeTrackKey(artist, title);
    if (m_matchedLocalTrackIds.contains(key)) {
        return m_matchedLocalTrackIds.value(key);
    }

    const QString normSpotTitle = normalizeForMatch(title);
    const QString normSpotArtist = normalizeForMatch(artist);
    if (normSpotTitle.isEmpty()) return -1;

    const auto allLocal = DatabaseManager::instance().getAllTracks();
    int bestId = -1;
    int bestScore = 0;

    for (const auto &loc : allLocal) {
        const QString normLocTitle = normalizeForMatch(loc.title);
        if (normLocTitle.isEmpty()) continue;

        bool titleExact = (normLocTitle == normSpotTitle);
        bool titleContains = false;
        if (!titleExact) {
            if (normLocTitle.contains(normSpotTitle) || normSpotTitle.contains(normLocTitle)) {
                int minLen = std::min(normLocTitle.length(), normSpotTitle.length());
                int maxLen = std::max(normLocTitle.length(), normSpotTitle.length());
                if (minLen >= 4 && minLen >= maxLen * 0.65) {
                    titleContains = true;
                }
            }
        }
        if (!titleExact && !titleContains) continue;

        const QString normLocArtist = normalizeForMatch(loc.artist);
        bool artistMatch = false;
        if (normLocArtist.isEmpty() || normSpotArtist.isEmpty()) {
            artistMatch = true;
        } else {
            artistMatch = (normLocArtist == normSpotArtist ||
                           normLocArtist.contains(normSpotArtist) ||
                           normSpotArtist.contains(normLocArtist));
        }

        int score = 0;
        if (titleExact && artistMatch) score = 100;
        else if (titleExact) score = 75;
        else if (titleContains && artistMatch) score = 65;
        else if (titleContains) score = 40;

        if (score > bestScore) {
            bestScore = score;
            bestId = loc.id;
            if (score >= 100) break;
        }
    }

    const int finalId = (bestScore >= 50) ? bestId : -1;
    m_matchedLocalTrackIds.insert(key, finalId);
    return finalId;
}

QString SpotifyManager::findLocalTrackPath(const QString &artist, const QString &title) const
{
    const QString key = makeTrackKey(artist, title);
    if (m_matchedLocalTrackPaths.contains(key)) {
        return m_matchedLocalTrackPaths.value(key);
    }

    const QString normSpotTitle = normalizeForMatch(title);
    const QString normSpotArtist = normalizeForMatch(artist);
    if (normSpotTitle.isEmpty()) return QString();

    const auto allLocal = DatabaseManager::instance().getAllTracks();
    QString bestPath;
    int bestScore = 0;

    for (const auto &loc : allLocal) {
        const QString normLocTitle = normalizeForMatch(loc.title);
        if (normLocTitle.isEmpty()) continue;

        bool titleExact = (normLocTitle == normSpotTitle);
        bool titleContains = false;
        if (!titleExact) {
            if (normLocTitle.contains(normSpotTitle) || normSpotTitle.contains(normLocTitle)) {
                int minLen = std::min(normLocTitle.length(), normSpotTitle.length());
                int maxLen = std::max(normLocTitle.length(), normSpotTitle.length());
                if (minLen >= 4 && minLen >= maxLen * 0.65) {
                    titleContains = true;
                }
            }
        }
        if (!titleExact && !titleContains) continue;

        const QString normLocArtist = normalizeForMatch(loc.artist);
        bool artistMatch = false;
        if (normLocArtist.isEmpty() || normSpotArtist.isEmpty()) {
            artistMatch = true;
        } else {
            artistMatch = (normLocArtist == normSpotArtist ||
                           normLocArtist.contains(normSpotArtist) ||
                           normSpotArtist.contains(normLocArtist));
        }

        int score = 0;
        if (titleExact && artistMatch) score = 100;
        else if (titleExact) score = 75;
        else if (titleContains && artistMatch) score = 65;
        else if (titleContains) score = 40;

        if (score > bestScore) {
            bestScore = score;
            bestPath = loc.filePath;
            if (score >= 100) break;
        }
    }

    const QString finalPath = (bestScore >= 50) ? bestPath : QString();
    m_matchedLocalTrackPaths.insert(key, finalPath);
    return finalPath;
}

void SpotifyManager::downloadSingleTrack(const QString &artist, const QString &title, const QString &coverUrl, const QString &album)
{
    if (artist.trimmed().isEmpty() && title.trimmed().isEmpty()) return;

    QVariantMap tMap;
    tMap[QStringLiteral("artist")] = artist.trimmed();
    tMap[QStringLiteral("title")] = title.trimmed();
    if (!album.trimmed().isEmpty()) {
        tMap[QStringLiteral("album")] = album.trimmed();
    } else if (!m_targetPlaylistName.isEmpty()) {
        tMap[QStringLiteral("album")] = m_targetPlaylistName;
    }
    if (!coverUrl.isEmpty()) {
        tMap[QStringLiteral("coverUrl")] = coverUrl;
    }

    const QString downloadDir = QStandardPaths::writableLocation(QStandardPaths::MusicLocation) + QStringLiteral("/Pulse/Spotify");
    QDir().mkpath(downloadDir);
    DatabaseManager::instance().addFolder(downloadDir);

    if (m_isDownloading) {
        m_downloadQueue.append(tMap);
        m_totalDownloadCount++;
        setDownloadStatus(tr("Добавлен в очередь: %1 — %2").arg(artist, title));
    } else {
        m_downloadQueue.clear();
        m_downloadQueue.append(tMap);
        m_totalDownloadCount = 1;
        m_currentDownloadIndex = 0;
        m_downloadedSuccessCount = 0;
        m_lastDownloadError.clear();
        m_isDownloading = true;
        emit isDownloadingChanged();
        setDownloadProgress(0.0);
        setDownloadStatus(tr("Скачивание: %1 — %2...").arg(artist, title));
        processNextDownload();
    }
}

void SpotifyManager::startDownloadMissingTracks(int targetPlaylistId)
{
    if (m_isDownloading) return;

    if (m_currentMissingTracks.isEmpty()) {
        checkPlaylistMatches();
    }

    if (m_currentMissingTracks.isEmpty()) {
        setStatus(tr("Все треки уже есть в вашей медиатеке!"));
        return;
    }

    if (targetPlaylistId > 0) {
        m_targetPlaylistId = targetPlaylistId;
    } else if (m_lastImportedPlaylistId > 0) {
        m_targetPlaylistId = m_lastImportedPlaylistId;
    } else {
        QString plName = m_urlPlaylistInfo.value(QStringLiteral("name")).toString();
        if (plName.isEmpty()) plName = tr("Spotify Плейлист");
        m_targetPlaylistId = DatabaseManager::instance().createPlaylist(plName, false);
        m_targetPlaylistName = plName;
        m_lastImportedPlaylistId = m_targetPlaylistId;
        emit lastImportedPlaylistIdChanged();
    }

    const QString downloadDir = QStandardPaths::writableLocation(QStandardPaths::MusicLocation) + QStringLiteral("/Pulse/Spotify");
    QDir().mkpath(downloadDir);
    DatabaseManager::instance().addFolder(downloadDir);

    m_downloadQueue = m_currentMissingTracks;
    m_totalDownloadCount = m_downloadQueue.size();
    m_currentDownloadIndex = 0;
    m_downloadedSuccessCount = 0;
    m_lastDownloadError.clear();
    m_isDownloading = true;
    emit isDownloadingChanged();

    setDownloadProgress(0.0);
    setDownloadStatus(tr("Подготовка к скачиванию %1 треков...").arg(m_totalDownloadCount));
    processNextDownload();
}

void SpotifyManager::cancelDownload()
{
    if (!m_isDownloading) return;

    m_downloadQueue.clear();
    if (m_downloadProcess && m_downloadProcess->state() != QProcess::NotRunning) {
        m_downloadProcess->kill();
    }
    m_isDownloading = false;
    emit isDownloadingChanged();
    setDownloadStatus(tr("Скачивание остановлено"));
}

void SpotifyManager::processNextDownload()
{
    m_downloadStdout.clear();

    if (m_downloadQueue.isEmpty()) {
        m_isDownloading = false;
        emit isDownloadingChanged();
        if (m_downloadedSuccessCount > 0) {
            setDownloadProgress(1.0);
            setDownloadStatus(tr("Скачано %1 из %2 треков").arg(m_downloadedSuccessCount).arg(m_totalDownloadCount));
            emit downloadFinished(m_downloadedSuccessCount, m_targetPlaylistName);
        } else {
            setDownloadProgress(0.0);
            const QString reason = !m_lastDownloadError.isEmpty()
                ? m_lastDownloadError
                : tr("Не удалось скачать треки (проверьте интернет или прокси)");
            setDownloadStatus(reason);
            setStatus(reason);
        }
        checkPlaylistMatches();
        return;
    }

    const QString pythonBin = resolvePythonPath();
    const QString ytDlpBin = resolveYtDlpPath();
    if (pythonBin.isEmpty() && ytDlpBin.isEmpty()) {
        m_downloadQueue.clear();
        m_isDownloading = false;
        emit isDownloadingChanged();
        const QString msg = tr("Для скачивания треков установите Python 3 (python.org) или поместите yt-dlp.exe в папку Pulse");
        m_lastDownloadError = msg;
        setDownloadProgress(0.0);
        setDownloadStatus(msg);
        setStatus(msg);
        return;
    }

    QVariantMap track = m_downloadQueue.takeFirst();
    m_activeDownloadTrack = track;
    m_currentDownloadIndex++;

    const QString artist = track.value(QStringLiteral("artist")).toString();
    const QString title = track.value(QStringLiteral("title")).toString();
    const QString album = track.value(QStringLiteral("album")).toString();
    QString coverUrl = track.value(QStringLiteral("coverUrl")).toString();
    if (coverUrl.isEmpty()) {
        coverUrl = m_urlPlaylistInfo.value(QStringLiteral("coverUrl")).toString();
    }

    setDownloadStatus(tr("[%1/%2] Скачивание: %3 — %4")
        .arg(m_currentDownloadIndex).arg(m_totalDownloadCount).arg(artist, title));
    setDownloadProgress((qreal)(m_currentDownloadIndex - 1) / (qreal)m_totalDownloadCount);

    const QString downloadDir = QStandardPaths::writableLocation(QStandardPaths::MusicLocation) + QStringLiteral("/Pulse/Spotify");
    QDir().mkpath(downloadDir);

    QString scriptPath = QCoreApplication::applicationDirPath() + QStringLiteral("/download_track.py");
    if (!QFileInfo::exists(scriptPath)) {
        scriptPath = QStringLiteral("C:/dev/player/download_track.py");
    }

    applyProxyEnv(m_downloadProcess);

    if (!pythonBin.isEmpty() && QFileInfo::exists(scriptPath)) {
        const int durSec = track.value(QStringLiteral("durationMs")).toInt() / 1000;
        QStringList args;
        args << scriptPath
             << QStringLiteral("--artist") << artist
             << QStringLiteral("--title") << title
             << QStringLiteral("--output-dir") << downloadDir;
        if (durSec > 0) {
            args << QStringLiteral("--duration") << QString::number(durSec);
        }
        if (!coverUrl.isEmpty()) {
            args << QStringLiteral("--cover-url") << coverUrl;
        }
        if (!album.isEmpty()) {
            args << QStringLiteral("--album") << album;
        } else if (!m_targetPlaylistName.isEmpty()) {
            args << QStringLiteral("--album") << m_targetPlaylistName;
        }
        m_downloadProcess->start(pythonBin, args);
    } else {
        // Прямая загрузка автономным yt-dlp.exe без установленного Python
        const QString baseName = sanitizeDownloadBaseName(artist, title);
        const QString outTmpl = downloadDir + QLatin1Char('/') + baseName + QStringLiteral(".%(ext)s");
        QStringList args;
        args << QStringLiteral("-f") << QStringLiteral("bestaudio[ext=m4a]/bestaudio[ext=mp3]/bestaudio/best")
             << QStringLiteral("--no-playlist")
             << QStringLiteral("--socket-timeout") << QStringLiteral("10")
             << QStringLiteral("-o") << outTmpl
             << QStringLiteral("scsearch1:%1 - %2").arg(artist, title);
        m_downloadProcess->start(ytDlpBin, args);
    }
}

void SpotifyManager::onDownloadProcessFinished(int exitCode, QProcess::ExitStatus exitStatus)
{
    Q_UNUSED(exitCode);
    Q_UNUSED(exitStatus);

    if (m_downloadProcess) {
        m_downloadStdout.append(m_downloadProcess->readAllStandardOutput());
        const QString errOut = QString::fromUtf8(m_downloadProcess->readAllStandardError()).trimmed();
        if (!errOut.isEmpty()) {
            const int eIdx = errOut.indexOf(QStringLiteral("ERROR:"));
            m_lastDownloadError = (eIdx != -1) ? errOut.mid(eIdx + 6).trimmed() : errOut.section(QLatin1Char('\n'), -1).trimmed();
        }

        const QString out = QString::fromUtf8(m_downloadStdout);
        const int rIdx = out.indexOf(QStringLiteral("RESULT:"));
        TrackRecord trRec;
        bool hasDownloadedFile = false;

        if (rIdx != -1) {
            QString jsonStr = out.mid(rIdx + 7).trimmed();
            const int nlIdx = jsonStr.indexOf(QLatin1Char('\n'));
            if (nlIdx != -1) jsonStr = jsonStr.left(nlIdx).trimmed();

            const QJsonDocument doc = QJsonDocument::fromJson(jsonStr.toUtf8());
            if (doc.isObject()) {
                const QJsonObject obj = doc.object();
                trRec.filePath = obj.value(QStringLiteral("filePath")).toString();
                trRec.title = obj.value(QStringLiteral("title")).toString();
                trRec.artist = obj.value(QStringLiteral("artist")).toString();
                const QString parsedAlbum = obj.value(QStringLiteral("album")).toString();
                trRec.album = !parsedAlbum.isEmpty() ? parsedAlbum : (m_targetPlaylistName.isEmpty() ? QStringLiteral("Spotify") : m_targetPlaylistName);
                const int durSec = obj.value(QStringLiteral("duration")).toInt();
                trRec.durationMs = durSec > 0 ? durSec * 1000 : 0;
                trRec.coverCachePath = obj.value(QStringLiteral("coverPath")).toString();
                hasDownloadedFile = QFileInfo::exists(trRec.filePath);
            }
        } else if (!m_activeDownloadTrack.isEmpty()) {
            // Проверяем файл от прямого запуска автономного yt-dlp.exe
            const QString artist = m_activeDownloadTrack.value(QStringLiteral("artist")).toString();
            const QString title = m_activeDownloadTrack.value(QStringLiteral("title")).toString();
            const QString baseName = sanitizeDownloadBaseName(artist, title);
            const QString downloadDir = QStandardPaths::writableLocation(QStandardPaths::MusicLocation) + QStringLiteral("/Pulse/Spotify");
            for (const QString &ext : { QStringLiteral(".m4a"), QStringLiteral(".mp3"), QStringLiteral(".opus"), QStringLiteral(".ogg"), QStringLiteral(".webm") }) {
                const QString cand = downloadDir + QLatin1Char('/') + baseName + ext;
                const QFileInfo cfi(cand);
                if (cfi.exists() && cfi.size() > 15000) {
                    trRec.filePath = cfi.absoluteFilePath();
                    trRec.title = title;
                    trRec.artist = artist;
                    const QString alb = m_activeDownloadTrack.value(QStringLiteral("album")).toString();
                    trRec.album = !alb.isEmpty() ? alb : (m_targetPlaylistName.isEmpty() ? QStringLiteral("Spotify") : m_targetPlaylistName);
                    trRec.durationMs = m_activeDownloadTrack.value(QStringLiteral("durationMs")).toInt();
                    hasDownloadedFile = true;
                    break;
                }
            }
        }

        if (hasDownloadedFile) {
            const QFileInfo fi(trRec.filePath);
            trRec.fileSize = fi.size();
            trRec.mtime = fi.lastModified().toSecsSinceEpoch();

            writeTagsAndCoverToFile(trRec.filePath, trRec.title, trRec.artist, trRec.album, trRec.coverCachePath);

            const int newTrackId = DatabaseManager::instance().insertOrUpdateTrack(trRec);
            if (newTrackId > 0 && m_targetPlaylistId > 0) {
                DatabaseManager::instance().addTrackToPlaylist(m_targetPlaylistId, newTrackId);
            }

            const QString key = makeTrackKey(trRec.artist, trRec.title);
            if (newTrackId > 0) {
                m_matchedLocalTrackIds.insert(key, newTrackId);
                m_matchedLocalTrackPaths.insert(key, trRec.filePath);
            }

            m_downloadedSuccessCount++;
            m_matchedTracksCount++;
            if (m_missingTracksCount > 0) {
                m_missingTracksCount--;
            }
            m_matchRevision++;
            emit matchRevisionChanged();
            emit matchedTracksChanged();
            emit missingTracksChanged();

            DatabaseManager::instance().notifyDatabaseUpdated();
        }
    }

    if (m_isDownloading) {
        processNextDownload();
    }
}

void SpotifyManager::onDownloadProcessError(QProcess::ProcessError error)
{
    if (error == QProcess::FailedToStart) {
        m_lastDownloadError = tr("Не удалось запустить загрузчик (установите Python 3 или yt-dlp.exe)");
    }
    if (m_isDownloading) {
        processNextDownload();
    }
}

void SpotifyManager::playPlaylistTrack(int spotifyTrackIndex, AudioPlayer *player)
{
    if (!player) return;

    const QVariantList tracks = m_urlPlaylistInfo.value(QStringLiteral("tracks")).toList();
    if (tracks.isEmpty() || spotifyTrackIndex < 0 || spotifyTrackIndex >= tracks.size()) return;

    // Сформируем полноценную очередь воспроизведения из ВСЕХ треков этого Spotify плейлиста / альбома!
    QVariantList queueList;
    for (int i = 0; i < tracks.size(); ++i) {
        const QVariantMap tMap = tracks.at(i).toMap();
        const QString artist = tMap.value(QStringLiteral("artist")).toString();
        const QString title = tMap.value(QStringLiteral("title")).toString();
        const QString localPath = findLocalTrackPath(artist, title);

        QVariantMap item;
        item[QStringLiteral("id")] = i + 1;
        item[QStringLiteral("title")] = title;
        item[QStringLiteral("artist")] = artist;
        item[QStringLiteral("album")] = !tMap.value(QStringLiteral("album")).toString().isEmpty()
            ? tMap.value(QStringLiteral("album")).toString()
            : m_urlPlaylistInfo.value(QStringLiteral("name")).toString();
        item[QStringLiteral("durationMs")] = tMap.value(QStringLiteral("durationMs")).toInt();
        item[QStringLiteral("duration")] = item.value(QStringLiteral("durationMs"));
        item[QStringLiteral("coverUri")] = !tMap.value(QStringLiteral("coverUrl")).toString().isEmpty()
            ? tMap.value(QStringLiteral("coverUrl")).toString()
            : m_urlPlaylistInfo.value(QStringLiteral("coverUrl")).toString();

        if (!localPath.isEmpty() && QFileInfo::exists(localPath)) {
            // Трек есть на диске
            item[QStringLiteral("filePath")] = localPath;
            item[QStringLiteral("isOnline")] = false;
        } else {
            // Трек для онлайн-воспроизведения (прямой стрим без обязательного скачивания)
            item[QStringLiteral("filePath")] = QStringLiteral("online:") + artist + QStringLiteral(" - ") + title;
            item[QStringLiteral("isOnline")] = true;
        }
        item[QStringLiteral("isSpotify")] = true;
        queueList.append(item);
    }

    // Устанавливаем очередь плейлиста в плеер на выбранный трек
    player->setQueue(queueList, spotifyTrackIndex);

    // Запускаем воспроизведение
    const QVariantMap currentItem = queueList.at(spotifyTrackIndex).toMap();
    if (currentItem.value(QStringLiteral("isOnline")).toBool()) {
        const QString artist = currentItem.value(QStringLiteral("artist")).toString();
        const QString title = currentItem.value(QStringLiteral("title")).toString();
        const QString cover = currentItem.value(QStringLiteral("coverUri")).toString();
        const QString album = currentItem.value(QStringLiteral("album")).toString();
        const int dur = currentItem.value(QStringLiteral("durationMs")).toInt();
        streamOnlineTrack(artist, title, cover, album, dur, player);
    } else {
        player->play();
    }
}

void SpotifyManager::playAllPlaylistTracks(AudioPlayer *player, bool shuffle)
{
    if (!player) return;

    const QVariantList tracks = m_urlPlaylistInfo.value(QStringLiteral("tracks")).toList();
    if (tracks.isEmpty()) return;

    QVariantList queueList;
    for (int i = 0; i < tracks.size(); ++i) {
        const QVariantMap tMap = tracks.at(i).toMap();
        const QString artist = tMap.value(QStringLiteral("artist")).toString();
        const QString title = tMap.value(QStringLiteral("title")).toString();
        const QString localPath = findLocalTrackPath(artist, title);

        QVariantMap item;
        item[QStringLiteral("id")] = i + 1;
        item[QStringLiteral("title")] = title;
        item[QStringLiteral("artist")] = artist;
        item[QStringLiteral("album")] = !tMap.value(QStringLiteral("album")).toString().isEmpty()
            ? tMap.value(QStringLiteral("album")).toString()
            : m_urlPlaylistInfo.value(QStringLiteral("name")).toString();
        item[QStringLiteral("durationMs")] = tMap.value(QStringLiteral("durationMs")).toInt();
        item[QStringLiteral("duration")] = item.value(QStringLiteral("durationMs"));
        item[QStringLiteral("coverUri")] = !tMap.value(QStringLiteral("coverUrl")).toString().isEmpty()
            ? tMap.value(QStringLiteral("coverUrl")).toString()
            : m_urlPlaylistInfo.value(QStringLiteral("coverUrl")).toString();

        if (!localPath.isEmpty() && QFileInfo::exists(localPath)) {
            item[QStringLiteral("filePath")] = localPath;
            item[QStringLiteral("isOnline")] = false;
        } else {
            item[QStringLiteral("filePath")] = QStringLiteral("online:") + artist + QStringLiteral(" - ") + title;
            item[QStringLiteral("isOnline")] = true;
        }
        item[QStringLiteral("isSpotify")] = true;
        queueList.append(item);
    }

    const int targetIndex = shuffle && queueList.size() > 1
        ? QRandomGenerator::global()->bounded(queueList.size())
        : 0;

    player->setShuffle(shuffle);
    player->setQueue(queueList, targetIndex);

    const QVariantMap first = queueList.at(targetIndex).toMap();
    if (first.value(QStringLiteral("isOnline")).toBool()) {
        const QString artist = first.value(QStringLiteral("artist")).toString();
        const QString title = first.value(QStringLiteral("title")).toString();
        const QString cover = first.value(QStringLiteral("coverUri")).toString();
        const QString album = first.value(QStringLiteral("album")).toString();
        const int dur = first.value(QStringLiteral("durationMs")).toInt();
        streamOnlineTrack(artist, title, cover, album, dur, player);
    } else {
        player->play();
    }
}

void SpotifyManager::playSearchResultTrack(int searchTrackIndex, AudioPlayer *player)
{
    if (!player || m_searchTracks.isEmpty() || searchTrackIndex < 0 || searchTrackIndex >= m_searchTracks.size()) return;

    QVariantList queueList;
    for (int i = 0; i < m_searchTracks.size(); ++i) {
        const QVariantMap tMap = m_searchTracks.at(i).toMap();
        const QString artist = tMap.value(QStringLiteral("artist")).toString();
        const QString title = tMap.value(QStringLiteral("title")).toString();
        const QString localPath = findLocalTrackPath(artist, title);

        QVariantMap item;
        item[QStringLiteral("id")] = i + 1;
        item[QStringLiteral("title")] = title;
        item[QStringLiteral("artist")] = artist;
        item[QStringLiteral("album")] = tMap.value(QStringLiteral("album")).toString();
        item[QStringLiteral("durationMs")] = tMap.value(QStringLiteral("durationMs")).toInt();
        item[QStringLiteral("duration")] = item.value(QStringLiteral("durationMs"));
        item[QStringLiteral("coverUri")] = tMap.value(QStringLiteral("coverUrl")).toString();

        if (!localPath.isEmpty() && QFileInfo::exists(localPath)) {
            item[QStringLiteral("filePath")] = localPath;
            item[QStringLiteral("isOnline")] = false;
        } else {
            item[QStringLiteral("filePath")] = QStringLiteral("online:") + artist + QStringLiteral(" - ") + title;
            item[QStringLiteral("isOnline")] = true;
        }
        item[QStringLiteral("isSpotify")] = true;
        queueList.append(item);
    }

    player->setQueue(queueList, searchTrackIndex);

    const QVariantMap target = queueList.at(searchTrackIndex).toMap();
    if (target.value(QStringLiteral("isOnline")).toBool()) {
        const QString artist = target.value(QStringLiteral("artist")).toString();
        const QString title = target.value(QStringLiteral("title")).toString();
        const QString cover = target.value(QStringLiteral("coverUri")).toString();
        const QString album = target.value(QStringLiteral("album")).toString();
        const int dur = target.value(QStringLiteral("durationMs")).toInt();
        streamOnlineTrack(artist, title, cover, album, dur, player);
    } else {
        player->play();
    }
}

void SpotifyManager::cancelOngoingStreamResolve()
{
    if (m_activeStreamProcess) {
        if (m_activeStreamProcess->state() != QProcess::NotRunning) {
            m_activeStreamProcess->kill();
        }
        m_activeStreamProcess->deleteLater();
        m_activeStreamProcess = nullptr;
    }
    m_activeResolvingKey.clear();
    m_isResolvingStream = false;
    emit resolvingStreamChanged();
}

void SpotifyManager::prefetchTrackStream(const QString &artist, const QString &title)
{
    if (artist.isEmpty() || title.isEmpty()) return;
    const QString localPath = findLocalTrackPath(artist, title);
    if (!localPath.isEmpty() && QFile::exists(localPath)) return;

    const QString key = makeTrackKey(artist, title);
    if (m_resolvedStreamUrls.contains(key)) return;
    if (m_activePrefetchProcess && m_activePrefetchProcess->state() != QProcess::NotRunning) return;

    const QString pythonBin = resolvePythonPath();
    if (pythonBin.isEmpty()) return;

    QString scriptPath = QCoreApplication::applicationDirPath() + QStringLiteral("/download_track.py");
    if (!QFileInfo::exists(scriptPath)) {
        scriptPath = QStringLiteral("C:/dev/player/download_track.py");
    }
    if (!QFileInfo::exists(scriptPath)) return;

    auto *proc = new QProcess(this);
    m_activePrefetchProcess = proc;
    applyProxyEnv(proc);
    QStringList args;
    args << scriptPath
         << QStringLiteral("--get-url")
         << QStringLiteral("--artist") << artist
         << QStringLiteral("--title") << title;

    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
            this, [this, proc, key](int exitCode, QProcess::ExitStatus exitStatus) {
        proc->deleteLater();
        if (exitCode != 0 || exitStatus != QProcess::NormalExit) return;

        const QString out = QString::fromUtf8(proc->readAllStandardOutput());
        const QStringList lines = out.split(QLatin1Char('\n'));
        for (const QString &line : lines) {
            const QString trm = line.trimmed();
            if (trm.startsWith(QLatin1String("STREAM:"))) {
                const QByteArray jsonBytes = trm.mid(7).toUtf8();
                const QJsonDocument doc = QJsonDocument::fromJson(jsonBytes);
                if (doc.isObject()) {
                    const QString streamUrl = doc.object().value(QStringLiteral("streamUrl")).toString();
                    if (!streamUrl.isEmpty()) {
                        m_resolvedStreamUrls[key] = streamUrl;
                    }
                }
                break;
            }
        }
    });

    connect(proc, &QProcess::errorOccurred, this, [proc](QProcess::ProcessError) {
        proc->deleteLater();
    });

    proc->start(pythonBin, args);
}

void SpotifyManager::streamOnlineTrack(const QString &artist,
                                       const QString &title,
                                       const QString &coverUrl,
                                       const QString &album,
                                       int durationMs,
                                       AudioPlayer *player)
{
    if (!player) return;

    // 1. Если трек уже скачан локально — играем его с диска мгновенно
    const QString localPath = findLocalTrackPath(artist, title);
    if (!localPath.isEmpty() && QFile::exists(localPath)) {
        cancelOngoingStreamResolve();
        player->playTrack(localPath);
        player->setIsSpotifyTrack(true);
        return;
    }

    const QString key = makeTrackKey(artist, title);

    // 2. Если URL потока уже был получен в текущей сессии — мгновенный старт
    if (m_resolvedStreamUrls.contains(key)) {
        cancelOngoingStreamResolve();
        const QString cachedUrl = m_resolvedStreamUrls.value(key);
        player->playStream(QUrl(cachedUrl), artist, title, album, coverUrl, durationMs);
        return;
    }

    // Если прямо сейчас этот трек уже резолвится — не перезапускаем процесс!
    if (m_isResolvingStream && m_activeResolvingKey == key && m_activeStreamProcess) {
        return;
    }

    // 3. Отменяем предыдущий запрос получения потока и сразу ставим старый трек на паузу,
    // чтобы во время загрузки нового трека (или при ошибке) не продолжал играть предыдущий
    cancelOngoingStreamResolve();
    player->prepareForOnlineTrack(artist, title, album, coverUrl, durationMs);

    m_isResolvingStream = true;
    m_activeResolvingKey = key;
    m_resolvingTrackTitle = QStringLiteral("%1 — %2").arg(artist, title);
    emit resolvingStreamChanged();
    setStatus(tr("Подключение онлайн-потока: %1 — %2...").arg(artist, title));

    const QString pythonBin = resolvePythonPath();
    const QString ytDlpBin = resolveYtDlpPath();
    QString scriptPath = QCoreApplication::applicationDirPath() + QStringLiteral("/download_track.py");
    if (!QFileInfo::exists(scriptPath)) {
        scriptPath = QStringLiteral("C:/dev/player/download_track.py");
    }

    // Если на ПК пользователя нет ни Python, ни yt-dlp.exe — сразу запускаем встроенный C++ поток через Deezer/iTunes
    if ((pythonBin.isEmpty() || !QFileInfo::exists(scriptPath)) && ytDlpBin.isEmpty()) {
        resolveDirectCatalogStream(artist, title, coverUrl, album, durationMs, player, key);
        return;
    }

    auto *proc = new QProcess(this);
    m_activeStreamProcess = proc;
    applyProxyEnv(proc);

    const bool usePythonScript = !pythonBin.isEmpty() && QFileInfo::exists(scriptPath);
    QStringList args;
    if (usePythonScript) {
        args << scriptPath
             << QStringLiteral("--get-url")
             << QStringLiteral("--artist") << artist
             << QStringLiteral("--title") << title;
        if (!album.isEmpty()) {
            args << QStringLiteral("--album") << album;
        }
        if (durationMs > 0) {
            args << QStringLiteral("--duration") << QString::number(qMax(1, durationMs / 1000));
        }
    } else {
        args << QStringLiteral("-f") << QStringLiteral("bestaudio[ext=m4a]/bestaudio[ext=mp3]/bestaudio/best")
             << QStringLiteral("--no-playlist")
             << QStringLiteral("--socket-timeout") << QStringLiteral("8")
             << QStringLiteral("-g")
             << QStringLiteral("scsearch1:%1 - %2").arg(artist, title);
    }

    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
            this, [this, proc, artist, title, coverUrl, album, durationMs, player, key, usePythonScript](int exitCode, QProcess::ExitStatus exitStatus) {
        proc->deleteLater();
        if (m_activeStreamProcess == proc) {
            m_activeStreamProcess = nullptr;
        }

        if (m_activeResolvingKey != key) {
            return;
        }

        QString streamUrl;
        int resolvedDuration = durationMs;

        if (exitCode == 0 && exitStatus == QProcess::NormalExit) {
            const QString out = QString::fromUtf8(proc->readAllStandardOutput());
            const QStringList lines = out.split(QLatin1Char('\n'));
            for (const QString &line : lines) {
                const QString trm = line.trimmed();
                if (usePythonScript && trm.startsWith(QLatin1String("STREAM:"))) {
                    const QByteArray jsonBytes = trm.mid(7).toUtf8();
                    const QJsonDocument doc = QJsonDocument::fromJson(jsonBytes);
                    if (doc.isObject()) {
                        const QJsonObject obj = doc.object();
                        streamUrl = obj.value(QStringLiteral("streamUrl")).toString();
                        const int dur = obj.value(QStringLiteral("duration")).toInt();
                        if (dur > 0) {
                            resolvedDuration = dur * 1000;
                        }
                    }
                    break;
                } else if (!usePythonScript && (trm.startsWith(QLatin1String("http://")) || trm.startsWith(QLatin1String("https://")))) {
                    streamUrl = trm;
                    break;
                }
            }
        }

        if (!streamUrl.isEmpty()) {
            m_isResolvingStream = false;
            emit resolvingStreamChanged();
            m_resolvedStreamUrls[key] = streamUrl;
            player->playStream(QUrl(streamUrl), artist, title, album, coverUrl, resolvedDuration);
            setStatus(tr("Сейчас играет (онлайн): %1 — %2").arg(artist, title));
        } else {
            // Резервный встроенный C++ поток через Deezer / iTunes (работает на любом ПК без Python)
            resolveDirectCatalogStream(artist, title, coverUrl, album, durationMs, player, key);
        }
    });

    connect(proc, &QProcess::errorOccurred,
            this, [this, proc, artist, title, coverUrl, album, durationMs, player, key](QProcess::ProcessError) {
        proc->deleteLater();
        if (m_activeStreamProcess == proc) {
            m_activeStreamProcess = nullptr;
        }
        if (m_activeResolvingKey == key) {
            resolveDirectCatalogStream(artist, title, coverUrl, album, durationMs, player, key);
        }
    });

    proc->start(usePythonScript ? pythonBin : ytDlpBin, args);
}

void SpotifyManager::resolveDirectCatalogStream(const QString &artist,
                                                const QString &title,
                                                const QString &coverUrl,
                                                const QString &album,
                                                int durationMs,
                                                AudioPlayer *player,
                                                const QString &key)
{
    QPointer<AudioPlayer> safePlayer(player);
    const QString term = QStringLiteral("%1 %2").arg(artist.trimmed(), title.trimmed()).simplified();

    QUrl dzUrl(QStringLiteral("https://api.deezer.com/search"));
    QUrlQuery dzQ;
    dzQ.addQueryItem(QStringLiteral("q"), term);
    dzQ.addQueryItem(QStringLiteral("limit"), QStringLiteral("5"));
    dzUrl.setQuery(dzQ);

    QNetworkRequest req(dzUrl);
    req.setRawHeader("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36");
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    req.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    req.setTransferTimeout(7000);

    QNetworkReply *reply = m_nam.get(req);
    connect(reply, &QNetworkReply::finished,
            this, [this, reply, artist, title, coverUrl, album, durationMs, safePlayer, key, term]() {
        reply->deleteLater();
        if (m_activeResolvingKey != key) return;

        QString previewUrl;
        QString resolvedCover = coverUrl;
        if (reply->error() == QNetworkReply::NoError) {
            const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
            const QJsonArray data = doc.object().value(QStringLiteral("data")).toArray();
            for (const QJsonValue &val : data) {
                const QJsonObject obj = val.toObject();
                const QString cand = obj.value(QStringLiteral("preview")).toString();
                if (!cand.isEmpty()) {
                    previewUrl = cand;
                    if (resolvedCover.isEmpty()) {
                        resolvedCover = obj.value(QStringLiteral("album")).toObject().value(QStringLiteral("cover_xl")).toString();
                    }
                    break;
                }
            }
        }

        if (!previewUrl.isEmpty() && safePlayer) {
            m_isResolvingStream = false;
            emit resolvingStreamChanged();
            m_resolvedStreamUrls[key] = previewUrl;
            safePlayer->playStream(QUrl(previewUrl), artist, title, album, resolvedCover, 30000);
            setStatus(tr("Онлайн-поток (аудио-превью): %1 — %2 · Для полных треков установите Python + yt-dlp").arg(artist, title));
            return;
        }

        // Резервный запрос в Apple iTunes Search API
        QUrl itUrl(QStringLiteral("https://itunes.apple.com/search"));
        QUrlQuery itQ;
        itQ.addQueryItem(QStringLiteral("entity"), QStringLiteral("song"));
        itQ.addQueryItem(QStringLiteral("limit"), QStringLiteral("5"));
        itQ.addQueryItem(QStringLiteral("term"), term);
        itUrl.setQuery(itQ);

        QNetworkRequest itReq(itUrl);
        itReq.setRawHeader("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36");
        itReq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
        itReq.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
        itReq.setTransferTimeout(8000);

        QNetworkReply *itReply = m_nam.get(itReq);
        connect(itReply, &QNetworkReply::finished,
                this, [this, itReply, artist, title, resolvedCover, album, safePlayer, key]() {
            itReply->deleteLater();
            if (m_activeResolvingKey != key) return;

            m_isResolvingStream = false;
            emit resolvingStreamChanged();

            QString itPreview;
            QString finalCover = resolvedCover;
            if (itReply->error() == QNetworkReply::NoError) {
                const QJsonDocument doc = QJsonDocument::fromJson(itReply->readAll());
                const QJsonArray results = doc.object().value(QStringLiteral("results")).toArray();
                for (const QJsonValue &val : results) {
                    const QJsonObject obj = val.toObject();
                    const QString cand = obj.value(QStringLiteral("previewUrl")).toString();
                    if (!cand.isEmpty()) {
                        itPreview = cand;
                        if (finalCover.isEmpty()) {
                            finalCover = obj.value(QStringLiteral("artworkUrl100")).toString();
                            finalCover.replace(QStringLiteral("100x100bb"), QStringLiteral("600x600bb"));
                        }
                        break;
                    }
                }
            }

            if (!itPreview.isEmpty() && safePlayer) {
                m_resolvedStreamUrls[key] = itPreview;
                safePlayer->playStream(QUrl(itPreview), artist, title, album, finalCover, 30000);
                setStatus(tr("Онлайн-поток (аудио-превью): %1 — %2 · Для полных треков установите Python + yt-dlp").arg(artist, title));
            } else {
                setStatus(tr("Не удалось получить аудиопоток «%1» (проверьте интернет или установите Python + yt-dlp)").arg(title));
            }
        });
    });
}

void SpotifyManager::fetchLikedSongs()
{
    if (!m_isConnected || m_accessToken.isEmpty()) {
        setStatus(tr("Для доступа к любимым трекам необходимо войти в Spotify"));
        return;
    }

    if (QDateTime::currentDateTime() >= m_tokenExpiry) {
        refreshAccessToken();
        return;
    }

    setLoadingUrl(true);
    setStatus(tr("Загрузка ваших любимых треков Spotify..."));

    fetchLikedSongsPage(0);
}

void SpotifyManager::fetchLikedSongsPage(int offset)
{
    if (!m_isConnected || m_accessToken.isEmpty()) {
        setLoadingUrl(false);
        return;
    }

    const QString url = QStringLiteral("https://api.spotify.com/v1/me/tracks?limit=50&offset=%1").arg(offset);
    const QNetworkRequest request = makeSpotifyApiRequest(QUrl(url), m_accessToken);

    QNetworkReply *reply = m_nam.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, offset]() {
        onLikedSongsReplyFinished(reply, offset);
    });
}

void SpotifyManager::onLikedSongsReplyFinished(QNetworkReply *reply, int offset)
{
    reply->deleteLater();
    if (offset == 0) {
        setLoadingUrl(false);
    }

    if (reply->error() != QNetworkReply::NoError) {
        int httpCode = 0;
        QString plainBody;
        const QString detailedMsg = extractSpotifyApiError(reply, httpCode, plainBody);
        if (offset == 0) {
            if (httpCode == 403) {
                setStatus(formatSpotify403Message(detailedMsg, plainBody));
            } else if (!detailedMsg.isEmpty()) {
                setStatus(tr("Ошибка загрузки любимых треков (%1): %2").arg(httpCode).arg(detailedMsg));
            } else {
                setStatus(tr("Ошибка загрузки любимых треков: %1").arg(reply->errorString()));
            }
            emit playlistUrlError(m_statusMessage);
        }
        return;
    }

    const QByteArray data = reply->readAll();
    const QJsonDocument doc = QJsonDocument::fromJson(data);
    if (!doc.isObject()) {
        if (offset == 0) setStatus(tr("Некорректный ответ от Spotify API"));
        return;
    }

    const QJsonObject rootObj = doc.object();
    const QJsonArray items = rootObj.value(QStringLiteral("items")).toArray();
    QVariantList pageTracks;
    QString firstCoverUrl;

    for (const auto &itemVal : items) {
        const QJsonObject itemObj = itemVal.toObject();
        const QJsonObject trackObj = itemObj.value(QStringLiteral("track")).toObject();
        if (trackObj.isEmpty()) continue;

        QVariantMap t;
        t[QStringLiteral("id")] = trackObj.value(QStringLiteral("id")).toString();
        t[QStringLiteral("title")] = trackObj.value(QStringLiteral("name")).toString();

        const QJsonArray artists = trackObj.value(QStringLiteral("artists")).toArray();
        QStringList artistNames;
        for (const auto &art : artists) {
            artistNames.append(art.toObject().value(QStringLiteral("name")).toString());
        }
        t[QStringLiteral("artist")] = artistNames.join(QStringLiteral(", "));
        t[QStringLiteral("artists")] = QVariant::fromValue(artistNames);

        const QJsonObject albumObj = trackObj.value(QStringLiteral("album")).toObject();
        t[QStringLiteral("album")] = albumObj.value(QStringLiteral("name")).toString();
        t[QStringLiteral("albumId")] = albumObj.value(QStringLiteral("id")).toString();

        const QJsonArray albumImages = albumObj.value(QStringLiteral("images")).toArray();
        if (!albumImages.isEmpty()) {
            const QString curCover = albumImages.first().toObject().value(QStringLiteral("url")).toString();
            t[QStringLiteral("coverUrl")] = curCover;
            if (firstCoverUrl.isEmpty()) firstCoverUrl = curCover;
        } else {
            t[QStringLiteral("coverUrl")] = QString();
        }

        const int ms = trackObj.value(QStringLiteral("duration_ms")).toInt();
        t[QStringLiteral("durationMs")] = ms;
        const int totalSec = ms / 1000;
        t[QStringLiteral("durationText")] = QStringLiteral("%1:%2")
            .arg(totalSec / 60)
            .arg(totalSec % 60, 2, 10, QLatin1Char('0'));
        t[QStringLiteral("uri")] = trackObj.value(QStringLiteral("uri")).toString();
        t[QStringLiteral("isPlayable")] = true;

        pageTracks.append(t);
    }

    if (offset == 0) {
        m_likedTracks = pageTracks;
        QVariantMap info;
        info[QStringLiteral("id")] = QStringLiteral("liked_songs");
        info[QStringLiteral("type")] = QStringLiteral("playlist");
        info[QStringLiteral("name")] = tr("Любимые треки (Liked Songs)");
        info[QStringLiteral("owner")] = !m_userName.isEmpty() ? m_userName : tr("Мой Spotify");
        info[QStringLiteral("coverUrl")] = firstCoverUrl;
        info[QStringLiteral("trackCount")] = pageTracks.size();
        info[QStringLiteral("tracks")] = m_likedTracks;
        info[QStringLiteral("sourceUrl")] = QStringLiteral("spotify:user:liked");

        m_urlPlaylistInfo = info;
        emit urlPlaylistInfoChanged();
        checkPlaylistMatches();
        emit playlistUrlLoaded(info);
    } else {
        m_likedTracks.append(pageTracks);
        m_urlPlaylistInfo[QStringLiteral("tracks")] = m_likedTracks;
        m_urlPlaylistInfo[QStringLiteral("trackCount")] = m_likedTracks.size();
        emit urlPlaylistInfoChanged();
    }

    for (const auto &trVal : pageTracks) {
        const QVariantMap trMap = trVal.toMap();
        const QString tId = trMap.value(QStringLiteral("id")).toString();
        const QString tArtist = trMap.value(QStringLiteral("artist")).toString();
        const QString tTitle = trMap.value(QStringLiteral("title")).toString();
        if (!tId.isEmpty()) m_likedTrackIds.insert(tId);
        m_likedTrackKeys.insert(makeTrackKey(tArtist, tTitle));
    }

    saveTokens();
    emit likedTracksChanged();

    // Загрузка следующей страницы любимых треков (до 1000 треков)
    const int total = rootObj.value(QStringLiteral("total")).toInt();
    const QString nextUrl = rootObj.value(QStringLiteral("next")).toString();
    if (!nextUrl.isEmpty() && (offset + 50 < total) && (offset + 50 < 1000)) {
        fetchLikedSongsPage(offset + 50);
    } else {
        checkPlaylistMatches();
        setStatus(tr("Загружено %1 любимых треков Spotify").arg(m_likedTracks.size()));
    }
}

void SpotifyManager::checkTracksLikedBatch(const QStringList &trackIds, const QList<QPair<QString, QString>> &artistTitles)
{
    if (!m_isConnected || m_accessToken.isEmpty() || trackIds.isEmpty()) return;
    if (QDateTime::currentDateTime() >= m_tokenExpiry) return;

    QStringList chunk;
    QStringList uriChunk;
    for (int i = 0; i < trackIds.size() && i < 40; ++i) {
        const QString tid = trackIds.at(i).trimmed();
        if (!tid.isEmpty()) {
            chunk.append(tid);
            uriChunk.append(QStringLiteral("spotify:track:") + tid);
        }
    }
    if (chunk.isEmpty()) return;

    // Spotify Web API (февраль 2026+): /v1/me/library/contains?uris=...
    const QString encodedUris = QString::fromUtf8(QUrl::toPercentEncoding(uriChunk.join(QLatin1Char(','))));
    const QString url = QStringLiteral("https://api.spotify.com/v1/me/library/contains?uris=%1").arg(encodedUris);
    const QNetworkRequest request = makeSpotifyApiRequest(QUrl(url), m_accessToken);

    QNetworkReply *reply = m_nam.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, chunk, artistTitles]() {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) return;

        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        if (!doc.isArray()) return;

        const QJsonArray arr = doc.array();
        bool changed = false;
        for (int i = 0; i < arr.size() && i < chunk.size(); ++i) {
            if (arr.at(i).toBool()) {
                const QString tId = chunk.at(i);
                m_likedTrackIds.insert(tId);
                if (i < artistTitles.size()) {
                    m_likedTrackKeys.insert(makeTrackKey(artistTitles.at(i).first, artistTitles.at(i).second));
                }
                changed = true;
            }
        }
        if (changed) {
            saveTokens();
            emit likedTracksChanged();
        }
    });
}

bool SpotifyManager::isSpotifyTrackLiked(const QString &trackId, const QString &artist, const QString &title) const
{
    if (!trackId.isEmpty() && m_likedTrackIds.contains(trackId)) {
        return true;
    }
    const QString key = makeTrackKey(artist, title);
    if (m_likedTrackKeys.contains(key)) {
        return true;
    }
    return false;
}

void SpotifyManager::toggleSpotifyTrackLiked(const QString &trackId,
                                             const QString &artist,
                                             const QString &title,
                                             const QString &album,
                                             const QString &coverUrl,
                                             int durationMs)
{
    const QString key = makeTrackKey(artist, title);
    const bool currentlyLiked = isSpotifyTrackLiked(trackId, artist, title);

    if (currentlyLiked) {
        if (!trackId.isEmpty()) m_likedTrackIds.remove(trackId);
        m_likedTrackKeys.remove(key);

        for (int i = 0; i < m_likedTracks.size(); ++i) {
            const QVariantMap item = m_likedTracks.at(i).toMap();
            if ((!trackId.isEmpty() && item.value(QStringLiteral("id")).toString() == trackId) ||
                makeTrackKey(item.value(QStringLiteral("artist")).toString(), item.value(QStringLiteral("title")).toString()) == key) {
                m_likedTracks.removeAt(i);
                break;
            }
        }

        // Если есть токен доступа — отправляем DELETE в Spotify Web API (февраль 2026+: /v1/me/library?uris=...)
        if (m_isConnected && !m_accessToken.isEmpty() && !trackId.isEmpty()) {
            const QString encodedUri = QString::fromUtf8(QUrl::toPercentEncoding(QStringLiteral("spotify:track:") + trackId));
            const QNetworkRequest request = makeSpotifyApiRequest(QUrl(QStringLiteral("https://api.spotify.com/v1/me/library?uris=%1").arg(encodedUri)), m_accessToken);
            m_nam.deleteResource(request);
        }
    } else {
        if (!trackId.isEmpty()) m_likedTrackIds.insert(trackId);
        m_likedTrackKeys.insert(key);

        QVariantMap t;
        t[QStringLiteral("id")] = trackId;
        t[QStringLiteral("title")] = title;
        t[QStringLiteral("artist")] = artist;
        t[QStringLiteral("album")] = album;
        t[QStringLiteral("coverUrl")] = coverUrl;
        t[QStringLiteral("durationMs")] = durationMs;
        const int totalSec = durationMs / 1000;
        t[QStringLiteral("durationText")] = QStringLiteral("%1:%2")
            .arg(totalSec / 60)
            .arg(totalSec % 60, 2, 10, QLatin1Char('0'));
        t[QStringLiteral("isPlayable")] = true;

        m_likedTracks.prepend(t);

        // Если есть токен доступа — отправляем PUT в Spotify Web API (февраль 2026+: /v1/me/library?uris=...)
        if (m_isConnected && !m_accessToken.isEmpty() && !trackId.isEmpty()) {
            const QString encodedUri = QString::fromUtf8(QUrl::toPercentEncoding(QStringLiteral("spotify:track:") + trackId));
            QNetworkRequest request = makeSpotifyApiRequest(QUrl(QStringLiteral("https://api.spotify.com/v1/me/library?uris=%1").arg(encodedUri)), m_accessToken);
            request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
            m_nam.put(request, QByteArray());
        }
    }

    saveTokens();
    emit likedTracksChanged();
}

void SpotifyManager::playAllLikedTracks(AudioPlayer *player, bool shuffle)
{
    if (!player || m_likedTracks.isEmpty()) return;

    QVariantList queueList;
    for (int i = 0; i < m_likedTracks.size(); ++i) {
        const QVariantMap tMap = m_likedTracks.at(i).toMap();
        const QString artist = tMap.value(QStringLiteral("artist")).toString();
        const QString title = tMap.value(QStringLiteral("title")).toString();
        const QString localPath = findLocalTrackPath(artist, title);

        QVariantMap item;
        item[QStringLiteral("id")] = i + 1;
        item[QStringLiteral("title")] = title;
        item[QStringLiteral("artist")] = artist;
        item[QStringLiteral("album")] = tMap.value(QStringLiteral("album")).toString();
        item[QStringLiteral("durationMs")] = tMap.value(QStringLiteral("durationMs")).toInt();
        item[QStringLiteral("duration")] = item.value(QStringLiteral("durationMs"));
        item[QStringLiteral("coverUri")] = tMap.value(QStringLiteral("coverUrl")).toString();

        if (!localPath.isEmpty() && QFileInfo::exists(localPath)) {
            item[QStringLiteral("filePath")] = localPath;
            item[QStringLiteral("isOnline")] = false;
        } else {
            item[QStringLiteral("filePath")] = QStringLiteral("online:") + artist + QStringLiteral(" - ") + title;
            item[QStringLiteral("isOnline")] = true;
        }
        item[QStringLiteral("isSpotify")] = true;
        queueList.append(item);
    }

    if (shuffle) {
        auto *rng = QRandomGenerator::global();
        for (int i = queueList.size() - 1; i > 0; --i) {
            int j = rng->bounded(i + 1);
            queueList.swapItemsAt(i, j);
        }
    }

    player->setQueue(queueList, 0);

    const QVariantMap firstItem = queueList.first().toMap();
    if (firstItem.value(QStringLiteral("isOnline")).toBool()) {
        const QString artist = firstItem.value(QStringLiteral("artist")).toString();
        const QString title = firstItem.value(QStringLiteral("title")).toString();
        const QString cover = firstItem.value(QStringLiteral("coverUri")).toString();
        const QString album = firstItem.value(QStringLiteral("album")).toString();
        const int dur = firstItem.value(QStringLiteral("durationMs")).toInt();
        streamOnlineTrack(artist, title, cover, album, dur, player);
    } else {
        player->play();
    }
}

void SpotifyManager::playLikedTrack(int index, AudioPlayer *player)
{
    if (!player || m_likedTracks.isEmpty() || index < 0 || index >= m_likedTracks.size()) return;

    QVariantList queueList;
    for (int i = 0; i < m_likedTracks.size(); ++i) {
        const QVariantMap tMap = m_likedTracks.at(i).toMap();
        const QString artist = tMap.value(QStringLiteral("artist")).toString();
        const QString title = tMap.value(QStringLiteral("title")).toString();
        const QString localPath = findLocalTrackPath(artist, title);

        QVariantMap item;
        item[QStringLiteral("id")] = i + 1;
        item[QStringLiteral("title")] = title;
        item[QStringLiteral("artist")] = artist;
        item[QStringLiteral("album")] = tMap.value(QStringLiteral("album")).toString();
        item[QStringLiteral("durationMs")] = tMap.value(QStringLiteral("durationMs")).toInt();
        item[QStringLiteral("duration")] = item.value(QStringLiteral("durationMs"));
        item[QStringLiteral("coverUri")] = tMap.value(QStringLiteral("coverUrl")).toString();

        if (!localPath.isEmpty() && QFileInfo::exists(localPath)) {
            item[QStringLiteral("filePath")] = localPath;
            item[QStringLiteral("isOnline")] = false;
        } else {
            item[QStringLiteral("filePath")] = QStringLiteral("online:") + artist + QStringLiteral(" - ") + title;
            item[QStringLiteral("isOnline")] = true;
        }
        item[QStringLiteral("isSpotify")] = true;
        queueList.append(item);
    }

    player->setQueue(queueList, index);

    const QVariantMap target = queueList.at(index).toMap();
    if (target.value(QStringLiteral("isOnline")).toBool()) {
        const QString artist = target.value(QStringLiteral("artist")).toString();
        const QString title = target.value(QStringLiteral("title")).toString();
        const QString cover = target.value(QStringLiteral("coverUri")).toString();
        const QString album = target.value(QStringLiteral("album")).toString();
        const int dur = target.value(QStringLiteral("durationMs")).toInt();
        streamOnlineTrack(artist, title, cover, album, dur, player);
    } else {
        player->play();
    }
}

void SpotifyManager::openUserPlaylistById(const QString &playlistId, const QString &name, const QString &coverUrl)
{
    if (playlistId.isEmpty()) return;

    if (playlistId == QStringLiteral("liked_songs")) {
        fetchLikedSongs();
        return;
    }

    if (m_isConnected && !m_accessToken.isEmpty() && QDateTime::currentDateTime() < m_tokenExpiry) {
        setLoadingUrl(true);
        setStatus(tr("Загрузка плейлиста «%1»...").arg(!name.isEmpty() ? name : playlistId));

        const QString url = QStringLiteral("https://api.spotify.com/v1/playlists/%1?market=from_token").arg(playlistId);
        const QNetworkRequest request = makeSpotifyApiRequest(QUrl(url), m_accessToken);

        QNetworkReply *reply = m_nam.get(request);
        connect(reply, &QNetworkReply::finished, this, [this, reply, playlistId, name, coverUrl]() {
            reply->deleteLater();
            setLoadingUrl(false);

            if (reply->error() != QNetworkReply::NoError) {
                int httpCode = 0;
                QString plainBody;
                const QString detailedMsg = extractSpotifyApiError(reply, httpCode, plainBody);
                if (httpCode == 403) {
                    setStatus(formatSpotify403Message(detailedMsg, plainBody));
                }
                fetchPlaylistEmbed(QStringLiteral("playlist"), playlistId, name, coverUrl);
                return;
            }

            const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
            if (!doc.isObject()) {
                fetchPlaylistEmbed(QStringLiteral("playlist"), playlistId, name, coverUrl);
                return;
            }

            const QJsonObject rootObj = doc.object();
            const QString plName = !rootObj.value(QStringLiteral("name")).toString().isEmpty()
                ? rootObj.value(QStringLiteral("name")).toString()
                : name;
            const QString plOwner = rootObj.value(QStringLiteral("owner")).toObject().value(QStringLiteral("display_name")).toString();

            QString plCover = coverUrl;
            const QJsonArray plImages = rootObj.value(QStringLiteral("images")).toArray();
            if (!plImages.isEmpty()) {
                plCover = plImages.first().toObject().value(QStringLiteral("url")).toString();
            }

            QJsonObject tracksObj = rootObj.value(QStringLiteral("items")).toObject();
            if (tracksObj.isEmpty()) {
                tracksObj = rootObj.value(QStringLiteral("tracks")).toObject();
            }
            const QJsonArray items = tracksObj.value(QStringLiteral("items")).toArray();

            QVariantList tracks;
            for (const auto &itemVal : items) {
                QJsonObject trackObj = itemVal.toObject().value(QStringLiteral("track")).toObject();
                if (trackObj.isEmpty()) {
                    trackObj = itemVal.toObject().value(QStringLiteral("item")).toObject();
                }
                if (trackObj.isEmpty()) continue;

                QVariantMap t;
                t[QStringLiteral("id")] = trackObj.value(QStringLiteral("id")).toString();
                t[QStringLiteral("title")] = trackObj.value(QStringLiteral("name")).toString();

                const QJsonArray artists = trackObj.value(QStringLiteral("artists")).toArray();
                QStringList artistNames;
                for (const auto &art : artists) {
                    artistNames.append(art.toObject().value(QStringLiteral("name")).toString());
                }
                t[QStringLiteral("artist")] = artistNames.join(QStringLiteral(", "));
            t[QStringLiteral("artists")] = QVariant::fromValue(artistNames);

                const QJsonObject albumObj = trackObj.value(QStringLiteral("album")).toObject();
                t[QStringLiteral("album")] = albumObj.value(QStringLiteral("name")).toString();
                t[QStringLiteral("albumId")] = albumObj.value(QStringLiteral("id")).toString();

                const QJsonArray albumImages = albumObj.value(QStringLiteral("images")).toArray();
                if (!albumImages.isEmpty()) {
                    t[QStringLiteral("coverUrl")] = albumImages.first().toObject().value(QStringLiteral("url")).toString();
                } else if (!plCover.isEmpty()) {
                    t[QStringLiteral("coverUrl")] = plCover;
                } else {
                    t[QStringLiteral("coverUrl")] = QString();
                }

                const int ms = trackObj.value(QStringLiteral("duration_ms")).toInt();
                t[QStringLiteral("durationMs")] = ms;
                const int totalSec = ms / 1000;
                t[QStringLiteral("durationText")] = QStringLiteral("%1:%2")
                    .arg(totalSec / 60)
                    .arg(totalSec % 60, 2, 10, QLatin1Char('0'));
                t[QStringLiteral("uri")] = trackObj.value(QStringLiteral("uri")).toString();
                t[QStringLiteral("isPlayable")] = true;

                tracks.append(t);
            }

            // Если Spotify API вернул 0 треков (ограниченный редакционный/алгоритмический микс), переходим на Embed/Deezer
            if (tracks.isEmpty()) {
                fetchPlaylistEmbed(QStringLiteral("playlist"), playlistId, plName, plCover);
                return;
            }

            QVariantMap info;
            info[QStringLiteral("id")] = playlistId;
            info[QStringLiteral("type")] = QStringLiteral("playlist");
            info[QStringLiteral("name")] = plName;
            info[QStringLiteral("owner")] = !plOwner.isEmpty() ? plOwner : tr("Spotify");
            info[QStringLiteral("coverUrl")] = plCover;
            info[QStringLiteral("trackCount")] = tracks.size();
            info[QStringLiteral("tracks")] = tracks;
            info[QStringLiteral("sourceUrl")] = QStringLiteral("https://open.spotify.com/playlist/") + playlistId;

            m_urlPlaylistInfo = info;
            emit urlPlaylistInfoChanged();
            checkPlaylistMatches();
            emit playlistUrlLoaded(info);
            setStatus(tr("Загружен плейлист «%1» (%2 треков)").arg(plName).arg(tracks.size()));

            QStringList tIds;
            QList<QPair<QString, QString>> artTitles;
            for (const auto &trItem : tracks) {
                const QVariantMap m = trItem.toMap();
                tIds.append(m.value(QStringLiteral("id")).toString());
                artTitles.append(qMakePair(m.value(QStringLiteral("artist")).toString(), m.value(QStringLiteral("title")).toString()));
            }
            checkTracksLikedBatch(tIds, artTitles);
        });
        return;
    }

    const QString spotifyUrl = QStringLiteral("https://open.spotify.com/playlist/") + playlistId;
    fetchPlaylistFromUrl(spotifyUrl);
}

void SpotifyManager::openAlbumById(const QString &albumId, const QString &name, const QString &coverUrl)
{
    if (albumId.isEmpty()) return;

    if (m_isConnected && !m_accessToken.isEmpty() && QDateTime::currentDateTime() < m_tokenExpiry) {
        setLoadingUrl(true);
        setStatus(tr("Загрузка альбома «%1»...").arg(!name.isEmpty() ? name : albumId));

        const QString url = QStringLiteral("https://api.spotify.com/v1/albums/%1").arg(albumId);
        const QNetworkRequest request = makeSpotifyApiRequest(QUrl(url), m_accessToken);

        QNetworkReply *reply = m_nam.get(request);
        connect(reply, &QNetworkReply::finished, this, [this, reply, albumId, name, coverUrl]() {
            reply->deleteLater();
            setLoadingUrl(false);

            if (reply->error() != QNetworkReply::NoError) {
                int httpCode = 0;
                QString plainBody;
                const QString detailedMsg = extractSpotifyApiError(reply, httpCode, plainBody);
                if (httpCode == 403) {
                    setStatus(formatSpotify403Message(detailedMsg, plainBody));
                }
                fetchPlaylistEmbed(QStringLiteral("album"), albumId);
                return;
            }

            const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
            if (!doc.isObject()) {
                fetchPlaylistEmbed(QStringLiteral("album"), albumId);
                return;
            }

            const QJsonObject rootObj = doc.object();
            const QString albName = !rootObj.value(QStringLiteral("name")).toString().isEmpty()
                ? rootObj.value(QStringLiteral("name")).toString()
                : name;

            const QJsonArray albArtists = rootObj.value(QStringLiteral("artists")).toArray();
            QStringList albArtistNames;
            for (const auto &art : albArtists) {
                albArtistNames.append(art.toObject().value(QStringLiteral("name")).toString());
            }
            const QString albOwner = albArtistNames.join(QStringLiteral(", "));

            QString albCover = coverUrl;
            const QJsonArray albImages = rootObj.value(QStringLiteral("images")).toArray();
            if (!albImages.isEmpty()) {
                albCover = albImages.first().toObject().value(QStringLiteral("url")).toString();
            }

            const QJsonObject tracksObj = rootObj.value(QStringLiteral("tracks")).toObject();
            const QJsonArray items = tracksObj.value(QStringLiteral("items")).toArray();

            QVariantList tracks;
            for (const auto &itemVal : items) {
                const QJsonObject trackObj = itemVal.toObject();
                if (trackObj.isEmpty()) continue;

                QVariantMap t;
                t[QStringLiteral("id")] = trackObj.value(QStringLiteral("id")).toString();
                t[QStringLiteral("title")] = trackObj.value(QStringLiteral("name")).toString();

                const QJsonArray artists = trackObj.value(QStringLiteral("artists")).toArray();
                QStringList artistNames;
                for (const auto &art : artists) {
                    artistNames.append(art.toObject().value(QStringLiteral("name")).toString());
                }
                t[QStringLiteral("artist")] = artistNames.join(QStringLiteral(", "));
            t[QStringLiteral("artists")] = QVariant::fromValue(artistNames);
                t[QStringLiteral("album")] = albName;
                t[QStringLiteral("albumId")] = albumId;
                t[QStringLiteral("coverUrl")] = albCover;

                const int ms = trackObj.value(QStringLiteral("duration_ms")).toInt();
                t[QStringLiteral("durationMs")] = ms;
                const int totalSec = ms / 1000;
                t[QStringLiteral("durationText")] = QStringLiteral("%1:%2")
                    .arg(totalSec / 60)
                    .arg(totalSec % 60, 2, 10, QLatin1Char('0'));
                t[QStringLiteral("uri")] = trackObj.value(QStringLiteral("uri")).toString();
                t[QStringLiteral("isPlayable")] = true;

                tracks.append(t);
            }

            QVariantMap info;
            info[QStringLiteral("id")] = albumId;
            info[QStringLiteral("type")] = QStringLiteral("album");
            info[QStringLiteral("name")] = albName;
            info[QStringLiteral("owner")] = !albOwner.isEmpty() ? albOwner : tr("Spotify");
            info[QStringLiteral("coverUrl")] = albCover;
            info[QStringLiteral("trackCount")] = tracks.size();
            info[QStringLiteral("tracks")] = tracks;
            info[QStringLiteral("sourceUrl")] = QStringLiteral("https://open.spotify.com/album/") + albumId;

            m_urlPlaylistInfo = info;
            emit urlPlaylistInfoChanged();
            checkPlaylistMatches();
            emit playlistUrlLoaded(info);
            setStatus(tr("Загружен альбом «%1» (%2 треков)").arg(albName).arg(tracks.size()));

            QStringList tIds;
            QList<QPair<QString, QString>> artTitles;
            for (const auto &trItem : tracks) {
                const QVariantMap m = trItem.toMap();
                tIds.append(m.value(QStringLiteral("id")).toString());
                artTitles.append(qMakePair(m.value(QStringLiteral("artist")).toString(), m.value(QStringLiteral("title")).toString()));
            }
            checkTracksLikedBatch(tIds, artTitles);
        });
        return;
    }

    const QString spotifyUrl = QStringLiteral("https://open.spotify.com/album/") + albumId;
    fetchPlaylistFromUrl(spotifyUrl);
}

void SpotifyManager::openAlbumBySearch(const QString &albumTitle, const QString &artistName, const QString &coverUrl, qint64 deezerAlbumId)
{
    const QString cleanTitle = albumTitle.trimmed();
    const QString cleanArtist = artistName.trimmed();
    if (cleanTitle.isEmpty()) return;

    clearUrlPreview();
    setLoadingUrl(true);
    setStatus(tr("Открытие альбома «%1»...").arg(cleanTitle));

    const QString query = !cleanArtist.isEmpty()
        ? QStringLiteral("%1 %2").arg(cleanArtist, cleanTitle)
        : cleanTitle;

    // Если Spotify авторизован и токен свежий — сначала пробуем найти альбом через Spotify Web API
    if (m_isConnected && !m_accessToken.isEmpty() && QDateTime::currentDateTime() < m_tokenExpiry) {
        const QString encoded = QString::fromUtf8(QUrl::toPercentEncoding(query));
        const QString url = QStringLiteral("https://api.spotify.com/v1/search?q=%1&type=album&limit=5").arg(encoded);
        const QNetworkRequest request = makeSpotifyApiRequest(QUrl(url), m_accessToken);

        QNetworkReply *reply = m_nam.get(request);
        connect(reply, &QNetworkReply::finished, this, [this, reply, cleanTitle, cleanArtist, coverUrl, deezerAlbumId]() {
            reply->deleteLater();

            if (reply->error() == QNetworkReply::NoError) {
                const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
                const QJsonArray items = doc.object().value(QStringLiteral("albums")).toObject().value(QStringLiteral("items")).toArray();
                if (!items.isEmpty()) {
                    QJsonObject bestObj = items.first().toObject();
                    const QString targetNorm = normalizeForMatch(cleanTitle);
                    for (const auto &v : items) {
                        const QJsonObject obj = v.toObject();
                        if (normalizeForMatch(obj.value(QStringLiteral("name")).toString()) == targetNorm) {
                            bestObj = obj;
                            break;
                        }
                    }

                    const QString albId = bestObj.value(QStringLiteral("id")).toString();
                    if (!albId.isEmpty()) {
                        const QString albName = bestObj.value(QStringLiteral("name")).toString();
                        QString albCover = coverUrl;
                        const QJsonArray imgs = bestObj.value(QStringLiteral("images")).toArray();
                        if (!imgs.isEmpty()) {
                            albCover = imgs.first().toObject().value(QStringLiteral("url")).toString();
                        }
                        openAlbumById(albId, albName.isEmpty() ? cleanTitle : albName, albCover);
                        return;
                    }
                }
            } else {
                int httpCode = 0;
                QString plainBody;
                const QString detailedMsg = extractSpotifyApiError(reply, httpCode, plainBody);
                if (httpCode == 403) {
                    setStatus(formatSpotify403Message(detailedMsg, plainBody));
                }
            }

            // Резервная загрузка треклиста из Deezer, если Spotify API недоступен (403/оффлайн) или не нашёл альбом
            if (deezerAlbumId > 0) {
                fetchDeezerAlbumFallback(deezerAlbumId, cleanTitle, cleanArtist, coverUrl);
            } else {
                setLoadingUrl(false);
                emit playlistUrlError(tr("Не удалось загрузить альбом «%1»").arg(cleanTitle));
            }
        });
        return;
    }

    if (deezerAlbumId > 0) {
        fetchDeezerAlbumFallback(deezerAlbumId, cleanTitle, cleanArtist, coverUrl);
        return;
    }

    setLoadingUrl(false);
    searchSpotify(query);
}

void SpotifyManager::fetchDeezerAlbumFallback(qint64 deezerAlbumId, const QString &albumTitle, const QString &artistName, const QString &coverUrl)
{
    if (deezerAlbumId <= 0) {
        setLoadingUrl(false);
        return;
    }

    setLoadingUrl(true);
    setStatus(tr("Загрузка альбома «%1»...").arg(albumTitle));

    const QString url = QStringLiteral("https://api.deezer.com/album/%1").arg(deezerAlbumId);
    QNetworkRequest request((QUrl(url)));
    request.setRawHeader("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36");
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);

    QNetworkReply *reply = m_nam.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, deezerAlbumId, albumTitle, artistName, coverUrl]() {
        reply->deleteLater();
        setLoadingUrl(false);

        if (reply->error() != QNetworkReply::NoError) {
            emit playlistUrlError(tr("Не удалось загрузить альбом: %1").arg(reply->errorString()));
            return;
        }

        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        if (!doc.isObject()) {
            emit playlistUrlError(tr("Некорректный ответ каталога альбомов"));
            return;
        }

        const QJsonObject rootObj = doc.object();
        const QString albName = !rootObj.value(QStringLiteral("title")).toString().isEmpty()
            ? rootObj.value(QStringLiteral("title")).toString()
            : albumTitle;
        const QString albArtist = !rootObj.value(QStringLiteral("artist")).toObject().value(QStringLiteral("name")).toString().isEmpty()
            ? rootObj.value(QStringLiteral("artist")).toObject().value(QStringLiteral("name")).toString()
            : artistName;

        QString albCover = rootObj.value(QStringLiteral("cover_xl")).toString();
        if (albCover.isEmpty()) albCover = rootObj.value(QStringLiteral("cover_big")).toString();
        if (albCover.isEmpty()) albCover = rootObj.value(QStringLiteral("cover_medium")).toString();
        if (albCover.isEmpty()) albCover = coverUrl;

        const QJsonArray items = rootObj.value(QStringLiteral("tracks")).toObject().value(QStringLiteral("data")).toArray();
        QVariantList tracks;
        for (const auto &itemVal : items) {
            const QJsonObject trackObj = itemVal.toObject();
            const QString tTitle = trackObj.value(QStringLiteral("title")).toString().trimmed();
            if (tTitle.isEmpty()) continue;

            QString tArtist = trackObj.value(QStringLiteral("artist")).toObject().value(QStringLiteral("name")).toString().trimmed();
            if (tArtist.isEmpty()) tArtist = albArtist;

            QVariantMap t;
            t[QStringLiteral("id")] = QString::number(trackObj.value(QStringLiteral("id")).toInteger());
            t[QStringLiteral("title")] = tTitle;
            t[QStringLiteral("artist")] = tArtist;
            t[QStringLiteral("artists")] = QVariant::fromValue(QStringList{tArtist});
            t[QStringLiteral("album")] = albName;
            t[QStringLiteral("albumId")] = QString::number(deezerAlbumId);
            t[QStringLiteral("coverUrl")] = albCover;

            const int ms = trackObj.value(QStringLiteral("duration")).toInt() * 1000;
            t[QStringLiteral("durationMs")] = ms;
            const int totalSec = ms / 1000;
            t[QStringLiteral("durationText")] = QStringLiteral("%1:%2")
                .arg(totalSec / 60)
                .arg(totalSec % 60, 2, 10, QLatin1Char('0'));
            t[QStringLiteral("uri")] = trackObj.value(QStringLiteral("link")).toString();
            t[QStringLiteral("isPlayable")] = true;

            tracks.append(t);
        }

        if (tracks.isEmpty()) {
            emit playlistUrlError(tr("В альбоме «%1» не найдено треков").arg(albName));
            return;
        }

        QVariantMap info;
        info[QStringLiteral("id")] = QStringLiteral("deezer_album_%1").arg(deezerAlbumId);
        info[QStringLiteral("type")] = QStringLiteral("album");
        info[QStringLiteral("name")] = albName;
        info[QStringLiteral("owner")] = !albArtist.isEmpty() ? albArtist : tr("Каталог альбомов");
        info[QStringLiteral("coverUrl")] = albCover;
        info[QStringLiteral("trackCount")] = tracks.size();
        info[QStringLiteral("tracks")] = tracks;
        info[QStringLiteral("sourceUrl")] = rootObj.value(QStringLiteral("link")).toString();

        m_urlPlaylistInfo = info;
        emit urlPlaylistInfoChanged();
        checkPlaylistMatches();
        emit playlistUrlLoaded(info);
        setStatus(tr("Открыт альбом «%1» (%2 треков)").arg(albName).arg(tracks.size()));
    });
}

bool SpotifyManager::deleteLocalTrack(const QString &artist, const QString &title)
{
    const int trackId = findLocalTrackId(artist, title);
    const QString filePath = findLocalTrackPath(artist, title);

    bool success = false;
    if (trackId > 0) {
        success = DatabaseManager::instance().deleteTrack(trackId, true);
    } else if (!filePath.isEmpty() && QFile::exists(filePath)) {
        success = QFile::moveToTrash(filePath);
    }

    const QString key = makeTrackKey(artist, title);
    m_matchedLocalTrackIds.remove(key);
    m_matchedLocalTrackPaths.remove(key);

    m_matchRevision++;
    emit matchRevisionChanged();

    // Перепроверяем совпадения для открытого плейлиста
    checkPlaylistMatches();
    return success;
}

void SpotifyManager::searchSpotify(const QString &query)
{
    const QString trimmed = query.trimmed();
    m_searchQuery = trimmed;

    if (trimmed.isEmpty()) {
        m_searchTracks.clear();
        m_searchAlbums.clear();
        m_searchPlaylists.clear();
        m_isSearching = false;
        emit searchChanged();
        return;
    }

    // Если передан URL или URI плейлиста / альбома — загружаем его напрямую
    QString dummyType, dummyId;
    if (parseSpotifyUrl(trimmed, dummyType, dummyId)) {
        fetchPlaylistFromUrl(trimmed);
        return;
    }

    if (!m_isConnected || m_accessToken.isEmpty()) {
        setStatus(tr("Для поиска в Spotify войдите в аккаунт во вкладке «Мой аккаунт»"));
        m_isSearching = false;
        emit searchChanged();
        return;
    }

    if (QDateTime::currentDateTime() >= m_tokenExpiry) {
        m_pendingSearchQuery = trimmed;
        m_isSearching = true;
        emit searchChanged();
        setStatus(tr("Обновление сессии Spotify..."));
        refreshAccessToken();
        return;
    }

    setLoadingUrl(false);
    m_isSearching = true;
    emit searchChanged();
    setStatus(tr("Поиск в Spotify: «%1»...").arg(trimmed));

    const QString encoded = QString::fromUtf8(QUrl::toPercentEncoding(trimmed));
    const QString url = QStringLiteral("https://api.spotify.com/v1/search?q=%1&type=track,album,playlist&limit=10").arg(encoded);

    const QNetworkRequest request = makeSpotifyApiRequest(QUrl(url), m_accessToken);

    QNetworkReply *reply = m_nam.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, trimmed]() {
        onSearchReplyFinished(reply, trimmed);
    });
}

void SpotifyManager::onSearchReplyFinished(QNetworkReply *reply, const QString &query)
{
    reply->deleteLater();
    m_isSearching = false;

    int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (statusCode == 401 && !m_refreshToken.isEmpty()) {
        qDebug() << "[Spotify] 401 Unauthorized during search, refreshing token and retrying for:" << query;
        m_pendingSearchQuery = query;
        m_isSearching = true;
        emit searchChanged();
        refreshAccessToken();
        return;
    }

    if (reply->error() != QNetworkReply::NoError) {
        QString plainBody;
        const QString detailedMsg = extractSpotifyApiError(reply, statusCode, plainBody);
        if (statusCode == 403) {
            setStatus(formatSpotify403Message(detailedMsg, plainBody));
        } else if (!detailedMsg.isEmpty()) {
            setStatus(tr("Ошибка поиска Spotify (%1): %2").arg(statusCode).arg(detailedMsg));
        } else {
            setStatus(tr("Ошибка поиска Spotify: %1").arg(reply->errorString()));
        }
        emit searchChanged();
        return;
    }

    const QByteArray data = reply->readAll();
    const QJsonDocument doc = QJsonDocument::fromJson(data);
    if (!doc.isObject()) {
        emit searchChanged();
        return;
    }

    const QJsonObject rootObj = doc.object();

    // 1. Треки
    QVariantList tracks;
    const QJsonObject tracksObj = rootObj.value(QStringLiteral("tracks")).toObject();
    const QJsonArray trackItems = tracksObj.value(QStringLiteral("items")).toArray();
    for (const auto &itemVal : trackItems) {
        if (itemVal.isNull() || !itemVal.isObject()) continue;
        const QJsonObject tObj = itemVal.toObject();
        const QString trackId = tObj.value(QStringLiteral("id")).toString();
        if (trackId.isEmpty()) continue;

        QVariantMap t;
        t[QStringLiteral("id")] = trackId;
        t[QStringLiteral("title")] = tObj.value(QStringLiteral("name")).toString();

        const QJsonArray artists = tObj.value(QStringLiteral("artists")).toArray();
        QStringList artNames;
        for (const auto &art : artists) {
            artNames.append(art.toObject().value(QStringLiteral("name")).toString());
        }
        t[QStringLiteral("artist")] = artNames.join(QStringLiteral(", "));
        t[QStringLiteral("artists")] = QVariant::fromValue(artNames);

        const QJsonObject albumObj = tObj.value(QStringLiteral("album")).toObject();
        t[QStringLiteral("album")] = albumObj.value(QStringLiteral("name")).toString();
        t[QStringLiteral("albumId")] = albumObj.value(QStringLiteral("id")).toString();

        const QJsonArray images = albumObj.value(QStringLiteral("images")).toArray();
        if (!images.isEmpty()) {
            t[QStringLiteral("coverUrl")] = images.first().toObject().value(QStringLiteral("url")).toString();
        } else {
            t[QStringLiteral("coverUrl")] = QString();
        }

        const int ms = tObj.value(QStringLiteral("duration_ms")).toInt();
        t[QStringLiteral("durationMs")] = ms;
        const int totalSec = ms / 1000;
        t[QStringLiteral("durationText")] = QStringLiteral("%1:%2")
            .arg(totalSec / 60)
            .arg(totalSec % 60, 2, 10, QLatin1Char('0'));
        t[QStringLiteral("uri")] = tObj.value(QStringLiteral("uri")).toString();

        tracks.append(t);
    }

    // 2. Альбомы
    QVariantList albums;
    const QJsonObject albumsObj = rootObj.value(QStringLiteral("albums")).toObject();
    const QJsonArray albumItems = albumsObj.value(QStringLiteral("items")).toArray();
    for (const auto &itemVal : albumItems) {
        if (itemVal.isNull() || !itemVal.isObject()) continue;
        const QJsonObject aObj = itemVal.toObject();
        const QString albumId = aObj.value(QStringLiteral("id")).toString();
        if (albumId.isEmpty()) continue;

        QVariantMap a;
        a[QStringLiteral("id")] = albumId;
        a[QStringLiteral("name")] = aObj.value(QStringLiteral("name")).toString();

        const QJsonArray artists = aObj.value(QStringLiteral("artists")).toArray();
        QStringList artNames;
        for (const auto &art : artists) {
            artNames.append(art.toObject().value(QStringLiteral("name")).toString());
        }
        a[QStringLiteral("artist")] = artNames.join(QStringLiteral(", "));
        a[QStringLiteral("totalTracks")] = aObj.value(QStringLiteral("total_tracks")).toInt();
        a[QStringLiteral("releaseDate")] = aObj.value(QStringLiteral("release_date")).toString();

        const QJsonArray images = aObj.value(QStringLiteral("images")).toArray();
        if (!images.isEmpty()) {
            a[QStringLiteral("coverUrl")] = images.first().toObject().value(QStringLiteral("url")).toString();
        } else {
            a[QStringLiteral("coverUrl")] = QString();
        }
        a[QStringLiteral("uri")] = aObj.value(QStringLiteral("uri")).toString();

        albums.append(a);
    }

    // 3. Плейлисты
    QVariantList playlists;
    const QJsonObject plObj = rootObj.value(QStringLiteral("playlists")).toObject();
    const QJsonArray plItems = plObj.value(QStringLiteral("items")).toArray();
    for (const auto &itemVal : plItems) {
        if (itemVal.isNull() || !itemVal.isObject()) continue;
        const QJsonObject pObj = itemVal.toObject();
        const QString plId = pObj.value(QStringLiteral("id")).toString();
        if (plId.isEmpty()) continue;

        QVariantMap p;
        p[QStringLiteral("id")] = plId;
        p[QStringLiteral("name")] = pObj.value(QStringLiteral("name")).toString();
        p[QStringLiteral("description")] = pObj.value(QStringLiteral("description")).toString();

        const QJsonObject ownerObj = pObj.value(QStringLiteral("owner")).toObject();
        p[QStringLiteral("owner")] = ownerObj.value(QStringLiteral("display_name")).toString();

        QJsonObject trObj = pObj.value(QStringLiteral("items")).toObject();
        if (trObj.isEmpty()) {
            trObj = pObj.value(QStringLiteral("tracks")).toObject();
        }
        p[QStringLiteral("totalTracks")] = trObj.value(QStringLiteral("total")).toInt();

        const QJsonArray images = pObj.value(QStringLiteral("images")).toArray();
        if (!images.isEmpty()) {
            p[QStringLiteral("coverUrl")] = images.first().toObject().value(QStringLiteral("url")).toString();
        } else {
            p[QStringLiteral("coverUrl")] = QString();
        }
        p[QStringLiteral("uri")] = pObj.value(QStringLiteral("uri")).toString();

        playlists.append(p);
    }

    m_searchTracks = tracks;
    m_searchAlbums = albums;
    m_searchPlaylists = playlists;
    emit searchChanged();
    setStatus(tr("Найдено в Spotify: %1 треков, %2 альбомов, %3 плейлистов").arg(tracks.size()).arg(albums.size()).arg(playlists.size()));
}

void SpotifyManager::fetchRecommendations()
{
    if (!m_isConnected || m_accessToken.isEmpty()) {
        m_isLoadingRecommendations = false;
        emit recommendationsChanged();
        return;
    }

    if (QDateTime::currentDateTime() >= m_tokenExpiry) {
        m_pendingRecommendations = true;
        m_isLoadingRecommendations = true;
        emit recommendationsChanged();
        refreshAccessToken();
        return;
    }

    m_isLoadingRecommendations = true;
    emit recommendationsChanged();

    // 1. Запрос свежих релизов и популярных альбомов (лимит 10 для строгой совместимости с API)
    {
        const QString url = QStringLiteral("https://api.spotify.com/v1/search?q=tag:new&type=album&limit=10");
        const QNetworkRequest request = makeSpotifyApiRequest(QUrl(url), m_accessToken);

        QNetworkReply *reply = m_nam.get(request);
        connect(reply, &QNetworkReply::finished, this, [this, reply]() {
            onRecommendationsAlbumsReplyFinished(reply);
        });
    }

    // 2. Запрос популярных подборок и миксов (лимит 10 для строгой совместимости с API)
    {
        const QString url = QStringLiteral("https://api.spotify.com/v1/search?q=top+hits+mix&type=playlist&limit=10");
        const QNetworkRequest request = makeSpotifyApiRequest(QUrl(url), m_accessToken);

        QNetworkReply *reply = m_nam.get(request);
        connect(reply, &QNetworkReply::finished, this, [this, reply]() {
            onRecommendationsPlaylistsReplyFinished(reply);
        });
    }
}

void SpotifyManager::onRecommendationsAlbumsReplyFinished(QNetworkReply *reply)
{
    reply->deleteLater();

    int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (statusCode == 401 && !m_refreshToken.isEmpty()) {
        m_pendingRecommendations = true;
        refreshAccessToken();
        return;
    }

    if (reply->error() != QNetworkReply::NoError) {
        QString plainBody;
        const QString detailedMsg = extractSpotifyApiError(reply, statusCode, plainBody);
        if (statusCode == 403) {
            setStatus(formatSpotify403Message(detailedMsg, plainBody));
        }
        m_isLoadingRecommendations = false;
        emit recommendationsChanged();
        return;
    }

    if (reply->error() == QNetworkReply::NoError) {
        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        if (doc.isObject()) {
            QVariantList albums;
            const QJsonObject albumsObj = doc.object().value(QStringLiteral("albums")).toObject();
            const QJsonArray albumItems = albumsObj.value(QStringLiteral("items")).toArray();
            for (const auto &itemVal : albumItems) {
                if (itemVal.isNull() || !itemVal.isObject()) continue;
                const QJsonObject aObj = itemVal.toObject();
                const QString aId = aObj.value(QStringLiteral("id")).toString();
                if (aId.isEmpty()) continue;

                QVariantMap a;
                a[QStringLiteral("id")] = aId;
                a[QStringLiteral("name")] = aObj.value(QStringLiteral("name")).toString();

                const QJsonArray artists = aObj.value(QStringLiteral("artists")).toArray();
                QStringList artNames;
                for (const auto &art : artists) {
                    artNames.append(art.toObject().value(QStringLiteral("name")).toString());
                }
                a[QStringLiteral("artist")] = artNames.join(QStringLiteral(", "));
                a[QStringLiteral("totalTracks")] = aObj.value(QStringLiteral("total_tracks")).toInt();
                a[QStringLiteral("releaseDate")] = aObj.value(QStringLiteral("release_date")).toString();

                const QJsonArray images = aObj.value(QStringLiteral("images")).toArray();
                if (!images.isEmpty()) {
                    a[QStringLiteral("coverUrl")] = images.first().toObject().value(QStringLiteral("url")).toString();
                } else {
                    a[QStringLiteral("coverUrl")] = QString();
                }
                a[QStringLiteral("uri")] = aObj.value(QStringLiteral("uri")).toString();

                albums.append(a);
            }
            m_recommendedAlbums = albums;
        }
    }

    m_isLoadingRecommendations = false;
    emit recommendationsChanged();
}

void SpotifyManager::onRecommendationsPlaylistsReplyFinished(QNetworkReply *reply)
{
    reply->deleteLater();

    int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (statusCode == 401 && !m_refreshToken.isEmpty()) {
        m_pendingRecommendations = true;
        refreshAccessToken();
        return;
    }

    if (reply->error() != QNetworkReply::NoError) {
        QString plainBody;
        const QString detailedMsg = extractSpotifyApiError(reply, statusCode, plainBody);
        if (statusCode == 403) {
            setStatus(formatSpotify403Message(detailedMsg, plainBody));
        }
        m_isLoadingRecommendations = false;
        emit recommendationsChanged();
        return;
    }

    if (reply->error() == QNetworkReply::NoError) {
        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        if (doc.isObject()) {
            QVariantList playlists;
            const QJsonObject plObj = doc.object().value(QStringLiteral("playlists")).toObject();
            const QJsonArray plItems = plObj.value(QStringLiteral("items")).toArray();
            for (const auto &itemVal : plItems) {
                if (itemVal.isNull() || !itemVal.isObject()) continue;
                const QJsonObject pObj = itemVal.toObject();
                const QString pId = pObj.value(QStringLiteral("id")).toString();
                if (pId.isEmpty()) continue;

                QVariantMap p;
                p[QStringLiteral("id")] = pId;
                p[QStringLiteral("name")] = pObj.value(QStringLiteral("name")).toString();
                p[QStringLiteral("description")] = pObj.value(QStringLiteral("description")).toString();

                const QJsonObject ownerObj = pObj.value(QStringLiteral("owner")).toObject();
                p[QStringLiteral("owner")] = ownerObj.value(QStringLiteral("display_name")).toString();

                QJsonObject trObj = pObj.value(QStringLiteral("items")).toObject();
                if (trObj.isEmpty()) {
                    trObj = pObj.value(QStringLiteral("tracks")).toObject();
                }
                p[QStringLiteral("totalTracks")] = trObj.value(QStringLiteral("total")).toInt();

                const QJsonArray images = pObj.value(QStringLiteral("images")).toArray();
                if (!images.isEmpty()) {
                    p[QStringLiteral("coverUrl")] = images.first().toObject().value(QStringLiteral("url")).toString();
                } else {
                    p[QStringLiteral("coverUrl")] = QString();
                }
                p[QStringLiteral("uri")] = pObj.value(QStringLiteral("uri")).toString();

                playlists.append(p);
            }
            m_recommendedPlaylists = playlists;
        }
    }

    m_isLoadingRecommendations = false;
    emit recommendationsChanged();
}

void SpotifyManager::loadProxySettings()
{
    QSettings s;
    m_proxyEnabled = s.value(QStringLiteral("spotify/proxy_enabled"), false).toBool();
    const QString t = s.value(QStringLiteral("spotify/proxy_type"), QStringLiteral("socks5")).toString().trimmed().toLower();
    m_proxyType = (t == QLatin1String("http")) ? QStringLiteral("http") : QStringLiteral("socks5");
    m_proxyHost = s.value(QStringLiteral("spotify/proxy_host"), QString()).toString().trimmed();
    m_proxyPort = qBound(1, s.value(QStringLiteral("spotify/proxy_port"), 10808).toInt(), 65535);
    m_proxyUsername = s.value(QStringLiteral("spotify/proxy_username"), QString()).toString();
    m_proxyPassword = s.value(QStringLiteral("spotify/proxy_password"), QString()).toString();
    m_proxyGlobal = s.value(QStringLiteral("spotify/proxy_global"), false).toBool();
    applyProxySettings();
}

void SpotifyManager::applyProxySettings()
{
    if (m_proxyEnabled && !m_proxyHost.isEmpty() && m_proxyPort > 0) {
        QNetworkProxy proxy(m_proxyType == QLatin1String("http")
                                ? QNetworkProxy::HttpProxy
                                : QNetworkProxy::Socks5Proxy,
                            m_proxyHost,
                            static_cast<quint16>(m_proxyPort),
                            m_proxyUsername,
                            m_proxyPassword);
        // HostNameLookupCapability заставляет SOCKS5/HTTP резолвить DNS через прокси, чтобы провайдер не видел SNI/DNS
        proxy.setCapabilities(proxy.capabilities() | QNetworkProxy::HostNameLookupCapability);
        m_nam.setProxy(proxy);

        if (m_proxyGlobal) {
            QNetworkProxy::setApplicationProxy(proxy);
        } else {
            QNetworkProxy::setApplicationProxy(QNetworkProxy(QNetworkProxy::DefaultProxy));
            QNetworkProxyFactory::setUseSystemConfiguration(true);
        }
    } else {
        m_nam.setProxy(QNetworkProxy(QNetworkProxy::DefaultProxy));
        QNetworkProxy::setApplicationProxy(QNetworkProxy(QNetworkProxy::DefaultProxy));
        QNetworkProxyFactory::setUseSystemConfiguration(true);
    }
}

void SpotifyManager::applyProxyEnv(QProcess *proc) const
{
    if (!proc) return;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    if (m_proxyEnabled && m_proxyGlobal && !m_proxyHost.isEmpty() && m_proxyPort > 0) {
        const QString scheme = (m_proxyType == QLatin1String("http"))
            ? QStringLiteral("http")
            : QStringLiteral("socks5h");
        QString auth;
        if (!m_proxyUsername.isEmpty()) {
            auth = QString::fromUtf8(QUrl::toPercentEncoding(m_proxyUsername));
            if (!m_proxyPassword.isEmpty()) {
                auth += QLatin1Char(':') + QString::fromUtf8(QUrl::toPercentEncoding(m_proxyPassword));
            }
            auth += QLatin1Char('@');
        }
        const QString proxyUrl = QStringLiteral("%1://%2%3:%4")
            .arg(scheme, auth, m_proxyHost)
            .arg(m_proxyPort);
        env.insert(QStringLiteral("HTTP_PROXY"), proxyUrl);
        env.insert(QStringLiteral("HTTPS_PROXY"), proxyUrl);
        env.insert(QStringLiteral("ALL_PROXY"), proxyUrl);
        env.insert(QStringLiteral("http_proxy"), proxyUrl);
        env.insert(QStringLiteral("https_proxy"), proxyUrl);
    }
    proc->setProcessEnvironment(env);
}

void SpotifyManager::configureProxy(bool enabled, const QString &type, const QString &host, int port,
                                    const QString &username, const QString &password, bool globalScope)
{
    QString cleanType = type.trimmed().toLower();
    QString cleanHost = host.trimmed();
    int cleanPort = port;

    // Если пользователь вставил URL вида socks5://1.2.3.4:10808 целиком в поле хоста — разбираем его автоматически
    if (cleanHost.startsWith(QLatin1String("socks5h://"), Qt::CaseInsensitive)) {
        cleanType = QStringLiteral("socks5");
        cleanHost = cleanHost.mid(10);
    } else if (cleanHost.startsWith(QLatin1String("socks5://"), Qt::CaseInsensitive)) {
        cleanType = QStringLiteral("socks5");
        cleanHost = cleanHost.mid(9);
    } else if (cleanHost.startsWith(QLatin1String("https://"), Qt::CaseInsensitive)) {
        cleanType = QStringLiteral("http");
        cleanHost = cleanHost.mid(8);
    } else if (cleanHost.startsWith(QLatin1String("http://"), Qt::CaseInsensitive)) {
        cleanType = QStringLiteral("http");
        cleanHost = cleanHost.mid(7);
    }

    const int slashIdx = cleanHost.indexOf(QLatin1Char('/'));
    if (slashIdx >= 0) {
        cleanHost = cleanHost.left(slashIdx);
    }

    const int colonIdx = cleanHost.lastIndexOf(QLatin1Char(':'));
    if (colonIdx > 0 && !cleanHost.contains(QLatin1Char(']'))) {
        bool ok = false;
        const int parsedPort = cleanHost.mid(colonIdx + 1).toInt(&ok);
        if (ok && parsedPort >= 1 && parsedPort <= 65535) {
            cleanHost = cleanHost.left(colonIdx).trimmed();
            cleanPort = parsedPort;
        }
    }

    m_proxyEnabled = enabled;
    m_proxyType = (cleanType == QLatin1String("http")) ? QStringLiteral("http") : QStringLiteral("socks5");
    m_proxyHost = cleanHost;
    m_proxyPort = qBound(1, cleanPort, 65535);
    m_proxyUsername = username.trimmed();
    m_proxyPassword = password;
    m_proxyGlobal = globalScope;

    QSettings s;
    s.setValue(QStringLiteral("spotify/proxy_enabled"), m_proxyEnabled);
    s.setValue(QStringLiteral("spotify/proxy_type"), m_proxyType);
    s.setValue(QStringLiteral("spotify/proxy_host"), m_proxyHost);
    s.setValue(QStringLiteral("spotify/proxy_port"), m_proxyPort);
    s.setValue(QStringLiteral("spotify/proxy_username"), m_proxyUsername);
    s.setValue(QStringLiteral("spotify/proxy_password"), m_proxyPassword);
    s.setValue(QStringLiteral("spotify/proxy_global"), m_proxyGlobal);

    applyProxySettings();
    m_proxyTestStatus.clear();
    m_proxyTestOk = false;
    emit proxyChanged();
    emit proxyTestChanged();

    // Повторно пробуем загрузить профиль/рекомендации при переключении прокси
    if (m_proxyEnabled && !m_proxyHost.isEmpty()) {
        if (!m_accessToken.isEmpty()) {
            fetchUserProfile();
        }
        fetchRecommendations();
    }
}

void SpotifyManager::resetProxy()
{
    m_proxyEnabled = false;
    m_proxyType = QStringLiteral("socks5");
    m_proxyHost.clear();
    m_proxyPort = 10808;
    m_proxyUsername.clear();
    m_proxyPassword.clear();
    m_proxyGlobal = false;

    QSettings s;
    s.setValue(QStringLiteral("spotify/proxy_enabled"), false);
    s.setValue(QStringLiteral("spotify/proxy_type"), m_proxyType);
    s.setValue(QStringLiteral("spotify/proxy_host"), QString());
    s.setValue(QStringLiteral("spotify/proxy_port"), 10808);
    s.setValue(QStringLiteral("spotify/proxy_username"), QString());
    s.setValue(QStringLiteral("spotify/proxy_password"), QString());
    s.setValue(QStringLiteral("spotify/proxy_global"), false);

    applyProxySettings();
    m_proxyTestStatus = tr("Прокси отключён (используется прямое/системное соединение)");
    m_proxyTestOk = false;
    emit proxyChanged();
    emit proxyTestChanged();
}

void SpotifyManager::testProxyConnection()
{
    applyProxySettings();

    if (m_proxyEnabled && m_proxyHost.trimmed().isEmpty()) {
        m_isTestingProxy = false;
        m_proxyTestOk = false;
        m_proxyTestStatus = tr("Укажите адрес (Host / IP) прокси-сервера");
        emit proxyTestChanged();
        return;
    }

    m_isTestingProxy = true;
    m_proxyTestOk = false;
    m_proxyTestStatus = m_proxyEnabled
        ? tr("Проверка подключения к api.spotify.com через %1 (%2:%3)...")
              .arg(m_proxyType.toUpper(), m_proxyHost)
              .arg(m_proxyPort)
        : tr("Проверка прямого/системного подключения к api.spotify.com...");
    emit proxyTestChanged();

    QNetworkRequest req(QUrl(QStringLiteral("https://api.spotify.com/v1/me")));
    req.setTransferTimeout(10000);
    if (!m_accessToken.isEmpty()) {
        req.setRawHeader("Authorization", "Bearer " + m_accessToken.toUtf8());
    }

    QNetworkReply *reply = m_nam.get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        const int httpStatus = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray raw = reply->readAll();
        const QNetworkReply::NetworkError err = reply->error();
        const QString errStr = reply->errorString();
        reply->deleteLater();

        m_isTestingProxy = false;

        if (httpStatus == 200) {
            m_proxyTestOk = true;
            m_proxyTestStatus = tr("Прокси работает! Spotify API доступен (аккаунт подключён).");
        } else if (httpStatus == 401) {
            m_proxyTestOk = true;
            m_proxyTestStatus = tr("Прокси работает! Геоблок Spotify обойдён — можно входить в аккаунт.");
        } else if (httpStatus == 403) {
            m_proxyTestOk = false;
            const QString body = QString::fromUtf8(raw);
            if (body.contains(QLatin1String("unavailable in this country"), Qt::CaseInsensitive)) {
                m_proxyTestStatus = tr("Соединение есть, но Spotify отклоняет IP этого прокси (403: страна не поддерживается). Нужен прокси другой страны.");
            } else {
                m_proxyTestStatus = tr("Соединение есть, но Spotify вернул 403 Forbidden (проверьте Client ID / доступ аккаунта).");
            }
        } else if (err != QNetworkReply::NoError) {
            m_proxyTestOk = false;
            m_proxyTestStatus = tr("Не удалось подключиться через прокси: %1").arg(errStr);
        } else {
            m_proxyTestOk = (httpStatus >= 200 && httpStatus < 400);
            m_proxyTestStatus = tr("Ответ Spotify API: HTTP %1").arg(httpStatus);
        }
        emit proxyTestChanged();
    });
}
