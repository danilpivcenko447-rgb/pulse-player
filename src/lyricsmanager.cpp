#include "lyricsmanager.h"

#include <QFileInfo>
#include <QDir>
#include <QFile>
#include <QTextStream>
#include <QStringConverter>
#include <QRegularExpression>
#include <QSettings>
#include <QStandardPaths>
#include <QCryptographicHash>
#include <QDateTime>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QUrlQuery>
#include <QNetworkAccessManager>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QNetworkProxy>
#include <QRandomGenerator>
#include <QDebug>

// Заголовочные файлы TagLib для чтения встроенных тегов текстов
#include <tag.h>
#include <fileref.h>
#include <mpegfile.h>
#include <id3v2tag.h>
#include <unsynchronizedlyricsframe.h>
#include <synchronizedlyricsframe.h>
#include <flacfile.h>
#include <xiphcomment.h>
#include <vorbisfile.h>
#include <opusfile.h>
#include <aifffile.h>
#include <mp4file.h>
#include <mp4tag.h>
#include <mp4item.h>

LyricsManager::LyricsManager(QObject *parent)
    : QObject(parent)
    , m_networkManager(new QNetworkAccessManager(this))
    , m_debounceTimer(new QTimer(this))
    , m_retryTimer(new QTimer(this))
{
    m_debounceTimer->setSingleShot(true);
    m_retryTimer->setSingleShot(true);

    // Если глобальный прокси Spotify включён с недоступным портом, не ломаем поиск и перевод текстов
    connect(m_networkManager, &QNetworkAccessManager::finished, this, [this](QNetworkReply *reply) {
        if (!reply) return;
        const auto err = reply->error();
        if (err == QNetworkReply::ProxyConnectionRefusedError
            || err == QNetworkReply::ProxyNotFoundError
            || err == QNetworkReply::ProxyTimeoutError
            || err == QNetworkReply::ProxyAuthenticationRequiredError) {
            if (m_networkManager->proxy().type() != QNetworkProxy::NoProxy) {
                qWarning() << "[LyricsManager] Прокси недоступен, переключаю поиск/перевод на прямое соединение:" << reply->errorString();
                m_networkManager->setProxy(QNetworkProxy(QNetworkProxy::NoProxy));
            }
        }
    });

    // Загружаем настройку разрешения онлайн-поиска (по умолчанию включена)
    QSettings settings;
    m_fetchOnline = settings.value(QStringLiteral("lyrics/fetchOnline"), true).toBool();
    m_providerLrcRed = settings.value(QStringLiteral("lyrics/providerLrcRed"), true).toBool();
    m_providerLrclib = settings.value(QStringLiteral("lyrics/providerLrclib"), true).toBool();
    m_providerKugou = settings.value(QStringLiteral("lyrics/providerKugou"), true).toBool();
    m_preferSyncedLyrics = settings.value(QStringLiteral("lyrics/preferSyncedLyrics"), true).toBool();
    m_autoGenerateLyrics = settings.value(QStringLiteral("lyrics/autoGenerateLyrics"), true).toBool();
    const QStringList forcedNonInstList = settings.value(QStringLiteral("lyrics/forcedNonInstrumental")).toStringList();
    m_forcedNonInstrumentalKeys = QSet<QString>(forcedNonInstList.begin(), forcedNonInstList.end());
}

LyricsManager::~LyricsManager()
{
    if (m_debounceTimer) {
        m_debounceTimer->stop();
    }
    if (m_retryTimer) {
        m_retryTimer->stop();
    }
    if (m_notificationTimer) {
        m_notificationTimer->stop();
    }
    abortCurrentReply();
}

bool LyricsManager::isLoading() const
{
    return m_isLoading;
}

bool LyricsManager::hasLyrics() const
{
    return m_hasLyrics;
}

bool LyricsManager::isSynced() const
{
    return m_isSynced;
}

bool LyricsManager::isInstrumental() const
{
    return m_isInstrumental;
}

int LyricsManager::currentLineIndex() const
{
    return m_currentLineIndex;
}

QString LyricsManager::plainLyrics() const
{
    return m_plainLyrics;
}

QVariantList LyricsManager::lines() const
{
    return m_linesVariant;
}

QString LyricsManager::statusText() const
{
    return m_statusText;
}

QString LyricsManager::failureReason() const
{
    return m_failureReason;
}

QString LyricsManager::sourceName() const
{
    return m_sourceName;
}

QString LyricsManager::matchedTrackInfo() const
{
    return m_matchedTrackInfo;
}

qint64 LyricsManager::offsetMs() const
{
    return m_offsetMs;
}

bool LyricsManager::fetchOnline() const
{
    return m_fetchOnline;
}

void LyricsManager::setFetchOnline(bool enabled)
{
    if (m_fetchOnline != enabled) {
        m_fetchOnline = enabled;
        QSettings settings;
        settings.setValue(QStringLiteral("lyrics/fetchOnline"), enabled);
        emit fetchOnlineChanged();
    }
}

void LyricsManager::setProviderLrcRed(bool enabled)
{
    if (m_providerLrcRed != enabled) {
        m_providerLrcRed = enabled;
        QSettings settings;
        settings.setValue(QStringLiteral("lyrics/providerLrcRed"), enabled);
        emit providersConfigChanged();
    }
}

void LyricsManager::setProviderLrclib(bool enabled)
{
    if (m_providerLrclib != enabled) {
        m_providerLrclib = enabled;
        QSettings settings;
        settings.setValue(QStringLiteral("lyrics/providerLrclib"), enabled);
        emit providersConfigChanged();
    }
}

void LyricsManager::setProviderKugou(bool enabled)
{
    if (m_providerKugou != enabled) {
        m_providerKugou = enabled;
        QSettings settings;
        settings.setValue(QStringLiteral("lyrics/providerKugou"), enabled);
        emit providersConfigChanged();
    }
}

void LyricsManager::setPreferSyncedLyrics(bool enabled)
{
    if (m_preferSyncedLyrics != enabled) {
        m_preferSyncedLyrics = enabled;
        QSettings settings;
        settings.setValue(QStringLiteral("lyrics/preferSyncedLyrics"), enabled);
        emit preferSyncedLyricsChanged();
    }
}

void LyricsManager::setAutoGenerateLyrics(bool enabled)
{
    if (m_autoGenerateLyrics != enabled) {
        m_autoGenerateLyrics = enabled;
        QSettings settings;
        settings.setValue(QStringLiteral("lyrics/autoGenerateLyrics"), enabled);
        emit autoGenerateLyricsChanged();
    }
}

void LyricsManager::setNetworkAccessManager(QNetworkAccessManager *manager)
{
    if (m_networkManager && m_networkManager->parent() == this) {
        m_networkManager->deleteLater();
    }
    m_networkManager = manager ? manager : new QNetworkAccessManager(this);
}

bool LyricsManager::canSaveBeside() const
{
    return m_hasLyrics && !m_currentFilePath.isEmpty() && QFile::exists(m_currentFilePath);
}

QString LyricsManager::saveNotification() const
{
    return m_saveNotification;
}

bool LyricsManager::saveNotificationIsError() const
{
    return m_saveNotificationIsError;
}

QUrl LyricsManager::suggestedFolderUrl() const
{
    if (!m_currentFilePath.isEmpty()) {
        const QFileInfo fi(m_currentFilePath);
        return QUrl::fromLocalFile(fi.absolutePath());
    }
    return QUrl::fromLocalFile(QStandardPaths::writableLocation(QStandardPaths::MusicLocation));
}

QString LyricsManager::suggestedFileName() const
{
    if (!m_currentFilePath.isEmpty()) {
        const QFileInfo fi(m_currentFilePath);
        return fi.completeBaseName() + QStringLiteral(".lrc");
    }
    if (!m_currentArtist.isEmpty() && !m_currentTitle.isEmpty()) {
        return QStringLiteral("%1 - %2.lrc").arg(m_currentArtist, m_currentTitle);
    }
    if (!m_currentTitle.isEmpty()) {
        return QStringLiteral("%1.lrc").arg(m_currentTitle);
    }
    return QStringLiteral("lyrics.lrc");
}

QUrl LyricsManager::suggestedFileUrl() const
{
    if (!m_currentFilePath.isEmpty()) {
        const QFileInfo fi(m_currentFilePath);
        return QUrl::fromLocalFile(fi.absolutePath() + QLatin1Char('/') + suggestedFileName());
    }
    const QString musicDir = QStandardPaths::writableLocation(QStandardPaths::MusicLocation);
    return QUrl::fromLocalFile(musicDir + QLatin1Char('/') + suggestedFileName());
}

QVariantList LyricsManager::searchResults() const
{
    return m_searchResults;
}

bool LyricsManager::hasSearchResults() const
{
    return !m_searchResults.isEmpty();
}

void LyricsManager::clear()
{
    if (m_debounceTimer) {
        m_debounceTimer->stop();
        m_debounceTimer->disconnect();
    }
    if (m_retryTimer) {
        m_retryTimer->stop();
        m_retryTimer->disconnect();
    }
    m_retryCount = 0;

    abortCurrentReply();

    m_isLoading = false;
    m_hasLyrics = false;
    m_isSynced = false;
    m_isInstrumental = false;
    m_isTranslated = false;
    m_fallbackPlainLyrics.clear();
    m_fallbackSource.clear();
    m_fallbackMatchedInfo.clear();
    emit translationChanged();
    m_currentLineIndex = -1;
    m_offsetMs = 0;
    m_plainLyrics.clear();
    m_rawLyricsContent.clear();
    m_parsedLines.clear();
    m_linesVariant.clear();
    m_statusText.clear();
    m_failureReason.clear();
    m_sourceName.clear();
    m_matchedTrackInfo.clear();
    m_currentLyricsId = -1;
    m_rejectedIds.clear();
    m_searchResults.clear();
    m_saveNotification.clear();
    m_saveNotificationIsError = false;

    emit isLoadingChanged();
    emit lyricsChanged();
    emit currentLineIndexChanged();
    emit statusTextChanged();
    emit offsetChanged();
    emit searchResultsChanged();
    emit saveNotificationChanged();
}

namespace {
LyricsManager::FileUnlockHandler s_fileUnlockHandler;
}

void LyricsManager::setFileUnlockHandler(FileUnlockHandler handler)
{
    s_fileUnlockHandler = std::move(handler);
}

QString LyricsManager::normalizeText(const QString &input)
{
    QString s = input.toLower();

    // Удаляем всё внутри круглых и квадратных скобок (feat. ...), [Remastered]
    static const QRegularExpression bracketRx(QStringLiteral(R"(\s*[\(\[][^\)\]]*[\)\]])"));
    QString withoutBrackets = s;
    withoutBrackets.remove(bracketRx);

    // Удаляем слова feat, ft, featuring, vs
    static const QRegularExpression featRx(QStringLiteral(R"(\b(?:feat|ft|featuring|vs)\b)"));
    withoutBrackets.remove(featRx);

    // Заменяем спецсимволы и знаки препинания на пробелы (оставляем буквы и цифры)
    static const QRegularExpression nonAlphaNum(QStringLiteral(R"([^\p{L}\p{N}\s])"));
    QString cleaned = withoutBrackets;
    cleaned.replace(nonAlphaNum, QStringLiteral(" "));

    // Схлопываем множественные пробелы
    static const QRegularExpression multipleSpaces(QStringLiteral(R"(\s+)"));
    cleaned = cleaned.replace(multipleSpaces, QStringLiteral(" ")).trimmed();

    if (!cleaned.isEmpty()) {
        return cleaned;
    }

    // Если удаление скобок или знаков препинания привело к пустой строке (например, "?" или "[Intro]"),
    // сохраняем исходное содержимое (убрав лишь знаки препинания или оставив оригинал)
    s.replace(nonAlphaNum, QStringLiteral(" "));
    s = s.replace(multipleSpaces, QStringLiteral(" ")).trimmed();
    if (!s.isEmpty()) {
        return s;
    }

    return input.trimmed().toLower();
}

QString LyricsManager::cleanArtistName(const QString &artist)
{
    static const QRegularExpression splitRegex(
        QStringLiteral(R"(\s*(?:feat\.?|ft\.?|featuring)\s+|\s*[/;&]\s*|\s+&\s+)"),
        QRegularExpression::CaseInsensitiveOption
    );
    const QStringList parts = artist.split(splitRegex, Qt::SkipEmptyParts);
    if (!parts.isEmpty() && !parts.first().trimmed().isEmpty()) {
        return parts.first().trimmed();
    }
    return artist.trimmed();
}

QString LyricsManager::cleanTrackTitle(const QString &title)
{
    QString s = title;
    // Удаляем скобки (...) и [...]
    static const QRegularExpression brackets(QStringLiteral(R"(\s*[\(\[][^\)\]]*[\)\]])"));
    const QString withoutBrackets = QString(s).remove(brackets);
    if (!withoutBrackets.trimmed().isEmpty()) {
        s = withoutBrackets;
    }

    // Удаляем суффиксы вида " - Remastered...", " - Live...", " - 2013 Remaster", " - Radio Edit"
    static const QRegularExpression dashSuffix(
        QStringLiteral(R"(\s*-\s*(?:\d{4}\s+)?(?:remaster|remastered|live|radio edit|mono|stereo|bonus track|instrumental|explicit|deluxe).*$)"),
        QRegularExpression::CaseInsensitiveOption
    );
    const QString withoutDash = QString(s).remove(dashSuffix);
    if (!withoutDash.trimmed().isEmpty()) {
        s = withoutDash;
    }

    // Удаляем "feat. ..." в конце
    static const QRegularExpression featSuffix(
        QStringLiteral(R"(\s*(?:feat\.?|ft\.?|featuring)\s+.*$)"),
        QRegularExpression::CaseInsensitiveOption
    );
    const QString withoutFeat = QString(s).remove(featSuffix);
    if (!withoutFeat.trimmed().isEmpty()) {
        s = withoutFeat;
    }

    return s.trimmed().isEmpty() ? title.trimmed() : s.trimmed();
}

void LyricsManager::loadLyricsForTrack(const QString &filePath,
                                      const QString &artist,
                                      const QString &title,
                                      const QString &album,
                                      qint64 durationMs)
{
    if (!filePath.isEmpty() && filePath == m_currentFilePath && title == m_currentTitle && (m_hasLyrics || m_isLoading)) {
        return; // Текст для этого трека уже загружен или загружается
    }

    const quint64 gen = ++m_currentGeneration;

    clear();

    m_currentFilePath = filePath;
    m_currentArtist = artist;
    m_currentTitle = title;
    m_currentAlbum = album;
    m_currentDurationMs = durationMs;

    qDebug() << "[Lyrics] >>> loadLyricsForTrack Gen:" << gen
             << "Path:" << filePath
             << "Artist:" << artist
             << "Title:" << title
             << "Dur:" << durationMs;

    if (filePath.isEmpty() && title.isEmpty()) {
        m_statusText = QStringLiteral("Нет активного трека");
        emit statusTextChanged();
        return;
    }

    m_isLoading = true;
    m_statusText = QStringLiteral("Поиск текста...");
    emit isLoadingChanged();
    emit statusTextChanged();

    // 1. Приоритет: встроенные теги аудиофайла (USLT, SYLT, LYRICS, ©lyr)
        const int durationSec = static_cast<int>(durationMs / 1000);
    const QString cacheKey = calculateCacheKey(filePath, artist, title, album, durationSec);

    // 0. Приоритет: явный инструментальный трек по названию или имени файла
    if (!isForcedNonInstrumental(cacheKey, filePath) && isInstrumentalTrack(filePath, artist, title)) {
        qDebug() << "[Lyrics] Track is identified as instrumental by title/filename for Gen:" << gen;
        const QString info = QStringLiteral("%1 — %2").arg(artist, title);
        saveToAppCache(cacheKey, QString(), false, true, QStringLiteral("Инструментальный трек"), info, -1);
        applyLyrics(QString(), false, true, QStringLiteral("Инструментальный трек"), info, -1);
        return;
    }

    // 1. Приоритет: встроенные теги аудиофайла (USLT, SYLT, LYRICS, ©lyr)
    if (!filePath.isEmpty() && tryLoadFromTags(filePath)) {
        if (!m_preferSyncedLyrics || m_isSynced) {
            qDebug() << "[Lyrics] Loaded lyrics from tags for Gen:" << gen;
            return;
        }
        m_fallbackPlainLyrics = m_plainLyrics;
        m_fallbackSource = m_sourceName;
        m_fallbackMatchedInfo = m_matchedTrackInfo;
        qDebug() << "[Lyrics] Tags contain plain lyrics, searching online for synced LRC...";
    }

    // 2. Приоритет: локальный .lrc файл рядом с треком
    if (!filePath.isEmpty() && tryLoadBesideFile(filePath)) {
        if (!m_preferSyncedLyrics || m_isSynced) {
            qDebug() << "[Lyrics] Loaded local .lrc beside file for Gen:" << gen;
            return;
        }
        m_fallbackPlainLyrics = m_plainLyrics;
        m_fallbackSource = m_sourceName;
        m_fallbackMatchedInfo = m_matchedTrackInfo;
        qDebug() << "[Lyrics] Local file is plain text, searching online for synced LRC...";
    }

    // 3. Приоритет: локальный кэш приложения в AppData
    bool isNegativeCached = false;
    if (tryLoadFromAppCache(cacheKey, isNegativeCached)) {
        if (!m_preferSyncedLyrics || m_isSynced) {
            qDebug() << "[Lyrics] Loaded lyrics from app cache for Gen:" << gen;
            return;
        }
        m_fallbackPlainLyrics = m_plainLyrics;
        m_fallbackSource = m_sourceName;
        m_fallbackMatchedInfo = m_matchedTrackInfo;
        qDebug() << "[Lyrics] App cache has plain lyrics, searching for synced LRC...";
    }

    if (isNegativeCached) {
        if (m_autoGenerateLyrics && !filePath.isEmpty()) {
            qDebug() << "[Lyrics] Negative cache hit, but autoGenerateLyrics enabled. Triggering Whisper generation for:" << filePath;
            handleSyncedLyricsNotFound();
            return;
        }
        m_isLoading = false;
        m_statusText = QStringLiteral("Текст не найден ранее");
        m_failureReason = QStringLiteral("Ранее не найден на серверах текстов");
        emit isLoadingChanged();
        emit statusTextChanged();
        qDebug() << "[Lyrics] Negative cache hit for Gen:" << gen;
        return;
    }

    // 4. Приоритет: онлайн-запрос с дебаунсингом
    if (!m_fetchOnline) {
        if (m_autoGenerateLyrics && !filePath.isEmpty()) {
            handleSyncedLyricsNotFound();
            return;
        }
        m_isLoading = false;
        m_statusText = QStringLiteral("Текст не найден (онлайн-поиск выключен)");
        m_failureReason = m_statusText;
        emit isLoadingChanged();
        emit statusTextChanged();
        return;
    }

    scheduleOnlineRequest(gen, filePath, artist, title, album, durationSec);
}

void LyricsManager::scheduleOnlineRequest(quint64 gen,
                                         const QString &filePath,
                                         const QString &artist,
                                         const QString &title,
                                         const QString &album,
                                         int durationSec)
{
    m_statusText = QStringLiteral("Ожидание перед онлайн-поиском...");
    emit statusTextChanged();

    m_debounceTimer->stop();
    m_debounceTimer->disconnect();

    QPointer<LyricsManager> self(this);
    connect(m_debounceTimer, &QTimer::timeout, this, [self, gen, filePath, artist, title, album, durationSec]() {
        if (!self) {
            return;
        }

        if (self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
            qDebug() << "[Lyrics] Debounce timer expired for obsolete Gen:" << gen;
            return;
        }

        qDebug() << "[Lyrics] Debounce timer fired for Gen:" << gen << "Starting cascade for:" << title;
        self->startCascade(gen, filePath, artist, title, album, durationSec);
    });

    // Быстрый дебаунсинг 80 мс (вместо 400 мс) для мгновенного отклика при переключении треков
    m_debounceTimer->start(80);
}

