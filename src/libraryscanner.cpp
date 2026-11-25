#include "libraryscanner.h"

#include <QDirIterator>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSettings>
#include <QDebug>

// TagLib
#include <tag.h>
#include <fileref.h>
#include <mpegfile.h>
#include <id3v2tag.h>
#include <attachedpictureframe.h>
#include <flacfile.h>
#include <flacpicture.h>
#include <vorbisfile.h>
#include <xiphcomment.h>
#include <wavfile.h>
#include <mp4file.h>
#include <mp4tag.h>
#include <mp4coverart.h>

ScannerWorker::ScannerWorker(QObject *parent)
    : QObject(parent)
{
}

void ScannerWorker::cancel()
{
    m_cancelRequested.storeRelaxed(1);
}

void ScannerWorker::processFolder(const QString &folderPath)
{
    processAllFolders({folderPath});
}

void ScannerWorker::processAllFolders(const QStringList &folderPaths)
{
    m_cancelRequested.storeRelaxed(0);
    emit scanStarted();

    int totalAddedOrUpdated = 0;
    int totalRemoved = 0;

    for (const QString &folder : folderPaths) {
        if (m_cancelRequested.loadRelaxed()) {
            break;
        }

        const QString normFolder = QDir::fromNativeSeparators(folder);
        QStringList diskFiles;
        scanDirectoryRecursive(normFolder, diskFiles);

        const auto existingMap = DatabaseManager::instance().getExistingTrackFingerprints(normFolder);
        QSet<QString> diskSet;
        diskSet.reserve(diskFiles.size());

        QList<TrackRecord> batch;
        batch.reserve(100);

        // Кэш путей к обложкам по "Исполнитель - Альбом" в рамках текущего сканирования
        QMap<QString, QString> albumCoverCache;

        const int totalFiles = diskFiles.size();
        for (int i = 0; i < totalFiles; ++i) {
            if (m_cancelRequested.loadRelaxed()) {
                break;
            }

            const QString &filePath = diskFiles.at(i);
            diskSet.insert(filePath);

            const QFileInfo fi(filePath);
            const qint64 mtime = fi.lastModified().toMSecsSinceEpoch();
            const qint64 size = fi.size();

            // Инкрементальность: пропускаем файл, только если он не менялся И у него уже есть кэш обложки
            if (existingMap.contains(filePath)) {
                const auto &fp = existingMap.value(filePath);
                if (fp.mtime == mtime && fp.fileSize == size && fp.hasCover) {
                    emit scanProgress(i + 1, totalFiles, fi.fileName());
                    continue;
                }
            }

            TrackRecord track = parseTrackFile(filePath, albumCoverCache);
            track.mtime = mtime;
            track.fileSize = size;
            batch.append(track);

            // Пакетная вставка БЕЗ отправки databaseUpdated на каждой пачке
            if (batch.size() >= 100) {
                totalAddedOrUpdated += DatabaseManager::instance().insertOrUpdateTracksBatch(batch, false);
                batch.clear();
            }

            emit scanProgress(i + 1, totalFiles, fi.fileName());
        }

        if (!batch.isEmpty() && !m_cancelRequested.loadRelaxed()) {
            totalAddedOrUpdated += DatabaseManager::instance().insertOrUpdateTracksBatch(batch, false);
            batch.clear();
        }

        // Удаление треков, которых больше нет на диске
        if (!m_cancelRequested.loadRelaxed()) {
            DatabaseManager::instance().removeTracksNotInPaths(normFolder, diskSet);
        }
    }

    // Консолидация библиотеки (слияние дублирующихся артистов и альбомов)
    DatabaseManager::instance().consolidateLibrary();

    // Оповещаем UI об обновлении базы ровно один раз по окончании сканирования
    DatabaseManager::instance().notifyDatabaseUpdated();

    emit scanFinished(totalAddedOrUpdated, totalRemoved);
}

