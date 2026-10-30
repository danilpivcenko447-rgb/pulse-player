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

    // Загружаем настройку разрешения онлайн-поиска (по умолчанию включена)
    QSettings settings;
    m_fetchOnline = settings.value(QStringLiteral("lyrics/fetchOnline"), true).toBool();
    m_providerLrcRed = settings.value(QStringLiteral("lyrics/providerLrcRed"), true).toBool();
    m_providerLrclib = settings.value(QStringLiteral("lyrics/providerLrclib"), true).toBool();
    m_providerKugou = settings.value(QStringLiteral("lyrics/providerKugou"), true).toBool();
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
    if (!filePath.isEmpty() && tryLoadFromTags(filePath)) {
        qDebug() << "[Lyrics] Loaded lyrics from tags for Gen:" << gen;
        return;
    }

    // 2. Приоритет: локальный .lrc файл рядом с треком
    if (!filePath.isEmpty() && tryLoadBesideFile(filePath)) {
        qDebug() << "[Lyrics] Loaded local .lrc beside file for Gen:" << gen;
        return;
    }

    const int durationSec = static_cast<int>(durationMs / 1000);
    const QString cacheKey = calculateCacheKey(filePath, artist, title, album, durationSec);

    // 3. Приоритет: локальный кэш приложения в AppData
    bool isNegativeCached = false;
    if (tryLoadFromAppCache(cacheKey, isNegativeCached)) {
        qDebug() << "[Lyrics] Loaded lyrics from app cache for Gen:" << gen;
        return;
    }

    // Если в кэше сохранена отметка "не найдено" и 30 минут не прошло
    if (isNegativeCached) {
        m_isLoading = false;
        m_statusText = QStringLiteral("Текст не найден ранее");
        m_failureReason = QStringLiteral("Ранее не найден на LRCLIB (нажмите «Повторить» для нового поиска)");
        emit isLoadingChanged();
        emit statusTextChanged();
        qDebug() << "[Lyrics] Negative cache hit for Gen:" << gen;
        return;
    }

    // 4. Приоритет: онлайн-запрос к LRCLIB с дебаунсингом 400 мс
    if (!m_fetchOnline) {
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

void LyricsManager::queryLrcRed(quint64 gen, const QString &filePath, const QString &artist, const QString &title, int durationSec)
{
    if (m_currentGeneration != gen || m_currentFilePath != filePath) return;

    abortCurrentReply();

    const QString cleanTitle = cleanTrackTitle(title);
    const QString cleanArtist = cleanArtistName(artist);
    const QString queryStr = (cleanArtist + QLatin1Char(' ') + cleanTitle).trimmed();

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

    connect(reply, &QNetworkReply::finished, this, [self, replyPtr, gen, filePath, artist, title, durationSec]() {
        if (!replyPtr || !self) return;
        if (self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
            replyPtr->deleteLater();
            return;
        }

        bool foundTtml = false;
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
                    const double hitDur = hit.value(QStringLiteral("duration")).toDouble();
                    const int hitSec = static_cast<int>(hitDur);

                    int diff = durationSec > 0 ? qAbs(hitSec - durationSec) : 0;
                    if (diff <= 8 && diff < bestDiff && !hitIsrc.isEmpty()) {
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

            connect(ttmlReply, &QNetworkReply::finished, self, [self, ttmlReply, gen, filePath, artist, title, durationSec]() {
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
                        ttmlReply->deleteLater();
                        return;
                    }
                }
                ttmlReply->deleteLater();

                // Фолбэк к следующему провайдеру: LRCLIB
                if (self->m_providerLrclib) {
                    self->executeCascadeStep(0, gen, filePath, artist, title, QString(), durationSec);
                } else if (self->m_providerKugou) {
                    self->queryKuGou(gen, filePath, artist, title, durationSec);
                }
            });
            return;
        }

        // Если на lrc.red ничего не найдено — переходим к LRCLIB
        if (self->m_providerLrclib) {
            self->executeCascadeStep(0, gen, filePath, artist, title, QString(), durationSec);
        } else if (self->m_providerKugou) {
            self->queryKuGou(gen, filePath, artist, title, durationSec);
        }
    });
}

