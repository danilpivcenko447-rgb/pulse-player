#include "vinylartmanager.h"
#include "databasemanager.h"
#include <QNetworkAccessManager>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QStandardPaths>
#include <QDir>
#include <QFileInfo>
#include <QSettings>
#include <QUrlQuery>
#include <QSaveFile>
#include <QRegularExpression>
#include <QTimer>
#include <QDebug>

VinylArtManager *VinylArtManager::s_instance = nullptr;

VinylArtManager *VinylArtManager::instance()
{
    if (!s_instance) {
        s_instance = new VinylArtManager();
    }
    return s_instance;
}

VinylArtManager::VinylArtManager(QObject *parent)
    : QObject(parent)
    , m_netManager(new QNetworkAccessManager(this))
{
    if (!s_instance) {
        s_instance = this;
    }

    // Загружаем сохранённую настройку из реестра/QSettings
    QSettings settings;
    m_autoDownloadVinylArt = settings.value(QStringLiteral("Player/AutoDownloadVinylArt"), true).toBool();
    
    // Сбрасываем старый ошибочный черный список при обновлении алгоритма поиска,
    // чтобы разблокировать ошибочно занесённые альбомы
    settings.remove(QStringLiteral("Vinyl/Blacklist"));
    m_blacklistedAlbums.clear();
}

VinylArtManager::~VinylArtManager()
{
    if (s_instance == this) {
        s_instance = nullptr;
    }
}

void VinylArtManager::loadBlacklist()
{
    QSettings settings;
    const QStringList list = settings.value(QStringLiteral("Vinyl/Blacklist")).toStringList();
    m_blacklistedAlbums = QSet<QString>(list.begin(), list.end());
}

void VinylArtManager::saveBlacklist()
{
    QSettings settings;
    QStringList list;
    for (const auto &item : m_blacklistedAlbums) {
        list.append(item);
    }
    settings.setValue(QStringLiteral("Vinyl/Blacklist"), list);
}

bool VinylArtManager::isAlbumBlacklisted(const QString &artist, const QString &album) const
{
    const QString cleanAlb = album.trimmed().isEmpty() ? QStringLiteral("Single") : album.trimmed();
    const QString key = safeFileName(artist.trimmed()) + QStringLiteral(" - ") + safeFileName(cleanAlb);
    return m_blacklistedAlbums.contains(key);
}

bool VinylArtManager::autoDownloadVinylArt() const
{
    return m_autoDownloadVinylArt;
}

void VinylArtManager::setAutoDownloadVinylArt(bool enabled)
{
    if (m_autoDownloadVinylArt != enabled) {
        m_autoDownloadVinylArt = enabled;
        QSettings settings;
        settings.setValue(QStringLiteral("Player/AutoDownloadVinylArt"), enabled);
        emit autoDownloadVinylArtChanged();
    }
}

bool VinylArtManager::isSearching() const
{
    return m_isBusy;
}

QString VinylArtManager::cacheDirectory()
{
    const QString basePath = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
    const QString cachePath = basePath + QStringLiteral("/Pulse/vinyl_cache");
    QDir().mkpath(cachePath);
    return cachePath;
}

QString VinylArtManager::safeFileName(const QString &input)
{
    static const QRegularExpression invalidChars(QStringLiteral(R"([<>:"/\\|?*\x00-\x1F])"));
    QString cleaned = input;
    cleaned.replace(invalidChars, QStringLiteral("_")).trimmed();
    if (cleaned.length() > 64) {
        cleaned = cleaned.left(64).trimmed();
    }
    return cleaned;
}

static QString primaryArtist(const QString &artist)
{
    static const QRegularExpression splitRx(QStringLiteral(R"(\s*(?:[/;|]|\bfeat\.?|\bft\.?)\s*)"), QRegularExpression::CaseInsensitiveOption);
    const QStringList parts = artist.split(splitRx);
    if (!parts.isEmpty() && !parts.first().trimmed().isEmpty()) {
        return parts.first().trimmed();
    }
    return artist.trimmed();
}

