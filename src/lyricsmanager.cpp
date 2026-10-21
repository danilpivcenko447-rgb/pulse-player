#include "lyricsmanager.h"

#include <QFileInfo>
#include <QDir>
#include <QFile>
#include <QTextStream>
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
    if (m_currentReply) {
        m_currentReply->abort();
        m_currentReply->deleteLater();
        m_currentReply = nullptr;
    }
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

bool LyricsManager::canSaveBeside() const
{
    return m_hasLyrics && !m_currentFilePath.isEmpty() && QFile::exists(m_currentFilePath);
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

    if (m_currentReply) {
        m_currentReply->abort();
        m_currentReply->deleteLater();
        m_currentReply = nullptr;
    }

    m_isLoading = false;
    m_hasLyrics = false;
    m_isSynced = false;
    m_currentLineIndex = -1;
    m_offsetMs = 0;
    m_plainLyrics.clear();
    m_rawLyricsContent.clear();
    m_parsedLines.clear();
    m_linesVariant.clear();
    m_statusText.clear();
    m_sourceName.clear();
    m_matchedTrackInfo.clear();
    m_currentLyricsId = -1;
    m_rejectedIds.clear();
    m_searchResults.clear();

    emit isLoadingChanged();
    emit lyricsChanged();
    emit currentLineIndexChanged();
    emit statusTextChanged();
    emit offsetChanged();
    emit searchResultsChanged();
}

QString LyricsManager::normalizeText(const QString &input)
{
    QString s = input.toLower();

    // Удаляем всё внутри скобок (feat. ...), [Remastered], (Bonus Track) и т.д.
    static const QRegularExpression bracketRx(QStringLiteral(R"(\s*[\(\[][^\)\]]*[\)\]])"));
    s.remove(bracketRx);

    // Удаляем слова feat, ft, featuring, vs
    static const QRegularExpression featRx(QStringLiteral(R"(\b(?:feat|ft|featuring|vs)\b)"));
    s.remove(featRx);

    // Заменяем спецсимволы и пунктуацию на пробелы (оставляем буквы и цифры)
    static const QRegularExpression nonAlphaNum(QStringLiteral(R"([^\p{L}\p{N}\s])"));
    s.replace(nonAlphaNum, QStringLiteral(" "));

    // Схлопываем множественные пробелы
    static const QRegularExpression multipleSpaces(QStringLiteral(R"(\s+)"));
    return s.replace(multipleSpaces, QStringLiteral(" ")).trimmed();
}

void LyricsManager::loadLyricsForTrack(const QString &filePath,
                                      const QString &artist,
                                      const QString &title,
                                      const QString &album,
                                      qint64 durationMs)
{
    // Увеличиваем счётчик поколения запроса — все старые асинхронные ответы автоматически аннулируются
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

    // 1. Приоритет: локальный .lrc рядом с файлом трека (мгновенно)
    if (!filePath.isEmpty() && tryLoadBesideFile(filePath)) {
        qDebug() << "[Lyrics] Loaded local .lrc beside file for Gen:" << gen;
        return;
    }

    // 2. Приоритет: встроенные теги аудиофайла (USLT, SYLT, LYRICS)
    if (!filePath.isEmpty() && tryLoadFromTags(filePath)) {
        qDebug() << "[Lyrics] Loaded lyrics from tags for Gen:" << gen;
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

    // Если в кэше сохранена отметка "не найдено" и 7 дней не прошло
    if (isNegativeCached) {
        m_isLoading = false;
        m_statusText = QStringLiteral("Текст не найден (в кэше)");
        emit isLoadingChanged();
        emit statusTextChanged();
        qDebug() << "[Lyrics] Negative cache hit for Gen:" << gen;
        return;
    }

    // 4. Приоритет: онлайн-запрос к LRCLIB с дебаунсингом 400 мс
    if (!m_fetchOnline) {
        m_isLoading = false;
        m_statusText = QStringLiteral("Текст не найден (онлайн-поиск выключен)");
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

        // Проверяем, что за 400 мс трек не сменился
        if (self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
            qDebug() << "[Lyrics] Debounce timer expired for obsolete Gen:" << gen
                     << "(Current is:" << self->m_currentGeneration << ")";
            return;
        }

        qDebug() << "[Lyrics] Debounce timer fired for Gen:" << gen
                 << "Starting request for:" << title << "by" << artist;
        self->requestFromLrclib(gen, filePath, artist, title, album, durationSec);
    });

    m_debounceTimer->start(400); // 400 мс задержка
}

