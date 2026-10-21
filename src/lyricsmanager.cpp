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
{
    // Загружаем настройку разрешения онлайн-поиска (по умолчанию включена)
    QSettings settings;
    m_fetchOnline = settings.value(QStringLiteral("lyrics/fetchOnline"), true).toBool();
}

LyricsManager::~LyricsManager()
{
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

void LyricsManager::clear()
{
    if (m_currentReply) {
        m_currentReply->abort();
        m_currentReply->deleteLater();
        m_currentReply = nullptr;
    }

    m_isLoading = false;
    m_hasLyrics = false;
    m_isSynced = false;
    m_currentLineIndex = -1;
    m_plainLyrics.clear();
    m_rawLyricsContent.clear();
    m_parsedLines.clear();
    m_linesVariant.clear();
    m_statusText.clear();
    m_sourceName.clear();

    emit isLoadingChanged();
    emit lyricsChanged();
    emit currentLineIndexChanged();
    emit statusTextChanged();
}

void LyricsManager::loadLyricsForTrack(const QString &filePath,
                                      const QString &artist,
                                      const QString &title,
                                      const QString &album,
                                      qint64 durationMs)
{
    clear();

    m_currentFilePath = filePath;
    m_currentArtist = artist;
    m_currentTitle = title;
    m_currentAlbum = album;
    m_currentDurationMs = durationMs;

    if (filePath.isEmpty() && title.isEmpty()) {
        m_statusText = QStringLiteral("Нет активного трека");
        emit statusTextChanged();
        return;
    }

    m_isLoading = true;
    m_statusText = QStringLiteral("Поиск текста...");
    emit isLoadingChanged();
    emit statusTextChanged();

    // 1. Приоритет: локальный .lrc рядом с файлом трека
    if (!filePath.isEmpty() && tryLoadBesideFile(filePath)) {
        return;
    }

    // 2. Приоритет: встроенные теги аудиофайла (USLT, SYLT, LYRICS)
    if (!filePath.isEmpty() && tryLoadFromTags(filePath)) {
        return;
    }

    const int durationSec = static_cast<int>(durationMs / 1000);
    const QString cacheKey = calculateCacheKey(artist, title, album, durationSec);

    // 3. Приоритет: локальный кэш приложения в AppData
    bool isNegativeCached = false;
    if (tryLoadFromAppCache(cacheKey, isNegativeCached)) {
        return;
    }

    // Если в кэше сохранена отметка "не найдено" и 7 дней не прошло
    if (isNegativeCached) {
        m_isLoading = false;
        m_statusText = QStringLiteral("Текст не найден (в кэше)");
        emit isLoadingChanged();
        emit statusTextChanged();
        return;
    }

    // 4. Приоритет: онлайн-запрос к сервису LRCLIB
    if (!m_fetchOnline) {
        m_isLoading = false;
        m_statusText = QStringLiteral("Текст не найден (онлайн-поиск выключен)");
        emit isLoadingChanged();
        emit statusTextChanged();
        return;
    }

    requestFromLrclib(artist, title, album, durationSec);
}

void LyricsManager::retrySearch()
{
    if (m_currentTitle.isEmpty()) {
        return;
    }

    clear();
    m_isLoading = true;
    m_statusText = QStringLiteral("Повторный онлайн-поиск...");
    emit isLoadingChanged();
    emit statusTextChanged();

    const int durationSec = static_cast<int>(m_currentDurationMs / 1000);
    requestFromLrclib(m_currentArtist, m_currentTitle, m_currentAlbum, durationSec);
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

bool LyricsManager::parseLrcString(const QString &content, QList<LyricLineEntry> &outLines, qint64 &outOffsetMs)
{
    outLines.clear();
    outOffsetMs = 0;

    if (content.trimmed().isEmpty()) {
        return false;
    }

    // Регулярное выражение смещения: [offset:+500] или [offset:-200]
    static const QRegularExpression offsetRx(
        QStringLiteral(R"(\[offset:\s*([+-]?\d+)\s*\])"),
        QRegularExpression::CaseInsensitiveOption
    );

    // Регулярное выражение таймкода: [мм:сс.xx] или [мм:сс.xxx] или [мм:сс]
    static const QRegularExpression timeRx(
        QStringLiteral(R"(\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\])")
    );

    const QStringList rawLines = content.split(QLatin1Char('\n'));

    for (const QString &rawLine : rawLines) {
        const QString line = rawLine.trimmed();
        if (line.isEmpty()) {
            continue;
        }

        // Проверяем тег offset
        const auto offsetMatch = offsetRx.match(line);
        if (offsetMatch.hasMatch()) {
            outOffsetMs = offsetMatch.captured(1).toLongLong();
            continue;
        }

        // Ищем все таймкоды на данной строке (поддержка нескольких меток на одну фразу)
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
            // Строка без временных меток (метаданные или обычный текст)
            continue;
        }

        // Очищаем текст строки от всех меток в квадратных скобках
        QString text = line;
        text.remove(timeRx);
        text = text.trimmed();

        for (qint64 ts : timestamps) {
            outLines.append({ ts, text });
        }
    }

    if (outLines.isEmpty()) {
        return false;
    }

    // Применяем смещение [offset:]
    if (outOffsetMs != 0) {
        for (auto &entry : outLines) {
            entry.timeMs += outOffsetMs;
            if (entry.timeMs < 0) {
                entry.timeMs = 0;
            }
        }
    }

    // Сортируем строки по возрастанию времени
    std::sort(outLines.begin(), outLines.end(), [](const LyricLineEntry &a, const LyricLineEntry &b) {
        return a.timeMs < b.timeMs;
    });

    return true;
}

void LyricsManager::applyLyrics(const QString &rawText, bool isSynced, const QString &source)
{
    m_rawLyricsContent = rawText;
    m_sourceName = source;
    m_isLoading = false;
    m_currentLineIndex = -1;

    if (isSynced) {
        qint64 offset = 0;
        QList<LyricLineEntry> parsed;
        if (parseLrcString(rawText, parsed, offset) && !parsed.isEmpty()) {
            m_parsedLines = parsed;
            m_isSynced = true;
            m_hasLyrics = true;

            m_linesVariant.clear();
            m_linesVariant.reserve(m_parsedLines.size());
            for (const auto &item : m_parsedLines) {
                QVariantMap map;
                map.insert(QStringLiteral("time"), item.timeMs);
                map.insert(QStringLiteral("text"), item.text);
                m_linesVariant.append(map);
            }

            m_statusText = QStringLiteral("Синхронизированный текст загружен (%1)").arg(source);
            emit isLoadingChanged();
            emit lyricsChanged();
            emit currentLineIndexChanged();
            emit statusTextChanged();
            return;
        }
    }

    // Если не синхронизирован или разбор меток не удался — показываем как обычный текст
    m_isSynced = false;
    m_parsedLines.clear();
    m_linesVariant.clear();
    m_plainLyrics = rawText;
    m_hasLyrics = !rawText.trimmed().isEmpty();
    m_statusText = m_hasLyrics ? QStringLiteral("Текст песни загружен (%1)").arg(source) : QStringLiteral("Текст не найден");

    emit isLoadingChanged();
    emit lyricsChanged();
    emit currentLineIndexChanged();
    emit statusTextChanged();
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

    applyLyrics(content, true, QStringLiteral("Файл .lrc рядом"));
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

    // 1. MP3 ID3v2: USLT / SYLT
    if (ext == QStringLiteral("mp3")) {
        TagLib::MPEG::File mpegFile(fileName);
        if (mpegFile.isValid() && mpegFile.ID3v2Tag()) {
            TagLib::ID3v2::Tag *tag = mpegFile.ID3v2Tag();

            // Проверяем синхронизированный текст SYLT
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
                    }
                }
            }

            // Если SYLT нет, проверяем несинхронизированный USLT
            if (extractedLyrics.isEmpty()) {
                const auto &usltList = tag->frameList("USLT");
                if (!usltList.isEmpty()) {
                    auto *uslt = dynamic_cast<TagLib::ID3v2::UnsynchronizedLyricsFrame*>(usltList.front());
                    if (uslt) {
                        extractedLyrics = QString::fromStdWString(uslt->text().toWString()).trimmed();
                    }
                }
            }
        }
    }
    // 2. FLAC: Xiph Comment LYRICS / UNSYNCEDLYRICS
    else if (ext == QStringLiteral("flac")) {
        TagLib::FLAC::File flacFile(fileName);
        if (flacFile.isValid() && flacFile.xiphComment()) {
            const auto &map = flacFile.xiphComment()->fieldListMap();
            if (map.contains("LYRICS") && !map["LYRICS"].isEmpty()) {
                extractedLyrics = QString::fromStdWString(map["LYRICS"].front().toWString()).trimmed();
            } else if (map.contains("UNSYNCEDLYRICS") && !map["UNSYNCEDLYRICS"].isEmpty()) {
                extractedLyrics = QString::fromStdWString(map["UNSYNCEDLYRICS"].front().toWString()).trimmed();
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
                }
            }
        }
    }

    if (!extractedLyrics.isEmpty()) {
        // Проверяем, содержит ли текст временные метки LRC
        static const QRegularExpression timeCheckRx(QStringLiteral(R"(\[\d{1,2}:\d{2})"));
        const bool hasLrcFormat = extractedLyrics.contains(timeCheckRx);
        applyLyrics(extractedLyrics, hasLrcFormat, QStringLiteral("Теги аудио"));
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

QString LyricsManager::calculateCacheKey(const QString &artist, const QString &title, const QString &album, int durationSec) const
{
    QCryptographicHash hash(QCryptographicHash::Sha1);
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

    if (notFound) {
        // Ограничение пометки "не найдено": 7 дней (7 * 86400 сек)
        if (now - cachedTime < 7 * 86400) {
            isNegativeCached = true;
        } else {
            // Кэш истёк — удаляем
            QFile::remove(cacheFilePath);
        }
        return false;
    }

    const QString lyrics = obj.value(QStringLiteral("lyrics")).toString();
    const bool isSynced = obj.value(QStringLiteral("isSynced")).toBool(false);
    const QString source = obj.value(QStringLiteral("source")).toString(QStringLiteral("Кэш"));

    if (!lyrics.isEmpty()) {
        applyLyrics(lyrics, isSynced, source + QStringLiteral(" (кэш)"));
        return true;
    }

    return false;
}

void LyricsManager::saveToAppCache(const QString &cacheKey, const QString &lyricsText, bool isSynced, const QString &source)
{
    const QString cacheFilePath = getAppCacheDir() + QLatin1Char('/') + cacheKey + QStringLiteral(".json");
    QFile file(cacheFilePath);
    if (!file.open(QIODevice::WriteOnly)) {
        return;
    }

    QJsonObject obj;
    obj.insert(QStringLiteral("notFound"), false);
    obj.insert(QStringLiteral("timestamp"), QDateTime::currentSecsSinceEpoch());
    obj.insert(QStringLiteral("lyrics"), lyricsText);
    obj.insert(QStringLiteral("isSynced"), isSynced);
    obj.insert(QStringLiteral("source"), source);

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

    file.write(QJsonDocument(obj).toJson(QJsonDocument::Compact));
    file.close();
}

void LyricsManager::requestFromLrclib(const QString &artist, const QString &title, const QString &album, int durationSec)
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
    if (!album.isEmpty() && album != QStringLiteral("Синглы")) {
        query.addQueryItem(QStringLiteral("album_name"), album);
    }
    if (durationSec > 0) {
        query.addQueryItem(QStringLiteral("duration"), QString::number(durationSec));
    }
    url.setQuery(query);

    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/0.1"));
    request.setTransferTimeout(10000); // 10 секунд таймаут

    m_currentReply = m_networkManager->get(request);

    connect(m_currentReply, &QNetworkReply::finished, this, [this, artist, title, album, durationSec]() {
        QNetworkReply *reply = m_currentReply;
        m_currentReply = nullptr;

        if (!reply) {
            return;
        }

        const int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray responseData = reply->readAll();
        reply->deleteLater();

        if (statusCode == 200) {
            const QJsonDocument doc = QJsonDocument::fromJson(responseData);
            if (doc.isObject()) {
                const QJsonObject obj = doc.object();
                const QString synced = obj.value(QStringLiteral("syncedLyrics")).toString();
                const QString plain = obj.value(QStringLiteral("plainLyrics")).toString();

                const QString cacheKey = calculateCacheKey(artist, title, album, durationSec);

                if (!synced.trimmed().isEmpty()) {
                    saveToAppCache(cacheKey, synced, true, QStringLiteral("LRCLIB"));
                    applyLyrics(synced, true, QStringLiteral("LRCLIB"));
                    return;
                } else if (!plain.trimmed().isEmpty()) {
                    saveToAppCache(cacheKey, plain, false, QStringLiteral("LRCLIB"));
                    applyLyrics(plain, false, QStringLiteral("LRCLIB"));
                    return;
                }
            }
        }

        // Если точное совпадение 404 — выполняем запасной поиск /api/search
        fallbackSearchLrclib(artist, title, durationSec);
    });
}