QString VinylArtManager::findLocalVinylArt(const QString &trackFilePath, const QString &artist, const QString &album) const
{
    // 0. Проверяем глобальный скан винила из QSettings (override везде, где берётся vinyl art)
    QSettings settings;
    const QString globalPath = settings.value(QStringLiteral("vinyl/globalScanPath")).toString();
    if (!globalPath.isEmpty() && QFileInfo::exists(globalPath)) {
        return QUrl::fromLocalFile(globalPath).toString();
    }

    // 1. Проверяем индивидуальные сканы под конкретный трек рядом с аудиофайлом
    if (!trackFilePath.isEmpty()) {
        const QFileInfo fileInfo(trackFilePath);
        const QDir trackDir = fileInfo.dir();
        const QString baseName = fileInfo.completeBaseName();

        const QStringList trackSpecificNames = {
            baseName + QStringLiteral(".vinyl.png"),
            baseName + QStringLiteral(".vinyl.jpg"),
            baseName + QStringLiteral(".vinyl.jpeg"),
            baseName + QStringLiteral(".vinyl.webp"),
            baseName + QStringLiteral(".disc.png"),
            baseName + QStringLiteral(".disc.jpg"),
            baseName + QStringLiteral(".label.png"),
            baseName + QStringLiteral(".label.jpg")
        };
        for (const QString &name : trackSpecificNames) {
            if (trackDir.exists(name)) {
                return QUrl::fromLocalFile(trackDir.absoluteFilePath(name)).toString();
            }
        }
    }

    // 2. Проверяем локальный кэш винила приложения в AppData (строго по артисту и альбому)
    const QString cleanArtist = artist.trimmed();
    const QString cleanAlbum = album.trimmed();
    const QDir cDir(cacheDirectory());
    const QStringList extensions = { QStringLiteral(".jpg"), QStringLiteral(".png"), QStringLiteral(".webp"), QStringLiteral(".jpeg") };

    if (!cleanArtist.isEmpty()) {
        const QString targetAlbum = cleanAlbum.isEmpty() ? QStringLiteral("Single") : cleanAlbum;
        const QString key1 = safeFileName(cleanArtist) + QStringLiteral(" - ") + safeFileName(targetAlbum);
        const QString key2 = safeFileName(primaryArtist(cleanArtist)) + QStringLiteral(" - ") + safeFileName(targetAlbum);
        const QStringList keysToCheck = (key1 == key2) ? QStringList{key1} : QStringList{key1, key2};
        for (const QString &k : keysToCheck) {
            for (const QString &ext : extensions) {
                const QString candidate = cDir.filePath(k + ext);
                if (QFileInfo::exists(candidate) && QFileInfo(candidate).size() > 500) {
                    return QUrl::fromLocalFile(candidate).toString();
                }
            }
        }
    } else if (!trackFilePath.isEmpty()) {
        const QFileInfo fi(trackFilePath);
        const QString key = QStringLiteral("Track_") + safeFileName(fi.completeBaseName());
        for (const QString &ext : extensions) {
            const QString candidate = cDir.filePath(key + ext);
            if (QFileInfo::exists(candidate) && QFileInfo(candidate).size() > 500) {
                return QUrl::fromLocalFile(candidate).toString();
            }
        }
    }

    // 3. Общие имена дисков/винила (vinyl.png, cd.png) проверяем ТОЛЬКО если папка действительно альбомная
    // и не является общей системной папкой или корневой папкой библиотеки (Downloads, flac music и т.д.)
    if (!trackFilePath.isEmpty() && !cleanAlbum.isEmpty()) {
        const QFileInfo fileInfo(trackFilePath);
        const QDir trackDir = fileInfo.dir();
        const QString trackDirPath = QDir::cleanPath(trackDir.absolutePath());
        const QString dirName = trackDir.dirName().toLower();
        static const QStringList genericFolders = {
            QStringLiteral("music"), QStringLiteral("музыка"), QStringLiteral("downloads"),
            QStringLiteral("загрузки"), QStringLiteral("desktop"), QStringLiteral("рабочий стол"),
            QStringLiteral("audio"), QStringLiteral("tracks"), QStringLiteral("flac"),
            QStringLiteral("flac music"), QStringLiteral("mp3"), QStringLiteral("songs"),
            QStringLiteral("песни"), QStringLiteral("моя музыка")
        };
        bool isGenericFolder = genericFolders.contains(dirName) || trackDir.isRoot();

        if (!isGenericFolder) {
            const auto libFolders = DatabaseManager::instance().getAllFolders();
            for (const auto &lf : libFolders) {
                if (QDir::cleanPath(lf.path).compare(trackDirPath, Qt::CaseInsensitive) == 0) {
                    isGenericFolder = true;
                    break;
                }
            }
        }

        if (!isGenericFolder) {
            static const QStringList commonNames = {
                QStringLiteral("vinyl.png"), QStringLiteral("vinyl.jpg"), QStringLiteral("vinyl.jpeg"), QStringLiteral("vinyl.webp"),
                QStringLiteral("label.png"), QStringLiteral("label.jpg"), QStringLiteral("label.jpeg"), QStringLiteral("label.webp"),
                QStringLiteral("disc.png"), QStringLiteral("disc.jpg"), QStringLiteral("disc.jpeg"), QStringLiteral("disc.webp"),
                QStringLiteral("disc1.png"), QStringLiteral("disc1.jpg"), QStringLiteral("disc_1.png"), QStringLiteral("disc_1.jpg"),
                QStringLiteral("record.png"), QStringLiteral("record.jpg"), QStringLiteral("record.jpeg"), QStringLiteral("record.webp"),
                QStringLiteral("side a.png"), QStringLiteral("side a.jpg"), QStringLiteral("side_a.png"), QStringLiteral("side_a.jpg"),
                QStringLiteral("side 1.png"), QStringLiteral("side 1.jpg"), QStringLiteral("side_1.png"), QStringLiteral("side_1.jpg"),
                QStringLiteral("cd.png"), QStringLiteral("cd.jpg"), QStringLiteral("cd1.png"), QStringLiteral("cd1.jpg")
            };
            for (const QString &name : commonNames) {
                if (trackDir.exists(name)) {
                    return QUrl::fromLocalFile(trackDir.absoluteFilePath(name)).toString();
                }
            }
        }
    }

    return QString();
}