void ScannerWorker::scanDirectoryRecursive(const QString &dirPath, QStringList &foundFiles)
{
    static const QStringList filters = {
        QStringLiteral("*.mp3"),
        QStringLiteral("*.flac"),
        QStringLiteral("*.ogg"),
        QStringLiteral("*.wav"),
        QStringLiteral("*.m4a")
    };

    QDirIterator it(dirPath, filters, QDir::Files | QDir::Readable, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        if (m_cancelRequested.loadRelaxed()) {
            return;
        }
        it.next();
        foundFiles.append(QDir::fromNativeSeparators(it.filePath()));
    }
}

TrackRecord ScannerWorker::parseTrackFile(const QString &filePath, QMap<QString, QString> &albumCoverCache)
{
    TrackRecord track;
    track.filePath = filePath;

    const QFileInfo fileInfo(filePath);
    track.title = fileInfo.completeBaseName();

    try {
        const std::wstring widePath = QDir::toNativeSeparators(filePath).toStdWString();
        TagLib::FileName fileName(widePath.c_str());

        // 1. Чтение основных тегов через FileRef
        {
            TagLib::FileRef fileRef(fileName);
            if (!fileRef.isNull() && fileRef.tag()) {
                TagLib::Tag *tag = fileRef.tag();

                const QString t = QString::fromStdWString(tag->title().toWString()).trimmed();
                if (!t.isEmpty()) {
                    track.title = t;
                }

                const QString rawArtist = QString::fromStdWString(tag->artist().toWString()).trimmed();
                track.artist = LibraryScanner::parsePrimaryArtist(rawArtist);

                track.album = QString::fromStdWString(tag->album().toWString()).trimmed();
                track.genre = QString::fromStdWString(tag->genre().toWString()).trimmed();
                track.year = tag->year();
                track.trackNumber = tag->track();

                if (fileRef.audioProperties()) {
                    track.durationMs = fileRef.audioProperties()->lengthInMilliseconds();
                }
            }
        } // fileRef закрыт, файл освобожден

        // 2. Извлечение обложки и album_artist
        QString mimeType;
        QByteArray coverBytes = extractEmbeddedCover(filePath, mimeType, track.albumArtist);

        // Нормализация и валидация
        if (track.title.trimmed().isEmpty()) {
            track.title = fileInfo.completeBaseName();
        }
        if (track.artist.trimmed().isEmpty()) {
            track.artist = !track.albumArtist.isEmpty() ? track.albumArtist : QStringLiteral("Неизвестный исполнитель");
        }
        if (track.album.trimmed().isEmpty()) {
            track.album.clear();
        }
        if (track.year < 1900 || track.year > 2099) {
            track.year = 0;
        }
        if (track.trackNumber < 0 || track.trackNumber > 999) {
            track.trackNumber = 0;
        }
        if (track.durationMs < 0 || track.durationMs > 86400000) {
            track.durationMs = 0;
        }

        // Ключ кэширования обложки альбома (все песни альбома получают одну и ту же обложку)
        const QString albumKey = ((!track.albumArtist.isEmpty() ? track.albumArtist : track.artist) + QStringLiteral(" - ") + track.album).trimmed();

        if (!albumKey.isEmpty() && albumCoverCache.contains(albumKey)) {
            track.coverCachePath = albumCoverCache.value(albumKey);
        } else {
            // Если встроенной нет — проверяем внешнюю в папке
            if (coverBytes.isEmpty()) {
                const QString folderPath = fileInfo.absolutePath();
                const QString extCover = findExternalCover(folderPath);
                if (!extCover.isEmpty()) {
                    QFile extFile(extCover);
                    if (extFile.open(QIODevice::ReadOnly)) {
                        coverBytes = extFile.readAll();
                    }
                }
            }

            // Сохраняем обложку в кэш
            if (!coverBytes.isEmpty()) {
                track.coverCachePath = DatabaseManager::instance().saveCoverThumbnail(albumKey, coverBytes);
                if (!track.coverCachePath.isEmpty() && !albumKey.isEmpty()) {
                    albumCoverCache.insert(albumKey, track.coverCachePath);
                }
            }
        }
    } catch (const std::exception &e) {
        qWarning() << "Error parsing track:" << filePath << e.what();
    } catch (...) {
        qWarning() << "Unknown error parsing track:" << filePath;
    }

    return track;
}