void LyricsManager::fallbackSearchLrclib(const QString &artist, const QString &title, int durationSec)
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

    m_currentReply = m_networkManager->get(request);

    connect(m_currentReply, &QNetworkReply::finished, this, [this, artist, title, durationSec]() {
        QNetworkReply *reply = m_currentReply;
        m_currentReply = nullptr;

        if (!reply) {
            return;
        }

        const int statusCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray responseData = reply->readAll();
        reply->deleteLater();

        const QString cacheKey = calculateCacheKey(artist, title, m_currentAlbum, durationSec);

        if (statusCode == 200) {
            const QJsonDocument doc = QJsonDocument::fromJson(responseData);
            if (doc.isArray()) {
                const QJsonArray array = doc.array();

                int bestIndex = -1;
                int minDurationDiff = 999999;

                for (int i = 0; i < array.size(); ++i) {
                    const QJsonObject item = array.at(i).toObject();
                    const int itemDuration = item.value(QStringLiteral("duration")).toInt();
                    const int diff = std::abs(itemDuration - durationSec);

                    // Допуск разницы длительности в несколько секунд (до 6 секунд)
                    if (diff <= 6 && diff < minDurationDiff) {
                        minDurationDiff = diff;
                        bestIndex = i;
                    }
                }

                if (bestIndex >= 0) {
                    const QJsonObject bestItem = array.at(bestIndex).toObject();
                    const QString synced = bestItem.value(QStringLiteral("syncedLyrics")).toString();
                    const QString plain = bestItem.value(QStringLiteral("plainLyrics")).toString();

                    if (!synced.trimmed().isEmpty()) {
                        saveToAppCache(cacheKey, synced, true, QStringLiteral("LRCLIB"));
                        applyLyrics(synced, true, QStringLiteral("LRCLIB"));
                        return;
                    } else if (!plain.trimmed().isEmpty()) {
                        saveToAppCache(cacheKey, plain, false, QStringLiteral("LRCLIB"));
                        applyLyrics(plain, false, QStringLiteral("LRCLIB"));
                        return;
                    }
                }
            }
        }

        // Ничего не найдено онлайн — кэшируем "не найдено" на 7 дней
        saveNotFoundToAppCache(cacheKey);

        m_isLoading = false;
        m_hasLyrics = false;
        m_statusText = QStringLiteral("Текст не найден");
        emit isLoadingChanged();
        emit lyricsChanged();
        emit statusTextChanged();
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

    applyLyrics(content, true, QStringLiteral("Локальный .lrc (вручную)"));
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