void VinylArtManager::searchVinylArt(const QString &trackFilePath, const QString &artist, const QString &album, const QString &title)
{
    // Ручной принудительный поиск (по кнопке рядом с винилом)
    resetVinylArt(trackFilePath, artist, album);
    requestVinylArt(trackFilePath, artist, album, title, true);
}

void VinylArtManager::resetVinylArt(const QString &trackFilePath, const QString &artist, const QString &album)
{
    // Если был задан глобальный скан, очищаем его и оповещаем систему
    QSettings settings;
    if (settings.contains(QStringLiteral("vinyl/globalScanPath"))) {
        settings.remove(QStringLiteral("vinyl/globalScanPath"));
        emit globalScanChanged();
    }

    const QString effectiveAlbum = album.trimmed().isEmpty() ? QStringLiteral("Single") : album.trimmed();
    const QString key1 = safeFileName(artist.trimmed()) + QStringLiteral(" - ") + safeFileName(effectiveAlbum);
    const QString key2 = safeFileName(artist.trimmed()) + QStringLiteral(" - ") + safeFileName(album.trimmed());

    const QDir cDir(cacheDirectory());
    const QStringList extensions = { QStringLiteral(".jpg"), QStringLiteral(".png"), QStringLiteral(".webp"), QStringLiteral(".jpeg") };

    auto removeFilesForKey = [&](const QString &k) {
        if (k.trimmed().isEmpty() || k == QStringLiteral(" - Single") || k == QStringLiteral(" - ")) {
            return;
        }
        for (const QString &ext : extensions) {
            const QString candidate = cDir.filePath(k + ext);
            if (QFileInfo::exists(candidate)) {
                QFile::remove(candidate);
                qDebug() << "VinylArtManager: Removed cached vinyl file:" << candidate;
            }
        }
        m_blacklistedAlbums.remove(k);
        m_activeKeys.remove(k);
    };

    removeFilesForKey(key1);
    if (key2 != key1) {
        removeFilesForKey(key2);
    }

    // Удаляем индивидуальный скан в папке трека
    if (!trackFilePath.isEmpty()) {
        const QFileInfo fi(trackFilePath);
        const QDir trackDir = fi.dir();
        const QString baseName = fi.completeBaseName();
        const QStringList trackSpecificFiles = {
            baseName + QStringLiteral(".vinyl.png"),
            baseName + QStringLiteral(".vinyl.jpg"),
            baseName + QStringLiteral(".vinyl.jpeg"),
            baseName + QStringLiteral(".vinyl.webp"),
            baseName + QStringLiteral(".disc.png"),
            baseName + QStringLiteral(".disc.jpg"),
            baseName + QStringLiteral(".label.png"),
            baseName + QStringLiteral(".label.jpg")
        };
        for (const QString &name : trackSpecificFiles) {
            if (trackDir.exists(name)) {
                QFile::remove(trackDir.filePath(name));
            }
        }

        removeFilesForKey(QStringLiteral("Track_") + safeFileName(baseName));
    }

    saveBlacklist();

    // Оповещаем подписчиков (включая AudioPlayer) о сбросе наклейки винила
    emit vinylArtReset(trackFilePath, artist, album);
}