void LyricsManager::retrySearch()
{
    if (m_currentTitle.isEmpty()) {
        return;
    }

    const quint64 gen = ++m_currentGeneration;

    if (m_debounceTimer) {
        m_debounceTimer->stop();
    }
    if (m_currentReply) {
        m_currentReply->abort();
        m_currentReply->deleteLater();
        m_currentReply = nullptr;
    }

    m_isLoading = true;
    m_statusText = QStringLiteral("Повторный онлайн-поиск...");
    emit isLoadingChanged();
    emit statusTextChanged();

    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    requestFromLrclib(gen, m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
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

void LyricsManager::adjustSyncOffset(qint64 deltaMs)
{
    m_offsetMs += deltaMs;
    emit offsetChanged();

    // Обновляем таймкоды всех распарсенных строк
    for (auto &entry : m_parsedLines) {
        entry.timeMs = qMax<qint64>(0, entry.baseTimeMs + m_offsetMs);
    }

    // Пересортировываем по возрастанию
    std::sort(m_parsedLines.begin(), m_parsedLines.end(), [](const LyricLineEntry &a, const LyricLineEntry &b) {
        return a.timeMs < b.timeMs;
    });

    rebuildLinesVariant();

    // Сохраняем обновлённый сдвиг в кэш трека
    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    saveToAppCache(cacheKey, m_rawLyricsContent, m_isSynced, m_sourceName, m_matchedTrackInfo, m_currentLyricsId);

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
    m_linesVariant.clear();
    m_parsedLines.clear();
    m_plainLyrics.clear();
    m_rawLyricsContent.clear();

    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
    saveToAppCache(cacheKey, QString(), false, QString(), QString(), -1);

    if (!m_searchResults.isEmpty()) {
        m_statusText = QStringLiteral("Текст отклонён. Выберите подходящий вариант:");
    } else {
        m_statusText = QStringLiteral("Текст отклонён. Выполняется поиск вариантов...");
        fallbackSearchLrclib(m_currentGeneration, m_currentFilePath, m_currentArtist, m_currentTitle, durationSec);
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
    const QString synced = item.value(QStringLiteral("syncedLyrics")).toString();
    const QString plain = item.value(QStringLiteral("plainLyrics")).toString();
    const QString matchedInfo = item.value(QStringLiteral("matchedInfo")).toString();

    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    const QString cacheKey = calculateCacheKey(m_currentFilePath, m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);

    if (!synced.trimmed().isEmpty()) {
        saveToAppCache(cacheKey, synced, true, QStringLiteral("LRCLIB"), matchedInfo, id);
        applyLyrics(synced, true, QStringLiteral("LRCLIB"), matchedInfo, id);
    } else if (!plain.trimmed().isEmpty()) {
        saveToAppCache(cacheKey, plain, false, QStringLiteral("LRCLIB"), matchedInfo, id);
        applyLyrics(plain, false, QStringLiteral("LRCLIB"), matchedInfo, id);
    }
}

void LyricsManager::updatePosition(qint64 positionMs)
{
    if (!m_isSynced || m_parsedLines.isEmpty()) {
        return;
    }

    // Находим активную строку: последняя строка, время которой <= positionMs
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

    // Применяем внутреннее смещение [offset:] из файла
    if (outLrcOffsetMs != 0) {
        for (auto &entry : outLines) {
            entry.baseTimeMs += outLrcOffsetMs;
            entry.timeMs += outLrcOffsetMs;
            if (entry.baseTimeMs < 0) entry.baseTimeMs = 0;
            if (entry.timeMs < 0) entry.timeMs = 0;
        }
    }

    return true;
}

void LyricsManager::rebuildLinesVariant()
{
    m_linesVariant.clear();
    m_linesVariant.reserve(m_parsedLines.size());
    for (const auto &item : m_parsedLines) {
        QVariantMap map;
        map.insert(QStringLiteral("time"), item.timeMs);
        map.insert(QStringLiteral("text"), item.text);
        m_linesVariant.append(map);
    }
}

void LyricsManager::applyLyrics(const QString &rawText,
                                bool isSynced,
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

    if (isSynced) {
        qint64 lrcOffset = 0;
        QList<LyricLineEntry> parsed;
        if (parseLrcString(rawText, parsed, lrcOffset) && !parsed.isEmpty()) {
            m_parsedLines = parsed;

            // Применяем сохранённый пользовательский сдвиг m_offsetMs
            if (m_offsetMs != 0) {
                for (auto &item : m_parsedLines) {
                    item.timeMs = qMax<qint64>(0, item.baseTimeMs + m_offsetMs);
                }
            }

            std::sort(m_parsedLines.begin(), m_parsedLines.end(), [](const LyricLineEntry &a, const LyricLineEntry &b) {
                return a.timeMs < b.timeMs;
            });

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
    m_plainLyrics = rawText;
    m_hasLyrics = !rawText.trimmed().isEmpty();
    m_statusText = m_hasLyrics ? QStringLiteral("Текст песни загружен") : QStringLiteral("Текст не найден");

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

    const QString lrcPath = audioInfo.absolutePath() + QLatin1Char('/') + audioInfo.completeBaseName() + QStringLiteral(".lrc");
    QFile file(lrcPath);
    if (!file.exists() || !file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return false;
    }

    QTextStream in(&file);
    const QString content = in.readAll();
    file.close();

    if (content.trimmed().isEmpty()) {
        return false;
    }

    const QString matchedInfo = QFileInfo(lrcPath).fileName();
    applyLyrics(content, true, QStringLiteral("Локальный .lrc"), matchedInfo);
    return true;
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
        applyLyrics(extractedLyrics, hasLrcFormat, QStringLiteral("Теги аудио"), tagType);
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

    // Загружаем список ранее отклонённых вариантов
    m_rejectedIds.clear();
    const QJsonArray rejectedArray = obj.value(QStringLiteral("rejectedIds")).toArray();
    for (const auto &val : rejectedArray) {
        m_rejectedIds.insert(val.toInt());
    }

    m_offsetMs = obj.value(QStringLiteral("offsetMs")).toInteger(0);

    if (notFound) {
        if (now - cachedTime < 7 * 86400) {
            isNegativeCached = true;
        } else {
            QFile::remove(cacheFilePath);
        }
        return false;
    }

    const QString lyrics = obj.value(QStringLiteral("lyrics")).toString();
    const bool isSynced = obj.value(QStringLiteral("isSynced")).toBool(false);
    const QString source = obj.value(QStringLiteral("source")).toString(QStringLiteral("Кэш"));
    const QString matchedInfo = obj.value(QStringLiteral("matchedInfo")).toString();
    const int candidateId = obj.value(QStringLiteral("candidateId")).toInt(-1);

    if (!lyrics.isEmpty()) {
        applyLyrics(lyrics, isSynced, source + QStringLiteral(" (кэш)"), matchedInfo, candidateId);
        return true;
    }

    return false;
}

void LyricsManager::saveToAppCache(const QString &cacheKey,
                                   const QString &lyricsText,
                                   bool isSynced,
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
    obj.insert(QStringLiteral("notFound"), lyricsText.isEmpty());
    obj.insert(QStringLiteral("timestamp"), QDateTime::currentSecsSinceEpoch());
    obj.insert(QStringLiteral("lyrics"), lyricsText);
    obj.insert(QStringLiteral("isSynced"), isSynced);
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

void LyricsManager::requestFromLrclib(quint64 gen,
                                      const QString &filePath,
                                      const QString &artist,
                                      const QString &title,
                                      const QString &album,
                                      int durationSec)
{
    if (m_currentReply) {
        m_currentReply->abort();
        m_currentReply->deleteLater();
        m_currentReply = nullptr;
    }

    QUrl url(QStringLiteral("https://lrclib.net/api/get"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("artist_name"), artist);
    query.addQueryItem(QStringLiteral("track_name"), title);
    query.addQueryItem(QStringLiteral("album_name"), album);
    query.addQueryItem(QStringLiteral("duration"), QString::number(durationSec));
    url.setQuery(query);

    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/0.1"));
    request.setTransferTimeout(10000);

    qDebug() << "[Lyrics] Sending /api/get for Gen:" << gen
             << "Artist:" << artist
             << "Title:" << title
             << "Album:" << album
             << "Duration:" << durationSec;

    QNetworkReply *reply = m_networkManager->get(request);
    m_currentReply = reply;

    QPointer<LyricsManager> self(this);
    QPointer<QNetworkReply> replyPtr(reply);

    connect(reply, &QNetworkReply::finished, this, [self, replyPtr, gen, filePath, artist, title, album, durationSec]() {
        if (!replyPtr) {
            return;
        }

        const int statusCode = replyPtr->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray responseData = replyPtr->readAll();
        replyPtr->deleteLater();

        if (!self) {
            return;
        }

        // Проверяем актуальность запроса (привязка к поколению и файлу)
        if (self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
            qDebug() << "[Lyrics] Discarding /api/get response for stale Gen:" << gen
                     << "(Current is:" << self->m_currentGeneration << ")";
            return;
        }

        qDebug() << "[Lyrics] /api/get finished for Gen:" << gen << "StatusCode:" << statusCode;

        if (statusCode == 200) {
            const QJsonDocument doc = QJsonDocument::fromJson(responseData);
            if (doc.isObject()) {
                const QJsonObject obj = doc.object();
                const int candidateId = obj.value(QStringLiteral("id")).toInt();

                if (!self->m_rejectedIds.contains(candidateId)) {
                    const QString itemTitle = obj.value(QStringLiteral("trackName")).toString();
                    const QString itemArtist = obj.value(QStringLiteral("artistName")).toString();
                    const QString itemAlbum = obj.value(QStringLiteral("albumName")).toString();
                    const int itemDuration = obj.value(QStringLiteral("duration")).toInt();
                    const int diff = std::abs(itemDuration - durationSec);

                    // Проверяем нормализованного исполнителя и длительность
                    const QString normItemArtist = normalizeText(itemArtist);
                    const QString normTargetArtist = normalizeText(artist);
                    const bool artistMatches = normTargetArtist.isEmpty()
                        || (normItemArtist == normTargetArtist)
                        || normItemArtist.contains(normTargetArtist)
                        || normTargetArtist.contains(normItemArtist);

                    if (artistMatches && (durationSec <= 0 || diff <= 3)) {
                        const QString synced = obj.value(QStringLiteral("syncedLyrics")).toString();
                        const QString plain = obj.value(QStringLiteral("plainLyrics")).toString();

                        const QString matchedInfo = QStringLiteral("%1 — %2 (%3, %4:%5)")
                            .arg(itemArtist, itemTitle, itemAlbum)
                            .arg(itemDuration / 60)
                            .arg(itemDuration % 60, 2, 10, QChar('0'));

                        const QString cacheKey = self->calculateCacheKey(filePath, artist, title, album, durationSec);

                        if (!synced.trimmed().isEmpty()) {
                            self->saveToAppCache(cacheKey, synced, true, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                            self->applyLyrics(synced, true, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                            qDebug() << "[Lyrics] Applied /api/get for Gen:" << gen << matchedInfo;
                            return;
                        } else if (!plain.trimmed().isEmpty()) {
                            self->saveToAppCache(cacheKey, plain, false, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                            self->applyLyrics(plain, false, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                            qDebug() << "[Lyrics] Applied plain /api/get for Gen:" << gen << matchedInfo;
                            return;
                        }
                    }
                }
            }
        }

        // Если точное совпадение не дало результата — выполняем строгий запасной поиск
        self->fallbackSearchLrclib(gen, filePath, artist, title, durationSec);
    });
}

void LyricsManager::fallbackSearchLrclib(quint64 gen,
                                        const QString &filePath,
                                        const QString &artist,
                                        const QString &title,
                                        int durationSec)
{
    if (m_currentReply) {
        m_currentReply->abort();
        m_currentReply->deleteLater();
        m_currentReply = nullptr;
    }

    QUrl url(QStringLiteral("https://lrclib.net/api/search"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("track_name"), title);
    if (!artist.isEmpty()) {
        query.addQueryItem(QStringLiteral("artist_name"), artist);
    }
    url.setQuery(query);

    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/0.1"));
    request.setTransferTimeout(10000);

    qDebug() << "[Lyrics] Sending /api/search for Gen:" << gen
             << "Artist:" << artist
             << "Title:" << title;

    QNetworkReply *reply = m_networkManager->get(request);
    m_currentReply = reply;

    QPointer<LyricsManager> self(this);
    QPointer<QNetworkReply> replyPtr(reply);

    connect(reply, &QNetworkReply::finished, this, [self, replyPtr, gen, filePath, artist, title, durationSec]() {
        if (!replyPtr) {
            return;
        }

        const int statusCode = replyPtr->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray responseData = replyPtr->readAll();
        replyPtr->deleteLater();

        if (!self) {
            return;
        }

        // Проверяем актуальность запроса (привязка к поколению и файлу)
        if (self->m_currentGeneration != gen || self->m_currentFilePath != filePath) {
            qDebug() << "[Lyrics] Discarding /api/search response for stale Gen:" << gen
                     << "(Current is:" << self->m_currentGeneration << ")";
            return;
        }

        qDebug() << "[Lyrics] /api/search finished for Gen:" << gen << "StatusCode:" << statusCode;

        self->m_searchResults.clear();
        const QString cacheKey = self->calculateCacheKey(filePath, artist, title, self->m_currentAlbum, durationSec);

        if (statusCode == 200) {
            const QJsonDocument doc = QJsonDocument::fromJson(responseData);
            if (doc.isArray()) {
                const QJsonArray array = doc.array();

                const QString normTargetTitle = normalizeText(title);
                const QString normTargetArtist = normalizeText(artist);

                int bestIndex = -1;
                int bestScore = -1;

                QVariantList candidatesWithin5Sec;
                QVariantList candidatesOther;

                for (int i = 0; i < array.size(); ++i) {
                    const QJsonObject item = array.at(i).toObject();
                    const int candidateId = item.value(QStringLiteral("id")).toInt();

                    // Пропускаем ранее отклонённые пользователем варианты
                    if (self->m_rejectedIds.contains(candidateId)) {
                        continue;
                    }

                    const QString itemTitle = item.value(QStringLiteral("trackName")).toString();
                    const QString itemArtist = item.value(QStringLiteral("artistName")).toString();
                    const QString itemAlbum = item.value(QStringLiteral("albumName")).toString();
                    const int itemDuration = item.value(QStringLiteral("duration")).toInt();
                    const QString itemSynced = item.value(QStringLiteral("syncedLyrics")).toString();
                    const QString itemPlain = item.value(QStringLiteral("plainLyrics")).toString();

                    if (itemSynced.trimmed().isEmpty() && itemPlain.trimmed().isEmpty()) {
                        continue;
                    }

                    const int diff = std::abs(itemDuration - durationSec);
                    const QString durText = QStringLiteral("%1:%2")
                        .arg(itemDuration / 60)
                        .arg(itemDuration % 60, 2, 10, QChar('0'));

                    QString diffBadgeText;
                    if (durationSec <= 0 || diff == 0) {
                        diffBadgeText = QStringLiteral("Точное совпадение");
                    } else if (itemDuration > durationSec) {
                        diffBadgeText = QStringLiteral("+%1 с").arg(itemDuration - durationSec);
                    } else {
                        diffBadgeText = QStringLiteral("-%1 с").arg(durationSec - itemDuration);
                    }

                    const QString matchedInfo = QStringLiteral("%1 — %2 (%3, %4)")
                        .arg(itemArtist, itemTitle, itemAlbum, durText);

                    // Формируем элемент для списка ручного выбора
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
                    resultItem.insert(QStringLiteral("syncedLyrics"), itemSynced);
                    resultItem.insert(QStringLiteral("plainLyrics"), itemPlain);
                    resultItem.insert(QStringLiteral("matchedInfo"), matchedInfo);

                    if (durationSec <= 0 || diff <= 5) {
                        candidatesWithin5Sec.append(resultItem);
                    } else {
                        candidatesOther.append(resultItem);
                    }

                    // --- СТРОГАЯ ПРОВЕРКА ДЛЯ АВТОМАТИЧЕСКОГО ВЫБОРА ---
                    // 1. Длительность: допуск не более 3 секунд и длительность > 0
                    if (durationSec > 0 && (diff > 3 || itemDuration <= 0)) {
                        continue;
                    }

                    const QString normItemTitle = normalizeText(itemTitle);
                    const QString normItemArtist = normalizeText(itemArtist);

                    // 2. Исполнитель: ДРУГОЙ ИСПОЛНИТЕЛЬ НИКОГДА НЕ ВЫБИРАЕТСЯ АВТОМАТИЧЕСКИ
                    const bool artistExact = (!normTargetArtist.isEmpty() && normItemArtist == normTargetArtist);
                    const bool artistContains = (!normTargetArtist.isEmpty() && (normItemArtist.contains(normTargetArtist) || normTargetArtist.contains(normItemArtist)));

                    if (!artistExact && !artistContains) {
                        continue;
                    }

                    // 3. Название: должно совпадать
                    const bool titleExact = (normItemTitle == normTargetTitle);
                    const bool titleContains = (!normTargetTitle.isEmpty() && (normItemTitle.contains(normTargetTitle) || normTargetTitle.contains(normItemTitle)));

                    if (!titleExact && !titleContains) {
                        continue;
                    }

                    int score = 0;
                    if (titleExact) score += 10;
                    else if (titleContains) score += 5;

                    if (artistExact) score += 8;
                    else if (artistContains) score += 4;

                    score += (3 - diff);
                    if (!itemSynced.trimmed().isEmpty()) score += 4;

                    if (score > bestScore) {
                        bestScore = score;
                        bestIndex = i;
                    }
                }

                // В ручном выборе показываем сначала кандидатов в допуске 5 секунд, а если их нет — остальные с пометкой разницы
                if (!candidatesWithin5Sec.isEmpty()) {
                    self->m_searchResults = candidatesWithin5Sec;
                } else {
                    self->m_searchResults = candidatesOther;
                }

                emit self->searchResultsChanged();

                // Автоматически применяем ТОЛЬКО при уверенном сопоставлении
                if (bestIndex >= 0 && bestScore >= 12) {
                    const QJsonObject bestItem = array.at(bestIndex).toObject();
                    const int candidateId = bestItem.value(QStringLiteral("id")).toInt();
                    const QString synced = bestItem.value(QStringLiteral("syncedLyrics")).toString();
                    const QString plain = bestItem.value(QStringLiteral("plainLyrics")).toString();

                    const QString matchedTitle = bestItem.value(QStringLiteral("trackName")).toString();
                    const QString matchedArtist = bestItem.value(QStringLiteral("artistName")).toString();
                    const QString matchedAlbum = bestItem.value(QStringLiteral("albumName")).toString();
                    const int matchedDuration = bestItem.value(QStringLiteral("duration")).toInt();

                    const QString matchedInfo = QStringLiteral("%1 — %2 (%3, %4:%5)")
                        .arg(matchedArtist, matchedTitle, matchedAlbum)
                        .arg(matchedDuration / 60)
                        .arg(matchedDuration % 60, 2, 10, QChar('0'));

                    if (!synced.trimmed().isEmpty()) {
                        self->saveToAppCache(cacheKey, synced, true, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                        self->applyLyrics(synced, true, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                        qDebug() << "[Lyrics] Confident auto-match for Gen:" << gen << matchedInfo;
                        return;
                    } else if (!plain.trimmed().isEmpty()) {
                        self->saveToAppCache(cacheKey, plain, false, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                        self->applyLyrics(plain, false, QStringLiteral("LRCLIB"), matchedInfo, candidateId);
                        qDebug() << "[Lyrics] Confident plain auto-match for Gen:" << gen << matchedInfo;
                        return;
                    }
                }
            }
        }

        // Если точного и уверенного совпадения нет — НЕ подставляем чужой трек!
        self->saveNotFoundToAppCache(cacheKey);

        self->m_isLoading = false;
        self->m_hasLyrics = false;
        if (!self->m_searchResults.isEmpty()) {
            self->m_statusText = QStringLiteral("Текст не сопоставлен автоматически (вариантов: %1)").arg(self->m_searchResults.size());
        } else {
            self->m_statusText = QStringLiteral("Текст не найден");
        }

        qDebug() << "[Lyrics] No confident match for Gen:" << gen << "Candidates available:" << self->m_searchResults.size();

        emit self->isLoadingChanged();
        emit self->lyricsChanged();
        emit self->statusTextChanged();
        emit self->searchResultsChanged();
    });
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
    const QString content = in.readAll();
    file.close();

    const QString matchedInfo = QFileInfo(localPath).fileName();
    applyLyrics(content, true, QStringLiteral("Пользовательский .lrc"), matchedInfo);
}

bool LyricsManager::saveLrcBesideTrack()
{
    if (m_currentFilePath.isEmpty() || m_rawLyricsContent.isEmpty()) {
        return false;
    }

    const QFileInfo audioInfo(m_currentFilePath);
    if (!audioInfo.exists()) {
        return false;
    }

    const QString targetLrcPath = audioInfo.absolutePath() + QLatin1Char('/') + audioInfo.completeBaseName() + QStringLiteral(".lrc");
    QFile file(targetLrcPath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text)) {
        m_statusText = QStringLiteral("Ошибка сохранения .lrc файла");
        emit statusTextChanged();
        return false;
    }

    QTextStream out(&file);
    out << m_rawLyricsContent;
    file.close();

    m_statusText = QStringLiteral("Файл сохранён рядом с треком (%1)").arg(QFileInfo(targetLrcPath).fileName());
    emit statusTextChanged();
    return true;
}