QByteArray ScannerWorker::extractEmbeddedCover(const QString &filePath, QString &mimeType, QString &albumArtist)
{
    try {
        const QFileInfo fileInfo(filePath);
        const QString ext = fileInfo.suffix().toLower();
        const std::wstring widePath = QDir::toNativeSeparators(filePath).toStdWString();
        TagLib::FileName fileName(widePath.c_str());

        if (ext == QStringLiteral("mp3")) {
            TagLib::MPEG::File f(fileName);
            if (f.isValid() && f.ID3v2Tag()) {
                const auto &frameMap = f.ID3v2Tag()->frameListMap();
                if (frameMap.contains("TPE2") && !frameMap["TPE2"].isEmpty()) {
                    albumArtist = QString::fromStdWString(frameMap["TPE2"].front()->toString().toWString()).trimmed();
                }
                if (frameMap.contains("APIC") && !frameMap["APIC"].isEmpty()) {
                    auto *frame = frameMap["APIC"].front();
                    if (frame && frame->frameID() == "APIC") {
                        auto *pic = static_cast<TagLib::ID3v2::AttachedPictureFrame*>(frame);
                        if (pic && !pic->picture().isEmpty()) {
                            mimeType = QString::fromStdWString(pic->mimeType().toWString());
                            return QByteArray(pic->picture().data(), pic->picture().size());
                        }
                    }
                }
            }
        } else if (ext == QStringLiteral("flac")) {
            TagLib::FLAC::File f(fileName);
            if (f.isValid()) {
                if (f.xiphComment()) {
                    const auto &fieldMap = f.xiphComment()->fieldListMap();
                    if (fieldMap.contains("ALBUMARTIST") && !fieldMap["ALBUMARTIST"].isEmpty()) {
                        albumArtist = QString::fromStdWString(fieldMap["ALBUMARTIST"].front().toWString()).trimmed();
                    } else if (fieldMap.contains("ALBUM ARTIST") && !fieldMap["ALBUM ARTIST"].isEmpty()) {
                        albumArtist = QString::fromStdWString(fieldMap["ALBUM ARTIST"].front().toWString()).trimmed();
                    }
                }
                const auto &pics = f.pictureList();
                if (!pics.isEmpty()) {
                    auto *pic = pics.front();
                    if (pic && !pic->data().isEmpty()) {
                        mimeType = QString::fromStdWString(pic->mimeType().toWString());
                        return QByteArray(pic->data().data(), pic->data().size());
                    }
                }
            }
        } else if (ext == QStringLiteral("ogg")) {
            TagLib::Ogg::Vorbis::File f(fileName);
            if (f.isValid() && f.tag()) {
                const auto &fieldMap = f.tag()->fieldListMap();
                if (fieldMap.contains("ALBUMARTIST") && !fieldMap["ALBUMARTIST"].isEmpty()) {
                    albumArtist = QString::fromStdWString(fieldMap["ALBUMARTIST"].front().toWString()).trimmed();
                } else if (fieldMap.contains("ALBUM ARTIST") && !fieldMap["ALBUM ARTIST"].isEmpty()) {
                    albumArtist = QString::fromStdWString(fieldMap["ALBUM ARTIST"].front().toWString()).trimmed();
                }
                if (fieldMap.contains("METADATA_BLOCK_PICTURE") && !fieldMap["METADATA_BLOCK_PICTURE"].isEmpty()) {
                    const auto &field = fieldMap["METADATA_BLOCK_PICTURE"].front();
                    const QByteArray base64Data = QByteArray::fromRawData(field.toCString(), field.size());
                    const QByteArray rawBlock = QByteArray::fromBase64(base64Data);
                    TagLib::ByteVector byteVector(rawBlock.constData(), rawBlock.size());
                    TagLib::FLAC::Picture pic;
                    if (pic.parse(byteVector) && !pic.data().isEmpty()) {
                        mimeType = QString::fromStdWString(pic.mimeType().toWString());
                        return QByteArray(pic.data().data(), pic.data().size());
                    }
                } else if (fieldMap.contains("COVERART") && !fieldMap["COVERART"].isEmpty()) {
                    const auto &field = fieldMap["COVERART"].front();
                    const QByteArray base64Data = QByteArray::fromRawData(field.toCString(), field.size());
                    mimeType = QStringLiteral("image/jpeg");
                    return QByteArray::fromBase64(base64Data);
                }
            }
        } else if (ext == QStringLiteral("wav")) {
            TagLib::RIFF::WAV::File f(fileName);
            if (f.isValid() && f.ID3v2Tag()) {
                const auto &frameMap = f.ID3v2Tag()->frameListMap();
                if (frameMap.contains("TPE2") && !frameMap["TPE2"].isEmpty()) {
                    albumArtist = QString::fromStdWString(frameMap["TPE2"].front()->toString().toWString()).trimmed();
                }
                if (frameMap.contains("APIC") && !frameMap["APIC"].isEmpty()) {
                    auto *frame = frameMap["APIC"].front();
                    if (frame && frame->frameID() == "APIC") {
                        auto *pic = static_cast<TagLib::ID3v2::AttachedPictureFrame*>(frame);
                        if (pic && !pic->picture().isEmpty()) {
                            mimeType = QString::fromStdWString(pic->mimeType().toWString());
                            return QByteArray(pic->picture().data(), pic->picture().size());
                        }
                    }
                }
            }
        } else if (ext == QStringLiteral("m4a")) {
            TagLib::MP4::File f(fileName);
            if (f.isValid() && f.tag()) {
                const auto &items = f.tag()->itemMap();
                auto aartIt = items.find("aART");
                if (aartIt != items.end()) {
                    albumArtist = QString::fromStdWString(aartIt->second.toStringList().front().toWString()).trimmed();
                }
                auto it = items.find("covr");
                if (it != items.end()) {
                    const auto covrList = it->second.toCoverArtList();
                    if (!covrList.isEmpty()) {
                        const auto &art = covrList.front();
                        return QByteArray(art.data().data(), art.data().size());
                    }
                }
            }
        }
    } catch (...) {
        qWarning() << "Error extracting embedded cover from:" << filePath;
    }

    return QByteArray();
}

