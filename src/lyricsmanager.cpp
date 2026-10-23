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
{
    m_debounceTimer->setSingleShot(true);

    // Загружаем настройку разрешения онлайн-поиска (по умолчанию включена)
    QSettings settings;
    m_fetchOnline = settings.value(QStringLiteral("lyrics/fetchOnline"), true).toBool();
}

LyricsManager::~LyricsManager()
{
    if (m_debounceTimer) {
        m_debounceTimer->stop();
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
    s.remove(bracketRx);

    // Удаляем слова feat, ft, featuring, vs
    static const QRegularExpression featRx(QStringLiteral(R"(\b(?:feat|ft|featuring|vs)\b)"));
    s.remove(featRx);

    // Заменяем спецсимволы и знаки препинания на пробелы (оставляем буквы и цифры)
    static const QRegularExpression nonAlphaNum(QStringLiteral(R"([^\p{L}\p{N}\s])"));
    s.replace(nonAlphaNum, QStringLiteral(" "));

    // Схлопываем множественные пробелы
    static const QRegularExpression multipleSpaces(QStringLiteral(R"(\s+)"));
    return s.replace(multipleSpaces, QStringLiteral(" ")).trimmed();
}

QString LyricsManager::cleanArtistName(const QString &artist)
{
    static const QRegularExpression splitRegex(
        QStringLiteral(R"(\s*(?:feat\.?|ft\.?|featuring)\s+|\s*[/;&]\s*|\s+&\s+)"),
        QRegularExpression::CaseInsensitiveOption
    );
    const QStringList parts = artist.split(splitRegex, Qt::SkipEmptyParts);
    if (!parts.isEmpty()) {
        return parts.first().trimmed();
    }
    return artist.trimmed();
}

QString LyricsManager::cleanTrackTitle(const QString &title)
{
    QString s = title;
    // Удаляем скобки (...) и [...]
    static const QRegularExpression brackets(QStringLiteral(R"(\s*[\(\[][^\)\]]*[\)\]])"));
    s.remove(brackets);

    // Удаляем суффиксы вида " - Remastered...", " - Live...", " - 2013 Remaster", " - Radio Edit"
    static const QRegularExpression dashSuffix(
        QStringLiteral(R"(\s*-\s*(?:\d{4}\s+)?(?:remaster|remastered|live|radio edit|mono|stereo|bonus track|instrumental|explicit|deluxe).*$)"),
        QRegularExpression::CaseInsensitiveOption
    );
    s.remove(dashSuffix);

    // Удаляем "feat. ..." в конце
    static const QRegularExpression featSuffix(
        QStringLiteral(R"(\s*(?:feat\.?|ft\.?|featuring)\s+.*$)"),
        QRegularExpression::CaseInsensitiveOption
    );
    s.remove(featSuffix);

    return s.trimmed();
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

    // Если в кэше сохранена отметка "не найдено" и 24 часа не прошло
    if (isNegativeCached) {
        m_isLoading = false;
        m_statusText = QStringLiteral("Текст не найден (в кэше 24ч)");
        m_failureReason = QStringLiteral("Ранее не найден на LRCLIB (кэш 24ч)");
        emit isLoadingChanged();
        emit statusTextChanged();
        qDebug() << "[Lyrics] Negative cache hit (24h) for Gen:" << gen;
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
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/0.1"));
    request.setTransferTimeout(10000);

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
    m_searchResults.clear();
    executeCascadeStep(0, gen, filePath, artist, title, album, durationSec);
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

    QUrl url;
    QUrlQuery query;

    // Шаг a: GET /api/get с 4 параметрами
    if (step == 0) {
        url.setUrl(QStringLiteral("https://lrclib.net/api/get"));
        query.addQueryItem(QStringLiteral("artist_name"), artist);
        query.addQueryItem(QStringLiteral("track_name"), title);
        if (!album.isEmpty() && album != QStringLiteral("Синглы")) {
            query.addQueryItem(QStringLiteral("album_name"), album);
        }
        if (durationSec > 0) {
            query.addQueryItem(QStringLiteral("duration"), QString::number(durationSec));
        }
        url.setQuery(query);
    }
    // Шаг b: GET /api/get БЕЗ album_name
    else if (step == 1) {
        url.setUrl(QStringLiteral("https://lrclib.net/api/get"));
        query.addQueryItem(QStringLiteral("artist_name"), artist);
        query.addQueryItem(QStringLiteral("track_name"), title);
        if (durationSec > 0) {
            query.addQueryItem(QStringLiteral("duration"), QString::number(durationSec));
        }
        url.setQuery(query);
    }
    // Шаг c: GET /api/search с исходными track_name и artist_name
    else if (step == 2) {
        url.setUrl(QStringLiteral("https://lrclib.net/api/search"));
        query.addQueryItem(QStringLiteral("track_name"), title);
        if (!artist.isEmpty()) {
            query.addQueryItem(QStringLiteral("artist_name"), artist);
        }
        url.setQuery(query);
    }
    // Шаг d: GET /api/search с очищенными значениями
    else if (step == 3) {
        const QString cleanedTitle = cleanTrackTitle(title);
        const QString cleanedArtist = cleanArtistName(artist);

        if (cleanedTitle == title && cleanedArtist == artist) {
            // Если очищенные строки такие же, как в шаге 2 — пропускаем к шагу e
            executeCascadeStep(4, gen, filePath, artist, title, album, durationSec);
            return;
        }

        url.setUrl(QStringLiteral("https://lrclib.net/api/search"));
        query.addQueryItem(QStringLiteral("track_name"), cleanedTitle);
        if (!cleanedArtist.isEmpty()) {
            query.addQueryItem(QStringLiteral("artist_name"), cleanedArtist);
        }
        url.setQuery(query);
    }
    // Шаг e: GET /api/search с параметром q = "очищенный_исполнитель очищенное_название"
    else if (step == 4) {
        const QString cleanedTitle = cleanTrackTitle(title);
        const QString cleanedArtist = cleanArtistName(artist);
        const QString qParam = (cleanedArtist + QLatin1Char(' ') + cleanedTitle).trimmed();

        url.setUrl(QStringLiteral("https://lrclib.net/api/search"));
        query.addQueryItem(QStringLiteral("q"), qParam);
        url.setQuery(query);
    } else {
        // Каскад исчерпан — оцениваем собранные результаты с расширенным допуском до 6 секунд
        qDebug() << "[LyricsCascade] All 5 steps completed. Evaluating collected candidates with relaxed 6s tolerance...";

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

        if (evaluateSearchResults(accumulatedArray, gen, filePath, artist, title, album, durationSec, 6, true)) {
            return;
        }

        // Ничего не подошло даже с допуском 6 секунд
        const QString cacheKey = calculateCacheKey(filePath, artist, title, album, durationSec);
        saveNotFoundToAppCache(cacheKey);

        m_isLoading = false;
        m_hasLyrics = false;
        m_isInstrumental = false;

        if (!m_searchResults.isEmpty()) {
            m_statusText = QStringLiteral("Результаты есть, но не подошли по длительности/названию (найдено %1)").arg(m_searchResults.size());
            m_failureReason = m_statusText;
        } else {
            m_statusText = QStringLiteral("Нет результатов");
            m_failureReason = QStringLiteral("На сервере LRCLIB не найдено записей для этого трека");
        }

        qDebug() << "[LyricsCascade] Finished. Result:" << m_statusText;

        emit isLoadingChanged();
        emit lyricsChanged();
        emit statusTextChanged();
        emit searchResultsChanged();
        return;
    }

    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/0.1"));
    request.setTransferTimeout(10000);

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
        replyPtr->deleteLater();

        if (!self || self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
            qDebug() << "[LyricsCascade] Discarding response for obsolete Gen:" << gen;
            return;
        }

        qDebug() << "[LyricsCascade] Step" << step << "finished. StatusCode:" << statusCode << "Error:" << netErr;

        if (netErr != QNetworkReply::NoError && statusCode == 0) {
            self->m_isLoading = false;
            if (netErr == QNetworkReply::TimeoutError || netErr == QNetworkReply::OperationCanceledError) {
                self->m_statusText = QStringLiteral("Таймаут (сервер не ответил за 10 с)");
            } else {
                self->m_statusText = QStringLiteral("Ошибка сети: %1").arg(errStr);
            }
            self->m_failureReason = self->m_statusText;
            emit self->isLoadingChanged();
            emit self->statusTextChanged();
            return;
        }

        // Обработка шагов a и b (/api/get)
        if (step == 0 || step == 1) {
            if (statusCode == 200) {
                const QJsonDocument doc = QJsonDocument::fromJson(responseData);
                if (doc.isObject()) {
                    const QJsonObject obj = doc.object();
                    const int candidateId = obj.value(QStringLiteral("id")).toInt();

                    if (!self->m_rejectedIds.contains(candidateId)) {
                        const bool isInst = obj.value(QStringLiteral("instrumental")).toBool(false);
                        const QString synced = obj.value(QStringLiteral("syncedLyrics")).toString();
                        const QString plain = obj.value(QStringLiteral("plainLyrics")).toString();
                        const QString matchedTitle = obj.value(QStringLiteral("trackName")).toString();
                        const QString matchedArtist = obj.value(QStringLiteral("artistName")).toString();
                        const QString matchedAlbum = obj.value(QStringLiteral("albumName")).toString();
                        const int matchedDuration = obj.value(QStringLiteral("duration")).toInt();

                        const QString durText = QStringLiteral("%1:%2").arg(matchedDuration / 60).arg(matchedDuration % 60, 2, 10, QChar('0'));
                        const QString matchedInfo = QStringLiteral("%1 — %2 (%3, %4)").arg(matchedArtist, matchedTitle, matchedAlbum, durText);
                        const QString cacheKey = self->calculateCacheKey(filePath, artist, title, album, durationSec);

                        if (isInst) {
                            self->saveToAppCache(cacheKey, QString(), false, true, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                            self->applyLyrics(QString(), false, true, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                            qDebug() << "[LyricsCascade] Applied instrumental at Step" << step;
                            return;
                        }

                        if (!synced.trimmed().isEmpty()) {
                            self->saveToAppCache(cacheKey, synced, true, false, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                            self->applyLyrics(synced, true, false, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                            qDebug() << "[LyricsCascade] Applied synced at Step" << step << matchedInfo;
                            return;
                        } else if (!plain.trimmed().isEmpty()) {
                            self->saveToAppCache(cacheKey, plain, false, false, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                            self->applyLyrics(plain, false, false, QStringLiteral("LRCLIB (без синхронизации)"), matchedInfo, candidateId);
                            qDebug() << "[LyricsCascade] Applied plain at Step" << step << matchedInfo;
                            return;
                        }
                    }
                }
            }
            // Переходим к следующему шагу каскада
            self->executeCascadeStep(step + 1, gen, filePath, artist, title, album, durationSec);
            return;
        }

        // Обработка шагов c, d, e (/api/search)
        if (statusCode == 200) {
            const QJsonDocument doc = QJsonDocument::fromJson(responseData);
            if (doc.isArray()) {
                const QJsonArray array = doc.array();
                qDebug() << "[LyricsCascade] Step" << step << "returned" << array.size() << "candidates";

                // Добавляем кандидатов в общий список
                for (const auto &val : array) {
                    const QJsonObject item = val.toObject();
                    const int candidateId = item.value(QStringLiteral("id")).toInt();

                    // Проверяем, нет ли уже такого кандидата в m_searchResults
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

                // Оцениваем совпадение со строгим допуском 3 секунды
                if (self->evaluateSearchResults(array, gen, filePath, artist, title, album, durationSec, 3, false)) {
                    return;
                }
            }
        }

        // Переходим к следующему шагу каскада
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
        if (durationSec > 0 && (diff > maxToleranceSec || itemDuration <= 0)) {
            continue;
        }

        const QString normItemTitle = normalizeText(itemTitle);
        const QString normItemArtist = normalizeText(itemArtist);

        // Проверка совпадения исполнителя
        const bool artistExact = (!normTargetArtist.isEmpty() && normItemArtist == normTargetArtist)
                              || (!cleanTargetArtist.isEmpty() && normItemArtist == cleanTargetArtist);
        const bool artistContains = (!normTargetArtist.isEmpty() && (normItemArtist.contains(normTargetArtist) || normTargetArtist.contains(normItemArtist)))
                                 || (!cleanTargetArtist.isEmpty() && (normItemArtist.contains(cleanTargetArtist) || cleanTargetArtist.contains(normItemArtist)));

        if (!artistExact && !artistContains) {
            continue;
        }

        // Проверка совпадения названия
        const bool titleExact = (normItemTitle == normTargetTitle) || (normItemTitle == cleanTargetTitle);
        const bool titleContains = (!normTargetTitle.isEmpty() && (normItemTitle.contains(normTargetTitle) || normTargetTitle.contains(normItemTitle)))
                                || (!cleanTargetTitle.isEmpty() && (normItemTitle.contains(cleanTargetTitle) || cleanTargetTitle.contains(normItemTitle)));

        if (!titleExact && !titleContains) {
            continue;
        }

        int score = 0;
        if (titleExact) score += 12;
        else if (titleContains) score += 6;

        if (artistExact) score += 10;
        else if (artistContains) score += 5;

        score += (maxToleranceSec - diff);
        if (!itemSynced.trimmed().isEmpty()) score += 5;
        if (isInst) score += 4;

        if (score > bestScore) {
            bestScore = score;
            bestIndex = i;
        }
    }

    if (bestIndex >= 0 && bestScore >= 12) {
        const QJsonObject bestItem = array.at(bestIndex).toObject();
        const int candidateId = bestItem.value(QStringLiteral("id")).toInt();
        const QString synced = bestItem.value(QStringLiteral("syncedLyrics")).toString();
        const QString plain = bestItem.value(QStringLiteral("plainLyrics")).toString();
        const bool isInst = bestItem.value(QStringLiteral("instrumental")).toBool(false);

        const QString matchedTitle = bestItem.value(QStringLiteral("trackName")).toString();
        const QString matchedArtist = bestItem.value(QStringLiteral("artistName")).toString();
        const QString matchedAlbum = bestItem.value(QStringLiteral("albumName")).toString();
        const int matchedDuration = bestItem.value(QStringLiteral("duration")).toInt();

        const QString durText = QStringLiteral("%1:%2").arg(matchedDuration / 60).arg(matchedDuration % 60, 2, 10, QChar('0'));
        const QString matchedInfo = QStringLiteral("%1 — %2 (%3, %4)").arg(matchedArtist, matchedTitle, matchedAlbum, durText);
        const QString cacheKey = calculateCacheKey(filePath, artist, title, album, durationSec);

        const QString srcBadge = isRelaxed ? QStringLiteral("LRCLIB (допуск 6с)") : QStringLiteral("LRCLIB");

        if (isInst) {
            saveToAppCache(cacheKey, QString(), false, true, srcBadge, matchedInfo, candidateId);
            applyLyrics(QString(), false, true, srcBadge, matchedInfo, candidateId);
            qDebug() << "[LyricsCascade] Auto-applied instrumental candidate for Gen:" << gen << matchedInfo;
            return true;
        }

        if (!synced.trimmed().isEmpty()) {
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
        }
    }

    return false;
}

void LyricsManager::adjustSyncOffset(qint64 deltaMs)
{
    m_offsetMs += deltaMs;
    emit offsetChanged();

    for (auto &entry : m_parsedLines) {
        entry.timeMs = qMax<qint64>(0, entry.baseTimeMs + m_offsetMs);
    }

    std::sort(m_parsedLines.begin(), m_parsedLines.end(), [](const LyricLineEntry &a, const LyricLineEntry &b) {
        return a.timeMs < b.timeMs;
    });

    computeWordTimings(m_parsedLines);
    rebuildLinesVariant();

    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    saveToAppCache(cacheKey, m_rawLyricsContent, m_isSynced, m_isInstrumental, m_sourceName, m_matchedTrackInfo, m_currentLyricsId);

    emit lyricsChanged();
    emit currentLineIndexChanged();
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

        for (qint64 ts : timestamps) {
            LyricLineEntry entry;
            entry.baseTimeMs = ts;
            entry.timeMs = ts;
            entry.text = text;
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
    // Регулярное выражение для очистки строки от тегов
    static const QRegularExpression inlineTagRx(QStringLiteral(R"(<[^>]+>)"));

    for (int i = 0; i < lines.size(); ++i) {
        auto &lineEntry = lines[i];
        lineEntry.words.clear();

        QString cleanText = lineEntry.text;
        cleanText.remove(inlineTagRx);

        const QStringList wordTokens = cleanText.split(QRegularExpression(QStringLiteral(R"(\s+)")), Qt::SkipEmptyParts);
        const qint64 lineStart = lineEntry.timeMs;

        if (wordTokens.isEmpty()) {
            lineEntry.endTimeMs = lineStart + 2000;
            continue;
        }

        qint64 lineEnd = lineStart + 3000;
        if (i + 1 < lines.size()) {
            const qint64 nextStart = lines[i + 1].timeMs;
            const qint64 gap = nextStart - lineStart;
            if (gap > 0) {
                if (gap <= 6000) {
                    // Короткая пауза между строками: строка звучит почти до начала следующей
                    lineEnd = nextStart - 100;
                } else {
                    // Длинная пауза/инструментальный проигрыш: пение длится пропорционально количеству слов
                    const qint64 singEstimate = static_cast<qint64>(wordTokens.size()) * 450 + 800;
                    const qint64 estimatedSingTime = std::clamp<qint64>(singEstimate, 1500, 7000);
                    lineEnd = lineStart + qMin(gap - 300, estimatedSingTime);
                }
            }
        } else {
            // Последняя строка песни
            const qint64 singEstimate = static_cast<qint64>(wordTokens.size()) * 500 + 1000;
            const qint64 estimatedSingTime = std::clamp<qint64>(singEstimate, 2000, 8000);
            lineEnd = lineStart + estimatedSingTime;
        }

        lineEntry.endTimeMs = lineEnd;

        // Распределяем длительность между словами пропорционально количеству букв (весу слова)
        int totalWeight = 0;
        QList<int> weights;
        weights.reserve(wordTokens.size());
        for (const QString &tok : wordTokens) {
            int w = qMax(2, tok.length());
            weights.append(w);
            totalWeight += w;
        }

        const qint64 totalDur = qMax<qint64>(300, lineEnd - lineStart);
        qint64 curWordStart = lineStart;

        for (int k = 0; k < wordTokens.size(); ++k) {
            const qint64 wordDur = (totalDur * weights[k]) / qMax(1, totalWeight);
            const qint64 wordEnd = (k == wordTokens.size() - 1) ? lineEnd : (curWordStart + wordDur);

            LyricWordEntry wordEntry;
            wordEntry.word = wordTokens[k];
            wordEntry.startTimeMs = curWordStart;
            wordEntry.endTimeMs = wordEnd;
            lineEntry.words.append(wordEntry);

            curWordStart = wordEnd;
        }
    }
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
    if (lineEntry.words.isEmpty()) {
        return lineEntry.text.toHtmlEscaped();
    }

    const QString accentHex = accentColor.isValid() ? accentColor.name() : QStringLiteral("#64b5f6");
    const QString primaryHex = primaryColor.isValid() ? primaryColor.name() : QStringLiteral("#ffffff");
    const QString dimHex = dimColor.isValid()
        ? (dimColor.alpha() < 255 ? dimColor.name(QColor::HexArgb) : dimColor.name())
        : QStringLiteral("#888888");

    QString html;
    html.reserve(lineEntry.text.length() * 4 + 64);

    for (int i = 0; i < lineEntry.words.size(); ++i) {
        const auto &w = lineEntry.words.at(i);
        const bool isCurrentWord = (currentPosMs >= w.startTimeMs && currentPosMs < w.endTimeMs);
        const bool isPastWord = (currentPosMs >= w.endTimeMs);

        const QString escapedWord = w.word.toHtmlEscaped();

        if (isCurrentWord) {
            // Текущее поющееся слово: акцентный цвет альбома + жирный шрифт
            html.append(QStringLiteral("<font color=\"%1\"><b>%2</b></font>").arg(accentHex, escapedWord));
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
        QVariantMap map;
        map.insert(QStringLiteral("time"), item.timeMs);
        map.insert(QStringLiteral("endTime"), item.endTimeMs);
        map.insert(QStringLiteral("text"), item.text);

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
                if (!usltList.isEmpty()) {
                    auto *uslt = dynamic_cast<TagLib::ID3v2::UnsynchronizedLyricsFrame*>(usltList.front());
                    if (uslt) {
                        extractedLyrics = QString::fromStdWString(uslt->text().toWString()).trimmed();
                        tagType = QStringLiteral("ID3v2 (USLT)");
                    }
                }
            }
        }
    }
    // 2. FLAC: Xiph Comment LYRICS
    else if (ext == QStringLiteral("flac")) {
        TagLib::FLAC::File flacFile(fileName);
        if (flacFile.isValid() && flacFile.xiphComment()) {
            const auto &map = flacFile.xiphComment()->fieldListMap();
            if (map.contains("LYRICS") && !map["LYRICS"].isEmpty()) {
                extractedLyrics = QString::fromStdWString(map["LYRICS"].front().toWString()).trimmed();
                tagType = QStringLiteral("FLAC (LYRICS)");
            } else if (map.contains("UNSYNCEDLYRICS") && !map["UNSYNCEDLYRICS"].isEmpty()) {
                extractedLyrics = QString::fromStdWString(map["UNSYNCEDLYRICS"].front().toWString()).trimmed();
                tagType = QStringLiteral("FLAC (UNSYNCEDLYRICS)");
            }
        }
    }
    // 3. OGG: Xiph Comment LYRICS
    else if (ext == QStringLiteral("ogg")) {
        TagLib::Ogg::Vorbis::File oggFile(fileName);
        if (oggFile.isValid() && oggFile.tag()) {
            const auto &map = oggFile.tag()->fieldListMap();
            if (map.contains("LYRICS") && !map["LYRICS"].isEmpty()) {
                extractedLyrics = QString::fromStdWString(map["LYRICS"].front().toWString()).trimmed();
                tagType = QStringLiteral("Vorbis (LYRICS)");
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
        // Ограничение пометки "не найдено" сокращено до 24 часов (24 * 3600 секунд)
        if (now - cachedTime < 24 * 3600) {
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