void LyricsManager::retrySearch()
{
    if (m_currentTitle.isEmpty()) {
        return;
    }

    // При ручном повторе всегда отменяем старый запрос и увеличиваем поколение
    const quint64 gen = ++m_currentGeneration;

    if (m_debounceTimer) {
        m_debounceTimer->stop();
    }
    if (m_retryTimer) {
        m_retryTimer->stop();
        m_retryTimer->disconnect();
    }
    m_retryCount = 0;
    abortCurrentReply();

    // Сбрасываем кэш "не найдено" для этого трека
    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    const QString cacheFilePath = getAppCacheDir() + QLatin1Char('/') + cacheKey + QStringLiteral(".json");
    QFile::remove(cacheFilePath);

    m_isLoading = true;
    m_hasLyrics = false;
    m_isInstrumental = false;
    m_searchResults.clear();
    m_failureReason.clear();
    m_statusText = QStringLiteral("Повторный онлайн-поиск (каскад)...");

    emit isLoadingChanged();
    emit lyricsChanged();
    emit statusTextChanged();
    emit searchResultsChanged();

    qDebug() << "[Lyrics] Manual retrySearch() triggered for Gen:" << gen << "Starting cascade immediately (no debounce)";
    // Запускаем каскад МГНОВЕННО без задержки
    startCascade(gen, m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
}

void LyricsManager::deleteAndReSearch()
{
    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    const QString cacheFilePath = getAppCacheDir() + QLatin1Char('/') + cacheKey + QStringLiteral(".json");

    QFile::remove(cacheFilePath);

    m_rejectedIds.clear();
    m_offsetMs = 0;
    emit offsetChanged();

    retrySearch();
}

void LyricsManager::searchCustom(const QString &customArtist, const QString &customTitle)
{
    const quint64 gen = ++m_currentGeneration;

    if (m_debounceTimer) {
        m_debounceTimer->stop();
    }
    if (m_retryTimer) {
        m_retryTimer->stop();
        m_retryTimer->disconnect();
    }
    m_retryCount = 0;
    abortCurrentReply();

    m_isLoading = true;
    m_searchResults.clear();
    m_statusText = QStringLiteral("Ручной поиск: %1 — %2...").arg(customArtist, customTitle);
    emit isLoadingChanged();
    emit statusTextChanged();
    emit searchResultsChanged();

    QUrl url(QStringLiteral("https://lrclib.net/api/search"));
    QUrlQuery query;
    if (!customTitle.trimmed().isEmpty()) {
        query.addQueryItem(QStringLiteral("track_name"), customTitle.trimmed());
    }
    if (!customArtist.trimmed().isEmpty()) {
        query.addQueryItem(QStringLiteral("artist_name"), customArtist.trimmed());
    }
    url.setQuery(query);

    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/1.0 (Windows; +https://github.com/player)"));
    request.setRawHeader("Lrclib-Client", "MusicPlayer/1.0");
    request.setTransferTimeout(7000);

    qDebug() << "[LyricsCustomSearch] Gen:" << gen << "URL:" << url.toString();

    QNetworkReply *reply = m_networkManager->get(request);
    m_currentReply = reply;

    QPointer<LyricsManager> self(this);
    QPointer<QNetworkReply> replyPtr(reply);

    connect(reply, &QNetworkReply::finished, this, [self, replyPtr, gen, customArtist, customTitle]() {
        if (!replyPtr) return;
        if (self && self->m_currentReply == replyPtr) {
            self->m_currentReply = nullptr;
        }
        const int statusCode = replyPtr->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray responseData = replyPtr->readAll();
        replyPtr->deleteLater();

        if (!self || self->m_currentGeneration != gen) return;

        qDebug() << "[LyricsCustomSearch] Finished Gen:" << gen << "StatusCode:" << statusCode;

        self->m_isLoading = false;
        self->m_searchResults.clear();

        if (statusCode == 200) {
            const QJsonDocument doc = QJsonDocument::fromJson(responseData);
            if (doc.isArray()) {
                const QJsonArray array = doc.array();
                const int targetDurationSec = static_cast<int>(self->m_currentDurationMs / 1000);

                for (const auto &val : array) {
                    const QJsonObject item = val.toObject();
                    const int candidateId = item.value(QStringLiteral("id")).toInt();
                    const QString itemTitle = item.value(QStringLiteral("trackName")).toString();
                    const QString itemArtist = item.value(QStringLiteral("artistName")).toString();
                    const QString itemAlbum = item.value(QStringLiteral("albumName")).toString();
                    const int itemDuration = item.value(QStringLiteral("duration")).toInt();
                    const QString itemSynced = item.value(QStringLiteral("syncedLyrics")).toString();
                    const QString itemPlain = item.value(QStringLiteral("plainLyrics")).toString();
                    const bool isInst = item.value(QStringLiteral("instrumental")).toBool(false);

                    const int diff = std::abs(itemDuration - targetDurationSec);
                    const QString durText = QStringLiteral("%1:%2")
                        .arg(itemDuration / 60)
                        .arg(itemDuration % 60, 2, 10, QChar('0'));

                    QString diffBadgeText;
                    if (targetDurationSec <= 0 || diff == 0) {
                        diffBadgeText = QStringLiteral("Точное совпадение");
                    } else if (itemDuration > targetDurationSec) {
                        diffBadgeText = QStringLiteral("+%1 с").arg(itemDuration - targetDurationSec);
                    } else {
                        diffBadgeText = QStringLiteral("-%1 с").arg(targetDurationSec - itemDuration);
                    }

                    const QString matchedInfo = QStringLiteral("%1 — %2 (%3, %4)")
                        .arg(itemArtist, itemTitle, itemAlbum, durText);

                    QVariantMap resultItem;
                    resultItem.insert(QStringLiteral("id"), candidateId);
                    resultItem.insert(QStringLiteral("trackName"), itemTitle);
                    resultItem.insert(QStringLiteral("artistName"), itemArtist);
                    resultItem.insert(QStringLiteral("albumName"), itemAlbum);
                    resultItem.insert(QStringLiteral("duration"), itemDuration);
                    resultItem.insert(QStringLiteral("durationText"), durText);
                    resultItem.insert(QStringLiteral("diff"), diff);
                    resultItem.insert(QStringLiteral("diffText"), diffBadgeText);
                    resultItem.insert(QStringLiteral("isWithin5Sec"), diff <= 5);
                    resultItem.insert(QStringLiteral("isSynced"), !itemSynced.trimmed().isEmpty());
                    resultItem.insert(QStringLiteral("isInstrumental"), isInst);
                    resultItem.insert(QStringLiteral("syncedLyrics"), itemSynced);
                    resultItem.insert(QStringLiteral("plainLyrics"), itemPlain);
                    resultItem.insert(QStringLiteral("matchedInfo"), matchedInfo);
                    resultItem.insert(QStringLiteral("source"), QStringLiteral("LRCLIB"));

                    self->m_searchResults.append(resultItem);
                }
            }
        }

        if (self->m_searchResults.isEmpty()) {
            self->m_statusText = QStringLiteral("По запросу «%1 — %2» ничего не найдено").arg(customArtist, customTitle);
        } else {
            self->m_statusText = QStringLiteral("Найдено вариантов: %1 (выберите подходящий)").arg(self->m_searchResults.size());
        }

        emit self->isLoadingChanged();
        emit self->statusTextChanged();
        emit self->searchResultsChanged();
    });

    // Также опрашиваем базу Apple Music (lrc.red) для пословного/синхронизированного караоке
    const QString cleanArtist = cleanArtistName(customArtist);
    const QString cleanTitle = cleanTrackTitle(customTitle);
    const QString queryStr = (cleanArtist + QLatin1Char(' ') + cleanTitle).trimmed();
    if (!queryStr.isEmpty()) {
        QUrl redUrl(QStringLiteral("https://lrc.red/search.json"));
        QUrlQuery rq;
        rq.addQueryItem(QStringLiteral("q"), queryStr);
        redUrl.setQuery(rq);

        QNetworkRequest redReq(redUrl);
        redReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/1.0 (Windows; +https://github.com/player)"));
        redReq.setTransferTimeout(5000);

        QNetworkReply *redReply = m_networkManager->get(redReq);
        connect(redReply, &QNetworkReply::finished, this, [self, redReply, gen]() {
            if (!redReply || !self) return;
            redReply->deleteLater();
            if (self->m_currentGeneration != gen) return;

            if (redReply->error() == QNetworkReply::NoError) {
                const QByteArray redData = redReply->readAll();
                const QJsonDocument redDoc = QJsonDocument::fromJson(redData);
                if (redDoc.isObject()) {
                    const QJsonArray hits = redDoc.object().value(QStringLiteral("hits")).toArray();
                    const int targetDurationSec = static_cast<int>(self->m_currentDurationMs / 1000);
                    for (const auto &val : hits) {
                        const QJsonObject hit = val.toObject();
                        const QString hitIsrc = hit.value(QStringLiteral("isrc")).toString();
                        if (hitIsrc.isEmpty()) continue;
                        const QString hitTitle = hit.value(QStringLiteral("title")).toString();
                        const QString hitArtist = hit.value(QStringLiteral("artist")).toString();
                        const QString hitAlbum = hit.value(QStringLiteral("album")).toString();
                        const int hitSec = static_cast<int>(hit.value(QStringLiteral("duration")).toDouble());
                        const int diff = std::abs(hitSec - targetDurationSec);
                        const QString durText = QStringLiteral("%1:%2").arg(hitSec / 60).arg(hitSec % 60, 2, 10, QChar('0'));
                        QString diffBadgeText;
                        if (targetDurationSec <= 0 || diff == 0) diffBadgeText = QStringLiteral("Точное совпадение");
                        else if (hitSec > targetDurationSec) diffBadgeText = QStringLiteral("+%1 с").arg(hitSec - targetDurationSec);
                        else diffBadgeText = QStringLiteral("-%1 с").arg(targetDurationSec - hitSec);

                        const QString matchedInfo = QStringLiteral("%1 — %2 (%3, %4)").arg(hitArtist, hitTitle, hitAlbum, durText);

                        QVariantMap item;
                        item.insert(QStringLiteral("id"), 0);
                        item.insert(QStringLiteral("trackName"), hitTitle);
                        item.insert(QStringLiteral("artistName"), hitArtist);
                        item.insert(QStringLiteral("albumName"), hitAlbum);
                        item.insert(QStringLiteral("duration"), hitSec);
                        item.insert(QStringLiteral("durationText"), durText);
                        item.insert(QStringLiteral("diff"), diff);
                        item.insert(QStringLiteral("diffText"), diffBadgeText);
                        item.insert(QStringLiteral("isWithin5Sec"), diff <= 5);
                        item.insert(QStringLiteral("isSynced"), true);
                        item.insert(QStringLiteral("isInstrumental"), false);
                        item.insert(QStringLiteral("matchedInfo"), matchedInfo);
                        item.insert(QStringLiteral("source"), QStringLiteral("lrc.red (Apple Music)"));
                        item.insert(QStringLiteral("isrc"), hitIsrc);

                        self->m_searchResults.prepend(item);
                    }
                    emit self->searchResultsChanged();
                }
            }
        });
    }
}

void LyricsManager::startCascade(quint64 gen, const QString &filePath, const QString &artist, const QString &title, const QString &album, int durationSec)
{
    m_retryCount = 0;
    m_searchResults.clear();

    // Каскадный опрос активных провайдеров
    if (m_providerLrcRed) {
        queryLrcRed(gen, filePath, artist, title, durationSec);
    } else if (m_providerLrclib) {
        executeCascadeStep(0, gen, filePath, artist, title, album, durationSec);
    } else if (m_providerKugou) {
        queryKuGou(gen, filePath, artist, title, durationSec);
    } else {
        m_isLoading = false;
        m_statusText = QStringLiteral("Все онлайн-провайдеры отключены");
        emit isLoadingChanged();
        emit statusTextChanged();
    }
}

void LyricsManager::queryLrcRed(quint64 gen, const QString &filePath, const QString &artist, const QString &title, int durationSec, bool isExplicit)
{
    if (m_currentGeneration != gen || m_currentFilePath != filePath) return;

    abortCurrentReply();

    const QString cleanTitle = cleanTrackTitle(title);
    const QString cleanArtist = cleanArtistName(artist);
    const QString queryStr = (cleanArtist + QLatin1Char(' ') + cleanTitle).trimmed();

    const QString normTitle = normalizeText(cleanTitle);
    const QString normArtist = normalizeText(cleanArtist);

    QUrl searchUrl(QStringLiteral("https://lrc.red/search.json"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("q"), queryStr);
    searchUrl.setQuery(q);

    QNetworkRequest request(searchUrl);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/1.0 (Windows; +https://github.com/player)"));
    request.setTransferTimeout(5000);

    QNetworkReply *reply = m_networkManager->get(request);
    m_currentReply = reply;

    QPointer<LyricsManager> self(this);
    QPointer<QNetworkReply> replyPtr(reply);

    connect(reply, &QNetworkReply::finished, this, [self, replyPtr, gen, filePath, artist, title, durationSec, normTitle, normArtist, isExplicit]() {
        if (!replyPtr || !self) return;
        if (self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
            replyPtr->deleteLater();
            return;
        }

        QString isrc;

        if (replyPtr->error() == QNetworkReply::NoError) {
            const QByteArray data = replyPtr->readAll();
            QJsonDocument doc = QJsonDocument::fromJson(data);
            if (doc.isObject()) {
                const QJsonArray hits = doc.object().value(QStringLiteral("hits")).toArray();
                int bestDiff = 999;
                for (const auto &val : hits) {
                    const QJsonObject hit = val.toObject();
                    const QString hitIsrc = hit.value(QStringLiteral("isrc")).toString();
                    const QString hitTitle = normalizeText(hit.value(QStringLiteral("title")).toString());
                    const QString hitArtist = normalizeText(hit.value(QStringLiteral("artist")).toString());

                    // Проверяем название и артиста: не брать чужие треки!
                    if (!normTitle.isEmpty() && !hitTitle.isEmpty() &&
                        !hitTitle.contains(normTitle) && !normTitle.contains(hitTitle)) {
                        continue;
                    }
                    if (!normArtist.isEmpty() && !hitArtist.isEmpty() &&
                        !hitArtist.contains(normArtist) && !normArtist.contains(hitArtist)) {
                        continue;
                    }

                    const double hitDur = hit.value(QStringLiteral("duration")).toDouble();
                    const int hitSec = static_cast<int>(hitDur);

                    int diff = durationSec > 0 ? qAbs(hitSec - durationSec) : 0;
                    if (diff <= 15 && diff < bestDiff && !hitIsrc.isEmpty()) {
                        bestDiff = diff;
                        isrc = hitIsrc;
                    }
                }
            }
        }
        replyPtr->deleteLater();

        if (!isrc.isEmpty()) {
            // Загружаем пословный TTML с lrc.red
            QUrl ttmlUrl(QStringLiteral("https://lrc.red/s/%1.ttml").arg(isrc));
            QNetworkRequest ttmlReq(ttmlUrl);
            ttmlReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/1.0 (Windows; +https://github.com/player)"));
            ttmlReq.setTransferTimeout(5000);

            QNetworkReply *ttmlReply = self->m_networkManager->get(ttmlReq);
            self->m_currentReply = ttmlReply;

            connect(ttmlReply, &QNetworkReply::finished, self, [self, ttmlReply, gen, filePath, artist, title, durationSec, isExplicit, isrc]() {
                if (!ttmlReply || !self) return;
                if (self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
                    ttmlReply->deleteLater();
                    return;
                }

                if (ttmlReply->error() == QNetworkReply::NoError) {
                    const QString ttmlContent = QString::fromUtf8(ttmlReply->readAll());
                    QList<LyricLineEntry> ttmlLines;
                    if (parseTtmlString(ttmlContent, ttmlLines) && !ttmlLines.isEmpty()) {
                        self->m_rawLyricsContent = ttmlContent;
                        self->applyLyrics(ttmlContent, true, false, QStringLiteral("lrc.red (Apple Music)"), QStringLiteral("%1 — %2").arg(artist, title));
                        if (isExplicit) {
                            self->showNotification(QStringLiteral("Текст успешно загружен из lrc.red"), false);
                        }
                        ttmlReply->deleteLater();
                        return;
                    }
                }
                ttmlReply->deleteLater();

                // Если TTML не удалось загрузить или распарсить, пробуем стандартный формат .lrc с таймингами
                QUrl lrcUrl(QStringLiteral("https://lrc.red/s/%1.lrc").arg(isrc));
                QNetworkRequest lrcReq(lrcUrl);
                lrcReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/1.0 (Windows; +https://github.com/player)"));
                lrcReq.setTransferTimeout(4000);
                QNetworkReply *lrcReply = self->m_networkManager->get(lrcReq);
                self->m_currentReply = lrcReply;

                connect(lrcReply, &QNetworkReply::finished, self, [self, lrcReply, gen, filePath, artist, title, durationSec, isExplicit]() {
                    if (!lrcReply || !self) return;
                    if (self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
                        lrcReply->deleteLater();
                        return;
                    }
                    if (lrcReply->error() == QNetworkReply::NoError) {
                        const QString lrcContent = QString::fromUtf8(lrcReply->readAll());
                        qint64 dummyOffset = 0;
                        QList<LyricLineEntry> lines;
                        if (parseLrcString(lrcContent, lines, dummyOffset) && !lines.isEmpty()) {
                            self->m_rawLyricsContent = lrcContent;
                            self->applyLyrics(lrcContent, true, false, QStringLiteral("lrc.red (Apple Music)"), QStringLiteral("%1 — %2").arg(artist, title));
                            if (isExplicit) {
                                self->showNotification(QStringLiteral("Текст успешно загружен из lrc.red"), false);
                            }
                            lrcReply->deleteLater();
                            return;
                        }
                    }
                    lrcReply->deleteLater();

                    if (isExplicit) {
                        self->m_isLoading = false;
                        self->m_statusText = QStringLiteral("В базе lrc.red караоке не найдено");
                        emit self->isLoadingChanged();
                        emit self->statusTextChanged();
                        self->showNotification(QStringLiteral("В базе lrc.red караоке не найдено"), true);
                        return;
                    }

                    // Фолбэк к следующему провайдеру: LRCLIB
                    if (self->m_providerLrclib) {
                        self->executeCascadeStep(0, gen, filePath, artist, title, QString(), durationSec);
                    } else if (self->m_providerKugou) {
                        self->queryKuGou(gen, filePath, artist, title, durationSec);
                    } else {
                        self->handleSyncedLyricsNotFound();
                    }
                });
                return;
            });
            return;
        }

        if (isExplicit) {
            self->m_isLoading = false;
            self->m_statusText = QStringLiteral("В базе lrc.red караоке не найдено");
            emit self->isLoadingChanged();
            emit self->statusTextChanged();
            self->showNotification(QStringLiteral("В базе lrc.red караоке не найдено"), true);
            return;
        }

        // Если на lrc.red ничего не найдено — переходим к LRCLIB
        if (self->m_providerLrclib) {
            self->executeCascadeStep(0, gen, filePath, artist, title, QString(), durationSec);
        } else if (self->m_providerKugou) {
            self->queryKuGou(gen, filePath, artist, title, durationSec);
        } else {
            self->handleSyncedLyricsNotFound();
        }
    });
}

void LyricsManager::queryKuGou(quint64 gen, const QString &filePath, const QString &artist, const QString &title, int durationSec, bool isExplicit)
{
    if (m_currentGeneration != gen || m_currentFilePath != filePath) return;

    abortCurrentReply();

    const QString cleanTitle = cleanTrackTitle(title);
    const QString cleanArtist = cleanArtistName(artist);
    const QString keyword = (cleanArtist + QLatin1Char(' ') + cleanTitle).trimmed();

    const QString normTitle = normalizeText(cleanTitle);
    const QString normArtist = normalizeText(cleanArtist);

    QUrl searchUrl(QStringLiteral("https://mobileservice.kugou.com/api/v3/search/song"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("version"), QStringLiteral("9108"));
    q.addQueryItem(QStringLiteral("plat"), QStringLiteral("0"));
    q.addQueryItem(QStringLiteral("pagesize"), QStringLiteral("20"));
    q.addQueryItem(QStringLiteral("showtype"), QStringLiteral("0"));
    q.addQueryItem(QStringLiteral("keyword"), keyword);
    searchUrl.setQuery(q);

    QNetworkRequest request(searchUrl);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("KuGou/9108"));
    request.setTransferTimeout(5000);

    QNetworkReply *reply = m_networkManager->get(request);
    m_currentReply = reply;

    QPointer<LyricsManager> self(this);
    QPointer<QNetworkReply> replyPtr(reply);

    connect(reply, &QNetworkReply::finished, this, [self, replyPtr, gen, filePath, artist, title, durationSec, normTitle, normArtist, isExplicit]() {
        if (!replyPtr || !self) return;
        if (self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
            replyPtr->deleteLater();
            return;
        }

        QString songHash;
        if (replyPtr->error() == QNetworkReply::NoError) {
            const QByteArray data = replyPtr->readAll();
            QJsonDocument doc = QJsonDocument::fromJson(data);
            const QJsonArray info = doc.object().value(QStringLiteral("data")).toObject().value(QStringLiteral("info")).toArray();
            int bestDiff = 999;
            for (const auto &val : info) {
                const QJsonObject item = val.toObject();
                const QString songName = normalizeText(item.value(QStringLiteral("songname")).toString());
                const QString songOrig = normalizeText(item.value(QStringLiteral("songname_original")).toString());
                const QString singer = normalizeText(item.value(QStringLiteral("singername")).toString());
                const QString fn = normalizeText(item.value(QStringLiteral("filename")).toString());

                // Проверка названия: нормализованное совпадение или совпадение базового названия
                if (!normTitle.isEmpty()) {
                    bool titleMatches = (songName.contains(normTitle) || normTitle.contains(songName) ||
                                         songOrig.contains(normTitle) || normTitle.contains(songOrig) ||
                                         fn.contains(normTitle));
                    if (!titleMatches) {
                        const QStringList tokens = normTitle.split(QLatin1Char(' '), Qt::SkipEmptyParts);
                        if (!tokens.isEmpty() && (songName.contains(tokens.first()) || fn.contains(tokens.first()))) {
                            titleMatches = true;
                        }
                    }
                    if (!titleMatches) continue;
                }

                // Проверка артиста (если артист задан)
                if (!normArtist.isEmpty()) {
                    const QStringList artistTokens = normArtist.split(QLatin1Char(' '), Qt::SkipEmptyParts);
                    bool artistMatches = (singer.contains(normArtist) || normArtist.contains(singer) ||
                                          fn.contains(normArtist));
                    if (!artistMatches && !artistTokens.isEmpty()) {
                        if (singer.contains(artistTokens.first()) || fn.contains(artistTokens.first())) {
                            artistMatches = true;
                        }
                    }
                    if (!artistMatches) continue;
                }

                const QString hash = item.value(QStringLiteral("hash")).toString();
                const int dur = item.value(QStringLiteral("duration")).toInt();
                int diff = durationSec > 0 ? qAbs(dur - durationSec) : 0;
                if (diff <= 15 && diff < bestDiff && !hash.isEmpty()) {
                    bestDiff = diff;
                    songHash = hash;
                }
            }
        }
        replyPtr->deleteLater();

        if (songHash.isEmpty()) {
            if (isExplicit) {
                self->m_isLoading = false;
                self->m_statusText = QStringLiteral("В базе KuGou подходящий текст не найден");
                emit self->isLoadingChanged();
                emit self->statusTextChanged();
                self->showNotification(QStringLiteral("В базе KuGou текст не найден"), true);
                return;
            }
            self->handleSyncedLyricsNotFound();
            return;
        }

        // Поиск кандидата текста по хэшу песни в KuGou
        QUrl candUrl(QStringLiteral("https://lyrics.kugou.com/search"));
        QUrlQuery candQ;
        candQ.addQueryItem(QStringLiteral("ver"), QStringLiteral("1"));
        candQ.addQueryItem(QStringLiteral("man"), QStringLiteral("yes"));
        candQ.addQueryItem(QStringLiteral("client"), QStringLiteral("pc"));
        candQ.addQueryItem(QStringLiteral("hash"), songHash);
        candUrl.setQuery(candQ);

        QNetworkRequest candReq(candUrl);
        candReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("KuGou/9108"));
        candReq.setTransferTimeout(5000);

        QNetworkReply *candReply = self->m_networkManager->get(candReq);
        self->m_currentReply = candReply;

        connect(candReply, &QNetworkReply::finished, self, [self, candReply, gen, filePath, artist, title, durationSec, isExplicit]() {
            if (!candReply || !self) return;
            if (self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
                candReply->deleteLater();
                return;
            }

            QString candId;
            QString accessKey;

            if (candReply->error() == QNetworkReply::NoError) {
                const QByteArray data = candReply->readAll();
                QJsonDocument doc = QJsonDocument::fromJson(data);
                const QJsonArray candidates = doc.object().value(QStringLiteral("candidates")).toArray();
                if (!candidates.isEmpty()) {
                    const QJsonObject c = candidates.first().toObject();
                    candId = c.value(QStringLiteral("id")).toVariant().toString();
                    accessKey = c.value(QStringLiteral("accesskey")).toString();
                }
            }
            candReply->deleteLater();

            if (candId.isEmpty() || accessKey.isEmpty()) {
                if (isExplicit) {
                    self->m_isLoading = false;
                    self->m_statusText = QStringLiteral("В базе KuGou нет текста для данного трека");
                    emit self->isLoadingChanged();
                    emit self->statusTextChanged();
                    self->showNotification(QStringLiteral("В KuGou текст не найден"), true);
                    return;
                }
                self->handleSyncedLyricsNotFound();
                return;
            }

            // Скачивание .lrc из KuGou
            QUrl dlUrl(QStringLiteral("https://lyrics.kugou.com/download"));
            QUrlQuery dlQ;
            dlQ.addQueryItem(QStringLiteral("fmt"), QStringLiteral("lrc"));
            dlQ.addQueryItem(QStringLiteral("charset"), QStringLiteral("utf8"));
            dlQ.addQueryItem(QStringLiteral("client"), QStringLiteral("pc"));
            dlQ.addQueryItem(QStringLiteral("ver"), QStringLiteral("1"));
            dlQ.addQueryItem(QStringLiteral("id"), candId);
            dlQ.addQueryItem(QStringLiteral("accesskey"), accessKey);
            dlUrl.setQuery(dlQ);

            QNetworkRequest dlReq(dlUrl);
            dlReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("KuGou/9108"));
            dlReq.setTransferTimeout(5000);

            QNetworkReply *dlReply = self->m_networkManager->get(dlReq);
            self->m_currentReply = dlReply;

            connect(dlReply, &QNetworkReply::finished, self, [self, dlReply, gen, filePath, artist, title, isExplicit]() {
                if (!dlReply || !self) return;
                if (self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
                    dlReply->deleteLater();
                    return;
                }

                if (dlReply->error() == QNetworkReply::NoError) {
                    const QByteArray data = dlReply->readAll();
                    QJsonDocument doc = QJsonDocument::fromJson(data);
                    const QByteArray base64Content = doc.object().value(QStringLiteral("content")).toString().toUtf8();
                    const QString lrcDecoded = QString::fromUtf8(QByteArray::fromBase64(base64Content));

                    if (!lrcDecoded.trimmed().isEmpty()) {
                        self->applyLyrics(lrcDecoded, true, false, QStringLiteral("KuGou"), QStringLiteral("%1 — %2").arg(artist, title));
                        if (isExplicit) {
                            self->showNotification(QStringLiteral("Текст успешно загружен из KuGou"), false);
                        }
                        dlReply->deleteLater();
                        return;
                    }
                }
                dlReply->deleteLater();

                if (isExplicit) {
                    self->m_isLoading = false;
                    self->m_statusText = QStringLiteral("Не удалось скачать текст из KuGou");
                    emit self->isLoadingChanged();
                    emit self->statusTextChanged();
                    self->showNotification(QStringLiteral("Не удалось скачать текст из KuGou"), true);
                    return;
                }

                self->handleSyncedLyricsNotFound();
            });
        });
    });
}

void LyricsManager::queryLrclibOnly(quint64 gen, const QString &filePath, const QString &artist, const QString &title, const QString &album, int durationSec)
{
    if (m_currentGeneration != gen || m_currentFilePath != filePath) return;

    abortCurrentReply();

    const QString cleanTitle = cleanTrackTitle(title);
    const QString cleanArtist = cleanArtistName(artist);

    QUrl url(QStringLiteral("https://lrclib.net/api/search"));
    QUrlQuery query;
    const QString searchTitle = !cleanTitle.isEmpty() ? cleanTitle : title;
    const QString searchArtist = !cleanArtist.isEmpty() ? cleanArtist : artist;

    query.addQueryItem(QStringLiteral("track_name"), searchTitle);
    if (!searchArtist.isEmpty()) {
        query.addQueryItem(QStringLiteral("artist_name"), searchArtist);
    }
    url.setQuery(query);

    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/1.0 (Windows; +https://github.com/player)"));
    request.setRawHeader("Lrclib-Client", "MusicPlayer/1.0");
    request.setTransferTimeout(7000);

    QNetworkReply *reply = m_networkManager->get(request);
    m_currentReply = reply;

    QPointer<LyricsManager> self(this);
    QPointer<QNetworkReply> replyPtr(reply);

    connect(reply, &QNetworkReply::finished, this, [self, replyPtr, gen, filePath, artist, title, album, durationSec]() {
        if (!replyPtr || !self) return;
        if (self->m_currentReply == replyPtr) {
            self->m_currentReply = nullptr;
        }

        const int statusCode = replyPtr->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray responseData = replyPtr->readAll();
        const QNetworkReply::NetworkError netErr = replyPtr->error();
        replyPtr->deleteLater();

        if (self->m_currentGeneration != gen || self->m_currentFilePath != filePath) return;

        if (statusCode == 502 || statusCode == 503 || statusCode == 429) {
            self->m_isLoading = false;
            self->m_statusText = QStringLiteral("Сервер LRCLIB перегружен (код %1). Попробуйте позже").arg(statusCode);
            emit self->isLoadingChanged();
            emit self->statusTextChanged();
            self->showNotification(QStringLiteral("Сервер LRCLIB перегружен (%1). Попробуйте позже").arg(statusCode), true);
            return;
        }

        if (netErr != QNetworkReply::NoError) {
            self->m_isLoading = false;
            self->m_statusText = QStringLiteral("Ошибка сети при обращении к LRCLIB");
            emit self->isLoadingChanged();
            emit self->statusTextChanged();
            self->showNotification(QStringLiteral("Не удалось подключиться к LRCLIB"), true);
            return;
        }

        if (statusCode == 200) {
            const QJsonDocument doc = QJsonDocument::fromJson(responseData);
            if (doc.isArray()) {
                const QJsonArray array = doc.array();
                self->m_searchResults.clear();

                for (const auto &val : array) {
                    const QJsonObject item = val.toObject();
                    const int candidateId = item.value(QStringLiteral("id")).toInt();
                    const QString itemTitle = item.value(QStringLiteral("trackName")).toString();
                    const QString itemArtist = item.value(QStringLiteral("artistName")).toString();
                    const QString itemAlbum = item.value(QStringLiteral("albumName")).toString();
                    const int itemDuration = item.value(QStringLiteral("duration")).toInt();
                    const QString itemSynced = item.value(QStringLiteral("syncedLyrics")).toString();
                    const QString itemPlain = item.value(QStringLiteral("plainLyrics")).toString();
                    const bool isInst = item.value(QStringLiteral("instrumental")).toBool(false);

                    const int diff = std::abs(itemDuration - durationSec);
                    const QString durText = QStringLiteral("%1:%2").arg(itemDuration / 60).arg(itemDuration % 60, 2, 10, QChar('0'));
                    QString diffBadgeText;
                    if (durationSec <= 0 || diff == 0) diffBadgeText = QStringLiteral("Точное совпадение");
                    else if (itemDuration > durationSec) diffBadgeText = QStringLiteral("+%1 с").arg(itemDuration - durationSec);
                    else diffBadgeText = QStringLiteral("-%1 с").arg(durationSec - itemDuration);

                    const QString matchedInfo = QStringLiteral("%1 — %2 (%3, %4)").arg(itemArtist, itemTitle, itemAlbum, durText);

                    QVariantMap res;
                    res.insert(QStringLiteral("id"), candidateId);
                    res.insert(QStringLiteral("trackName"), itemTitle);
                    res.insert(QStringLiteral("artistName"), itemArtist);
                    res.insert(QStringLiteral("albumName"), itemAlbum);
                    res.insert(QStringLiteral("duration"), itemDuration);
                    res.insert(QStringLiteral("durationText"), durText);
                    res.insert(QStringLiteral("diff"), diff);
                    res.insert(QStringLiteral("diffText"), diffBadgeText);
                    res.insert(QStringLiteral("isSynced"), !itemSynced.trimmed().isEmpty());
                    res.insert(QStringLiteral("isInstrumental"), isInst);
                    res.insert(QStringLiteral("syncedLyrics"), itemSynced);
                    res.insert(QStringLiteral("plainLyrics"), itemPlain);
                    res.insert(QStringLiteral("matchedInfo"), matchedInfo);
                    res.insert(QStringLiteral("source"), QStringLiteral("LRCLIB"));

                    self->m_searchResults.append(res);
                }
                emit self->searchResultsChanged();

                if (!self->m_searchResults.isEmpty()) {
                    int bestIdx = -1;
                    int minDiff = 999;
                    for (int i = 0; i < self->m_searchResults.size(); ++i) {
                        const QVariantMap m = self->m_searchResults.at(i).toMap();
                        const int diff = m.value(QStringLiteral("diff")).toInt();
                        const bool synced = m.value(QStringLiteral("isSynced")).toBool();
                        if (synced && diff < minDiff) {
                            minDiff = diff;
                            bestIdx = i;
                        }
                    }
                    if (bestIdx == -1) {
                        for (int i = 0; i < self->m_searchResults.size(); ++i) {
                            const QVariantMap m = self->m_searchResults.at(i).toMap();
                            if (!m.value(QStringLiteral("plainLyrics")).toString().trimmed().isEmpty()) {
                                bestIdx = i;
                                break;
                            }
                        }
                    }

                    if (bestIdx >= 0) {
                        self->selectSearchResult(bestIdx);
                        self->showNotification(QStringLiteral("Текст успешно загружен из LRCLIB"), false);
                        return;
                    }
                }
            }
        }

        self->m_isLoading = false;
        self->m_statusText = QStringLiteral("В базе LRCLIB текст не найден");
        emit self->isLoadingChanged();
        emit self->statusTextChanged();
        self->showNotification(QStringLiteral("В LRCLIB текст не найден"), true);
    });
}

void LyricsManager::executeCascadeStep(int step,
                                      quint64 gen,
                                      const QString &filePath,
                                      const QString &artist,
                                      const QString &title,
                                      const QString &album,
                                      int durationSec)
{
    if (m_currentGeneration != gen || m_currentFilePath != filePath) {
        qDebug() << "[LyricsCascade] Aborting cascade step" << step << "for obsolete Gen:" << gen;
        return;
    }

    abortCurrentReply();

    const QString cleanTitle = cleanTrackTitle(title);
    const QString cleanArtist = cleanArtistName(artist);

    QUrl url(QStringLiteral("https://lrclib.net/api/search"));
    QUrlQuery query;

    // Шаг 0: Быстрый таргетированный поиск по названию и артисту (/api/search)
    // Возвращает до 20 вариантов с полным текстом сразу в одном ответе!
    if (step == 0) {
        const QString searchTitle = !cleanTitle.isEmpty() ? cleanTitle : title;
        const QString searchArtist = !cleanArtist.isEmpty() ? cleanArtist : artist;

        query.addQueryItem(QStringLiteral("track_name"), searchTitle);
        if (!searchArtist.isEmpty()) {
            query.addQueryItem(QStringLiteral("artist_name"), searchArtist);
        }
        url.setQuery(query);
    }
    // Шаг 1: Полнотекстовый fallback-поиск через параметр 'q'
    else if (step == 1) {
        QString qParam = (cleanArtist + QLatin1Char(' ') + cleanTitle).trimmed();
        if (qParam.isEmpty()) {
            qParam = title;
        }
        query.addQueryItem(QStringLiteral("q"), qParam);
        url.setQuery(query);
    } else {
        // Каскад исчерпан — оцениваем все накопленные варианты с мягкими допусками
        qDebug() << "[LyricsCascade] Finished search steps. Evaluating accumulated candidates (" << m_searchResults.size() << ")...";

        QJsonArray accumulatedArray;
        for (const auto &item : m_searchResults) {
            QJsonObject obj;
            const QVariantMap m = item.toMap();
            obj.insert(QStringLiteral("id"), m.value(QStringLiteral("id")).toInt());
            obj.insert(QStringLiteral("trackName"), m.value(QStringLiteral("trackName")).toString());
            obj.insert(QStringLiteral("artistName"), m.value(QStringLiteral("artistName")).toString());
            obj.insert(QStringLiteral("albumName"), m.value(QStringLiteral("albumName")).toString());
            obj.insert(QStringLiteral("duration"), m.value(QStringLiteral("duration")).toInt());
            obj.insert(QStringLiteral("syncedLyrics"), m.value(QStringLiteral("syncedLyrics")).toString());
            obj.insert(QStringLiteral("plainLyrics"), m.value(QStringLiteral("plainLyrics")).toString());
            obj.insert(QStringLiteral("instrumental"), m.value(QStringLiteral("isInstrumental")).toBool());
            accumulatedArray.append(obj);
        }

        if (evaluateSearchResults(accumulatedArray, gen, filePath, artist, title, album, durationSec, 15, true)) {
            return;
        }

        m_isLoading = false;
        m_hasLyrics = false;
        m_isInstrumental = false;

        if (!m_searchResults.isEmpty()) {
            // Варианты найдены, но требуют ручного выбора пользователем
            m_statusText = QStringLiteral("Найдено вариантов: %1 (выберите подходящий)").arg(m_searchResults.size());
            m_failureReason = m_statusText;
        } else {
            // Действительно ничего не найдено на сервере (только при чистом ответе сервера)
            const QString cacheKey = calculateCacheKey(filePath, artist, title, album, durationSec);
            saveNotFoundToAppCache(cacheKey);

            if (m_providerKugou) {
                queryKuGou(gen, filePath, artist, title, durationSec);
                return;
            }
            m_statusText = QStringLiteral("Текст не найден");
            m_failureReason = QStringLiteral("На серверах LRCLIB и KuGou не найдено записей для этого трека");
        }

        qDebug() << "[LyricsCascade] Finished. Result:" << m_statusText;

        emit isLoadingChanged();
        emit lyricsChanged();
        emit statusTextChanged();
        emit searchResultsChanged();
        return;
    }

    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/1.0 (Windows; +https://github.com/player)"));
    request.setRawHeader("Lrclib-Client", "MusicPlayer/1.0");
    request.setTransferTimeout(7000); // 7 секунд таймаут на один сетевой запрос

    qDebug() << "[LyricsCascade] Step" << step << "URL:" << url.toString();

    QNetworkReply *reply = m_networkManager->get(request);
    m_currentReply = reply;

    QPointer<LyricsManager> self(this);
    QPointer<QNetworkReply> replyPtr(reply);

    connect(reply, &QNetworkReply::finished, this, [self, replyPtr, step, gen, filePath, artist, title, album, durationSec]() {
        if (!replyPtr) return;
        if (self && self->m_currentReply == replyPtr) {
            self->m_currentReply = nullptr;
        }

        const int statusCode = replyPtr->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray responseData = replyPtr->readAll();
        const QNetworkReply::NetworkError netErr = replyPtr->error();
        const QString errStr = replyPtr->errorString();
        const QByteArray retryAfterHeader = replyPtr->rawHeader("Retry-After");
        replyPtr->deleteLater();

        if (!self || self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
            qDebug() << "[LyricsCascade] Discarding response for obsolete Gen:" << gen;
            return;
        }

        qDebug() << "[LyricsCascade] Step" << step << "finished. StatusCode:" << statusCode << "Error:" << netErr;

        // 1. Ошибки сервера LRCLIB (502 Bad Gateway / 503 / 500 / 429 / сетевой сбой)
        // Не прекращаем поиск! Мгновенно переходим к KuGou и фолбэкам
        if (statusCode >= 500 || statusCode == 429 || (netErr != QNetworkReply::NoError && statusCode == 0)) {
            qDebug() << "[LyricsCascade] LRCLIB error" << statusCode << netErr << "on step" << step << "- cascading to KuGou!";
            if (self->m_providerKugou) {
                self->queryKuGou(gen, filePath, artist, title, durationSec);
                return;
            }
            self->handleSyncedLyricsNotFound();
            return;
        }

        // 3. Успешный ответ со списком вариантов (/api/search)
        if (statusCode == 200) {
            const QJsonDocument doc = QJsonDocument::fromJson(responseData);
            if (doc.isArray()) {
                const QJsonArray array = doc.array();
                qDebug() << "[LyricsCascade] Step" << step << "returned" << array.size() << "candidates";

                for (const auto &val : array) {
                    const QJsonObject item = val.toObject();
                    const int candidateId = item.value(QStringLiteral("id")).toInt();

                    bool exists = false;
                    for (const auto &existing : self->m_searchResults) {
                        if (existing.toMap().value(QStringLiteral("id")).toInt() == candidateId) {
                            exists = true;
                            break;
                        }
                    }
                    if (exists) continue;

                    const QString itemTitle = item.value(QStringLiteral("trackName")).toString();
                    const QString itemArtist = item.value(QStringLiteral("artistName")).toString();
                    const QString itemAlbum = item.value(QStringLiteral("albumName")).toString();
                    const int itemDuration = item.value(QStringLiteral("duration")).toInt();
                    const QString itemSynced = item.value(QStringLiteral("syncedLyrics")).toString();
                    const QString itemPlain = item.value(QStringLiteral("plainLyrics")).toString();
                    const bool isInst = item.value(QStringLiteral("instrumental")).toBool(false);

                    const int diff = std::abs(itemDuration - durationSec);
                    const QString durText = QStringLiteral("%1:%2").arg(itemDuration / 60).arg(itemDuration % 60, 2, 10, QChar('0'));

                    QString diffBadgeText;
                    if (durationSec <= 0 || diff == 0) {
                        diffBadgeText = QStringLiteral("Точное совпадение");
                    } else if (itemDuration > durationSec) {
                        diffBadgeText = QStringLiteral("+%1 с").arg(itemDuration - durationSec);
                    } else {
                        diffBadgeText = QStringLiteral("-%1 с").arg(durationSec - itemDuration);
                    }

                    const QString matchedInfo = QStringLiteral("%1 — %2 (%3, %4)").arg(itemArtist, itemTitle, itemAlbum, durText);

                    QVariantMap resultItem;
                    resultItem.insert(QStringLiteral("id"), candidateId);
                    resultItem.insert(QStringLiteral("trackName"), itemTitle);
                    resultItem.insert(QStringLiteral("artistName"), itemArtist);
                    resultItem.insert(QStringLiteral("albumName"), itemAlbum);
                    resultItem.insert(QStringLiteral("duration"), itemDuration);
                    resultItem.insert(QStringLiteral("durationText"), durText);
                    resultItem.insert(QStringLiteral("diff"), diff);
                    resultItem.insert(QStringLiteral("diffText"), diffBadgeText);
                    resultItem.insert(QStringLiteral("isWithin5Sec"), diff <= 5);
                    resultItem.insert(QStringLiteral("isSynced"), !itemSynced.trimmed().isEmpty());
                    resultItem.insert(QStringLiteral("isInstrumental"), isInst);
                    resultItem.insert(QStringLiteral("syncedLyrics"), itemSynced);
                    resultItem.insert(QStringLiteral("plainLyrics"), itemPlain);
                    resultItem.insert(QStringLiteral("matchedInfo"), matchedInfo);

                    self->m_searchResults.append(resultItem);
                }

                emit self->searchResultsChanged();

                // Оцениваем совпадение (если найдено уверенное совпадение — применяем сразу)
                if (self->evaluateSearchResults(array, gen, filePath, artist, title, album, durationSec, 15, false)) {
                    return;
                }
            }
        }

        // Переходим к следующему шагу каскада (fallback 'q')
        self->executeCascadeStep(step + 1, gen, filePath, artist, title, album, durationSec);
    });
}

bool LyricsManager::evaluateSearchResults(const QJsonArray &array,
                                         quint64 gen,
                                         const QString &filePath,
                                         const QString &artist,
                                         const QString &title,
                                         const QString &album,
                                         int durationSec,
                                         int maxToleranceSec,
                                         bool isRelaxed)
{
    if (array.isEmpty()) {
        return false;
    }

    const QString normTargetTitle = normalizeText(title);
    const QString normTargetArtist = normalizeText(artist);
    const QString cleanTargetArtist = normalizeText(cleanArtistName(artist));
    const QString cleanTargetTitle = normalizeText(cleanTrackTitle(title));

    int bestIndex = -1;
    int bestScore = -1;

    for (int i = 0; i < array.size(); ++i) {
        const QJsonObject item = array.at(i).toObject();
        const int candidateId = item.value(QStringLiteral("id")).toInt();

        if (m_rejectedIds.contains(candidateId)) {
            continue;
        }

        const QString itemTitle = item.value(QStringLiteral("trackName")).toString();
        const QString itemArtist = item.value(QStringLiteral("artistName")).toString();
        const int itemDuration = item.value(QStringLiteral("duration")).toInt();
        const QString itemSynced = item.value(QStringLiteral("syncedLyrics")).toString();
        const QString itemPlain = item.value(QStringLiteral("plainLyrics")).toString();
        const bool isInst = item.value(QStringLiteral("instrumental")).toBool(false);

        if (!isInst && itemSynced.trimmed().isEmpty() && itemPlain.trimmed().isEmpty()) {
            continue;
        }

        const int diff = std::abs(itemDuration - durationSec);
        const QString normItemTitle = normalizeText(itemTitle);
        const QString normItemArtist = normalizeText(itemArtist);

        // Проверка совпадения исполнителя
        const bool artistExact = (!normTargetArtist.isEmpty() && normItemArtist == normTargetArtist)
                              || (!cleanTargetArtist.isEmpty() && normItemArtist == cleanTargetArtist);
        const bool artistContains = (!normTargetArtist.isEmpty() && (normItemArtist.contains(normTargetArtist) || normTargetArtist.contains(normItemArtist)))
                                 || (!cleanTargetArtist.isEmpty() && (normItemArtist.contains(cleanTargetArtist) || cleanTargetArtist.contains(normItemArtist)));

        if (!normTargetArtist.isEmpty() && !cleanTargetArtist.isEmpty() && !artistExact && !artistContains) {
            continue;
        }

        // Проверка совпадения названия
        const bool titleExact = (!normTargetTitle.isEmpty() && normItemTitle == normTargetTitle)
                             || (!cleanTargetTitle.isEmpty() && normItemTitle == cleanTargetTitle);
        const bool titleContains = (!normTargetTitle.isEmpty() && (normItemTitle.contains(normTargetTitle) || normTargetTitle.contains(normItemTitle)))
                                || (!cleanTargetTitle.isEmpty() && (normItemTitle.contains(cleanTargetTitle) || cleanTargetTitle.contains(normItemTitle)));

        if (!titleExact && !titleContains) {
            continue;
        }

        int score = 0;
        if (titleExact) score += 15;
        else if (titleContains) score += 8;

        if (artistExact) score += 12;
        else if (artistContains) score += 6;

        // Оценка по длительности трека
        if (durationSec > 0 && itemDuration > 0) {
            if (diff <= 2) {
                score += 10;
            } else if (diff <= 5) {
                score += 7;
            } else if (diff <= 10) {
                score += 4;
            } else if (diff <= maxToleranceSec) {
                score += 1;
            } else {
                // Если разница по времени большая: штраф для synced, но не отбрасываем
                if (!itemSynced.trimmed().isEmpty() && itemPlain.trimmed().isEmpty()) {
                    score -= 8;
                }
            }
        } else {
            score += 5;
        }

        if (!itemSynced.trimmed().isEmpty()) score += 5;
        if (isInst) score += 4;

        if (score > bestScore) {
            bestScore = score;
            bestIndex = i;
        }
    }

    const int requiredScore = isRelaxed ? 13 : 18;

    if (bestIndex >= 0 && bestScore >= requiredScore) {
        const QJsonObject bestItem = array.at(bestIndex).toObject();
        const int candidateId = bestItem.value(QStringLiteral("id")).toInt();
        const QString synced = bestItem.value(QStringLiteral("syncedLyrics")).toString();
        const QString plain = bestItem.value(QStringLiteral("plainLyrics")).toString();
        const bool isInst = bestItem.value(QStringLiteral("instrumental")).toBool(false);

        const QString matchedTitle = bestItem.value(QStringLiteral("trackName")).toString();
        const QString matchedArtist = bestItem.value(QStringLiteral("artistName")).toString();
        const QString matchedAlbum = bestItem.value(QStringLiteral("albumName")).toString();
        const int matchedDuration = bestItem.value(QStringLiteral("duration")).toInt();
        const int diff = std::abs(matchedDuration - durationSec);

        const QString durText = QStringLiteral("%1:%2").arg(matchedDuration / 60).arg(matchedDuration % 60, 2, 10, QChar('0'));
        const QString matchedInfo = QStringLiteral("%1 — %2 (%3, %4)").arg(matchedArtist, matchedTitle, matchedAlbum, durText);
        const QString cacheKey = calculateCacheKey(filePath, artist, title, album, durationSec);

        const QString srcBadge = QStringLiteral("LRCLIB");

        if (isInst) {
            if (isForcedNonInstrumental(cacheKey, filePath)) {
                qDebug() << "[LyricsCascade] Candidate is marked instrumental in LRCLIB, but track is forced non-instrumental. Skipping auto-apply for Gen:" << gen;
            } else {
                saveToAppCache(cacheKey, QString(), false, true, srcBadge, matchedInfo, candidateId);
                applyLyrics(QString(), false, true, srcBadge, matchedInfo, candidateId);
                qDebug() << "[LyricsCascade] Auto-applied instrumental candidate for Gen:" << gen << matchedInfo;
                return true;
            }
        }

        // Если есть синхронизированный текст и разница по времени в пределах 15 с (можно подогнать смещением)
        if (!synced.trimmed().isEmpty() && (durationSec <= 0 || diff <= 15)) {
            saveToAppCache(cacheKey, synced, true, false, srcBadge, matchedInfo, candidateId);
            applyLyrics(synced, true, false, srcBadge, matchedInfo, candidateId);
            qDebug() << "[LyricsCascade] Auto-applied synced candidate for Gen:" << gen << matchedInfo;
            return true;
        } else if (!plain.trimmed().isEmpty()) {
            const QString plainSrc = srcBadge + QStringLiteral(" (без синхронизации)");
            saveToAppCache(cacheKey, plain, false, false, plainSrc, matchedInfo, candidateId);
            applyLyrics(plain, false, false, plainSrc, matchedInfo, candidateId);
            qDebug() << "[LyricsCascade] Auto-applied plain candidate for Gen:" << gen << matchedInfo;
            return true;
        } else if (!synced.trimmed().isEmpty()) {
            // Если доступен только синхронизированный текст, даже при существенной разнице во времени
            saveToAppCache(cacheKey, synced, true, false, srcBadge, matchedInfo, candidateId);
            applyLyrics(synced, true, false, srcBadge, matchedInfo, candidateId);
            qDebug() << "[LyricsCascade] Auto-applied synced candidate (large diff) for Gen:" << gen << matchedInfo;
            return true;
        }
    }

    return false;
}

void LyricsManager::adjustSyncOffset(qint64 deltaMs)
{
    m_offsetMs += deltaMs;
    emit offsetChanged();

    qint64 lrcOffset = 0;
    QList<LyricLineEntry> parsed;
    if (parseLrcString(m_rawLyricsContent, parsed, lrcOffset) && !parsed.isEmpty()) {
        m_parsedLines = parsed;
        if (m_offsetMs != 0) {
            for (auto &item : m_parsedLines) {
                item.timeMs = qMax<qint64>(0, item.baseTimeMs + m_offsetMs);
            }
        }

        std::sort(m_parsedLines.begin(), m_parsedLines.end(), [](const LyricLineEntry &a, const LyricLineEntry &b) {
            return a.timeMs < b.timeMs;
        });

        computeWordTimings(m_parsedLines);
        insertInstrumentalBreaks(m_parsedLines, m_currentDurationMs);
    }

    rebuildLinesVariant();

    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    saveToAppCache(cacheKey, m_rawLyricsContent, m_isSynced, m_isInstrumental, m_sourceName, m_matchedTrackInfo, m_currentLyricsId);

    emit lyricsChanged();
    emit currentLineIndexChanged();
}

void LyricsManager::resetSyncOffset()
{
    if (m_offsetMs != 0) {
        adjustSyncOffset(-m_offsetMs);
    }
}

void LyricsManager::rejectCurrentLyrics()
{
    if (m_currentLyricsId > 0) {
        m_rejectedIds.insert(m_currentLyricsId);
    }

    m_hasLyrics = false;
    m_isSynced = false;
    m_isInstrumental = false;
    m_linesVariant.clear();
    m_parsedLines.clear();
    m_plainLyrics.clear();
    m_rawLyricsContent.clear();

    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    saveToAppCache(cacheKey, QString(), false, false, QString(), QString(), -1);

    if (!m_searchResults.isEmpty()) {
        m_statusText = QStringLiteral("Текст отклонён. Выберите подходящий вариант:");
    } else {
        m_statusText = QStringLiteral("Текст отклонён. Запуск поиска вариантов...");
        retrySearch();
    }

    emit lyricsChanged();
    emit statusTextChanged();
    emit currentLineIndexChanged();
}

void LyricsManager::selectSearchResult(int index)
{
    if (index < 0 || index >= m_searchResults.size()) {
        return;
    }

    const QVariantMap item = m_searchResults.at(index).toMap();
    const int id = item.value(QStringLiteral("id")).toInt();
    const bool isInst = item.value(QStringLiteral("isInstrumental")).toBool();
    const QString synced = item.value(QStringLiteral("syncedLyrics")).toString();
    const QString plain = item.value(QStringLiteral("plainLyrics")).toString();
    const QString matchedInfo = item.value(QStringLiteral("matchedInfo")).toString();
    const QString source = item.value(QStringLiteral("source")).toString();
    const QString isrc = item.value(QStringLiteral("isrc")).toString();

    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);

    if (!isrc.isEmpty()) {
        m_isLoading = true;
        m_statusText = QStringLiteral("Загрузка караоке Apple Music...");
        emit isLoadingChanged();
        emit statusTextChanged();

        QUrl ttmlUrl(QStringLiteral("https://lrc.red/s/%1.ttml").arg(isrc));
        QNetworkRequest ttmlReq(ttmlUrl);
        ttmlReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/1.0 (Windows; +https://github.com/player)"));
        ttmlReq.setTransferTimeout(5000);

        QNetworkReply *ttmlReply = m_networkManager->get(ttmlReq);
        m_currentReply = ttmlReply;
        QPointer<LyricsManager> self(this);

        connect(ttmlReply, &QNetworkReply::finished, this, [self, ttmlReply, cacheKey, matchedInfo, id]() {
            if (!self || !ttmlReply) return;
            ttmlReply->deleteLater();
            self->m_isLoading = false;
            emit self->isLoadingChanged();
            if (ttmlReply->error() == QNetworkReply::NoError) {
                const QString ttmlContent = QString::fromUtf8(ttmlReply->readAll());
                QList<LyricLineEntry> ttmlLines;
                if (parseTtmlString(ttmlContent, ttmlLines) && !ttmlLines.isEmpty()) {
                    self->saveToAppCache(cacheKey, ttmlContent, true, false, QStringLiteral("lrc.red (Apple Music)"), matchedInfo, id);
                    self->applyLyrics(ttmlContent, true, false, QStringLiteral("lrc.red (Apple Music)"), matchedInfo, id);
                    if (self->hasLocalLrcFile()) {
                        self->saveLrcBesideTrack();
                    }
                    self->showNotification(QStringLiteral("Караоке Apple Music успешно применено"), false);
                } else {
                    self->showNotification(QStringLiteral("Не удалось прочитать караоке из Apple Music"), true);
                }
            } else {
                self->showNotification(QStringLiteral("Ошибка загрузки караоке из Apple Music"), true);
            }
        });
        return;
    }

    if (isInst) {
        saveToAppCache(cacheKey, QString(), false, true, QStringLiteral("LRCLIB (вручную)"), matchedInfo, id);
        applyLyrics(QString(), false, true, QStringLiteral("LRCLIB (вручную)"), matchedInfo, id);
    } else if (!synced.trimmed().isEmpty()) {
        saveToAppCache(cacheKey, synced, true, false, QStringLiteral("LRCLIB (вручную)"), matchedInfo, id);
        applyLyrics(synced, true, false, QStringLiteral("LRCLIB (вручную)"), matchedInfo, id);
        if (hasLocalLrcFile()) {
            saveLrcBesideTrack();
        }
    } else if (!plain.trimmed().isEmpty()) {
        saveToAppCache(cacheKey, plain, false, false, QStringLiteral("LRCLIB (вручную, без синхронизации)"), matchedInfo, id);
        applyLyrics(plain, false, false, QStringLiteral("LRCLIB (вручную, без синхронизации)"), matchedInfo, id);
        if (hasLocalLrcFile()) {
            saveLrcBesideTrack();
        }
    }
    showNotification(QStringLiteral("Текст песни успешно применён"), false);
}

void LyricsManager::updatePosition(qint64 positionMs)
{
    if (!m_isSynced || m_parsedLines.isEmpty()) {
        return;
    }

    int activeIndex = -1;
    for (int i = 0; i < m_parsedLines.size(); ++i) {
        if (m_parsedLines.at(i).timeMs <= positionMs) {
            activeIndex = i;
        } else {
            break;
        }
    }

    if (activeIndex != m_currentLineIndex) {
        m_currentLineIndex = activeIndex;
        emit currentLineIndexChanged();
    }
}

bool LyricsManager::isInstrumentalLineText(const QString &text)
{
    const QString trimmed = text.trimmed();
    if (trimmed.isEmpty()) {
        return true;
    }
    // Быстрая проверка на частые обозначения проигрыша или многоточия
    if (trimmed == QStringLiteral("...") || trimmed == QStringLiteral("…") ||
        trimmed == QStringLiteral("..") || trimmed == QStringLiteral("....") ||
        trimmed == QStringLiteral(". . .") || trimmed == QStringLiteral(". . . .") ||
        trimmed == QStringLiteral("♪ ♪ ♪") || trimmed == QStringLiteral("♪") ||
        trimmed == QStringLiteral("♫") || trimmed == QStringLiteral("♫ ♫") ||
        trimmed == QStringLiteral("//") || trimmed == QStringLiteral("/") ||
        trimmed == QStringLiteral("---") || trimmed == QStringLiteral("--") || trimmed == QStringLiteral("-") ||
        trimmed.compare(QStringLiteral("[instrumental]"), Qt::CaseInsensitive) == 0 ||
        trimmed.compare(QStringLiteral("(instrumental)"), Qt::CaseInsensitive) == 0 ||
        trimmed.compare(QStringLiteral("instrumental"), Qt::CaseInsensitive) == 0) {
        return true;
    }

    // Проверяем, состоит ли строка исключительно из точек, пробелов, многоточий или нот
    bool onlyPauseChars = true;
    int dotOrNoteCount = 0;
    for (const QChar &ch : trimmed) {
        const ushort u = ch.unicode();
        if (ch == QLatin1Char('.') || u == 0x2026 /* … */ ||
            u == 0x266A /* ♪ */ || u == 0x266B /* ♫ */ ||
            u == 0x266C /* ♬ */ || u == 0x2669 /* ♩ */) {
            dotOrNoteCount++;
        } else if (!ch.isSpace() && ch != QLatin1Char('-') && ch != QLatin1Char('~') && ch != QLatin1Char('/') && ch != QLatin1Char('\\')) {
            onlyPauseChars = false;
            break;
        }
    }

    if (onlyPauseChars && dotOrNoteCount >= 1) {
        return true;
    }

    return false;
}


bool LyricsManager::isInstrumentalTrack(const QString &filePath, const QString &artist, const QString &title) const
{
    Q_UNUSED(artist);
    static const QRegularExpression instTitleRx(
        QStringLiteral(R"([\(\[\{](?:instrumental|karaoke|no vocals?|off vocal|минусовка|инструментал)[\)\]\}]|\b(?:instrumental|karaoke)\s+version\b|\s*-\s*(?:instrumental|karaoke)\b)"),
        QRegularExpression::CaseInsensitiveOption
    );
    if (title.contains(instTitleRx)) {
        return true;
    }

    const QString fileName = QFileInfo(filePath).fileName();
    if (fileName.contains(instTitleRx)) {
        return true;
    }

    return false;
}

void LyricsManager::setInstrumental(bool instrumental)
{
    if (m_currentTitle.isEmpty()) {
        return;
    }

    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);

    if (instrumental) {
        if (!cacheKey.isEmpty()) m_forcedNonInstrumentalKeys.remove(cacheKey);
        if (!m_currentFilePath.isEmpty()) m_forcedNonInstrumentalKeys.remove(m_currentFilePath);
        saveForcedNonInstrumental();

        abortCurrentReply();
        if (m_debounceTimer) m_debounceTimer->stop();
        if (m_retryTimer) m_retryTimer->stop();

        const QString matchedInfo = QStringLiteral("%1 — %2").arg(m_currentArtist, m_currentTitle);
        saveToAppCache(cacheKey, QString(), false, true, QStringLiteral("Пользователь (инструментал)"), matchedInfo, -1);
        applyLyrics(QString(), false, true, QStringLiteral("Инструментальный трек"), matchedInfo, -1);
        showNotification(QStringLiteral("Трек отмечен как инструментальный"), false);
    } else {
        if (!cacheKey.isEmpty()) m_forcedNonInstrumentalKeys.insert(cacheKey);
        if (!m_currentFilePath.isEmpty()) m_forcedNonInstrumentalKeys.insert(m_currentFilePath);
        saveForcedNonInstrumental();

        deleteAndReSearch();
        showNotification(QStringLiteral("Отметка инструментала снята, поиск текстов возобновлен"), false);
    }
}

bool LyricsManager::isForcedNonInstrumental(const QString &cacheKey, const QString &filePath) const
{
    return (!cacheKey.isEmpty() && m_forcedNonInstrumentalKeys.contains(cacheKey)) ||
           (!filePath.isEmpty() && m_forcedNonInstrumentalKeys.contains(filePath));
}

void LyricsManager::saveForcedNonInstrumental()
{
    QSettings settings;
    settings.setValue(QStringLiteral("lyrics/forcedNonInstrumental"), QStringList(m_forcedNonInstrumentalKeys.values()));
}

void LyricsManager::unmarkInstrumentalAndSearch()
{
    setInstrumental(false);
}

void LyricsManager::unmarkTrackInstrumental(const QString &filePath, const QString &artist, const QString &title)
{
    if (filePath.isEmpty() && title.isEmpty()) {
        return;
    }

    if (!filePath.isEmpty()) {
        m_forcedNonInstrumentalKeys.insert(filePath);
    }

    // Удаляем из кэша приложения для различных распространенных длительностей
    const QList<int> sampleDurations = { -1, 0, 180, 200, 240, 270, 300, 360, 400 };
    for (int durSec : sampleDurations) {
        const QString k = calculateCacheKey(filePath, artist, title, QString(), durSec);
        if (!k.isEmpty()) {
            m_forcedNonInstrumentalKeys.insert(k);
            const QString cachePath = getAppCacheDir() + QLatin1Char('/') + k + QStringLiteral(".json");
            QFile::remove(cachePath);
        }
    }
    saveForcedNonInstrumental();

    // Если этот трек играет прямо сейчас — мгновенно перезапускаем онлайн-поиск
    if (m_currentFilePath == filePath || (!title.isEmpty() && m_currentTitle.compare(title, Qt::CaseInsensitive) == 0)) {
        unmarkInstrumentalAndSearch();
    }
}

void LyricsManager::toggleInstrumental()
{
    setInstrumental(!m_isInstrumental);
}

static qint64 parseTtmlTimestamp(const QString &str)
{
    // Поддерживает "0.020", "21.145", "6:48.480", "01:23.456"
    if (str.isEmpty()) return 0;
    if (str.contains(QLatin1Char(':'))) {
        const QStringList parts = str.split(QLatin1Char(':'));
        if (parts.size() == 2) {
            const qint64 min = parts[0].toLongLong();
            const double sec = parts[1].toDouble();
            return min * 60000 + static_cast<qint64>(sec * 1000.0);
        }
    }
    return static_cast<qint64>(str.toDouble() * 1000.0);
}

bool LyricsManager::parseTtmlString(const QString &ttmlContent, QList<LyricLineEntry> &outLines)
{
    outLines.clear();
    if (ttmlContent.trimmed().isEmpty()) return false;

    // Регулярные выражения для поиска строк <p begin="..." end="...">...</p>
    // и слов <span begin="..." end="...">текст</span>
    static const QRegularExpression pRegex(QStringLiteral("<p\\s+begin=\"([^\"]+)\"\\s+end=\"([^\"]+)\"[^>]*>(.*?)</p>"), QRegularExpression::DotMatchesEverythingOption);
    static const QRegularExpression spanRegex(QStringLiteral("<span\\s+begin=\"([^\"]+)\"\\s+end=\"([^\"]+)\"[^>]*>([^<]*)</span>"));

    auto pMatches = pRegex.globalMatch(ttmlContent);
    while (pMatches.hasNext()) {
        auto pMatch = pMatches.next();
        const QString pBeginStr = pMatch.captured(1);
        const QString pEndStr = pMatch.captured(2);
        const QString pInner = pMatch.captured(3);

        const qint64 lineStartMs = parseTtmlTimestamp(pBeginStr);
        const qint64 lineEndMs = parseTtmlTimestamp(pEndStr);

        LyricLineEntry line;
        line.baseTimeMs = lineStartMs;
        line.timeMs = lineStartMs;
        line.endTimeMs = lineEndMs;

        auto spanMatches = spanRegex.globalMatch(pInner);
        QString fullLineText;
        while (spanMatches.hasNext()) {
            auto spanMatch = spanMatches.next();
            const QString sBeginStr = spanMatch.captured(1);
            const QString sEndStr = spanMatch.captured(2);
            QString wordText = spanMatch.captured(3).trimmed();

            // Очистка XML мнемоник
            wordText.replace(QStringLiteral("&apos;"), QStringLiteral("'"));
            wordText.replace(QStringLiteral("&quot;"), QStringLiteral("\""));
            wordText.replace(QStringLiteral("&amp;"), QStringLiteral("&"));
            wordText.replace(QStringLiteral("&lt;"), QStringLiteral("<"));
            wordText.replace(QStringLiteral("&gt;"), QStringLiteral(">"));

            if (wordText.isEmpty()) continue;

            LyricWordEntry word;
            word.startTimeMs = parseTtmlTimestamp(sBeginStr);
            word.endTimeMs = parseTtmlTimestamp(sEndStr);
            word.word = wordText;
            line.words.append(word);

            if (!fullLineText.isEmpty()) fullLineText += QLatin1Char(' ');
            fullLineText += wordText;
        }

        if (line.words.isEmpty()) {
            QString plain = pInner;
            plain.remove(QRegularExpression(QStringLiteral("<[^>]*>")));
            plain.replace(QStringLiteral("&apos;"), QStringLiteral("'"));
            plain.replace(QStringLiteral("&quot;"), QStringLiteral("\""));
            plain.replace(QStringLiteral("&amp;"), QStringLiteral("&"));
            plain.replace(QStringLiteral("&lt;"), QStringLiteral("<"));
            plain.replace(QStringLiteral("&gt;"), QStringLiteral(">"));
            plain = plain.trimmed();
            if (!plain.isEmpty()) {
                line.text = plain;
                outLines.append(line);
            }
        } else {
            line.text = fullLineText;
            outLines.append(line);
        }
    }

    return !outLines.isEmpty();
}

bool LyricsManager::parseLrcString(const QString &content, QList<LyricLineEntry> &outLines, qint64 &outLrcOffsetMs)
{
    outLines.clear();
    outLrcOffsetMs = 0;

    if (content.trimmed().isEmpty()) {
        return false;
    }

    static const QRegularExpression offsetRx(
        QStringLiteral(R"(\[offset:\s*([+-]?\d+)\s*\])"),
        QRegularExpression::CaseInsensitiveOption
    );

    static const QRegularExpression timeRx(
        QStringLiteral(R"(\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\])")
    );

    const QStringList rawLines = content.split(QLatin1Char('\n'));

    for (const QString &rawLine : rawLines) {
        const QString line = rawLine.trimmed();
        if (line.isEmpty()) {
            continue;
        }

        const auto offsetMatch = offsetRx.match(line);
        if (offsetMatch.hasMatch()) {
            outLrcOffsetMs = offsetMatch.captured(1).toLongLong();
            continue;
        }

        QList<qint64> timestamps;
        auto iterator = timeRx.globalMatch(line);
        while (iterator.hasNext()) {
            const auto match = iterator.next();
            const qint64 minutes = match.captured(1).toLongLong();
            const qint64 seconds = match.captured(2).toLongLong();
            qint64 fractionMs = 0;
            if (match.lastCapturedIndex() >= 3 && !match.captured(3).isEmpty()) {
                const QString fracStr = match.captured(3);
                if (fracStr.length() == 1) {
                    fractionMs = fracStr.toLongLong() * 100;
                } else if (fracStr.length() == 2) {
                    fractionMs = fracStr.toLongLong() * 10;
                } else {
                    fractionMs = fracStr.left(3).toLongLong();
                }
            }
            timestamps.append(minutes * 60000 + seconds * 1000 + fractionMs);
        }

        if (timestamps.isEmpty()) {
            continue;
        }

        QString text = line;
        text.remove(timeRx);
        text = text.trimmed();

        const bool isInst = isInstrumentalLineText(text);

        for (qint64 ts : timestamps) {
            LyricLineEntry entry;
            entry.baseTimeMs = ts;
            entry.timeMs = ts;
            entry.text = (isInst && text.isEmpty()) ? QStringLiteral("♪ ♪ ♪") : text;
            entry.isInstrumental = isInst;
            outLines.append(entry);
        }
    }

    if (outLines.isEmpty()) {
        return false;
    }

    if (outLrcOffsetMs != 0) {
        for (auto &entry : outLines) {
            entry.timeMs += outLrcOffsetMs;
            if (entry.timeMs < 0) entry.timeMs = 0;
        }
    }

    // Сортировка строк в хронологическом порядке
    std::sort(outLines.begin(), outLines.end(), [](const LyricLineEntry &a, const LyricLineEntry &b) {
        if (a.timeMs != b.timeMs) {
            return a.timeMs < b.timeMs;
        }
        return a.baseTimeMs < b.baseTimeMs;
    });

    // Расчет пословных таймингов для строк караоке
    computeWordTimings(outLines);

    return true;
}

void LyricsManager::computeWordTimings(QList<LyricLineEntry> &lines)
{
    // Регулярное выражение для инлайн-тегов Enhanced LRC: <mm:ss.xx> или <mm:ss:xx>
    static const QRegularExpression inlineWordRx(
        QStringLiteral(R"(<(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?>)")
    );
    // Регулярное выражение для очистки от любых угловых тегов
    static const QRegularExpression anyTagRx(QStringLiteral(R"(<[^>]+>)"));

    // Гласные буквы (русские и латинские) для точного расчета слогов
    static const QString vowels = QStringLiteral("aeiouyAEIOUYаеёиоуыэюяАЕЁИОУЫЭЮЯ");

    for (int i = 0; i < lines.size(); ++i) {
        auto &lineEntry = lines[i];
        lineEntry.words.clear();

        // Если строка является инструментальным проигрышем (пауза, "..." или пустая строка),
        // не генерируем пословные тайминги, а продлеваем отображение до следующей строки
        if (lineEntry.isInstrumental || isInstrumentalLineText(lineEntry.text) || lineEntry.text.trimmed().isEmpty()) {
            lineEntry.isInstrumental = true;
            if (lineEntry.text.trimmed().isEmpty()) {
                lineEntry.text = QStringLiteral("♪ ♪ ♪");
            }
            if (i + 1 < lines.size()) {
                lineEntry.endTimeMs = lines[i + 1].timeMs;
            } else {
                lineEntry.endTimeMs = lineEntry.timeMs + 3000;
            }
            continue;
        }

        const qint64 lineStart = lineEntry.timeMs;
        const qint64 lineOffset = lineEntry.timeMs - lineEntry.baseTimeMs;

        // 1. Проверяем, содержит ли строка пословные тайминги Enhanced LRC (<00:12.34>слово)
        QList<QRegularExpressionMatch> matches;
        auto it = inlineWordRx.globalMatch(lineEntry.text);
        while (it.hasNext()) {
            matches.append(it.next());
        }

        if (!matches.isEmpty()) {
            // Если перед первой временной меткой есть начальное слово без тега
            if (matches[0].capturedStart() > 0) {
                QString preWord = lineEntry.text.left(matches[0].capturedStart()).trimmed();
                preWord.remove(anyTagRx);
                if (!preWord.isEmpty()) {
                    const auto &firstM = matches[0];
                    const qint64 fMin = firstM.captured(1).toLongLong();
                    const qint64 fSec = firstM.captured(2).toLongLong();
                    qint64 fFrac = 0;
                    if (firstM.lastCapturedIndex() >= 3 && !firstM.captured(3).isEmpty()) {
                        const QString s = firstM.captured(3);
                        if (s.length() == 1) fFrac = s.toLongLong() * 100;
                        else if (s.length() == 2) fFrac = s.toLongLong() * 10;
                        else fFrac = s.left(3).toLongLong();
                    }
                    const qint64 firstWordStart = qMax<qint64>(0, fMin * 60000 + fSec * 1000 + fFrac + lineOffset);
                    LyricWordEntry preEntry;
                    preEntry.word = preWord;
                    preEntry.startTimeMs = qMax<qint64>(0, lineStart);
                    preEntry.endTimeMs = qMax<qint64>(preEntry.startTimeMs + 200, firstWordStart);
                    lineEntry.words.append(preEntry);
                }
            }

            for (int k = 0; k < matches.size(); ++k) {
                const auto &m = matches[k];
                const qint64 minutes = m.captured(1).toLongLong();
                const qint64 seconds = m.captured(2).toLongLong();
                qint64 fractionMs = 0;
                if (m.lastCapturedIndex() >= 3 && !m.captured(3).isEmpty()) {
                    const QString fracStr = m.captured(3);
                    if (fracStr.length() == 1) fractionMs = fracStr.toLongLong() * 100;
                    else if (fracStr.length() == 2) fractionMs = fracStr.toLongLong() * 10;
                    else fractionMs = fracStr.left(3).toLongLong();
                }
                const qint64 wordStart = qMax<qint64>(0, minutes * 60000 + seconds * 1000 + fractionMs + lineOffset);

                const int wordTextStart = m.capturedEnd();
                const int wordTextEnd = (k + 1 < matches.size()) ? matches[k + 1].capturedStart() : lineEntry.text.length();
                QString rawWord = lineEntry.text.mid(wordTextStart, wordTextEnd - wordTextStart).trimmed();
                rawWord.remove(anyTagRx);
                rawWord.replace(QStringLiteral("&apos;"), QStringLiteral("'"))
                       .replace(QStringLiteral("&#x27;"), QStringLiteral("'"))
                       .replace(QStringLiteral("&quot;"), QStringLiteral("\""))
                       .replace(QStringLiteral("&amp;"), QStringLiteral("&"));

                if (rawWord.isEmpty()) {
                    continue;
                }

                qint64 wordEnd = 0;
                if (k + 1 < matches.size()) {
                    const auto &nextM = matches[k + 1];
                    const qint64 nMin = nextM.captured(1).toLongLong();
                    const qint64 nSec = nextM.captured(2).toLongLong();
                    qint64 nFrac = 0;
                    if (nextM.lastCapturedIndex() >= 3 && !nextM.captured(3).isEmpty()) {
                        const QString s = nextM.captured(3);
                        if (s.length() == 1) nFrac = s.toLongLong() * 100;
                        else if (s.length() == 2) nFrac = s.toLongLong() * 10;
                        else nFrac = s.left(3).toLongLong();
                    }
                    wordEnd = qMax<qint64>(0, nMin * 60000 + nSec * 1000 + nFrac + lineOffset);
                } else {
                    wordEnd = wordStart + 600;
                }

                if (wordEnd <= wordStart) {
                    wordEnd = wordStart + 250;
                }

                LyricWordEntry wordEntry;
                wordEntry.word = rawWord;
                wordEntry.startTimeMs = wordStart;
                wordEntry.endTimeMs = wordEnd;
                lineEntry.words.append(wordEntry);
            }

            if (!lineEntry.words.isEmpty()) {
                lineEntry.endTimeMs = lineEntry.words.last().endTimeMs;
                QString clean = lineEntry.text;
                clean.remove(anyTagRx);
                lineEntry.text = clean.simplified();
                continue;
            }
        }

        // 2. Если пословных меток в файле нет: интеллектуальный расчёт таймингов
        QString cleanText = lineEntry.text;
        cleanText.remove(anyTagRx);
        lineEntry.text = cleanText.simplified();

        const QStringList wordTokens = lineEntry.text.split(QRegularExpression(QStringLiteral(R"(\s+)")), Qt::SkipEmptyParts);
        if (wordTokens.isEmpty()) {
            lineEntry.endTimeMs = lineStart + 2000;
            continue;
        }

        // Расчёт слогов и веса каждого слова
        QList<qint64> wordBaseDurs;
        wordBaseDurs.reserve(wordTokens.size());
        qint64 totalEstimatedDur = 0;

        for (const QString &tok : wordTokens) {
            int syllables = 0;
            for (const QChar &ch : tok) {
                if (vowels.contains(ch)) {
                    syllables++;
                }
            }
            if (syllables == 0) {
                syllables = qMax(1, tok.length() / 3);
            }

            // Базовая скорость вокала: ~180-200 мс на слог
            qint64 dur = syllables * 190;
            if (tok.length() <= 2) {
                dur = qMin<qint64>(dur, 150); // короткие предлоги "to", "in", "и", "в"
            } else if (tok.length() > 6) {
                dur += 60;
            }

            // Дополнительная задержка на знаках препинания (естественные паузы в фразе)
            if (tok.endsWith(QLatin1Char(',')) || tok.endsWith(QLatin1Char(';')) || tok.endsWith(QLatin1Char('-'))) {
                dur += 160;
            } else if (tok.endsWith(QLatin1Char('.')) || tok.endsWith(QLatin1Char('!')) || tok.endsWith(QLatin1Char('?'))) {
                dur += 260;
            }

            wordBaseDurs.append(dur);
            totalEstimatedDur += dur;
        }

        // Определение реального окна пения строки (с учётом дыхательных пауз)
        qint64 lineEnd = lineStart + totalEstimatedDur;
        if (i + 1 < lines.size()) {
            const qint64 nextStart = lines[i + 1].timeMs;
            const qint64 gap = nextStart - lineStart;
            if (gap > 0) {
                if (gap <= totalEstimatedDur + 150) {
                    // Быстрый вокал (рэп / плотный куплет): строка занимает окно за вычетом микро-паузы для вдоха
                    lineEnd = lineStart + qMax<qint64>(250, gap - 60);
                } else {
                    // Естественный темп фразы: слова звучат столько, сколько требуется по слогам (+280 мс на затухание)
                    const qint64 naturalSingTime = totalEstimatedDur + 280;
                    // Оставляем обязательную дыхательную паузу перед началом следующей строки (минимум 250 мс)
                    const qint64 maxAllowedSingTime = qMax<qint64>(300, gap - 250);
                    lineEnd = lineStart + qBound<qint64>(300, naturalSingTime, maxAllowedSingTime);
                }
            }
        } else {
            lineEnd = lineStart + qMax<qint64>(1500, totalEstimatedDur + 300);
        }

        lineEntry.endTimeMs = lineEnd;

        // Распределяем длительность пропорционально слоговому весу каждого слова
        const qint64 actualDur = qMax<qint64>(200, lineEnd - lineStart);
        qint64 curWordStart = lineStart;

        for (int k = 0; k < wordTokens.size(); ++k) {
            const qint64 wDur = (actualDur * wordBaseDurs[k]) / qMax<qint64>(1, totalEstimatedDur);
            const qint64 wEnd = (k == wordTokens.size() - 1) ? lineEnd : (curWordStart + wDur);

            LyricWordEntry wordEntry;
            wordEntry.word = wordTokens[k];
            wordEntry.startTimeMs = curWordStart;
            wordEntry.endTimeMs = wEnd;
            lineEntry.words.append(wordEntry);

            curWordStart = wEnd;
        }
    }
}

void LyricsManager::insertInstrumentalBreaks(QList<LyricLineEntry> &lines, qint64 totalDurationMs)
{
    if (lines.isEmpty()) {
        return;
    }

    // Минимальная пауза без слов (3 секунды) для отображения анимированного проигрыша
    constexpr qint64 kMinBreakMs = 3000;
    QList<LyricLineEntry> result;
    result.reserve(lines.size() + 16);

    // 1. Проверяем вступление (интро) до первой вокальной строки
    const auto &firstLine = lines.first();
    if (!firstLine.isInstrumental && !isInstrumentalLineText(firstLine.text) && firstLine.timeMs >= kMinBreakMs) {
        LyricLineEntry introBreak;
        introBreak.baseTimeMs = 0;
        introBreak.timeMs = 0;
        introBreak.endTimeMs = firstLine.timeMs;
        introBreak.text = QStringLiteral("♪ ♪ ♪");
        introBreak.isInstrumental = true;
        result.append(introBreak);
    }

    // 2. Проверяем паузы между вокальными строками
    for (int i = 0; i < lines.size(); ++i) {
        result.append(lines.at(i));

        if (i + 1 < lines.size()) {
            const auto &curLine = lines.at(i);
            const auto &nextLine = lines.at(i + 1);

            // Если текущая или следующая строка уже инструментальная (например, строка с "..." в LRC или пустая),
            // не вставляем дополнительный искусственный проигрыш
            if (curLine.isInstrumental || isInstrumentalLineText(curLine.text) ||
                nextLine.isInstrumental || isInstrumentalLineText(nextLine.text)) {
                continue;
            }

            // Время окончания пения текущей строки
            qint64 singEnd = curLine.endTimeMs;
            if (singEnd <= curLine.timeMs) {
                // Оцениваем длительность вокала на основе текста строки: ~75 мс на символ, от 1.5 до 4.5 с
                const qint64 rawDuration = static_cast<qint64>(curLine.text.length()) * 75;
                const qint64 estimatedDuration = qBound(qint64(1500), rawDuration, qint64(4500));
                singEnd = curLine.timeMs + estimatedDuration;
            }

            // Если до начала следующей строки остаётся пауза не менее kMinBreakMs (3 с)
            if (nextLine.timeMs - singEnd >= kMinBreakMs) {
                LyricLineEntry interludeBreak;
                interludeBreak.baseTimeMs = singEnd;
                interludeBreak.timeMs = singEnd;
                interludeBreak.endTimeMs = nextLine.timeMs;
                interludeBreak.text = QStringLiteral("♪ ♪ ♪");
                interludeBreak.isInstrumental = true;
                result.append(interludeBreak);
            }
        }
    }

    // 3. Проверяем концовку трека (аутро), если известна общая длительность
    if (totalDurationMs > 0 && !result.isEmpty()) {
        const auto &lastLine = result.last();
        if (!lastLine.isInstrumental && !isInstrumentalLineText(lastLine.text)) {
            qint64 lastEnd = lastLine.endTimeMs;
            if (lastEnd <= lastLine.timeMs) {
                const qint64 rawDuration = static_cast<qint64>(lastLine.text.length()) * 75;
                const qint64 estimatedDuration = qBound(qint64(1500), rawDuration, qint64(4500));
                lastEnd = lastLine.timeMs + estimatedDuration;
            }

            if (totalDurationMs - lastEnd >= kMinBreakMs) {
                LyricLineEntry outroBreak;
                outroBreak.baseTimeMs = lastEnd;
                outroBreak.timeMs = lastEnd;
                outroBreak.endTimeMs = totalDurationMs;
                outroBreak.text = QStringLiteral("♪ ♪ ♪");
                outroBreak.isInstrumental = true;
                result.append(outroBreak);
            }
        }
    }

    // 4. Очищаем от возможных повторных пустых/инструментальных строк подряд
    QList<LyricLineEntry> cleanResult;
    cleanResult.reserve(result.size());
    for (const auto &entry : result) {
        if (!cleanResult.isEmpty()) {
            const auto &prev = cleanResult.last();
            if ((prev.isInstrumental || isInstrumentalLineText(prev.text)) &&
                (entry.isInstrumental || isInstrumentalLineText(entry.text))) {
                cleanResult.last().endTimeMs = qMax(cleanResult.last().endTimeMs, entry.endTimeMs);
                continue;
            }
        }
        cleanResult.append(entry);
    }

    lines = std::move(cleanResult);
}

QString LyricsManager::formatKaraokeLineHtml(int lineIndex,
                                             qint64 currentPosMs,
                                             const QColor &accentColor,
                                             const QColor &primaryColor,
                                             const QColor &dimColor) const
{
    if (lineIndex < 0 || lineIndex >= m_parsedLines.size()) {
        return QString();
    }

    const auto &lineEntry = m_parsedLines.at(lineIndex);
    if (lineEntry.isInstrumental || isInstrumentalLineText(lineEntry.text)) {
        return QString();
    }
    if (lineEntry.words.isEmpty()) {
        return lineEntry.text.toHtmlEscaped();
    }

    const QString accentHex = accentColor.isValid() ? accentColor.name() : QStringLiteral("#64b5f6");
    const QString primaryHex = primaryColor.isValid() ? primaryColor.name() : QStringLiteral("#ffffff");
    const QString dimHex = dimColor.isValid()
        ? (dimColor.alpha() < 255 ? dimColor.name(QColor::HexArgb) : dimColor.name())
        : QStringLiteral("#888888");

    const QColor effectiveAccent = accentColor.isValid() ? accentColor : QColor(QStringLiteral("#64b5f6"));
    const QColor effectiveDim = dimColor.isValid() ? dimColor : QColor(QStringLiteral("#888888"));

    QString html;
    html.reserve(lineEntry.text.length() * 6 + 128);

    for (int i = 0; i < lineEntry.words.size(); ++i) {
        const auto &w = lineEntry.words.at(i);
        const bool isCurrentWord = (currentPosMs >= w.startTimeMs && currentPosMs < w.endTimeMs);
        const bool isPastWord = (currentPosMs >= w.endTimeMs);

        const QString escapedWord = w.word.toHtmlEscaped();

        if (isCurrentWord) {
            // Текущее звучащее слово: плавное посимвольное наполнение караоке
            const qint64 wordDur = w.endTimeMs - w.startTimeMs;
            const qint64 elapsedInWord = currentPosMs - w.startTimeMs;
            const double progress = (wordDur > 0)
                ? qBound(0.0, static_cast<double>(elapsedInWord) / static_cast<double>(wordDur), 1.0)
                : 1.0;

            const int charCount = w.word.length();
            if (charCount <= 0) {
                // Пустое слово
            } else if (progress >= 1.0) {
                // Слово завершило вокальное наполнение в текущем кадре
                html.append(QStringLiteral("<font color=\"%1\"><b>%2</b></font>").arg(accentHex, escapedWord));
            } else {
                // Плавное продвижение по буквам слова:
                // Буквы левее активной — уже подсвечены акцентным цветом альбома
                // Активная буква — плавно интерполируется по цвету (dimColor -> accentColor)
                // Буквы правее активной — ещё ожидают своей очереди (dimColor)
                const double charPos = progress * static_cast<double>(charCount);
                const int activeCharIndex = qBound(0, static_cast<int>(std::floor(charPos)), charCount - 1);
                const double subProgress = qBound(0.0, charPos - static_cast<double>(activeCharIndex), 1.0);

                // 1. Уже подсвеченная часть слова
                if (activeCharIndex > 0) {
                    const QString litPart = w.word.left(activeCharIndex).toHtmlEscaped();
                    html.append(QStringLiteral("<font color=\"%1\"><b>%2</b></font>").arg(accentHex, litPart));
                }

                // 2. Текущая переходная буква с интерполяцией оттенка
                int activeCharLen = 1;
                if (w.word.at(activeCharIndex).isHighSurrogate() && activeCharIndex + 1 < charCount) {
                    activeCharLen = 2;
                }
                const QString activeCharEscaped = w.word.mid(activeCharIndex, activeCharLen).toHtmlEscaped();

                const int r = static_cast<int>(effectiveDim.red() + (effectiveAccent.red() - effectiveDim.red()) * subProgress);
                const int g = static_cast<int>(effectiveDim.green() + (effectiveAccent.green() - effectiveDim.green()) * subProgress);
                const int b = static_cast<int>(effectiveDim.blue() + (effectiveAccent.blue() - effectiveDim.blue()) * subProgress);
                const int a = static_cast<int>(effectiveDim.alpha() + (effectiveAccent.alpha() - effectiveDim.alpha()) * subProgress);
                const QColor transColor = QColor::fromRgb(qBound(0, r, 255), qBound(0, g, 255), qBound(0, b, 255), qBound(0, a, 255));
                const QString transHex = (transColor.alpha() < 255) ? transColor.name(QColor::HexArgb) : transColor.name();

                html.append(QStringLiteral("<font color=\"%1\"><b>%2</b></font>").arg(transHex, activeCharEscaped));

                // 3. Оставшаяся часть слова (приглушённый цвет)
                if (activeCharIndex + activeCharLen < charCount) {
                    const QString unlitPart = w.word.mid(activeCharIndex + activeCharLen).toHtmlEscaped();
                    html.append(QStringLiteral("<font color=\"%1\">%2</font>").arg(dimHex, unlitPart));
                }
            }
        } else if (isPastWord) {
            // Уже спетое слово: яркий цвет основного текста
            html.append(QStringLiteral("<font color=\"%1\"><b>%2</b></font>").arg(primaryHex, escapedWord));
        } else {
            // Предстоящее слово: полупрозрачный/приглушенный цвет
            html.append(QStringLiteral("<font color=\"%1\">%2</font>").arg(dimHex, escapedWord));
        }

        if (i < lineEntry.words.size() - 1) {
            html.append(QLatin1Char(' '));
        }
    }

    return html;
}

void LyricsManager::rebuildLinesVariant()
{
    m_linesVariant.clear();
    m_linesVariant.reserve(m_parsedLines.size());
    for (const auto &item : m_parsedLines) {
        const bool isInst = item.isInstrumental || isInstrumentalLineText(item.text) || item.text.trimmed().isEmpty();
        QVariantMap map;
        map.insert(QStringLiteral("time"), item.timeMs);
        map.insert(QStringLiteral("endTime"), item.endTimeMs);
        map.insert(QStringLiteral("text"), (isInst && item.text.trimmed().isEmpty()) ? QStringLiteral("♪ ♪ ♪") : item.text);
        map.insert(QStringLiteral("isInstrumental"), isInst);
        map.insert(QStringLiteral("translation"), item.translation);

        QVariantList wordsVariant;
        wordsVariant.reserve(item.words.size());
        for (const auto &w : item.words) {
            QVariantMap wMap;
            wMap.insert(QStringLiteral("word"), w.word);
            wMap.insert(QStringLiteral("startTime"), w.startTimeMs);
            wMap.insert(QStringLiteral("endTime"), w.endTimeMs);
            wordsVariant.append(wMap);
        }
        map.insert(QStringLiteral("words"), wordsVariant);
        m_linesVariant.append(map);
    }
}

void LyricsManager::applyLyrics(const QString &rawText,
                                bool isSynced,
                                bool isInstrumental,
                                const QString &source,
                                const QString &matchedInfo,
                                int candidateId)
{
    m_rawLyricsContent = rawText;
    m_sourceName = source;
    m_matchedTrackInfo = matchedInfo;
    m_currentLyricsId = candidateId;
    m_isLoading = false;
    m_currentLineIndex = -1;
    m_isInstrumental = isInstrumental;

    if (isInstrumental) {
        m_hasLyrics = false;
        m_isSynced = false;
        m_parsedLines.clear();
        m_linesVariant.clear();
        m_plainLyrics.clear();
        m_statusText = QStringLiteral("Инструментальный трек");
        m_failureReason = m_statusText;
        emit isLoadingChanged();
        emit lyricsChanged();
        emit statusTextChanged();
        return;
    }

    if (isSynced) {
        qint64 lrcOffset = 0;
        QList<LyricLineEntry> parsed;
        bool parseOk = false;
        if (rawText.contains(QLatin1String("<tt")) || rawText.contains(QLatin1String("<p "))) {
            parseOk = parseTtmlString(rawText, parsed);
        } else {
            parseOk = parseLrcString(rawText, parsed, lrcOffset);
        }
        if (parseOk && !parsed.isEmpty()) {
            m_parsedLines = parsed;

            if (m_offsetMs != 0) {
                for (auto &item : m_parsedLines) {
                    item.timeMs = qMax<qint64>(0, item.baseTimeMs + m_offsetMs);
                }
            }

            std::sort(m_parsedLines.begin(), m_parsedLines.end(), [](const LyricLineEntry &a, const LyricLineEntry &b) {
                return a.timeMs < b.timeMs;
            });

            computeWordTimings(m_parsedLines);
            insertInstrumentalBreaks(m_parsedLines, m_currentDurationMs);

            m_isSynced = true;
            m_hasLyrics = true;

            // Формируем чистый текст без тегов на случай необходимости
            QStringList plainLines;
            for (const auto &line : m_parsedLines) {
                if (!line.isInstrumental && !line.text.trimmed().isEmpty()) {
                    plainLines.append(line.text.trimmed());
                }
            }
            m_plainLyrics = plainLines.join(QLatin1Char('\n'));

            rebuildLinesVariant();

            m_statusText = QStringLiteral("Синхронизированный текст загружен");
            emit isLoadingChanged();
            emit lyricsChanged();
            emit currentLineIndexChanged();
            emit statusTextChanged();
            emit offsetChanged();
            return;
        }
    }

    m_isSynced = false;
    m_parsedLines.clear();
    m_linesVariant.clear();

    // Очищаем от мета-тегов в квадратных скобках [ti:...], [ar:...], [length:...] для чистого отображения
    static const QRegularExpression headerTagRx(
        QStringLiteral(R"(^\[(?:ti|ar|al|by|length|offset|re|ve):[^\]]*\]\r?\n?)"),
        QRegularExpression::CaseInsensitiveOption | QRegularExpression::MultilineOption
    );
    QString cleanPlain = rawText;
    cleanPlain.remove(headerTagRx);
    m_plainLyrics = cleanPlain.trimmed();
    m_hasLyrics = !m_plainLyrics.isEmpty();
    m_statusText = m_hasLyrics ? QStringLiteral("Текст без синхронизации") : QStringLiteral("Текст не найден");
    m_failureReason = m_hasLyrics ? QString() : m_statusText;

    emit isLoadingChanged();
    emit lyricsChanged();
    emit currentLineIndexChanged();
    emit statusTextChanged();
    emit offsetChanged();
}

void LyricsManager::handleSyncedLyricsNotFound()
{
    m_isLoading = false;
    m_isSynced = false;
    m_isInstrumental = false;

    if (!m_fallbackPlainLyrics.isEmpty()) {
        applyLyrics(m_fallbackPlainLyrics, false, false, m_fallbackSource, m_fallbackMatchedInfo);
        m_statusText = QStringLiteral("Караоке не найдено в сети. Запуск распознавания Whisper...");
        m_failureReason = QStringLiteral("В онлайн-базах нет синхронизированного караоке для этого трека");
    } else {
        m_hasLyrics = false;
        m_plainLyrics.clear();
        m_rawLyricsContent.clear();
        m_parsedLines.clear();
        m_linesVariant.clear();
        m_statusText = QStringLiteral("Текст не найден в сети. Запуск распознавания Whisper...");
        m_failureReason = QStringLiteral("Текст песни не найден ни в одной из онлайн-баз");
        emit lyricsChanged();
    }

    emit isLoadingChanged();
    emit statusTextChanged();

    if (m_autoGenerateLyrics && !m_currentFilePath.isEmpty()) {
        qDebug() << "[Lyrics] Karaoke not found online. Triggering Whisper generation for:" << m_currentFilePath;
        emit requestKaraokeGeneration(m_currentFilePath, m_currentArtist, m_currentTitle, m_fallbackPlainLyrics);
    }
}

bool LyricsManager::tryLoadBesideFile(const QString &audioPath)
{
    const QFileInfo audioInfo(audioPath);
    if (!audioInfo.exists()) {
        return false;
    }

    const QDir dir = audioInfo.absoluteDir();
    const QString baseName = audioInfo.completeBaseName();

    QStringList candidates;
    candidates << (baseName + QStringLiteral(".lrc"));
    candidates << (baseName + QStringLiteral(".txt"));

    if (!m_currentArtist.isEmpty() && !m_currentTitle.isEmpty()) {
        candidates << QStringLiteral("%1 - %2.lrc").arg(m_currentArtist, m_currentTitle);
        candidates << QStringLiteral("%1 - %2.txt").arg(m_currentArtist, m_currentTitle);
    }
    if (!m_currentTitle.isEmpty()) {
        candidates << QStringLiteral("%1.lrc").arg(m_currentTitle);
        candidates << QStringLiteral("%1.txt").arg(m_currentTitle);
    }

    candidates.removeDuplicates();

    for (const QString &candidateName : candidates) {
        const QString lrcPath = dir.filePath(candidateName);
        QFile file(lrcPath);
        if (file.exists() && file.open(QIODevice::ReadOnly | QIODevice::Text)) {
            QTextStream in(&file);
            in.setEncoding(QStringConverter::Utf8);
            const QString content = in.readAll();
            file.close();

            if (!content.trimmed().isEmpty()) {
                const QString matchedInfo = candidateName;
const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
                const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
                if (!isForcedNonInstrumental(cacheKey, m_currentFilePath) && isInstrumentalLineText(content)) {
                    applyLyrics(QString(), false, true, QStringLiteral("Локальный .lrc (инструментал)"), matchedInfo);
                    saveToAppCache(cacheKey, QString(), false, true, QStringLiteral("Локальный .lrc (инструментал)"), matchedInfo, -1);
                    return true;
                }
                applyLyrics(content, true, false, QStringLiteral("Локальный .lrc"), matchedInfo);

                // Сохраняем в кэш приложения, чтобы в следующий раз было доступно мгновенно
                saveToAppCache(cacheKey, content, m_isSynced, false, QStringLiteral("Локальный .lrc"), matchedInfo, -1);
                return true;
            }
        }
    }

    return false;
}

bool LyricsManager::tryLoadFromTags(const QString &audioPath)
{
    const QFileInfo fileInfo(audioPath);
    if (!fileInfo.exists()) {
        return false;
    }

    const std::wstring widePath = QDir::toNativeSeparators(audioPath).toStdWString();
    const TagLib::FileName fileName(widePath.c_str());
    const QString ext = fileInfo.suffix().toLower();

    QString extractedLyrics;
    QString tagType;

    // 1. MP3 ID3v2: USLT / SYLT
    if (ext == QStringLiteral("mp3")) {
        TagLib::MPEG::File mpegFile(fileName);
        if (mpegFile.isValid() && mpegFile.ID3v2Tag()) {
            TagLib::ID3v2::Tag *tag = mpegFile.ID3v2Tag();

            const auto &syltList = tag->frameList("SYLT");
            if (!syltList.isEmpty()) {
                auto *sylt = dynamic_cast<TagLib::ID3v2::SynchronizedLyricsFrame*>(syltList.front());
                if (sylt) {
                    const auto &syncedList = sylt->synchedText();
                    QString lrcConstructed;
                    for (const auto &item : syncedList) {
                        const qint64 ms = item.time;
                        const qint64 min = ms / 60000;
                        const qint64 sec = (ms % 60000) / 1000;
                        const qint64 csec = (ms % 1000) / 10;
                        const QString lineText = QString::fromStdWString(item.text.toWString());
                        lrcConstructed += QString::asprintf("[%02lld:%02lld.%02lld]%s\n", min, sec, csec, qPrintable(lineText));
                    }
                    if (!lrcConstructed.trimmed().isEmpty()) {
                        extractedLyrics = lrcConstructed;
                        tagType = QStringLiteral("ID3v2 (SYLT)");
                    }
                }
            }

            if (extractedLyrics.isEmpty()) {
                const auto &usltList = tag->frameList("USLT");
                for (auto *frame : usltList) {
                    auto *uslt = dynamic_cast<TagLib::ID3v2::UnsynchronizedLyricsFrame*>(frame);
                    if (uslt) {
                        const QString text = QString::fromStdWString(uslt->text().toWString()).trimmed();
                        if (!text.isEmpty()) {
                            extractedLyrics = text;
                            tagType = QStringLiteral("ID3v2 (USLT)");
                            break;
                        }
                    }
                }
            }
        }
    }
    // 2. FLAC: Xiph Comment LYRICS (регистронезависимый поиск)
    else if (ext == QStringLiteral("flac")) {
        TagLib::FLAC::File flacFile(fileName);
        if (flacFile.isValid() && flacFile.xiphComment()) {
            const auto &map = flacFile.xiphComment()->fieldListMap();
            for (auto it = map.begin(); it != map.end(); ++it) {
                const QString key = QString::fromStdWString(it->first.toWString()).toUpper();
                if ((key == QStringLiteral("LYRICS") ||
                     key == QStringLiteral("UNSYNCEDLYRICS") ||
                     key == QStringLiteral("UNSYNCED LYRICS") ||
                     key == QStringLiteral("SYNCEDLYRICS") ||
                     key == QStringLiteral("TEXT")) && !it->second.isEmpty()) {
                    const QString val = QString::fromStdWString(it->second.front().toWString()).trimmed();
                    if (!val.isEmpty()) {
                        extractedLyrics = val;
                        tagType = QStringLiteral("FLAC (%1)").arg(key);
                        break;
                    }
                }
            }
        }
    }
    // 3. OGG / OPUS: Xiph Comment LYRICS (регистронезависимый поиск)
    else if (ext == QStringLiteral("ogg") || ext == QStringLiteral("oga") || ext == QStringLiteral("opus")) {
        auto readXiphLyrics = [&](TagLib::Ogg::XiphComment *xiph, const QString &label) {
            if (!xiph) return;
            const auto &map = xiph->fieldListMap();
            for (auto it = map.begin(); it != map.end(); ++it) {
                const QString key = QString::fromStdWString(it->first.toWString()).toUpper();
                if ((key == QStringLiteral("LYRICS") ||
                     key == QStringLiteral("UNSYNCEDLYRICS") ||
                     key == QStringLiteral("UNSYNCED LYRICS") ||
                     key == QStringLiteral("SYNCEDLYRICS") ||
                     key == QStringLiteral("TEXT")) && !it->second.isEmpty()) {
                    const QString val = QString::fromStdWString(it->second.front().toWString()).trimmed();
                    if (!val.isEmpty()) {
                        extractedLyrics = val;
                        tagType = QStringLiteral("%1 (%2)").arg(label, key);
                        break;
                    }
                }
            }
        };
        if (ext == QStringLiteral("opus")) {
            TagLib::Ogg::Opus::File opusFile(fileName);
            if (opusFile.isValid()) readXiphLyrics(opusFile.tag(), QStringLiteral("Opus"));
        } else {
            TagLib::Ogg::Vorbis::File oggFile(fileName);
            if (oggFile.isValid()) readXiphLyrics(oggFile.tag(), QStringLiteral("Vorbis"));
        }
    }
    // 3b. AIFF: ID3v2 USLT / SYLT
    else if (ext == QStringLiteral("aiff") || ext == QStringLiteral("aif")) {
        TagLib::RIFF::AIFF::File aiffFile(fileName);
        if (aiffFile.isValid() && aiffFile.tag()) {
            const auto &usltList = aiffFile.tag()->frameList("USLT");
            for (auto *frame : usltList) {
                auto *uslt = dynamic_cast<TagLib::ID3v2::UnsynchronizedLyricsFrame*>(frame);
                if (uslt) {
                    const QString text = QString::fromStdWString(uslt->text().toWString()).trimmed();
                    if (!text.isEmpty()) {
                        extractedLyrics = text;
                        tagType = QStringLiteral("AIFF ID3v2 (USLT)");
                        break;
                    }
                }
            }
        }
    }
    // 4. M4A / ALAC / MP4: атом \xa9lyr
    else if (ext == QStringLiteral("m4a") || ext == QStringLiteral("alac") || ext == QStringLiteral("mp4")) {
        TagLib::MP4::File mp4File(fileName);
        if (mp4File.isValid() && mp4File.tag()) {
            const auto &items = mp4File.tag()->itemMap();
            auto lyrIt = items.find("\xa9lyr");
            if (lyrIt != items.end()) {
                const TagLib::StringList list = lyrIt->second.toStringList();
                if (!list.isEmpty()) {
                    extractedLyrics = QString::fromStdWString(list.front().toWString()).trimmed();
                    tagType = QStringLiteral("MP4 (©lyr)");
                }
            }
        }
    }

    if (!extractedLyrics.isEmpty()) {
        const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
        const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
        if (!isForcedNonInstrumental(cacheKey, m_currentFilePath) && isInstrumentalLineText(extractedLyrics)) {
            applyLyrics(QString(), false, true, QStringLiteral("Теги аудио (инструментал)"), tagType);
            saveToAppCache(cacheKey, QString(), false, true, QStringLiteral("Теги аудио (инструментал)"), tagType, -1);
            return true;
        }
        static const QRegularExpression timeCheckRx(QStringLiteral(R"(\[\d{1,2}:\d{2})"));
        const bool hasLrcFormat = extractedLyrics.contains(timeCheckRx);
        applyLyrics(extractedLyrics, hasLrcFormat, false, QStringLiteral("Теги аудио"), tagType);
        return true;
    }

    return false;
}

QString LyricsManager::getAppCacheDir() const
{
    const QString cacheDir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/lyrics_cache");
    QDir().mkpath(cacheDir);
    return cacheDir;
}

QString LyricsManager::calculateCacheKey(const QString &filePath, const QString &artist, const QString &title, const QString &album, int durationSec) const
{
    QCryptographicHash hash(QCryptographicHash::Sha1);
    hash.addData(filePath.trimmed().toUtf8());
    hash.addData(artist.trimmed().toLower().toUtf8());
    hash.addData(title.trimmed().toLower().toUtf8());
    hash.addData(album.trimmed().toLower().toUtf8());
    hash.addData(QByteArray::number(durationSec));
    return QString::fromLatin1(hash.result().toHex());
}

bool LyricsManager::tryLoadFromAppCache(const QString &cacheKey, bool &isNegativeCached)
{
    isNegativeCached = false;
    const QString cacheFilePath = getAppCacheDir() + QLatin1Char('/') + cacheKey + QStringLiteral(".json");
    QFile file(cacheFilePath);
    if (!file.exists() || !file.open(QIODevice::ReadOnly)) {
        return false;
    }

    const QByteArray data = file.readAll();
    file.close();

    const QJsonDocument doc = QJsonDocument::fromJson(data);
    if (!doc.isObject()) {
        return false;
    }

    const QJsonObject obj = doc.object();
    const bool notFound = obj.value(QStringLiteral("notFound")).toBool(false);
    const qint64 cachedTime = obj.value(QStringLiteral("timestamp")).toInteger(0);
    const qint64 now = QDateTime::currentSecsSinceEpoch();

    m_rejectedIds.clear();
    const QJsonArray rejectedArray = obj.value(QStringLiteral("rejectedIds")).toArray();
    for (const auto &val : rejectedArray) {
        m_rejectedIds.insert(val.toInt());
    }

    m_offsetMs = obj.value(QStringLiteral("offsetMs")).toInteger(0);

    if (notFound) {
        // Ограничение пометки "не найдено" сокращено до 30 минут (1800 секунд)
        if (now - cachedTime < 1800) {
            isNegativeCached = true;
        } else {
            QFile::remove(cacheFilePath);
        }
        return false;
    }

    const bool isInst = obj.value(QStringLiteral("isInstrumental")).toBool(false);
    const QString lyrics = obj.value(QStringLiteral("lyrics")).toString();
    const bool isSynced = obj.value(QStringLiteral("isSynced")).toBool(false);
    const QString source = obj.value(QStringLiteral("source")).toString(QStringLiteral("Кэш"));
    const QString matchedInfo = obj.value(QStringLiteral("matchedInfo")).toString();
    const int candidateId = obj.value(QStringLiteral("candidateId")).toInt(-1);

    if (isInst) {
        if (isForcedNonInstrumental(cacheKey, m_currentFilePath)) {
            return false;
        }
        applyLyrics(QString(), false, true, source + QStringLiteral(" (кэш)"), matchedInfo, candidateId);
        return true;
    }

    if (!lyrics.isEmpty()) {
        applyLyrics(lyrics, isSynced, false, source + QStringLiteral(" (кэш)"), matchedInfo, candidateId);
        return true;
    }

    return false;
}

void LyricsManager::saveToAppCache(const QString &cacheKey,
                                   const QString &lyricsText,
                                   bool isSynced,
                                   bool isInstrumental,
                                   const QString &source,
                                   const QString &matchedInfo,
                                   int currentCandidateId)
{
    const QString cacheFilePath = getAppCacheDir() + QLatin1Char('/') + cacheKey + QStringLiteral(".json");
    QFile file(cacheFilePath);
    if (!file.open(QIODevice::WriteOnly)) {
        return;
    }

    QJsonObject obj;
    obj.insert(QStringLiteral("notFound"), lyricsText.isEmpty() && !isInstrumental);
    obj.insert(QStringLiteral("timestamp"), QDateTime::currentSecsSinceEpoch());
    obj.insert(QStringLiteral("lyrics"), lyricsText);
    obj.insert(QStringLiteral("isSynced"), isSynced);
    obj.insert(QStringLiteral("isInstrumental"), isInstrumental);
    obj.insert(QStringLiteral("source"), source);
    obj.insert(QStringLiteral("matchedInfo"), matchedInfo);
    obj.insert(QStringLiteral("offsetMs"), m_offsetMs);
    obj.insert(QStringLiteral("candidateId"), currentCandidateId);

    QJsonArray rejectedArray;
    for (int id : m_rejectedIds) {
        rejectedArray.append(id);
    }
    obj.insert(QStringLiteral("rejectedIds"), rejectedArray);

    file.write(QJsonDocument(obj).toJson(QJsonDocument::Compact));
    file.close();
}

void LyricsManager::saveNotFoundToAppCache(const QString &cacheKey)
{
    const QString cacheFilePath = getAppCacheDir() + QLatin1Char('/') + cacheKey + QStringLiteral(".json");
    QFile file(cacheFilePath);
    if (!file.open(QIODevice::WriteOnly)) {
        return;
    }

    QJsonObject obj;
    obj.insert(QStringLiteral("notFound"), true);
    obj.insert(QStringLiteral("timestamp"), QDateTime::currentSecsSinceEpoch());

    QJsonArray rejectedArray;
    for (int id : m_rejectedIds) {
        rejectedArray.append(id);
    }
    obj.insert(QStringLiteral("rejectedIds"), rejectedArray);

    file.write(QJsonDocument(obj).toJson(QJsonDocument::Compact));
    file.close();
}

void LyricsManager::loadLrcFromFile(const QUrl &fileUrl)
{
    if (fileUrl.isEmpty()) {
        return;
    }

    const QString localPath = fileUrl.isLocalFile() ? fileUrl.toLocalFile() : fileUrl.toString();
    QFile file(localPath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        m_statusText = QStringLiteral("Не удалось открыть выбранный файл");
        emit statusTextChanged();
        return;
    }

    QTextStream in(&file);
    in.setEncoding(QStringConverter::Utf8);
    const QString content = in.readAll();
    file.close();

    const QString matchedInfo = QFileInfo(localPath).fileName();
    applyLyrics(content, true, false, QStringLiteral("Пользовательский .lrc"), matchedInfo);

    // Сохраняем в кэш приложения, чтобы при повторном включении трека текст автоматически подгружался
    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    saveToAppCache(cacheKey, content, m_isSynced, false, QStringLiteral("Пользовательский .lrc"), matchedInfo, -1);
}

QString LyricsManager::generateLrcContent() const
{
    // Формируем стандартные заголовки метаданных LRC
    QString headers;
    QTextStream hOut(&headers);

    if (!m_currentTitle.isEmpty()) {
        hOut << QStringLiteral("[ti:%1]\n").arg(m_currentTitle);
    }
    if (!m_currentArtist.isEmpty()) {
        hOut << QStringLiteral("[ar:%1]\n").arg(m_currentArtist);
    }
    if (!m_currentAlbum.isEmpty()) {
        hOut << QStringLiteral("[al:%1]\n").arg(m_currentAlbum);
    }
    if (m_currentDurationMs > 0) {
        const qint64 totalSec = m_currentDurationMs / 1000;
        hOut << QStringLiteral("[length:%1:%2]\n")
                    .arg(totalSec / 60, 2, 10, QChar('0'))
                    .arg(totalSec % 60, 2, 10, QChar('0'));
    }
    hOut << QStringLiteral("[by:MusicPlayer]\n");

    // Если есть синхронизированные строки, форматируем полноценный LRC
    // с сохранением скорректированных временных меток (с учётом смещения m_offsetMs)
    if (m_isSynced && !m_parsedLines.isEmpty()) {
        QString result = headers;
        QTextStream out(&result);

        for (const auto &line : m_parsedLines) {
            if (line.isInstrumental || isInstrumentalLineText(line.text)) {
                continue; // Не записываем инструментальные проигрыши обратно при сохранении LRC-файла
            }
            const qint64 ms = qMax<qint64>(0, line.timeMs);
            const qint64 totalSec = ms / 1000;
            const qint64 minutes = totalSec / 60;
            const qint64 seconds = totalSec % 60;
            const qint64 centiseconds = (ms % 1000) / 10;
            out << QStringLiteral("[%1:%2.%3]%4\n")
                       .arg(minutes, 2, 10, QChar('0'))
                       .arg(seconds, 2, 10, QChar('0'))
                       .arg(centiseconds, 2, 10, QChar('0'))
                       .arg(line.text);
        }
        return result;
    }

    // Если обычный текст
    QString plain = m_plainLyrics;
    if (plain.isEmpty()) {
        plain = m_rawLyricsContent;
    }

    if (!plain.isEmpty()) {
        static const QRegularExpression oldTagsRx(
            QStringLiteral(R"(^\[(?:ti|ar|al|by|length|offset|re|ve):[^\]]*\]\r?\n?)"),
            QRegularExpression::CaseInsensitiveOption | QRegularExpression::MultilineOption
        );
        plain.remove(oldTagsRx);
        return headers + QStringLiteral("\n") + plain.trimmed() + QStringLiteral("\n");
    }

    return QString();
}

void LyricsManager::showNotification(const QString &message, bool isError)
{
    m_saveNotification = message;
    m_saveNotificationIsError = isError;
    emit saveNotificationChanged();

    if (!m_notificationTimer) {
        m_notificationTimer = new QTimer(this);
        m_notificationTimer->setSingleShot(true);
        connect(m_notificationTimer, &QTimer::timeout, this, [this]() {
            m_saveNotification.clear();
            m_saveNotificationIsError = false;
            emit saveNotificationChanged();
        });
    }
    m_notificationTimer->start(4000);
}

bool LyricsManager::saveLrcBesideTrack()
{
    const QString content = generateLrcContent();
    if (m_currentFilePath.isEmpty() || content.trimmed().isEmpty()) {
        showNotification(QStringLiteral("Нет текста для сохранения"), true);
        return false;
    }

    const QFileInfo audioInfo(m_currentFilePath);
    if (!audioInfo.exists()) {
        showNotification(QStringLiteral("Аудиофайл не найден на диске"), true);
        return false;
    }

    const QString targetLrcPath = audioInfo.absolutePath() + QLatin1Char('/') + audioInfo.completeBaseName() + QStringLiteral(".lrc");
    QFile file(targetLrcPath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text)) {
        showNotification(QStringLiteral("Ошибка записи в папку: %1").arg(file.errorString()), true);
        m_statusText = QStringLiteral("Ошибка сохранения .lrc файла");
        emit statusTextChanged();
        return false;
    }

    QTextStream out(&file);
    out.setEncoding(QStringConverter::Utf8);
    out << content;
    file.close();

    const QString fileName = QFileInfo(targetLrcPath).fileName();
    m_statusText = QStringLiteral("Файл сохранён рядом с треком (%1)").arg(fileName);
    emit statusTextChanged();
    showNotification(QStringLiteral("Сохранено рядом с треком: %1").arg(fileName), false);

    // Сохраняем в кэш приложения, чтобы в следующий раз текст был мгновенно доступен
    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    saveToAppCache(cacheKey, content, m_isSynced, false, QStringLiteral("Локальный .lrc"), fileName, m_currentLyricsId);
    return true;
}

bool LyricsManager::hasLocalLrcFile() const
{
    if (m_currentFilePath.isEmpty()) {
        return false;
    }
    const QFileInfo audioInfo(m_currentFilePath);
    if (!audioInfo.exists()) {
        return false;
    }
    const QString targetLrcPath = audioInfo.absolutePath() + QLatin1Char('/') + audioInfo.completeBaseName() + QStringLiteral(".lrc");
    return QFile::exists(targetLrcPath);
}

bool LyricsManager::deleteLocalLrcFile()
{
    if (m_currentFilePath.isEmpty()) {
        return false;
    }
    const QFileInfo audioInfo(m_currentFilePath);
    if (!audioInfo.exists()) {
        return false;
    }
    const QString targetLrcPath = audioInfo.absolutePath() + QLatin1Char('/') + audioInfo.completeBaseName() + QStringLiteral(".lrc");
    bool removed = false;
    if (QFile::exists(targetLrcPath)) {
        removed = QFile::remove(targetLrcPath);
        qDebug() << "[Lyrics] Deleted local .lrc file:" << targetLrcPath;
    }

    // Очищаем кэш и перезапускаем онлайн-поиск (базы LRCLIB, lrc.red и т.д.)
    deleteAndReSearch();
    showNotification(removed ? QStringLiteral("Локальный .lrc удалён. Загрузка из базы...")
                             : QStringLiteral("Локальный .lrc не найден на диске"), !removed);
    emit lyricsChanged();
    return removed;
}

bool LyricsManager::saveLrcToFile(const QUrl &fileUrl)
{
    if (fileUrl.isEmpty()) {
        return false;
    }

    const QString localPath = fileUrl.isLocalFile() ? fileUrl.toLocalFile() : fileUrl.toString();
    const QString content = generateLrcContent();
    if (content.trimmed().isEmpty()) {
        showNotification(QStringLiteral("Нет текста для сохранения"), true);
        return false;
    }

    QFile file(localPath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text)) {
        showNotification(QStringLiteral("Ошибка сохранения файла: %1").arg(file.errorString()), true);
        return false;
    }

    QTextStream out(&file);
    out.setEncoding(QStringConverter::Utf8);
    out << content;
    file.close();

    const QString fileName = QFileInfo(localPath).fileName();
    m_statusText = QStringLiteral("Текст сохранён в %1").arg(fileName);
    emit statusTextChanged();
    showNotification(QStringLiteral("Файл успешно сохранён: %1").arg(fileName), false);

    // Сохраняем в кэш приложения для надёжной автоматической подгрузки при повторном воспроизведении
    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    saveToAppCache(cacheKey, content, m_isSynced, false, QStringLiteral("Сохранённый .lrc"), fileName, m_currentLyricsId);
    return true;
}

bool LyricsManager::saveLyricsToTrackTags()
{
    if (!m_hasLyrics || m_isInstrumental) {
        showNotification(QStringLiteral("Нет текста для сохранения"), true);
        return false;
    }

    if (m_currentFilePath.isEmpty()) {
        showNotification(QStringLiteral("Нет активного аудиофайла"), true);
        return false;
    }

    const QFileInfo audioInfo(m_currentFilePath);
    if (!audioInfo.exists()) {
        showNotification(QStringLiteral("Аудиофайл не найден на диске"), true);
        return false;
    }

    const QString content = generateLrcContent();
    if (content.trimmed().isEmpty()) {
        showNotification(QStringLiteral("Текст песни пуст"), true);
        return false;
    }

    const QString ext = audioInfo.suffix().toLower();
    if (ext != QStringLiteral("mp3") && ext != QStringLiteral("flac")
        && ext != QStringLiteral("ogg") && ext != QStringLiteral("oga") && ext != QStringLiteral("opus")
        && ext != QStringLiteral("aiff") && ext != QStringLiteral("aif")
        && ext != QStringLiteral("m4a") && ext != QStringLiteral("alac") && ext != QStringLiteral("mp4")) {
        showNotification(QStringLiteral("Формат .%1 не поддерживает вшивание текста в теги").arg(ext), true);
        return false;
    }

    QString tagFormatName;

    auto writeLyricsTask = [&]() -> bool {
        // Храним std::wstring/QByteArray в стеке до завершения работы TagLib (избегаем висячего указателя на временный QString)
#ifdef Q_OS_WIN
        const std::wstring widePath = QDir::toNativeSeparators(audioInfo.absoluteFilePath()).toStdWString();
        const TagLib::FileName fileName(widePath.c_str());
#else
        const QByteArray utf8Path = audioInfo.absoluteFilePath().toUtf8();
        const TagLib::FileName fileName(utf8Path.constData());
#endif

        const TagLib::String tagContent(content.toUtf8().constData(), TagLib::String::UTF8);

        // 1. MP3: ID3v2 USLT (Unsynchronized lyrics frame)
        if (ext == QStringLiteral("mp3")) {
            TagLib::MPEG::File mpegFile(fileName);
            if (mpegFile.isValid()) {
                TagLib::ID3v2::Tag *tag = mpegFile.ID3v2Tag(true);
                if (tag) {
                    tag->removeFrames("USLT");
                    auto *frame = new TagLib::ID3v2::UnsynchronizedLyricsFrame(TagLib::String::UTF8);
                    frame->setDescription("Lyrics");
                    frame->setLanguage("eng");
                    frame->setText(tagContent);
                    tag->addFrame(frame);
                    tagFormatName = QStringLiteral("ID3v2 (USLT)");
                    return mpegFile.save();
                }
            }
        }
        // 2. FLAC: Xiph Comment LYRICS и UNSYNCEDLYRICS
        else if (ext == QStringLiteral("flac")) {
            TagLib::FLAC::File flacFile(fileName);
            if (flacFile.isValid()) {
                TagLib::Ogg::XiphComment *comment = flacFile.xiphComment(true);
                if (comment) {
                    comment->addField("LYRICS", tagContent, true);
                    comment->addField("UNSYNCEDLYRICS", tagContent, true);
                    tagFormatName = QStringLiteral("FLAC (LYRICS)");
                    return flacFile.save();
                }
            }
        }
        // 3. OGG Vorbis / Opus: Xiph Comment LYRICS
        else if (ext == QStringLiteral("ogg") || ext == QStringLiteral("oga")) {
            TagLib::Ogg::Vorbis::File oggFile(fileName);
            if (oggFile.isValid() && oggFile.tag()) {
                oggFile.tag()->addField("LYRICS", tagContent, true);
                tagFormatName = QStringLiteral("Vorbis (LYRICS)");
                return oggFile.save();
            }
        }
        else if (ext == QStringLiteral("opus")) {
            TagLib::Ogg::Opus::File opusFile(fileName);
            if (opusFile.isValid() && opusFile.tag()) {
                opusFile.tag()->addField("LYRICS", tagContent, true);
                tagFormatName = QStringLiteral("Opus (LYRICS)");
                return opusFile.save();
            }
        }
        // 3b. AIFF: ID3v2 USLT
        else if (ext == QStringLiteral("aiff") || ext == QStringLiteral("aif")) {
            TagLib::RIFF::AIFF::File aiffFile(fileName);
            if (aiffFile.isValid() && aiffFile.tag()) {
                TagLib::ID3v2::Tag *tag = aiffFile.tag();
                tag->removeFrames("USLT");
                auto *frame = new TagLib::ID3v2::UnsynchronizedLyricsFrame(TagLib::String::UTF8);
                frame->setDescription("Lyrics");
                frame->setLanguage("eng");
                frame->setText(tagContent);
                tag->addFrame(frame);
                tagFormatName = QStringLiteral("AIFF ID3v2 (USLT)");
                return aiffFile.save();
            }
        }
        // 4. M4A / ALAC / MP4: атом \xa9lyr
        else if (ext == QStringLiteral("m4a") || ext == QStringLiteral("alac") || ext == QStringLiteral("mp4")) {
            TagLib::MP4::File mp4File(fileName);
            if (mp4File.isValid() && mp4File.tag()) {
                TagLib::StringList list;
                list.append(tagContent);
                mp4File.tag()->setItem("\xa9lyr", TagLib::MP4::Item(list));
                tagFormatName = QStringLiteral("MP4 (©lyr)");
                return mp4File.save();
            }
        }
        return false;
    };

    const bool saved = s_fileUnlockHandler
        ? s_fileUnlockHandler(m_currentFilePath, writeLyricsTask)
        : writeLyricsTask();

    if (saved) {
        showNotification(QStringLiteral("Текст успешно вшит в теги трека (%1)").arg(tagFormatName), false);
        m_statusText = QStringLiteral("Текст вшит в файл (%1)").arg(tagFormatName);
        emit statusTextChanged();

        // Обновляем кэш приложения
        const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
        const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
        saveToAppCache(cacheKey, content, m_isSynced, false, QStringLiteral("Теги аудио"), tagFormatName, m_currentLyricsId);
        return true;
    } else {
        showNotification(QStringLiteral("Не удалось записать теги (возможно, файл защищён или занят)"), true);
        return false;
    }
}

void LyricsManager::abortCurrentReply()
{
    if (m_currentReply) {
        QPointer<QNetworkReply> replyToAbort = m_currentReply;
        m_currentReply = nullptr;
        if (replyToAbort) {
            replyToAbort->abort();
            replyToAbort->deleteLater();
        }
    }
}

QVariantList LyricsManager::availableProviders() const
{
    static const QVariantList providers = {
        QVariantMap{
            {QStringLiteral("id"), QStringLiteral("lrclib")},
            {QStringLiteral("name"), QStringLiteral("LRCLIB")},
            {QStringLiteral("badge"), QStringLiteral("Караоке и текст")},
            {QStringLiteral("description"), QStringLiteral("Глобальная открытая база текстов и синхронизации")}
        },
        QVariantMap{
            {QStringLiteral("id"), QStringLiteral("lrcred")},
            {QStringLiteral("name"), QStringLiteral("lrc.red")},
            {QStringLiteral("badge"), QStringLiteral("LRC Караоке")},
            {QStringLiteral("description"), QStringLiteral("Apple Music (пословный TTML и LRC)")}
        },
        QVariantMap{
            {QStringLiteral("id"), QStringLiteral("kugou")},
            {QStringLiteral("name"), QStringLiteral("KuGou")},
            {QStringLiteral("badge"), QStringLiteral("LRC Караоке")},
            {QStringLiteral("description"), QStringLiteral("Международная база караоке LRC")}
        },
        QVariantMap{
            {QStringLiteral("id"), QStringLiteral("tags")},
            {QStringLiteral("name"), QStringLiteral("Теги аудиофайла")},
            {QStringLiteral("badge"), QStringLiteral("Локально")},
            {QStringLiteral("description"), QStringLiteral("Вшитый текст песни из ID3v2 / FLAC / MP4")}
        },
        QVariantMap{
            {QStringLiteral("id"), QStringLiteral("local_file")},
            {QStringLiteral("name"), QStringLiteral("Файл рядом (.lrc / .txt)")},
            {QStringLiteral("badge"), QStringLiteral("Локально")},
            {QStringLiteral("description"), QStringLiteral("Файл с текстом в одной папке с треком")}
        },
        QVariantMap{
            {QStringLiteral("id"), QStringLiteral("whisper")},
            {QStringLiteral("name"), QStringLiteral("Нейросеть Whisper AI")},
            {QStringLiteral("badge"), QStringLiteral("AI Караоке")},
            {QStringLiteral("description"), QStringLiteral("Сгенерировать пословное караоке прямо сейчас")}
        },
        QVariantMap{
            {QStringLiteral("id"), QStringLiteral("instrumental")},
            {QStringLiteral("name"), QStringLiteral("Инструментальный трек")},
            {QStringLiteral("badge"), QStringLiteral("Без слов")},
            {QStringLiteral("description"), QStringLiteral("Включить режим инструментала с красивой аудио-анимацией")}
        }
    };
    return providers;
}

void LyricsManager::fetchFromProvider(const QString &providerId)
{
    if (m_currentFilePath.isEmpty()) return;

    const quint64 gen = ++m_currentGeneration;
    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);

    if (providerId == QStringLiteral("instrumental")) {
        setInstrumental(true);
        return;
    }

    if (providerId == QStringLiteral("whisper")) {
        emit requestKaraokeGeneration(m_currentFilePath, m_currentArtist, m_currentTitle, m_plainLyrics);
        showNotification(QStringLiteral("Запущена автогенерация караоке через Whisper..."), false);
        return;
    }

    if (providerId == QStringLiteral("tags")) {
        if (tryLoadFromTags(m_currentFilePath)) {
            showNotification(QStringLiteral("Текст успешно загружен из тегов файла"), false);
        } else {
            showNotification(QStringLiteral("В тегах аудиофайла текст не найден"), true);
        }
        return;
    }

    if (providerId == QStringLiteral("local_file")) {
        if (tryLoadBesideFile(m_currentFilePath)) {
            showNotification(QStringLiteral("Локальный файл .lrc успешно загружен"), false);
        } else {
            showNotification(QStringLiteral("Рядом с аудиофайлом не найден .lrc или .txt"), true);
        }
        return;
    }

    m_isLoading = true;
    m_statusText = QStringLiteral("Загрузка из %1...").arg(providerId);
    emit isLoadingChanged();
    emit statusTextChanged();

    if (providerId == QStringLiteral("kugou")) {
        queryKuGou(gen, m_currentFilePath, m_currentArtist, m_currentTitle, durationSec, true /* isExplicit */);
    } else if (providerId == QStringLiteral("lrcred")) {
        queryLrcRed(gen, m_currentFilePath, m_currentArtist, m_currentTitle, durationSec, true /* isExplicit */);
    } else if (providerId == QStringLiteral("lrclib")) {
        queryLrclibOnly(gen, m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    } else {
        queryLrclibOnly(gen, m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    }
}

bool LyricsManager::setCustomLyricsText(const QString &rawText)
{
    const QString trimmed = rawText.trimmed();
    if (trimmed.isEmpty()) {
        m_statusText = QStringLiteral("Введён пустой текст");
        emit statusTextChanged();
        return false;
    }

    static const QRegularExpression lrcTimeRegex(QStringLiteral(R"(\[\d{1,2}:\d{2})"));
    const bool isSynced = lrcTimeRegex.match(trimmed).hasMatch();
    const QString matchedInfo = isSynced ? QStringLiteral("Синхронизированный (LRC)") : QStringLiteral("Обычный текст");
    applyLyrics(trimmed, isSynced, false, QStringLiteral("Пользовательский ввод"), matchedInfo);

    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    saveToAppCache(cacheKey, trimmed, isSynced, false, QStringLiteral("Пользовательский ввод"), matchedInfo, -1);
    showNotification(QStringLiteral("Текст песни успешно сохранён"), false);
    return true;
}

namespace {
// Нормализует разговорные англоязычные сокращения и песенный сленг на копии текста
// перед отправкой в переводчик, чтобы повысить связность и естественность перевода.
QString preprocessLineForTranslation(const QString &input)
{
    QString s = input.trimmed();
    if (s.isEmpty()) {
        return s;
    }

    struct ReplRule {
        QRegularExpression re;
        const char *rep;
    };
    static const QList<ReplRule> rules = {
        // Контекстная замена ain't (до общих сокращений)
        { QRegularExpression(QStringLiteral("\\bI\\s+ain['’]t\\s+got\\b"), QRegularExpression::CaseInsensitiveOption), "I do not have" },
        { QRegularExpression(QStringLiteral("\\bain['’]t\\s+got\\b"), QRegularExpression::CaseInsensitiveOption), "do not have" },
        { QRegularExpression(QStringLiteral("\\bain['’]t\\s+no\\b"), QRegularExpression::CaseInsensitiveOption), "there is no" },
        { QRegularExpression(QStringLiteral("\\bI\\s+ain['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "I am not" },
        { QRegularExpression(QStringLiteral("\\b(you|we|they)\\s+ain['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "\\1 are not" },
        { QRegularExpression(QStringLiteral("\\bain['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "is not" },

        // Песенные и разговорные сленговые конструкции
        { QRegularExpression(QStringLiteral("\\b('cause|cuz)\\b"), QRegularExpression::CaseInsensitiveOption), "because" },
        { QRegularExpression(QStringLiteral("\\btryna\\b"), QRegularExpression::CaseInsensitiveOption), "trying to" },
        { QRegularExpression(QStringLiteral("\\bfinna\\b"), QRegularExpression::CaseInsensitiveOption), "going to" },
        { QRegularExpression(QStringLiteral("\\bboutta\\b"), QRegularExpression::CaseInsensitiveOption), "about to" },
        { QRegularExpression(QStringLiteral("(?:^|\\s)['’]bout\\b"), QRegularExpression::CaseInsensitiveOption), " about" },
        { QRegularExpression(QStringLiteral("\\bgonna\\b"), QRegularExpression::CaseInsensitiveOption), "going to" },
        { QRegularExpression(QStringLiteral("\\bgon['’](?=\\s|$)"), QRegularExpression::CaseInsensitiveOption), "going to" },
        { QRegularExpression(QStringLiteral("\\bwanna\\b"), QRegularExpression::CaseInsensitiveOption), "want to" },
        { QRegularExpression(QStringLiteral("\\bgotta\\b"), QRegularExpression::CaseInsensitiveOption), "got to" },
        { QRegularExpression(QStringLiteral("\\b(imma|i['’]?mma)\\b"), QRegularExpression::CaseInsensitiveOption), "I am going to" },
        { QRegularExpression(QStringLiteral("\\by['’]?all\\b"), QRegularExpression::CaseInsensitiveOption), "you all" },
        { QRegularExpression(QStringLiteral("\\boutta\\b"), QRegularExpression::CaseInsensitiveOption), "out of" },
        { QRegularExpression(QStringLiteral("\\bkinda\\b"), QRegularExpression::CaseInsensitiveOption), "kind of" },
        { QRegularExpression(QStringLiteral("\\bsorta\\b"), QRegularExpression::CaseInsensitiveOption), "sort of" },
        { QRegularExpression(QStringLiteral("\\bshoulda\\b"), QRegularExpression::CaseInsensitiveOption), "should have" },
        { QRegularExpression(QStringLiteral("\\bcoulda\\b"), QRegularExpression::CaseInsensitiveOption), "could have" },
        { QRegularExpression(QStringLiteral("\\bwoulda\\b"), QRegularExpression::CaseInsensitiveOption), "would have" },
        { QRegularExpression(QStringLiteral("\\bmusta\\b"), QRegularExpression::CaseInsensitiveOption), "must have" },
        { QRegularExpression(QStringLiteral("\\boughta\\b"), QRegularExpression::CaseInsensitiveOption), "ought to" },
        { QRegularExpression(QStringLiteral("\\blemme\\b"), QRegularExpression::CaseInsensitiveOption), "let me" },
        { QRegularExpression(QStringLiteral("\\bgimme\\b"), QRegularExpression::CaseInsensitiveOption), "give me" },
        { QRegularExpression(QStringLiteral("\\bprolly\\b"), QRegularExpression::CaseInsensitiveOption), "probably" },
        { QRegularExpression(QStringLiteral("\\b['’]til\\b"), QRegularExpression::CaseInsensitiveOption), "until" },
        { QRegularExpression(QStringLiteral("\\b['’]fore\\b"), QRegularExpression::CaseInsensitiveOption), "before" },
        { QRegularExpression(QStringLiteral("\\b['’]em\\b"), QRegularExpression::CaseInsensitiveOption), "them" },
        { QRegularExpression(QStringLiteral("\\blil['’]?\\b"), QRegularExpression::CaseInsensitiveOption), "little" },
        { QRegularExpression(QStringLiteral("\\bol['’]\\b"), QRegularExpression::CaseInsensitiveOption), "old" },
        { QRegularExpression(QStringLiteral("\\bthru\\b"), QRegularExpression::CaseInsensitiveOption), "through" },
        { QRegularExpression(QStringLiteral("\\btho\\b"), QRegularExpression::CaseInsensitiveOption), "though" },

        // Укороченные причастия на -in' (tryin' -> trying, smokin' -> smoking, nothin' -> nothing)
        { QRegularExpression(QStringLiteral("\\b([A-Za-z]+)yin['’](?=\\s|$|[,.!?])"), QRegularExpression::CaseInsensitiveOption), "\\1ying" },
        { QRegularExpression(QStringLiteral("\\b([A-Za-z]{2,})in['’](?=\\s|$|[,.!?])"), QRegularExpression::CaseInsensitiveOption), "\\1ing" },

        // Стандартные английские сокращения (улучшают синтаксис при построчном переводе)
        { QRegularExpression(QStringLiteral("\\bdon['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "do not" },
        { QRegularExpression(QStringLiteral("\\bdoesn['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "does not" },
        { QRegularExpression(QStringLiteral("\\bdidn['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "did not" },
        { QRegularExpression(QStringLiteral("\\bcan['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "cannot" },
        { QRegularExpression(QStringLiteral("\\bwon['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "will not" },
        { QRegularExpression(QStringLiteral("\\bwouldn['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "would not" },
        { QRegularExpression(QStringLiteral("\\bcouldn['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "could not" },
        { QRegularExpression(QStringLiteral("\\bshouldn['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "should not" },
        { QRegularExpression(QStringLiteral("\\bhaven['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "have not" },
        { QRegularExpression(QStringLiteral("\\bhasn['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "has not" },
        { QRegularExpression(QStringLiteral("\\bisn['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "is not" },
        { QRegularExpression(QStringLiteral("\\baren['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "are not" },
        { QRegularExpression(QStringLiteral("\\bwasn['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "was not" },
        { QRegularExpression(QStringLiteral("\\bweren['’]t\\b"), QRegularExpression::CaseInsensitiveOption), "were not" }
    };

    for (const auto &rule : rules) {
        s.replace(rule.re, QString::fromLatin1(rule.rep));
    }
    return s.simplified();
}

// Аккуратная постобработка переведённой строки: типографика, капитализация и чистка пробелов
QString postprocessTranslatedLine(QString s)
{
    s = s.trimmed();
    if (s.isEmpty()) {
        return s;
    }
    s.replace(QRegularExpression(QStringLiteral("\\s+([,.;!?])")), QStringLiteral("\\1"));
    s.replace(QRegularExpression(QStringLiteral("\\s+-\\s+")), QStringLiteral(" — "));
    s.replace(QRegularExpression(QStringLiteral("\\(\\s+")), QStringLiteral("("));
    s.replace(QRegularExpression(QStringLiteral("\\s+\\)")), QStringLiteral(")"));
    s.replace(QRegularExpression(QStringLiteral("\\s{2,}")), QStringLiteral(" "));
    if (s.at(0).isLetter() && s.at(0).isLower()) {
        s[0] = s.at(0).toUpper();
    }
    return s;
}

bool isSectionHeaderLine(const QString &trimmed)
{
    static const QRegularExpression re(QStringLiteral("^\\[.*\\]$"));
    return re.match(trimmed).hasMatch();
}
}

void LyricsManager::toggleTranslation()
{
    if (m_parsedLines.isEmpty()) return;

    if (m_isTranslated) {
        m_isTranslated = false;
        emit translationChanged();
        rebuildLinesVariant();
        emit lyricsChanged();
        emit currentLineIndexChanged();
        return;
    }

    bool hasAnyTranslation = false;
    for (const auto &line : m_parsedLines) {
        if (!line.translation.isEmpty()) {
            hasAnyTranslation = true;
            break;
        }
    }
    if (hasAnyTranslation) {
        m_isTranslated = true;
        emit translationChanged();
        rebuildLinesVariant();
        emit lyricsChanged();
        emit currentLineIndexChanged();
        return;
    }

    // Собираем уникальные переводимые строки и группируем их в контекстные чанки
    // (до 30 строк / 1500 символов), чтобы длинные треки не обрезались и строки не съезжали
    QList<QPair<QList<int>, QString>> chunks;
    QList<int> curIndices;
    QStringList curTexts;
    int curChars = 0;

    for (int i = 0; i < m_parsedLines.size(); ++i) {
        const auto &line = m_parsedLines[i];
        const QString trimmed = line.text.trimmed();
        if (line.isInstrumental || isInstrumentalLineText(line.text) || trimmed.isEmpty()) {
            continue;
        }
        // Заголовки секций вроде [Verse 1] / [Chorus] оставляем в оригинале без искажений
        if (isSectionHeaderLine(trimmed)) {
            m_parsedLines[i].translation = trimmed;
            continue;
        }

        const QString prepared = preprocessLineForTranslation(trimmed);
        if (!curIndices.isEmpty() && (curIndices.size() >= 30 || curChars + prepared.length() > 1500)) {
            chunks.append(qMakePair(curIndices, curTexts.join(QLatin1Char('\n'))));
            curIndices.clear();
            curTexts.clear();
            curChars = 0;
        }
        curIndices.append(i);
        curTexts.append(prepared);
        curChars += prepared.length() + 1;
    }

    if (!curIndices.isEmpty()) {
        chunks.append(qMakePair(curIndices, curTexts.join(QLatin1Char('\n'))));
    }

    if (chunks.isEmpty()) {
        m_isTranslated = true;
        emit translationChanged();
        rebuildLinesVariant();
        emit lyricsChanged();
        emit currentLineIndexChanged();
        return;
    }

    sendTranslationChunk(chunks, 0, false, m_currentGeneration, m_currentFilePath);
}

void LyricsManager::sendTranslationChunk(const QList<QPair<QList<int>, QString>> &chunks, int chunkIndex, bool bypassProxy, quint64 gen, const QString &curPath)
{
    if (chunkIndex >= chunks.size()) {
        m_isTranslated = true;
        emit translationChanged();
        rebuildLinesVariant();
        emit lyricsChanged();
        emit currentLineIndexChanged();
        return;
    }

    const QList<int> &lineIndices = chunks[chunkIndex].first;
    const QString &queryText = chunks[chunkIndex].second;

    QUrl url(QStringLiteral("https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=ru&dt=t"));
    QUrlQuery postData;
    postData.addQueryItem(QStringLiteral("q"), queryText);

    QNetworkRequest req(url);
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("Mozilla/5.0 (Windows NT 10.0; Win64; x64)"));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/x-www-form-urlencoded"));
    req.setTransferTimeout(12000);

    // Для обхода проблемного прокси используем отдельный временный менеджер,
    // чтобы не сбрасывать настройки прокси у основного m_networkManager
    QNetworkAccessManager *mgr = m_networkManager;
    QNetworkAccessManager *tempDirectMgr = nullptr;
    if (bypassProxy) {
        tempDirectMgr = new QNetworkAccessManager(this);
        tempDirectMgr->setProxy(QNetworkProxy(QNetworkProxy::NoProxy));
        mgr = tempDirectMgr;
    }

    QPointer<LyricsManager> self(this);
    QNetworkReply *reply = mgr->post(req, postData.toString(QUrl::FullyEncoded).toUtf8());
    connect(reply, &QNetworkReply::finished, this, [self, reply, tempDirectMgr, chunks, chunkIndex, lineIndices, bypassProxy, gen, curPath]() {
        const auto err = reply->error();
        const QString errStr = reply->errorString();
        const int httpStatus = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray data = reply->readAll();
        reply->deleteLater();
        if (tempDirectMgr) {
            tempDirectMgr->deleteLater();
        }

        if (!self || self->m_currentGeneration != gen || self->m_currentFilePath != curPath) return;

        if (err == QNetworkReply::NoError) {
            QJsonDocument doc = QJsonDocument::fromJson(data);
            if (doc.isArray()) {
                const QJsonArray topArr = doc.array();
                if (!topArr.isEmpty() && topArr[0].isArray()) {
                    const QJsonArray transItems = topArr[0].toArray();

                    // Точное выравнивание по origPart (item[1]): считаем переводы строк в исходном тексте,
                    // чтобы разбиение одного длинного стиха на несколько предложений не сдвигало следующие строки
                    QStringList aligned(lineIndices.size());
                    int cursor = 0;

                    for (const auto &item : transItems) {
                        if (!item.isArray()) continue;
                        const QJsonArray pair = item.toArray();
                        if (pair.isEmpty()) continue;

                        QString transPart = pair[0].toString();
                        const QString origPart = (pair.size() > 1) ? pair[1].toString() : QString();
                        const int origNl = origPart.count(QLatin1Char('\n'));

                        if (origNl == 0) {
                            if (cursor < aligned.size()) {
                                transPart.replace(QLatin1Char('\n'), QLatin1Char(' '));
                                aligned[cursor] += transPart;
                            }
                        } else if (origNl == 1 && origPart.endsWith(QLatin1Char('\n'))) {
                            if (cursor < aligned.size()) {
                                transPart.replace(QLatin1Char('\n'), QLatin1Char(' '));
                                aligned[cursor] += transPart;
                            }
                            ++cursor;
                        } else {
                            const QStringList splitTrans = transPart.split(QLatin1Char('\n'));
                            for (int k = 0; k <= origNl; ++k) {
                                if (k < splitTrans.size() && cursor < aligned.size()) {
                                    aligned[cursor] += splitTrans[k];
                                }
                                if (k < origNl) {
                                    ++cursor;
                                }
                            }
                        }
                    }

                    for (int idx = 0; idx < lineIndices.size(); ++idx) {
                        const int lineIdx = lineIndices[idx];
                        if (lineIdx >= 0 && lineIdx < self->m_parsedLines.size()) {
                            QString cleaned = postprocessTranslatedLine(aligned[idx]);
                            if (!cleaned.isEmpty()) {
                                self->m_parsedLines[lineIdx].translation = cleaned;
                                // Копируем перевод на повторяющиеся строки (припев / одинаковые фразы), чтобы они совпадали 1:1
                                const QString normOrig = preprocessLineForTranslation(self->m_parsedLines[lineIdx].text.trimmed());
                                for (int dup = 0; dup < self->m_parsedLines.size(); ++dup) {
                                    if (dup != lineIdx && self->m_parsedLines[dup].translation.isEmpty()
                                        && preprocessLineForTranslation(self->m_parsedLines[dup].text.trimmed()) == normOrig) {
                                        self->m_parsedLines[dup].translation = cleaned;
                                    }
                                }
                            }
                        }
                    }

                    // Если переводчик склеил две соседние строки и одна осталась пустой,
                    // допереводим пропущенные строки одиночными запросами (максимум по 1 строке в чанке)
                    QList<QPair<QList<int>, QString>> nextChunks = chunks;
                    if (lineIndices.size() > 1) {
                        QList<QPair<QList<int>, QString>> recovery;
                        for (int idx = 0; idx < lineIndices.size(); ++idx) {
                            const int lineIdx = lineIndices[idx];
                            if (lineIdx >= 0 && lineIdx < self->m_parsedLines.size() && self->m_parsedLines[lineIdx].translation.isEmpty()) {
                                const QString prep = preprocessLineForTranslation(self->m_parsedLines[lineIdx].text.trimmed());
                                if (!prep.isEmpty()) {
                                    recovery.append(qMakePair(QList<int>{lineIdx}, prep));
                                }
                            }
                        }
                        for (int r = recovery.size() - 1; r >= 0; --r) {
                            nextChunks.insert(chunkIndex + 1, recovery[r]);
                        }
                    }

                    self->sendTranslationChunk(nextChunks, chunkIndex + 1, bypassProxy, gen, curPath);
                    return;
                }
            }
        }

        // Если запрос упал на этапе активного прокси, повторяем напрямую без прокси
        const bool hadActiveProxy = QNetworkProxy::applicationProxy().type() != QNetworkProxy::NoProxy
                                 && QNetworkProxy::applicationProxy().type() != QNetworkProxy::DefaultProxy;
        if (!bypassProxy && err != QNetworkReply::NoError && (hadActiveProxy
            || err == QNetworkReply::ProxyConnectionRefusedError
            || err == QNetworkReply::ProxyNotFoundError
            || err == QNetworkReply::ProxyTimeoutError
            || err == QNetworkReply::ProxyAuthenticationRequiredError)) {
            qWarning() << "[LyricsTranslate] Прокси-ошибка, повторяю напрямую:" << errStr;
            self->sendTranslationChunk(chunks, chunkIndex, true, gen, curPath);
            return;
        }

        qWarning() << "[LyricsTranslate] Ошибка перевода:" << err << "HTTP" << httpStatus << errStr;
        self->showNotification(QStringLiteral("Не удалось перевести текст песни (%1)").arg(
            httpStatus > 0 ? QStringLiteral("HTTP %1").arg(httpStatus) : errStr), true);
    });
}