void VinylArtManager::requestVinylArt(const QString &trackFilePath, const QString &artist, const QString &album, const QString &title, bool isManual)
{
    if ((!m_autoDownloadVinylArt && !isManual) || artist.trimmed().isEmpty()) {
        return;
    }

    const QString effectiveAlbum = album.trimmed().isEmpty() ? title.trimmed() : album.trimmed();
    const QString key = safeFileName(artist.trimmed()) + QStringLiteral(" - ") + safeFileName(effectiveAlbum);

    // Если поиск автоматический, и альбом уже был проверен ранее безрезультатно — пропускаем
    if (!isManual && m_blacklistedAlbums.contains(key)) {
        return;
    }

    // Защита от дублирования сетевых запросов
    if (isManual) {
        m_blacklistedAlbums.remove(key);
    }

    if (m_activeKeys.contains(key)) {
        return;
    }

    // Если уже есть в локальном кэше, сразу испускаем сигнал
    const QString localCached = findLocalVinylArt(trackFilePath, artist, album);
    if (!localCached.isEmpty()) {
        emit vinylArtFound(trackFilePath, localCached);
        emit vinylSearchFinished(artist, album, true);
        return;
    }

    m_activeKeys.insert(key);

    FetchTask task;
    task.trackFilePath = trackFilePath;
    task.artist = artist.trimmed();
    task.album = effectiveAlbum;
    task.title = title.trimmed();
    task.safeKey = key;
    task.isManual = isManual;

    m_queue.enqueue(task);

    if (!m_isBusy) {
        processNextTask();
    }
}

void VinylArtManager::processNextTask()
{
    if (m_queue.isEmpty()) {
        m_isBusy = false;
        emit isSearchingChanged();
        return;
    }

    m_isBusy = true;
    emit isSearchingChanged();

    const FetchTask task = m_queue.dequeue();
    startMusicBrainzQuery(task);
}



static QString cleanMusicBrainzTerm(const QString &text)
{
    QString s = text;
    // Удаляем круглые и квадратные скобки и их содержимое: (feat...), (Deluxe), [Remastered]
    static const QRegularExpression bracketRx(QStringLiteral(R"(\s*[\(\[][^\)\]]*[\)\]])"));
    s.remove(bracketRx);

    // Заменяем спецсимволы и знаки препинания на пробелы
    static const QRegularExpression nonAlphaNum(QStringLiteral(R"([^\p{L}\p{N}\s])"));
    s.replace(nonAlphaNum, QStringLiteral(" "));

    static const QRegularExpression multiSpace(QStringLiteral(R"(\s+)"));
    return s.replace(multiSpace, QStringLiteral(" ")).trimmed();
}