QString ScannerWorker::findExternalCover(const QString &folderPath)
{
    static const QStringList candidates = {
        QStringLiteral("cover.jpg"), QStringLiteral("cover.png"),
        QStringLiteral("folder.jpg"), QStringLiteral("folder.png"),
        QStringLiteral("front.jpg"), QStringLiteral("front.png")
    };

    const QDir dir(folderPath);
    for (const QString &c : candidates) {
        if (dir.exists(c)) {
            return dir.filePath(c);
        }
    }
    return QString();
}

// --- LibraryScanner ---

LibraryScanner::LibraryScanner(QObject *parent)
    : QObject(parent)
    , m_worker(new ScannerWorker)
{
    m_worker->moveToThread(&m_thread);

    connect(&m_thread, &QThread::finished, m_worker, &QObject::deleteLater);

    connect(m_worker, &ScannerWorker::scanStarted, this, &LibraryScanner::onScanStarted);
    connect(m_worker, &ScannerWorker::scanProgress, this, &LibraryScanner::onScanProgress);
    connect(m_worker, &ScannerWorker::scanFinished, this, &LibraryScanner::onScanFinished);

    m_thread.start();
}

LibraryScanner::~LibraryScanner()
{
    cancel();
    m_thread.quit();
    m_thread.wait();
}

bool LibraryScanner::isScanning() const
{
    return m_isScanning;
}

qreal LibraryScanner::progress() const
{
    return m_progress;
}

QString LibraryScanner::statusText() const
{
    return m_statusText;
}

QString LibraryScanner::currentFile() const
{
    return m_currentFile;
}

bool LibraryScanner::shouldPromptForMusicFolder() const
{
    QSettings settings;
    if (settings.value(QStringLiteral("library/initialFolderAsked"), false).toBool()) {
        return false;
    }
    return DatabaseManager::instance().getAllFolders().isEmpty();
}

void LibraryScanner::markMusicFolderPromptHandled()
{
    QSettings settings;
    settings.setValue(QStringLiteral("library/initialFolderAsked"), true);
}