void LyricsManager::queryKuGou(quint64 gen, const QString &filePath, const QString &artist, const QString &title, int durationSec)
{
    if (m_currentGeneration != gen || m_currentFilePath != filePath) return;

    abortCurrentReply();

    const QString cleanTitle = cleanTrackTitle(title);
    const QString cleanArtist = cleanArtistName(artist);
    const QString keyword = (cleanArtist + QLatin1Char(' ') + cleanTitle).trimmed();

    QUrl searchUrl(QStringLiteral("https://mobileservice.kugou.com/api/v3/search/song"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("version"), QStringLiteral("9108"));
    q.addQueryItem(QStringLiteral("plat"), QStringLiteral("0"));
    q.addQueryItem(QStringLiteral("pagesize"), QStringLiteral("8"));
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

    connect(reply, &QNetworkReply::finished, this, [self, replyPtr, gen, filePath, artist, title, durationSec]() {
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
                const QString hash = item.value(QStringLiteral("hash")).toString();
                const int dur = item.value(QStringLiteral("duration")).toInt();
                int diff = durationSec > 0 ? qAbs(dur - durationSec) : 0;
                if (diff <= 10 && diff < bestDiff && !hash.isEmpty()) {
                    bestDiff = diff;
                    songHash = hash;
                }
            }
        }
        replyPtr->deleteLater();

        if (songHash.isEmpty()) {
            self->m_isLoading = false;
            self->m_hasLyrics = false;
            self->m_statusText = QStringLiteral("Текст не найден");
            self->m_failureReason = QStringLiteral("Текст не найден ни у одного из активных провайдеров");
            emit self->isLoadingChanged();
            emit self->lyricsChanged();
            emit self->statusTextChanged();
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

        connect(candReply, &QNetworkReply::finished, self, [self, candReply, gen, filePath, artist, title, durationSec]() {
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
                self->m_isLoading = false;
                self->m_hasLyrics = false;
                self->m_statusText = QStringLiteral("Текст не найден");
                emit self->isLoadingChanged();
                emit self->lyricsChanged();
                emit self->statusTextChanged();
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

            connect(dlReply, &QNetworkReply::finished, self, [self, dlReply, gen, filePath, artist, title]() {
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
                        dlReply->deleteLater();
                        return;
                    }
                }
                dlReply->deleteLater();

                self->m_isLoading = false;
                self->m_hasLyrics = false;
                self->m_statusText = QStringLiteral("Текст не найден");
                emit self->isLoadingChanged();
                emit self->lyricsChanged();
                emit self->statusTextChanged();
            });
        });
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

        // 1. Временные перегрузки сервера LRCLIB (503 Service Unavailable / 429 Too Many Requests)
        if (statusCode == 503 || statusCode == 429) {
            int waitMs = 1200;
            if (!retryAfterHeader.isEmpty()) {
                bool ok = false;
                const int parsedSec = retryAfterHeader.toInt(&ok);
                if (ok && parsedSec > 0) {
                    waitMs = parsedSec * 1000;
                }
            }
            waitMs += QRandomGenerator::global()->bounded(100, 400);

            if (self->m_retryCount < 2) {
                self->m_retryCount++;
                self->m_statusText = QStringLiteral("Сервер LRCLIB занят, повтор через %1 с...").arg(QString::number(waitMs / 1000.0, 'f', 1));
                emit self->statusTextChanged();
                qDebug() << "[LyricsCascade] Server 503/429. Retrying in" << waitMs << "ms (attempt" << self->m_retryCount << ")...";

                if (self->m_retryTimer) {
                    self->m_retryTimer->stop();
                    self->m_retryTimer->disconnect();
                }
                connect(self->m_retryTimer, &QTimer::timeout, self, [self, step, gen, filePath, artist, title, album, durationSec]() {
                    if (self && self->m_currentGeneration == gen && self->m_currentFilePath == filePath) {
                        self->executeCascadeStep(step, gen, filePath, artist, title, album, durationSec);
                    }
                });
                self->m_retryTimer->start(waitMs);
                return;
            } else {
                // Превышен лимит попыток повтора — сообщаем об этом БЕЗ записи "не найдено" в кэш!
                self->m_isLoading = false;
                if (statusCode == 429) {
                    self->m_statusText = QStringLiteral("Превышен лимит запросов к серверу LRCLIB (429)");
                } else {
                    self->m_statusText = QStringLiteral("Сервер LRCLIB перегружен (503). Попробуйте обновить позже.");
                }
                self->m_failureReason = self->m_statusText;
                emit self->isLoadingChanged();
                emit self->statusTextChanged();
                return;
            }
        }

        // 2. Ошибки сети / таймауты (также НЕ кэшируются как "не найдено"!)
        if (netErr != QNetworkReply::NoError && (statusCode == 0 || statusCode >= 500)) {
            self->m_isLoading = false;
            if (netErr == QNetworkReply::TimeoutError || netErr == QNetworkReply::OperationCanceledError) {
                self->m_statusText = QStringLiteral("Таймаут подключения к серверу текстов");
            } else {
                self->m_statusText = QStringLiteral("Ошибка сети при поиске текста: %1").arg(errStr);
            }
            self->m_failureReason = self->m_statusText;
            emit self->isLoadingChanged();
            emit self->statusTextChanged();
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
            saveToAppCache(cacheKey, QString(), false, true, srcBadge, matchedInfo, candidateId);
            applyLyrics(QString(), false, true, srcBadge, matchedInfo, candidateId);
            qDebug() << "[LyricsCascade] Auto-applied instrumental candidate for Gen:" << gen << matchedInfo;
            return true;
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

    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);

    if (isInst) {
        saveToAppCache(cacheKey, QString(), false, true, QStringLiteral("LRCLIB (вручную)"), matchedInfo, id);
        applyLyrics(QString(), false, true, QStringLiteral("LRCLIB (вручную)"), matchedInfo, id);
    } else if (!synced.trimmed().isEmpty()) {
        saveToAppCache(cacheKey, synced, true, false, QStringLiteral("LRCLIB (вручную)"), matchedInfo, id);
        applyLyrics(synced, true, false, QStringLiteral("LRCLIB (вручную)"), matchedInfo, id);
    } else if (!plain.trimmed().isEmpty()) {
        saveToAppCache(cacheKey, plain, false, false, QStringLiteral("LRCLIB (вручную, без синхронизации)"), matchedInfo, id);
        applyLyrics(plain, false, false, QStringLiteral("LRCLIB (вручную, без синхронизации)"), matchedInfo, id);
    }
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
        return false;
    }
    // Быстрая проверка на частые обозначения проигрыша или многоточия
    if (trimmed == QStringLiteral("...") || trimmed == QStringLiteral("…") ||
        trimmed == QStringLiteral("..") || trimmed == QStringLiteral("....") ||
        trimmed == QStringLiteral(". . .") || trimmed == QStringLiteral(". . . .") ||
        trimmed == QStringLiteral("♪ ♪ ♪") || trimmed == QStringLiteral("♪") ||
        trimmed == QStringLiteral("♫") || trimmed == QStringLiteral("♫ ♫") ||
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
        } else if (!ch.isSpace() && ch != QLatin1Char('-') && ch != QLatin1Char('~')) {
            onlyPauseChars = false;
            break;
        }
    }

    if (onlyPauseChars && dotOrNoteCount >= 1) {
        return true;
    }

    return false;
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
            entry.text = text;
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

        // Если строка является инструментальным проигрышем (пауза или "..."),
        // не генерируем пословные тайминги, а продлеваем отображение до следующей строки
        if (lineEntry.isInstrumental || isInstrumentalLineText(lineEntry.text)) {
            lineEntry.isInstrumental = true;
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
                if (gap <= totalEstimatedDur + 300) {
                    lineEnd = lineStart + qMax<qint64>(300, gap - 80);
                } else if (gap >= 6000) {
                    // При наличии длинной паузы (соло/проигрыш) пение строки завершается естественно,
                    // не растягиваясь на весь инструментальный промежуток
                    const qint64 naturalSingTime = totalEstimatedDur + 600;
                    lineEnd = lineStart + qMin(naturalSingTime, gap - 2500);
                } else {
                    // Оставляем естественную дыхательную паузу перед следующей строкой
                    const qint64 maxSingTime = gap - 350;
                    const qint64 reasonableTime = qMin(maxSingTime, qMax(totalEstimatedDur, static_cast<qint64>(gap * 0.72)));
                    lineEnd = lineStart + qMax<qint64>(400, reasonableTime);
                }
            }
        } else {
            lineEnd = lineStart + qMax<qint64>(1800, totalEstimatedDur + 400);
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

    // Минимальная пауза без слов (5 секунд) для отображения анимированного проигрыша
    constexpr qint64 kMinBreakMs = 5000;
    QList<LyricLineEntry> result;
    result.reserve(lines.size() + 8);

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

            // Если текущая или следующая строка уже инструментальная (например, строка с "..." в LRC),
            // не вставляем дополнительный искусственный проигрыш
            if (curLine.isInstrumental || isInstrumentalLineText(curLine.text) ||
                nextLine.isInstrumental || isInstrumentalLineText(nextLine.text)) {
                continue;
            }

            // Время окончания пения текущей строки
            qint64 singEnd = curLine.endTimeMs;
            if (singEnd <= curLine.timeMs) {
                singEnd = curLine.timeMs + 2500;
            }

            // Если до начала следующей строки остаётся пауза не менее kMinBreakMs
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
                lastEnd = lastLine.timeMs + 2500;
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

    lines = std::move(result);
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
        const bool isInst = item.isInstrumental || isInstrumentalLineText(item.text);
        QVariantMap map;
        map.insert(QStringLiteral("time"), item.timeMs);
        map.insert(QStringLiteral("endTime"), item.endTimeMs);
        map.insert(QStringLiteral("text"), item.text);
        map.insert(QStringLiteral("isInstrumental"), isInst);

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
        if (parseLrcString(rawText, parsed, lrcOffset) && !parsed.isEmpty()) {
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
                applyLyrics(content, true, false, QStringLiteral("Локальный .lrc"), matchedInfo);

                // Сохраняем в кэш приложения, чтобы в следующий раз было доступно мгновенно
                const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
                const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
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
    // 3. OGG: Xiph Comment LYRICS (регистронезависимый поиск)
    else if (ext == QStringLiteral("ogg")) {
        TagLib::Ogg::Vorbis::File oggFile(fileName);
        if (oggFile.isValid() && oggFile.tag()) {
            const auto &map = oggFile.tag()->fieldListMap();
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
                        tagType = QStringLiteral("Vorbis (%1)").arg(key);
                        break;
                    }
                }
            }
        }
    }
    // 4. M4A: атом \xa9lyr
    else if (ext == QStringLiteral("m4a")) {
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
    bool saved = false;
    QString tagFormatName;

#ifdef Q_OS_WIN
    const wchar_t *fileName = reinterpret_cast<const wchar_t*>(audioInfo.absoluteFilePath().utf16());
#else
    const char *fileName = audioInfo.absoluteFilePath().toUtf8().constData();
#endif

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
                frame->setText(TagLib::String(content.toStdWString()));
                tag->addFrame(frame);
                saved = mpegFile.save();
                tagFormatName = QStringLiteral("ID3v2 (USLT)");
            }
        }
    }
    // 2. FLAC: Xiph Comment LYRICS и UNSYNCEDLYRICS
    else if (ext == QStringLiteral("flac")) {
        TagLib::FLAC::File flacFile(fileName);
        if (flacFile.isValid()) {
            TagLib::Ogg::XiphComment *comment = flacFile.xiphComment(true);
            if (comment) {
                comment->addField("LYRICS", TagLib::String(content.toStdWString()), true);
                comment->addField("UNSYNCEDLYRICS", TagLib::String(content.toStdWString()), true);
                saved = flacFile.save();
                tagFormatName = QStringLiteral("FLAC (LYRICS)");
            }
        }
    }
    // 3. OGG Vorbis: Xiph Comment LYRICS
    else if (ext == QStringLiteral("ogg")) {
        TagLib::Ogg::Vorbis::File oggFile(fileName);
        if (oggFile.isValid() && oggFile.tag()) {
            TagLib::Ogg::XiphComment *comment = oggFile.tag();
            comment->addField("LYRICS", TagLib::String(content.toStdWString()), true);
            saved = oggFile.save();
            tagFormatName = QStringLiteral("Vorbis (LYRICS)");
        }
    }
    // 4. M4A / MP4: атом \xa9lyr
    else if (ext == QStringLiteral("m4a") || ext == QStringLiteral("mp4")) {
        TagLib::MP4::File mp4File(fileName);
        if (mp4File.isValid() && mp4File.tag()) {
            TagLib::StringList list;
            list.append(TagLib::String(content.toStdWString()));
            mp4File.tag()->setItem("\xa9lyr", TagLib::MP4::Item(list));
            saved = mp4File.save();
            tagFormatName = QStringLiteral("MP4 (©lyr)");
        }
    }
    else {
        showNotification(QStringLiteral("Формат .%1 не поддерживает вшивание текста в теги").arg(ext), true);
        return false;
    }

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