void VinylArtManager::startMusicBrainzQuery(const FetchTask &task)
{
    const QString cleanArtist = cleanMusicBrainzTerm(primaryArtist(task.artist));
    const QString cleanAlbum = cleanMusicBrainzTerm(task.album);
    const QString cleanTitle = cleanMusicBrainzTerm(task.title);

    const bool isVarious = cleanArtist.startsWith(QStringLiteral("Various"), Qt::CaseInsensitive);
    QString query;
    if (!cleanArtist.isEmpty() && !isVarious && !cleanAlbum.isEmpty()) {
        // Таргетированный запрос по полям Lucene гарантирует нахождение нужного релиза альбома
        query = QStringLiteral("artist:\"%1\" AND release:\"%2\"").arg(cleanArtist, cleanAlbum);
    } else if (!cleanArtist.isEmpty() && !isVarious) {
        query = QStringLiteral("artist:\"%1\" AND \"%2\"").arg(cleanArtist, cleanTitle.isEmpty() ? cleanAlbum : cleanTitle);
    } else if (!cleanAlbum.isEmpty()) {
        query = QStringLiteral("release:\"%1\"").arg(cleanAlbum);
    } else if (!cleanTitle.isEmpty()) {
        query = cleanTitle;
    }

    if (query.trimmed().isEmpty()) {
        finishTask(task, QString(), false);
        return;
    }

    QUrl url(QStringLiteral("https://musicbrainz.org/ws/2/release/"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("query"), query);
    q.addQueryItem(QStringLiteral("fmt"), QStringLiteral("json"));
    q.addQueryItem(QStringLiteral("limit"), QStringLiteral("35"));
    url.setQuery(q);

    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("PulseMusicPlayer/2.1 (https://github.com/danya/pulse; pulse@local.dev)"));
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);

    QNetworkReply *reply = m_netManager->get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, task]() {
        reply->deleteLater();

        if (reply->error() != QNetworkReply::NoError) {
            qDebug() << "MusicBrainz query error:" << reply->errorString();
            // При ошибке сети (например 503) не заносим в черный список
            finishTask(task, QString(), false);
            return;
        }

        const QByteArray responseData = reply->readAll();
        QJsonParseError parseError;
        const QJsonDocument doc = QJsonDocument::fromJson(responseData, &parseError);
        if (parseError.error != QJsonParseError::NoError || !doc.isObject()) {
            finishTask(task, QString(), false);
            return;
        }

        const QJsonArray releases = doc.object().value(QStringLiteral("releases")).toArray();
        if (releases.isEmpty()) {
            finishTask(task, QString(), true);
            return;
        }

        QStringList vinylMbids;
        QStringList cdMbids;
        QStringList otherMbids;

        for (const QJsonValue &val : releases) {
            const QJsonObject relObj = val.toObject();
            const QString mbid = relObj.value(QStringLiteral("id")).toString();
            if (mbid.isEmpty()) continue;

            // Проверяем релевантность (score в MusicBrainz)
            int score = 100;
            if (relObj.contains(QStringLiteral("score"))) {
                score = relObj.value(QStringLiteral("score")).toString().toInt();
                if (score == 0) {
                    score = relObj.value(QStringLiteral("score")).toInt(100);
                }
            }
            if (score < 55) {
                continue;
            }

            // Проверяем соответствие исполнителя для защиты от ложных совпадений
            if (!task.artist.isEmpty()) {
                const QString taskArtistLow = task.artist.toLower();
                const QString relTitleLow = relObj.value(QStringLiteral("title")).toString().toLower();
                const QString cleanAlbumLow = cleanMusicBrainzTerm(task.album).toLower();

                // 1. Имя артиста может фигурировать прямо в названии релиза (например "Kanye West Presents...")
                bool artistMatched = relTitleLow.contains(taskArtistLow);

                const QJsonArray artistCredit = relObj.value(QStringLiteral("artist-credit")).toArray();
                if (!artistMatched && !artistCredit.isEmpty()) {
                    for (const QJsonValue &acVal : artistCredit) {
                        QString aName;
                        if (acVal.isObject()) {
                            aName = acVal.toObject().value(QStringLiteral("name")).toString();
                            if (aName.isEmpty()) {
                                aName = acVal.toObject().value(QStringLiteral("artist")).toObject().value(QStringLiteral("name")).toString();
                            }
                        } else if (acVal.isString()) {
                            aName = acVal.toString();
                        }
                        if (!aName.isEmpty()) {
                            const QString aLow = aName.toLower();
                            if (aLow.contains(taskArtistLow) || taskArtistLow.contains(aLow)) {
                                artistMatched = true;
                                break;
                            }
                            // 2. Сборники/Various Artists, у которых совпадает название альбома
                            if (aLow.contains(QStringLiteral("various")) && !cleanAlbumLow.isEmpty() &&
                                (relTitleLow.contains(cleanAlbumLow) || cleanAlbumLow.contains(relTitleLow))) {
                                artistMatched = true;
                                break;
                            }
                        }
                    }
                }
                if (!artistMatched) {
                    continue;
                }
            }
            if (mbid.isEmpty()) continue;

            bool isPhysicalVinyl = false;
            bool isPhysicalCd = false;
            const QJsonArray media = relObj.value(QStringLiteral("media")).toArray();
            for (const QJsonValue &mVal : media) {
                const QString format = mVal.toObject().value(QStringLiteral("format")).toString().toLower();
                if (format.contains(QStringLiteral("vinyl")) ||
                    format.contains(QStringLiteral("12\"")) ||
                    format.contains(QStringLiteral("lp")) ||
                    format.contains(QStringLiteral("7\""))) {
                    isPhysicalVinyl = true;
                    break;
                }
                if (format.contains(QStringLiteral("cd"))) {
                    isPhysicalCd = true;
                }
            }

            if (isPhysicalVinyl) {
                vinylMbids.append(mbid);
            } else if (isPhysicalCd) {
                cdMbids.append(mbid);
            } else {
                otherMbids.append(mbid);
            }
        }

        FetchTask updatedTask = task;
        // Приоритет отдаем изданиям на виниле (Vinyl / 12" / LP), затем компакт-дискам (CD Disc Art) и остальным
        updatedTask.candidateMbids = vinylMbids + cdMbids + otherMbids;
        if (updatedTask.candidateMbids.size() > 40) {
            updatedTask.candidateMbids = updatedTask.candidateMbids.mid(0, 40);
        }
        updatedTask.currentMbidIndex = 0;

        if (updatedTask.candidateMbids.isEmpty()) {
            finishTask(updatedTask, QString(), true);
        } else {
            checkCoverArtArchive(updatedTask);
        }
    });
}