void LibraryScanner::addFolder(const QUrl &folderUrl)
{
    if (folderUrl.isEmpty()) {
        return;
    }
    const QString localPath = folderUrl.isLocalFile() ? folderUrl.toLocalFile() : folderUrl.toString();
    DatabaseManager::instance().addFolder(localPath);

    QMetaObject::invokeMethod(m_worker, "processFolder", Qt::QueuedConnection,
                              Q_ARG(QString, localPath));
}

void LibraryScanner::removeFolder(int folderId)
{
    DatabaseManager::instance().removeFolder(folderId);
}

void LibraryScanner::rescanAll()
{
    const auto folders = DatabaseManager::instance().getAllFolders();
    QStringList paths;
    paths.reserve(folders.size());
    for (const auto &f : folders) {
        paths.append(f.path);
    }

    if (!paths.isEmpty()) {
        QMetaObject::invokeMethod(m_worker, "processAllFolders", Qt::QueuedConnection,
                                  Q_ARG(QStringList, paths));
    }
}

void LibraryScanner::rescanFolder(const QString &folderPath)
{
    if (m_isScanning || folderPath.isEmpty()) {
        return;
    }
    QMetaObject::invokeMethod(m_worker, "processFolder", Qt::QueuedConnection,
                              Q_ARG(QString, folderPath));
}

void LibraryScanner::cancel()
{
    if (m_worker) {
        m_worker->cancel();
    }
}

void LibraryScanner::onScanStarted()
{
    m_isScanning = true;
    m_progress = 0.0;
    m_statusText = tr("Поиск файлов...");
    m_currentFile.clear();

    emit isScanningChanged();
    emit progressChanged();
    emit statusTextChanged();
    emit currentFileChanged();
}

void LibraryScanner::onScanProgress(int current, int total, const QString &currentFile)
{
    m_progress = total > 0 ? static_cast<qreal>(current) / total : 0.0;
    m_statusText = tr("Сканирование: %1 / %2").arg(current).arg(total);
    m_currentFile = currentFile;

    emit progressChanged();
    emit statusTextChanged();
    emit currentFileChanged();
}

void LibraryScanner::onScanFinished(int addedOrUpdated, int removed)
{
    m_isScanning = false;
    m_progress = 1.0;
    m_statusText = tr("Готово. Обновлено: %1").arg(addedOrUpdated);
    m_currentFile.clear();

    emit isScanningChanged();
    emit progressChanged();
    emit statusTextChanged();
    emit currentFileChanged();

    emit scanCompleted(addedOrUpdated, removed);
}

QString LibraryScanner::parsePrimaryArtist(const QString &rawArtist)
{
    const QStringList parts = splitArtists(rawArtist);
    return parts.isEmpty() ? rawArtist.trimmed() : parts.first().trimmed();
}

QStringList LibraryScanner::splitArtists(const QString &rawArtist)
{
    const QString trimmed = rawArtist.trimmed();
    if (trimmed.isEmpty()) {
        return QStringList();
    }

    // Разбор исполнителей: разделители feat., ft., featuring, with, vs., &, ;, /,
    // а также запятая с пробелом (кроме случаев "Tyler, The Creator")
    static const QRegularExpression splitRegex(
        QStringLiteral(R"(\s*(?:\(|\[)?\s*(?:feat\.?|ft\.?|featuring|with|vs\.?)\s+[^)\]]*(?:\)|\])?|\s*[/;&]\s*|\s+&\s+|,\s*(?!\s*the creator\b))"),
        QRegularExpression::CaseInsensitiveOption);

    QStringList parts = trimmed.split(splitRegex, Qt::SkipEmptyParts);
    QStringList result;
    for (QString &part : parts) {
        part = part.trimmed();
        while (part.endsWith(')') || part.endsWith(']')) {
            part.chop(1);
            part = part.trimmed();
        }
        while (part.startsWith('(') || part.startsWith('[')) {
            part.remove(0, 1);
            part = part.trimmed();
        }
        if (!part.isEmpty()) {
            result.append(part);
        }
    }
    return result.isEmpty() ? QStringList{trimmed} : result;
}