void VinylArtManager::checkCoverArtArchive(FetchTask task)
{
    if (task.currentMbidIndex >= task.candidateMbids.size()) {
        // Все релизы проверены, сканов Medium/Vinyl не найдено (верифицированное отсутствие)
        finishTask(task, QString(), true);
        return;
    }

    const QString mbid = task.candidateMbids.at(task.currentMbidIndex);
    const QUrl caaUrl(QStringLiteral("https://coverartarchive.org/release/") + mbid);

    QNetworkRequest request(caaUrl);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("PulseMusicPlayer/2.1 (https://github.com/danya/pulse; pulse@local.dev)"));
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);

    QNetworkReply *reply = m_netManager->get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, task]() mutable {
        reply->deleteLater();

        if (reply->error() != QNetworkReply::NoError) {
            task.currentMbidIndex++;
            QTimer::singleShot(150, this, [this, task]() {
                checkCoverArtArchive(task);
            });
            return;
        }

        const QByteArray responseData = reply->readAll();
        const QJsonDocument doc = QJsonDocument::fromJson(responseData);
        if (!doc.isObject()) {
            task.currentMbidIndex++;
            QTimer::singleShot(150, this, [this, task]() {
                checkCoverArtArchive(task);
            });
            return;
        }

        const QJsonArray images = doc.object().value(QStringLiteral("images")).toArray();
        QString targetImageUrl;

        for (const QJsonValue &imgVal : images) {
            const QJsonObject imgObj = imgVal.toObject();
            const QJsonArray types = imgObj.value(QStringLiteral("types")).toArray();
            bool hasMedium = false;
            for (const QJsonValue &t : types) {
                if (t.toString().compare(QStringLiteral("Medium"), Qt::CaseInsensitive) == 0) {
                    hasMedium = true;
                    break;
                }
            }

            if (hasMedium) {
                const QJsonObject thumbs = imgObj.value(QStringLiteral("thumbnails")).toObject();
                if (thumbs.contains(QStringLiteral("500"))) {
                    targetImageUrl = thumbs.value(QStringLiteral("500")).toString();
                } else if (thumbs.contains(QStringLiteral("large"))) {
                    targetImageUrl = thumbs.value(QStringLiteral("large")).toString();
                } else {
                    targetImageUrl = imgObj.value(QStringLiteral("image")).toString();
                }
                break;
            }
        }

        if (targetImageUrl.isEmpty()) {
            for (const QJsonValue &imgVal : images) {
                const QJsonObject imgObj = imgVal.toObject();
                const QString comment = imgObj.value(QStringLiteral("comment")).toString().toLower();
                if (comment.contains(QStringLiteral("vinyl")) ||
                    comment.contains(QStringLiteral("label")) ||
                    comment.contains(QStringLiteral("disc")) ||
                    comment.contains(QStringLiteral("record")) ||
                    comment.contains(QStringLiteral("side"))) {
                    const QJsonObject thumbs = imgObj.value(QStringLiteral("thumbnails")).toObject();
                    if (thumbs.contains(QStringLiteral("500"))) {
                        targetImageUrl = thumbs.value(QStringLiteral("500")).toString();
                    } else {
                        targetImageUrl = imgObj.value(QStringLiteral("image")).toString();
                    }
                    break;
                }
            }
        }

        if (!targetImageUrl.isEmpty()) {
            downloadImage(task, QUrl(targetImageUrl));
        } else {
            task.currentMbidIndex++;
            QTimer::singleShot(150, this, [this, task]() {
                checkCoverArtArchive(task);
            });
        }
    });
}
void VinylArtManager::downloadImage(const FetchTask &task, const QUrl &imageUrl)
{
    QNetworkRequest request(imageUrl);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("PulseMusicPlayer/1.0 (contact: pulse@local.dev)"));
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);

    QNetworkReply *reply = m_netManager->get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, task]() {
        reply->deleteLater();

        if (reply->error() != QNetworkReply::NoError) {
            finishTask(task);
            return;
        }

        const QByteArray imageData = reply->readAll();
        if (imageData.size() < 500) {
            finishTask(task);
            return;
        }

        QString ext = QStringLiteral(".jpg");
        if (imageData.startsWith("\x89PNG")) {
            ext = QStringLiteral(".png");
        } else if (imageData.contains("WEBP")) {
            ext = QStringLiteral(".webp");
        }

        const QString targetPath = cacheDirectory() + QStringLiteral("/") + task.safeKey + ext;
        QSaveFile saveFile(targetPath);
        if (saveFile.open(QIODevice::WriteOnly)) {
            saveFile.write(imageData);
            if (saveFile.commit()) {
                qDebug() << "Successfully cached vinyl disc art for:" << task.safeKey << "->" << targetPath;
                finishTask(task, targetPath);
                return;
            }
        }

        finishTask(task);
    });
}

void VinylArtManager::finishTask(const FetchTask &task, const QString &cachedPath, bool verifiedNotFound)
{
    m_activeKeys.remove(task.safeKey);

    if (!cachedPath.isEmpty()) {
        const QString localUrl = QUrl::fromLocalFile(cachedPath).toString();
        m_blacklistedAlbums.remove(task.safeKey);
        saveBlacklist();
        emit vinylArtFound(task.trackFilePath, localUrl);
        emit vinylSearchFinished(task.artist, task.album, true);
    } else {
        // Заносим в черный список только если база была успешно опрошена и скан действительно отсутствует.
        // При ошибках сети или таймаутах альбом не блокируется.
        if (verifiedNotFound) {
            m_blacklistedAlbums.insert(task.safeKey);
            saveBlacklist();
        }
        emit vinylSearchFinished(task.artist, task.album, false);
    }

    // Небольшая задержка перед следующим запросом, чтобы не превышать лимиты API MusicBrainz
    QTimer::singleShot(200, this, [this]() {
        processNextTask();
    });
}

bool VinylArtManager::setCustomVinylArt(const QString &trackFilePath, const QString &artist, const QString &album, const QString &sourceImagePath, const QString &title)
{
    QString localSource = sourceImagePath;
    if (localSource.startsWith(QStringLiteral("file:///"))) {
        localSource = QUrl(sourceImagePath).toLocalFile();
    }
    if (!QFileInfo::exists(localSource)) {
        qWarning() << "VinylArtManager: Custom image file does not exist:" << localSource;
        return false;
    }

    const QString suffix = QFileInfo(localSource).suffix().toLower();
    const QString ext = suffix.isEmpty() ? QStringLiteral(".png") : (QStringLiteral(".") + suffix);

    const QString cleanArtist = artist.trimmed();
    const QString cleanAlbum = album.trimmed();
    const QString cleanTitle = title.trimmed();

    QString key1;
    QString key2;
    if (!cleanArtist.isEmpty()) {
        const QString effectiveAlbum = !cleanAlbum.isEmpty() ? cleanAlbum : (!cleanTitle.isEmpty() ? cleanTitle : QStringLiteral("Single"));
        key1 = safeFileName(cleanArtist) + QStringLiteral(" - ") + safeFileName(effectiveAlbum);
        key2 = safeFileName(primaryArtist(cleanArtist)) + QStringLiteral(" - ") + safeFileName(effectiveAlbum);
    } else if (!trackFilePath.isEmpty()) {
        const QFileInfo fi(trackFilePath);
        key1 = QStringLiteral("Track_") + safeFileName(fi.completeBaseName());
        key2 = key1;
    }

    if (!key1.isEmpty()) {
        const QString targetPath1 = cacheDirectory() + QStringLiteral("/") + key1 + ext;
        const QString targetPath2 = cacheDirectory() + QStringLiteral("/") + key2 + ext;

        if (QFile::exists(targetPath1)) QFile::remove(targetPath1);
        QFile::copy(localSource, targetPath1);

        if (key2 != key1) {
            if (QFile::exists(targetPath2)) QFile::remove(targetPath2);
            QFile::copy(localSource, targetPath2);
        }

        m_blacklistedAlbums.remove(key1);
        m_blacklistedAlbums.remove(key2);
        saveBlacklist();
    }

    // Сохраняем рядом с треком СТРОГО персонально под имя файла: [имя_файла].vinyl.ext
    // Никогда не создаем и не перезаписываем общий vinyl.png в папке трека,
    // чтобы скан не применился ко всем другим песням в этой папке
    QString targetFileUrl;
    if (!trackFilePath.isEmpty()) {
        const QFileInfo fi(trackFilePath);
        const QString trackSpecificPath = fi.dir().filePath(fi.completeBaseName() + QStringLiteral(".vinyl") + ext);
        if (QFile::exists(trackSpecificPath)) {
            QFile::remove(trackSpecificPath);
        }
        if (QFile::copy(localSource, trackSpecificPath)) {
            targetFileUrl = QUrl::fromLocalFile(trackSpecificPath).toString();
        }

        // Если в папке ранее был создан общий vinyl.png / vinyl.jpg, удаляем его,
        // чтобы устранить последствия предыдущих ошибочных сохранений
        const QStringList commonToRemove = {
            fi.dir().filePath(QStringLiteral("vinyl") + ext),
            fi.dir().filePath(QStringLiteral("vinyl.png")),
            fi.dir().filePath(QStringLiteral("vinyl.jpg"))
        };
        for (const QString &oldVinyl : commonToRemove) {
            if (QFile::exists(oldVinyl)) {
                QFile::remove(oldVinyl);
            }
        }
    }

    if (targetFileUrl.isEmpty() && !key1.isEmpty()) {
        targetFileUrl = QUrl::fromLocalFile(cacheDirectory() + QStringLiteral("/") + key1 + ext).toString();
    }

    emit vinylArtFound(trackFilePath, targetFileUrl);
    emit vinylSearchFinished(artist, album, true);
    return true;
}

void VinylArtManager::clearVinylCache()
{
    // Очищаем глобальный скан из настроек, если он был задан
    QSettings settings;
    if (settings.contains(QStringLiteral("vinyl/globalScanPath"))) {
        settings.remove(QStringLiteral("vinyl/globalScanPath"));
        emit globalScanChanged();
    }

    emit vinylArtReset(QString(), QString(), QString());
    QDir dir(cacheDirectory());
    const QFileInfoList files = dir.entryInfoList(QDir::Files | QDir::NoDotAndDotDot);
    for (const QFileInfo &fi : files) {
        QFile::remove(fi.absoluteFilePath());
    }
    m_blacklistedAlbums.clear();
    saveBlacklist();
}

QString VinylArtManager::globalScanPath() const
{
    QSettings settings;
    return settings.value(QStringLiteral("vinyl/globalScanPath")).toString();
}

void VinylArtManager::setGlobalScanPath(const QString &path)
{
    QString local = path;
    if (local.startsWith(QStringLiteral("file:///"))) {
        local = QUrl(path).toLocalFile();
    }
    QSettings settings;
    if (local.isEmpty()) {
        settings.remove(QStringLiteral("vinyl/globalScanPath"));
    } else {
        settings.setValue(QStringLiteral("vinyl/globalScanPath"), local);
    }
    clearVinylCache();
    emit globalScanChanged();
}

