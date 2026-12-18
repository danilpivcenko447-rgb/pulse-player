#include "databasemanager.h"
#include "libraryscanner.h"

#include <QStandardPaths>
#include <QDir>
#include <QFileInfo>
#include <QUrl>
#include <QSqlError>
#include <QCryptographicHash>
#include <QImage>
#include <QImageReader>
#include <QThread>
#include <QCoreApplication>
#include <QRegularExpression>
#include <QRandomGenerator>
#include <QDebug>

DatabaseManager& DatabaseManager::instance()
{
    static DatabaseManager instance;
    return instance;
}

DatabaseManager::DatabaseManager(QObject *parent)
    : QObject(parent)
{
}

DatabaseManager::~DatabaseManager()
{
    close();
}

bool DatabaseManager::init(const QString &customDbPath)
{
    if (!customDbPath.isEmpty()) {
        m_dbPath = customDbPath;
        if (customDbPath == QStringLiteral(":memory:")) {
            m_coverCacheDir = QDir::tempPath();
        } else {
            m_coverCacheDir = QFileInfo(customDbPath).dir().filePath(QStringLiteral("covers"));
            QDir().mkpath(m_coverCacheDir);
        }
    } else {
        const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
        QDir dir(appData);
        if (!dir.exists()) {
            dir.mkpath(QStringLiteral("."));
        }

        m_coverCacheDir = dir.filePath(QStringLiteral("covers"));
        QDir().mkpath(m_coverCacheDir);

        m_dbPath = dir.filePath(QStringLiteral("music_player.db"));
    }

    if (!createTables()) {
        return false;
    }

    // Автоматическая консолидация и валидация библиотеки при старте
    consolidateLibrary();

    // Очищаем случайно просканированные ранее файлы из кэша Spotify (Music/Pulse/Spotify)
    {
        QSqlDatabase db = getDatabase();
        if (db.isValid() && db.isOpen()) {
            QSqlQuery q(db);
            q.exec(QStringLiteral(
                "DELETE FROM playlist_tracks WHERE track_id IN "
                "(SELECT id FROM tracks WHERE LOWER(REPLACE(file_path, '\\\\', '/')) LIKE '%/pulse/spotify/%');"));
            q.exec(QStringLiteral(
                "DELETE FROM plays WHERE track_id IN "
                "(SELECT id FROM tracks WHERE LOWER(REPLACE(file_path, '\\\\', '/')) LIKE '%/pulse/spotify/%');"));
            q.exec(QStringLiteral(
                "DELETE FROM tracks WHERE LOWER(REPLACE(file_path, '\\\\', '/')) LIKE '%/pulse/spotify/%';"));
            if (q.numRowsAffected() > 0) {
                q.exec(QStringLiteral("DELETE FROM albums WHERE id NOT IN (SELECT DISTINCT album_id FROM tracks WHERE album_id IS NOT NULL);"));
                q.exec(QStringLiteral(
                    "DELETE FROM artists WHERE id NOT IN (SELECT DISTINCT artist_id FROM tracks WHERE artist_id IS NOT NULL) "
                    "AND id NOT IN (SELECT DISTINCT artist_id FROM albums WHERE artist_id IS NOT NULL);"));
            }
        }
    }
    return true;
}

void DatabaseManager::close()
{
    QMutexLocker locker(&m_mutex);
    const QString currentThreadConn = QStringLiteral("db_conn_%1").arg(
        reinterpret_cast<quintptr>(QThread::currentThreadId()), 0, 16);

    const QStringList connNames = QSqlDatabase::connectionNames();
    for (const QString &name : connNames) {
        if (name.startsWith(QStringLiteral("db_conn_"))) {
            if (name == currentThreadConn) {
                {
                    QSqlDatabase db = QSqlDatabase::database(name, false);
                    if (db.isOpen()) {
                        db.close();
                    }
                }
            }
            QSqlDatabase::removeDatabase(name);
        }
    }
}

QSqlDatabase DatabaseManager::getDatabase() const
{
    QMutexLocker locker(&m_mutex);

    const QString connName = QStringLiteral("db_conn_%1").arg(
        reinterpret_cast<quintptr>(QThread::currentThreadId()), 0, 16);

    if (QSqlDatabase::contains(connName)) {
        QSqlDatabase existing = QSqlDatabase::database(connName, false);
        if (existing.isValid() && existing.isOpen()) {
            return existing;
        }
    }

    QSqlDatabase db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connName);
    db.setDatabaseName(m_dbPath);

    if (db.open()) {
        QSqlQuery pragma(db);
        pragma.exec(QStringLiteral("PRAGMA foreign_keys = ON;"));
        pragma.exec(QStringLiteral("PRAGMA journal_mode = WAL;"));
        pragma.exec(QStringLiteral("PRAGMA synchronous = NORMAL;"));
        pragma.exec(QStringLiteral("PRAGMA busy_timeout = 10000;"));
        // Ускорение выборок для больших библиотек: кэш страниц 32 МБ, временные данные в ОЗУ, mmap 128 МБ
        pragma.exec(QStringLiteral("PRAGMA cache_size = -32768;"));
        pragma.exec(QStringLiteral("PRAGMA temp_store = MEMORY;"));
        pragma.exec(QStringLiteral("PRAGMA mmap_size = 134217728;"));
    } else {
        qWarning() << "Failed to open SQLite database for thread" << connName << ":" << db.lastError().text();
    }

    return db;
}

QString DatabaseManager::coverCacheDirectory() const
{
    return m_coverCacheDir;
}

QString DatabaseManager::toCoverUri(const QString &coverPath)
{
    if (coverPath.isEmpty()) {
        return QString();
    }
    if (coverPath.startsWith(QStringLiteral("image://")) ||
        coverPath.startsWith(QStringLiteral("http://")) ||
        coverPath.startsWith(QStringLiteral("https://")) ||
        coverPath.startsWith(QStringLiteral("file://")) ||
        coverPath.startsWith(QStringLiteral("qrc:/"))) {
        return coverPath;
    }

    const QString cleanCache = QDir::cleanPath(DatabaseManager::instance().coverCacheDirectory());
    const QString cleanPath = QDir::cleanPath(coverPath);
    if (!cleanCache.isEmpty() && cleanPath.startsWith(cleanCache + QLatin1Char('/'), Qt::CaseInsensitive)) {
        return QStringLiteral("image://covers/") + QFileInfo(cleanPath).fileName();
    }

    // Внешние обложки (например C:/Music/.../cover.jpg) передаём полным путём,
    // иначе CoverImageProvider будет искать cover.jpg только в каталоге кэша
    const QFileInfo fi(coverPath);
    if (fi.isAbsolute()) {
        return QStringLiteral("image://covers/") + QString::fromUtf8(QUrl::toPercentEncoding(QDir::fromNativeSeparators(cleanPath), "/:"));
    }
    return QStringLiteral("image://covers/") + fi.fileName();
}

bool DatabaseManager::createTables()
{
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);

    const QStringList statements = {
        QStringLiteral(
            "CREATE TABLE IF NOT EXISTS artists ("
            "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "  name TEXT NOT NULL UNIQUE"
            ");"
        ),
        QStringLiteral(
            "CREATE TABLE IF NOT EXISTS albums ("
            "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "  title TEXT NOT NULL,"
            "  artist_id INTEGER REFERENCES artists(id) ON DELETE SET NULL,"
            "  cover_cache_path TEXT,"
            "  UNIQUE(title, artist_id)"
            ");"
        ),
        QStringLiteral(
            "CREATE TABLE IF NOT EXISTS genres ("
            "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "  name TEXT NOT NULL UNIQUE"
            ");"
        ),
        QStringLiteral(
            "CREATE TABLE IF NOT EXISTS folders ("
            "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "  path TEXT NOT NULL UNIQUE"
            ");"
        ),
        QStringLiteral(
            "CREATE TABLE IF NOT EXISTS tracks ("
            "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "  file_path TEXT NOT NULL UNIQUE,"
            "  title TEXT NOT NULL,"
            "  artist_id INTEGER REFERENCES artists(id) ON DELETE SET NULL,"
            "  album_id INTEGER REFERENCES albums(id) ON DELETE SET NULL,"
            "  genre_id INTEGER REFERENCES genres(id) ON DELETE SET NULL,"
            "  album_artist TEXT,"
            "  duration_ms INTEGER DEFAULT 0,"
            "  track_number INTEGER DEFAULT 0,"
            "  year INTEGER DEFAULT 0,"
            "  file_size INTEGER DEFAULT 0,"
            "  mtime INTEGER DEFAULT 0,"
            "  cover_cache_path TEXT,"
            "  rating INTEGER DEFAULT 0"
            ");"
        ),
        QStringLiteral(
            "CREATE TABLE IF NOT EXISTS plays ("
            "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "  track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,"
            "  started_at INTEGER NOT NULL,"
            "  listened_ms INTEGER NOT NULL,"
            "  completed INTEGER NOT NULL,"
            "  skipped INTEGER NOT NULL,"
            "  source TEXT DEFAULT 'library'"
            ");"
        ),
        QStringLiteral(
            "CREATE TABLE IF NOT EXISTS playlists ("
            "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "  name TEXT NOT NULL,"
            "  created_at TEXT NOT NULL,"
            "  is_system INTEGER DEFAULT 0"
            ");"
        ),
        QStringLiteral(
            "CREATE TABLE IF NOT EXISTS playlist_tracks ("
            "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "  playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,"
            "  track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,"
            "  position INTEGER NOT NULL,"
            "  reason TEXT"
            ");"
        ),
        QStringLiteral(
            "CREATE TABLE IF NOT EXISTS daily_playlist_history ("
            "  id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "  track_id INTEGER NOT NULL,"
            "  generated_date TEXT NOT NULL"
            ");"
        ),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_tracks_file_path ON tracks(file_path);"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_tracks_artist_id ON tracks(artist_id);"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_tracks_album_id ON tracks(album_id);"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_plays_track_id ON plays(track_id);"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_plays_started_at ON plays(started_at);"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_playlist_tracks_playlist ON playlist_tracks(playlist_id);"),
        // Без индекса по track_id каскадное удаление трека сканирует всю таблицу playlist_tracks / daily_playlist_history
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_playlist_tracks_track ON playlist_tracks(track_id);"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_daily_history_track ON daily_playlist_history(track_id);"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_daily_history_date ON daily_playlist_history(generated_date);")
    };

    for (const QString &stmt : statements) {
        if (!query.exec(stmt)) {
            qWarning() << "Database setup error:" << query.lastError().text() << "Query:" << stmt;
            return false;
        }
    }

    // Миграция существующей БД: добавляем колонку rating в tracks, если её нет
    QSqlQuery checkCol(db);
    if (checkCol.exec(QStringLiteral("PRAGMA table_info(tracks);"))) {
        bool hasRating = false;
        while (checkCol.next()) {
            if (checkCol.value(1).toString() == QStringLiteral("rating")) {
                hasRating = true;
                break;
            }
        }
        if (!hasRating) {
            query.exec(QStringLiteral("ALTER TABLE tracks ADD COLUMN rating INTEGER DEFAULT 0;"));
        }
    }

    // Миграция: добавляем колонку photo_cache_path в artists для хранения настоящих фото артистов
    QSqlQuery checkArtistPhoto(db);
    if (checkArtistPhoto.exec(QStringLiteral("PRAGMA table_info(artists);"))) {
        bool hasPhotoCol = false;
        while (checkArtistPhoto.next()) {
            if (checkArtistPhoto.value(1).toString() == QStringLiteral("photo_cache_path")) {
                hasPhotoCol = true;
                break;
            }
        }
        if (!hasPhotoCol) {
            query.exec(QStringLiteral("ALTER TABLE artists ADD COLUMN photo_cache_path TEXT;"));
        }
    }

    // Очищаем ошибочно привязанные общие cover.jpg / folder.jpg из плоской папки музыки,
    // которые попали сразу нескольким разным исполнителям
    query.exec(QStringLiteral(
        "UPDATE artists SET photo_cache_path = NULL "
        "WHERE photo_cache_path IS NOT NULL AND photo_cache_path != '' "
        "  AND (LOWER(photo_cache_path) LIKE '%/cover.jpg' OR LOWER(photo_cache_path) LIKE '%/folder.jpg' "
        "       OR LOWER(photo_cache_path) LIKE '%\\cover.jpg' OR LOWER(photo_cache_path) LIKE '%\\folder.jpg') "
        "  AND photo_cache_path IN ("
        "      SELECT photo_cache_path FROM artists "
        "      WHERE photo_cache_path IS NOT NULL AND photo_cache_path != '' "
        "      GROUP BY photo_cache_path HAVING COUNT(*) > 1"
        "  );"
    ));

    return true;
}

QString DatabaseManager::saveCoverThumbnail(const QString &albumKey, const QByteArray &coverData)
{
    if (coverData.isEmpty()) {
        return QString();
    }

    const QString hash = QString::fromLatin1(
        QCryptographicHash::hash(
            albumKey.isEmpty() ? coverData : albumKey.toUtf8(),
            QCryptographicHash::Sha1
        ).toHex()
    );

    const QString destPath = QDir(m_coverCacheDir).filePath(hash + QStringLiteral(".jpg"));
    if (QFileInfo::exists(destPath) && QFileInfo(destPath).size() > 0) {
        // Если уже сохранена качественная обложка (разрешение больше 300px), возвращаем её.
        // Если старая миниатюра была сохранена в 300x300, перезаписываем её в высоком разрешении.
        QImageReader reader(destPath);
        const QSize existingSize = reader.size();
        if (existingSize.isValid() && (existingSize.width() > 300 || existingSize.height() > 300)) {
            return destPath;
        }
    }

    QImage image;
    if (image.loadFromData(coverData)) {
        // Увеличиваем разрешение кэшируемых обложек до 1200x1200:
        // сохраняем оригинальное разрешение если оно <= 1200, и плавно масштабируем только если оно больше
        QImage highRes;
        if (image.width() > 1200 || image.height() > 1200) {
            highRes = image.scaled(1200, 1200, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        } else {
            highRes = image;
        }

        if (highRes.save(destPath, "JPG", 92)) {
            return destPath;
        }
    }

    return QString();
}

int DatabaseManager::addFolder(const QString &folderPath)
{
    const QString normPath = QDir::fromNativeSeparators(folderPath).trimmed();
    if (normPath.isEmpty()) {
        return 0;
    }

    QSqlDatabase db = getDatabase();
    QSqlQuery check(db);
    check.prepare(QStringLiteral("SELECT id FROM folders WHERE path = :path;"));
    check.bindValue(QStringLiteral(":path"), normPath);
    if (check.exec() && check.next()) {
        return check.value(0).toInt();
    }

    QSqlQuery insert(db);
    insert.prepare(QStringLiteral("INSERT INTO folders (path) VALUES (:path);"));
    insert.bindValue(QStringLiteral(":path"), normPath);
    if (insert.exec()) {
        QMetaObject::invokeMethod(this, &DatabaseManager::foldersUpdated, Qt::QueuedConnection);
        return insert.lastInsertId().toInt();
    }
    return 0;
}

bool DatabaseManager::removeFolder(int folderId)
{
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    query.prepare(QStringLiteral("SELECT path FROM folders WHERE id = :id;"));
    query.bindValue(QStringLiteral(":id"), folderId);
    if (!query.exec() || !query.next()) {
        return false;
    }

    const QString folderPath = query.value(0).toString();

    db.transaction();

    QSqlQuery delTracks(db);
    delTracks.prepare(QStringLiteral("DELETE FROM tracks WHERE file_path LIKE :prefix;"));
    delTracks.bindValue(QStringLiteral(":prefix"), folderPath + QStringLiteral("/%"));
    delTracks.exec();

    QSqlQuery delFolder(db);
    delFolder.prepare(QStringLiteral("DELETE FROM folders WHERE id = :id;"));
    delFolder.bindValue(QStringLiteral(":id"), folderId);
    delFolder.exec();

    db.commit();

    QMetaObject::invokeMethod(this, &DatabaseManager::foldersUpdated, Qt::QueuedConnection);
    QMetaObject::invokeMethod(this, &DatabaseManager::databaseUpdated, Qt::QueuedConnection);
    return true;
}

QList<FolderRecord> DatabaseManager::getAllFolders() const
{
    QList<FolderRecord> list;
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    if (query.exec(QStringLiteral("SELECT id, path FROM folders ORDER BY path ASC;"))) {
        while (query.next()) {
            FolderRecord r;
            r.id = query.value(0).toInt();
            r.path = query.value(1).toString();
            list.append(r);
        }
    }
    return list;
}

int DatabaseManager::getOrCreateArtist(QSqlDatabase &db, const QString &name)
{
    const QString trimmed = name.trimmed();
    if (trimmed.isEmpty()) {
        return 0;
    }

    QSqlQuery check(db);
    check.prepare(QStringLiteral("SELECT id FROM artists WHERE LOWER(TRIM(name)) = LOWER(TRIM(:name)) LIMIT 1;"));
    check.bindValue(QStringLiteral(":name"), trimmed);
    if (check.exec() && check.next()) {
        return check.value(0).toInt();
    }

    QSqlQuery insert(db);
    insert.prepare(QStringLiteral("INSERT INTO artists (name) VALUES (:name);"));
    insert.bindValue(QStringLiteral(":name"), trimmed);
    if (insert.exec()) {
        return insert.lastInsertId().toInt();
    }
    return 0;
}

int DatabaseManager::getOrCreateAlbum(QSqlDatabase &db, const QString &title, int artistId, const QString &albumArtist, const QString &coverCachePath)
{
    const QString trimmed = title.trimmed();
    if (trimmed.isEmpty()) {
        return 0;
    }

    int preferredArtistId = artistId;
    if (!albumArtist.trimmed().isEmpty()) {
        const QString primaryAlbumArtist = LibraryScanner::parsePrimaryArtist(albumArtist.trimmed());
        const int aaid = getOrCreateArtist(db, primaryAlbumArtist);
        if (aaid > 0) {
            preferredArtistId = aaid;
        }
    }

    // Ищем существующий альбом по названию и исполнителю.
    // Одноимённые альбомы разных исполнителей разделяются!
    QSqlQuery check(db);
    if (preferredArtistId > 0) {
        check.prepare(QStringLiteral("SELECT id, artist_id, cover_cache_path FROM albums WHERE LOWER(TRIM(title)) = LOWER(TRIM(:title)) AND (artist_id = :artist_id OR artist_id <= 0) LIMIT 1;"));
        check.bindValue(QStringLiteral(":title"), trimmed);
        check.bindValue(QStringLiteral(":artist_id"), preferredArtistId);
    } else {
        check.prepare(QStringLiteral("SELECT id, artist_id, cover_cache_path FROM albums WHERE LOWER(TRIM(title)) = LOWER(TRIM(:title)) LIMIT 1;"));
        check.bindValue(QStringLiteral(":title"), trimmed);
    }

    if (check.exec() && check.next()) {
        const int albumId = check.value(0).toInt();
        const int existingArtistId = check.value(1).toInt();
        const QString existingCover = check.value(2).toString();

        bool needUpdate = false;
        QString updateCover = existingCover;
        int updateArtistId = existingArtistId;

        if (existingCover.isEmpty() && !coverCachePath.isEmpty()) {
            updateCover = coverCachePath;
            needUpdate = true;
        }

        if ((existingArtistId <= 0 && preferredArtistId > 0) || (!albumArtist.trimmed().isEmpty() && existingArtistId != preferredArtistId)) {
            updateArtistId = preferredArtistId;
            needUpdate = true;
        }

        if (needUpdate) {
            QSqlQuery update(db);
            update.prepare(QStringLiteral("UPDATE albums SET cover_cache_path = :cover, artist_id = :aid WHERE id = :id;"));
            update.bindValue(QStringLiteral(":cover"), updateCover);
            update.bindValue(QStringLiteral(":aid"), updateArtistId > 0 ? QVariant(updateArtistId) : QVariant());
            update.bindValue(QStringLiteral(":id"), albumId);
            update.exec();
        }
        return albumId;
    }

    QSqlQuery insert(db);
    insert.prepare(QStringLiteral("INSERT INTO albums (title, artist_id, cover_cache_path) VALUES (:title, :aid, :cover);"));
    insert.bindValue(QStringLiteral(":title"), trimmed);
    insert.bindValue(QStringLiteral(":aid"), preferredArtistId > 0 ? QVariant(preferredArtistId) : QVariant());
    insert.bindValue(QStringLiteral(":cover"), coverCachePath);

    if (insert.exec()) {
        return insert.lastInsertId().toInt();
    }
    return 0;
}

int DatabaseManager::getOrCreateGenre(QSqlDatabase &db, const QString &name)
{
    const QString trimmed = name.trimmed();
    if (trimmed.isEmpty()) {
        return 0;
    }

    QSqlQuery check(db);
    check.prepare(QStringLiteral("SELECT id FROM genres WHERE name = :name;"));
    check.bindValue(QStringLiteral(":name"), trimmed);
    if (check.exec() && check.next()) {
        return check.value(0).toInt();
    }

    QSqlQuery insert(db);
    insert.prepare(QStringLiteral("INSERT INTO genres (name) VALUES (:name);"));
    insert.bindValue(QStringLiteral(":name"), trimmed);
    if (insert.exec()) {
        return insert.lastInsertId().toInt();
    }
    return 0;
}

int DatabaseManager::insertOrUpdateTrack(const TrackRecord &track)
{
    insertOrUpdateTracksBatch({track}, true);
    // Возвращаем реальный id трека из базы данных
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral("SELECT id FROM tracks WHERE file_path = :path LIMIT 1;"));
    q.bindValue(QStringLiteral(":path"), track.filePath);
    if (q.exec() && q.next()) {
        return q.value(0).toInt();
    }
    return -1;
}

int DatabaseManager::insertOrUpdateTracksBatch(const QList<TrackRecord> &tracks, bool emitNotify)
{
    if (tracks.isEmpty()) {
        return 0;
    }

    QSqlDatabase db = getDatabase();
    db.transaction();

    QSqlQuery query(db);
    query.prepare(QStringLiteral(
        "INSERT INTO tracks (file_path, title, artist_id, album_id, genre_id, album_artist, duration_ms, track_number, year, file_size, mtime, cover_cache_path) "
        "VALUES (:path, :title, :artist_id, :album_id, :genre_id, :album_artist, :duration_ms, :track_num, :year, :size, :mtime, :cover) "
        "ON CONFLICT(file_path) DO UPDATE SET "
        "title = excluded.title, "
        "artist_id = excluded.artist_id, "
        "album_id = excluded.album_id, "
        "genre_id = excluded.genre_id, "
        "album_artist = excluded.album_artist, "
        "duration_ms = excluded.duration_ms, "
        "track_number = excluded.track_number, "
        "year = excluded.year, "
        "file_size = excluded.file_size, "
        "mtime = excluded.mtime, "
        "cover_cache_path = excluded.cover_cache_path;"
    ));

    int count = 0;
    for (const TrackRecord &track : tracks) {
        // Гарантируем привязку трека к основному исполнителю без создания дубликатов с фитами
        const QString primaryArtist = LibraryScanner::parsePrimaryArtist(track.artist);
        const int artistId = getOrCreateArtist(db, primaryArtist);
        const int albumId = getOrCreateAlbum(db, track.album, artistId, track.albumArtist, track.coverCachePath);
        const int genreId = getOrCreateGenre(db, track.genre);

        query.bindValue(QStringLiteral(":path"), track.filePath);
        query.bindValue(QStringLiteral(":title"), track.title);
        query.bindValue(QStringLiteral(":artist_id"), artistId > 0 ? QVariant(artistId) : QVariant());
        query.bindValue(QStringLiteral(":album_id"), albumId > 0 ? QVariant(albumId) : QVariant());
        query.bindValue(QStringLiteral(":genre_id"), genreId > 0 ? QVariant(genreId) : QVariant());
        query.bindValue(QStringLiteral(":album_artist"), track.albumArtist);
        query.bindValue(QStringLiteral(":duration_ms"), track.durationMs);
        query.bindValue(QStringLiteral(":track_num"), track.trackNumber);
        query.bindValue(QStringLiteral(":year"), track.year);
        query.bindValue(QStringLiteral(":size"), track.fileSize);
        query.bindValue(QStringLiteral(":mtime"), track.mtime);
        query.bindValue(QStringLiteral(":cover"), track.coverCachePath);

        if (query.exec()) {
            count++;
        }
    }

    db.commit();

    if (emitNotify) {
        notifyDatabaseUpdated();
    }
    return count;
}

void DatabaseManager::notifyDatabaseUpdated()
{
    QMetaObject::invokeMethod(this, &DatabaseManager::databaseUpdated, Qt::QueuedConnection);
}

QMap<QString, TrackFingerprint> DatabaseManager::getExistingTrackFingerprints(const QString &folderPrefix) const
{
    QMap<QString, TrackFingerprint> map;
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    if (!folderPrefix.isEmpty()) {
        query.prepare(QStringLiteral("SELECT file_path, mtime, file_size, cover_cache_path FROM tracks WHERE file_path LIKE :prefix;"));
        query.bindValue(QStringLiteral(":prefix"), folderPrefix + QStringLiteral("/%"));
    } else {
        query.prepare(QStringLiteral("SELECT file_path, mtime, file_size, cover_cache_path FROM tracks;"));
    }

    if (query.exec()) {
        while (query.next()) {
            TrackFingerprint fp;
            fp.mtime = query.value(1).toLongLong();
            fp.fileSize = query.value(2).toLongLong();
            const QString coverPath = query.value(3).toString();
            fp.hasCover = !coverPath.isEmpty() && QFileInfo::exists(coverPath);
            map.insert(query.value(0).toString(), fp);
        }
    }
    return map;
}

void DatabaseManager::removeTracksNotInPaths(const QString &folderPrefix, const QSet<QString> &existingPaths)
{
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    query.prepare(QStringLiteral("SELECT file_path FROM tracks WHERE file_path LIKE :prefix;"));
    query.bindValue(QStringLiteral(":prefix"), folderPrefix + QStringLiteral("/%"));

    QStringList toRemove;
    if (query.exec()) {
        while (query.next()) {
            const QString p = query.value(0).toString();
            if (!existingPaths.contains(p)) {
                toRemove.append(p);
            }
        }
    }

    if (!toRemove.isEmpty()) {
        db.transaction();
        QSqlQuery del(db);
        del.prepare(QStringLiteral("DELETE FROM tracks WHERE file_path = :path;"));
        for (const QString &p : toRemove) {
            del.bindValue(QStringLiteral(":path"), p);
            del.exec();
        }
        db.commit();
        notifyDatabaseUpdated();
    }
}

bool DatabaseManager::deleteTrack(int trackId, bool deleteFileFromDisk)
{
    if (trackId <= 0) return false;

    QString filePath;
    QSqlDatabase db = getDatabase();
    {
        QSqlQuery q(db);
        q.prepare(QStringLiteral("SELECT file_path FROM tracks WHERE id = :id;"));
        q.bindValue(QStringLiteral(":id"), trackId);
        if (q.exec() && q.next()) {
            filePath = q.value(0).toString();
        }
    }

    if (deleteFileFromDisk && !filePath.isEmpty() && QFile::exists(filePath)) {
        if (!QFile::moveToTrash(filePath)) {
            QFile::remove(filePath);
        }
        const QFileInfo fi(filePath);
        const QString coverCand = fi.dir().filePath(fi.completeBaseName() + QStringLiteral("_cover.jpg"));
        if (QFile::exists(coverCand)) {
            QFile::remove(coverCand);
        }
    }

    db.transaction();
    QSqlQuery q(db);
    q.prepare(QStringLiteral("DELETE FROM playlist_tracks WHERE track_id = :id;"));
    q.bindValue(QStringLiteral(":id"), trackId);
    q.exec();

    q.prepare(QStringLiteral("DELETE FROM listening_history WHERE track_id = :id;"));
    q.bindValue(QStringLiteral(":id"), trackId);
    q.exec();

    q.prepare(QStringLiteral("DELETE FROM tracks WHERE id = :id;"));
    q.bindValue(QStringLiteral(":id"), trackId);
    bool ok = q.exec();
    db.commit();

    if (ok) {
        notifyDatabaseUpdated();
    }
    return ok;
}

QList<TrackRecord> DatabaseManager::getAllTracks() const
{
    QList<TrackRecord> result;

    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    const QString sql = QStringLiteral(
        "SELECT t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
        "       t.album_artist, "
        "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path, "
        "       COALESCE(t.rating, 0) AS rating "
        "FROM tracks t "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "LEFT JOIN genres g ON t.genre_id = g.id "
        "ORDER BY t.title COLLATE NOCASE ASC;"
    );

    if (query.exec(sql)) {
        while (query.next()) {
            TrackRecord r;
            r.id = query.value(0).toInt();
            r.filePath = query.value(1).toString();
            r.title = query.value(2).toString();
            r.artist = query.value(3).toString();
            r.album = query.value(4).toString();
            r.genre = query.value(5).toString();
            r.albumArtist = query.value(6).toString();
            r.durationMs = query.value(7).toLongLong();
            r.trackNumber = query.value(8).toInt();
            r.year = query.value(9).toInt();
            r.fileSize = query.value(10).toLongLong();
            r.mtime = query.value(11).toLongLong();
            r.coverCachePath = query.value(12).toString();
            r.rating = query.value(13).toInt();
            result.append(r);
        }
    }

    return result;
}


QList<TrackRecord> DatabaseManager::getFavoriteTracks() const
{
    QList<TrackRecord> result;

    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    const QString sql = QStringLiteral(
        "SELECT t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
        "       t.album_artist, "
        "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path, "
        "       COALESCE(t.rating, 0) AS rating "
        "FROM tracks t "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "LEFT JOIN genres g ON t.genre_id = g.id "
        "WHERE t.rating = 1 "
        "ORDER BY t.title COLLATE NOCASE ASC;"
    );

    if (query.exec(sql)) {
        while (query.next()) {
            TrackRecord r;
            r.id = query.value(0).toInt();
            r.filePath = query.value(1).toString();
            r.title = query.value(2).toString();
            r.artist = query.value(3).toString();
            r.album = query.value(4).toString();
            r.genre = query.value(5).toString();
            r.albumArtist = query.value(6).toString();
            r.durationMs = query.value(7).toLongLong();
            r.trackNumber = query.value(8).toInt();
            r.year = query.value(9).toInt();
            r.fileSize = query.value(10).toLongLong();
            r.mtime = query.value(11).toLongLong();
            r.coverCachePath = query.value(12).toString();
            r.rating = query.value(13).toInt();
            result.append(r);
        }
    }

    return result;
}

QList<TrackRecord> DatabaseManager::getForgottenFavoriteTracks(int daysLimit, int limit) const
{
    // Адаптивный поиск забытых хитов: сначала пробуем указанный интервал (по умолчанию 14 дней),
    // если библиотека новая или треков не нашлось — пробуем 7 дней, затем 3 дня,
    // и в крайнем случае выбираем наименее недавно прослушанные / любимые треки.
    const int candidateLimits[] = { daysLimit, 7, 3, 1 };
    QList<TrackRecord> result;

    for (int days : candidateLimits) {
        if (days <= 0) continue;
        const qint64 thresholdSec = QDateTime::currentDateTime().toSecsSinceEpoch() - (days * 86400LL);

        QSqlDatabase db = getDatabase();
        QSqlQuery query(db);
        query.prepare(QStringLiteral(
            "SELECT t.id, t.file_path, t.title, "
            "       COALESCE(ar.name, '') AS artist_name, "
            "       COALESCE(al.title, '') AS album_title, "
            "       COALESCE(g.name, '') AS genre_name, "
            "       t.album_artist, "
            "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
            "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path, "
            "       COALESCE(t.rating, 0) AS rating, "
            "       MAX(p.started_at) AS last_play, "
            "       COUNT(p.id) AS play_count "
            "FROM tracks t "
            "LEFT JOIN artists ar ON t.artist_id = ar.id "
            "LEFT JOIN albums al ON t.album_id = al.id "
            "LEFT JOIN genres g ON t.genre_id = g.id "
            "LEFT JOIN plays p ON t.id = p.track_id "
            "WHERE (t.rating = 1 OR p.id IS NOT NULL) "
            "GROUP BY t.id "
            "HAVING (last_play IS NULL OR last_play < :threshold) "
            "   AND (t.rating = 1 OR play_count >= 2) "
            "ORDER BY t.rating DESC, (last_play IS NULL) DESC, last_play ASC, play_count DESC "
            "LIMIT :limit;"
        ));
        query.bindValue(QStringLiteral(":threshold"), thresholdSec);
        query.bindValue(QStringLiteral(":limit"), limit);

        if (query.exec()) {
            while (query.next()) {
                TrackRecord r;
                r.id = query.value(0).toInt();
                r.filePath = query.value(1).toString();
                r.title = query.value(2).toString();
                r.artist = query.value(3).toString();
                r.album = query.value(4).toString();
                r.genre = query.value(5).toString();
                r.albumArtist = query.value(6).toString();
                r.durationMs = query.value(7).toLongLong();
                r.trackNumber = query.value(8).toInt();
                r.year = query.value(9).toInt();
                r.fileSize = query.value(10).toLongLong();
                r.mtime = query.value(11).toLongLong();
                r.coverCachePath = query.value(12).toString();
                r.rating = query.value(13).toInt();
                result.append(r);
            }
        }

        if (!result.isEmpty()) {
            return result;
        }
        if (days == 1) break;
    }

    // Финальный fallback: если в библиотеке мало истории,
    // выводим любимые треки или треки с прослушиваниями в порядке давности воспроизведения
    if (result.isEmpty()) {
        QSqlDatabase db = getDatabase();
        QSqlQuery query(db);
        query.prepare(QStringLiteral(
            "SELECT t.id, t.file_path, t.title, "
            "       COALESCE(ar.name, '') AS artist_name, "
            "       COALESCE(al.title, '') AS album_title, "
            "       COALESCE(g.name, '') AS genre_name, "
            "       t.album_artist, "
            "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
            "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path, "
            "       COALESCE(t.rating, 0) AS rating, "
            "       MAX(p.started_at) AS last_play, "
            "       COUNT(p.id) AS play_count "
            "FROM tracks t "
            "LEFT JOIN artists ar ON t.artist_id = ar.id "
            "LEFT JOIN albums al ON t.album_id = al.id "
            "LEFT JOIN genres g ON t.genre_id = g.id "
            "LEFT JOIN plays p ON t.id = p.track_id "
            "WHERE (t.rating = 1 OR p.id IS NOT NULL) "
            "GROUP BY t.id "
            "ORDER BY t.rating DESC, (last_play IS NULL) DESC, last_play ASC, play_count DESC "
            "LIMIT :limit;"
        ));
        query.bindValue(QStringLiteral(":limit"), limit);
        if (query.exec()) {
            while (query.next()) {
                TrackRecord r;
                r.id = query.value(0).toInt();
                r.filePath = query.value(1).toString();
                r.title = query.value(2).toString();
                r.artist = query.value(3).toString();
                r.album = query.value(4).toString();
                r.genre = query.value(5).toString();
                r.albumArtist = query.value(6).toString();
                r.durationMs = query.value(7).toLongLong();
                r.trackNumber = query.value(8).toInt();
                r.year = query.value(9).toInt();
                r.fileSize = query.value(10).toLongLong();
                r.mtime = query.value(11).toLongLong();
                r.coverCachePath = query.value(12).toString();
                r.rating = query.value(13).toInt();
                result.append(r);
            }
        }
    }

    return result;
}

QList<TrackRecord> DatabaseManager::getRecentlyAddedTracks(int limit) const
{
    QList<TrackRecord> result;
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);

    query.prepare(QStringLiteral(
        "SELECT t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
        "       t.album_artist, "
        "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path, "
        "       COALESCE(t.rating, 0) AS rating "
        "FROM tracks t "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "LEFT JOIN genres g ON t.genre_id = g.id "
        "ORDER BY t.mtime DESC, t.id DESC "
        "LIMIT :limit;"
    ));
    query.bindValue(QStringLiteral(":limit"), limit);

    if (query.exec()) {
        while (query.next()) {
            TrackRecord r;
            r.id = query.value(0).toInt();
            r.filePath = query.value(1).toString();
            r.title = query.value(2).toString();
            r.artist = query.value(3).toString();
            r.album = query.value(4).toString();
            r.genre = query.value(5).toString();
            r.albumArtist = query.value(6).toString();
            r.durationMs = query.value(7).toLongLong();
            r.trackNumber = query.value(8).toInt();
            r.year = query.value(9).toInt();
            r.fileSize = query.value(10).toLongLong();
            r.mtime = query.value(11).toLongLong();
            r.coverCachePath = query.value(12).toString();
            r.rating = query.value(13).toInt();
            result.append(r);
        }
    }
    return result;
}

QList<TrackRecord> DatabaseManager::getUnplayedTracks(int limit) const
{
    QList<TrackRecord> result;
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);

    query.prepare(QStringLiteral(
        "SELECT t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
        "       t.album_artist, "
        "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path, "
        "       COALESCE(t.rating, 0) AS rating "
        "FROM tracks t "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "LEFT JOIN genres g ON t.genre_id = g.id "
        "WHERE t.id NOT IN (SELECT DISTINCT track_id FROM plays WHERE track_id > 0) "
        "ORDER BY t.title COLLATE NOCASE ASC "
        "LIMIT :limit;"
    ));
    query.bindValue(QStringLiteral(":limit"), limit);

    if (query.exec()) {
        while (query.next()) {
            TrackRecord r;
            r.id = query.value(0).toInt();
            r.filePath = query.value(1).toString();
            r.title = query.value(2).toString();
            r.artist = query.value(3).toString();
            r.album = query.value(4).toString();
            r.genre = query.value(5).toString();
            r.albumArtist = query.value(6).toString();
            r.durationMs = query.value(7).toLongLong();
            r.trackNumber = query.value(8).toInt();
            r.year = query.value(9).toInt();
            r.fileSize = query.value(10).toLongLong();
            r.mtime = query.value(11).toLongLong();
            r.coverCachePath = query.value(12).toString();
            r.rating = query.value(13).toInt();
            result.append(r);
        }
    }
    return result;
}

QList<TrackRecord> DatabaseManager::getLosslessTracks() const
{
    QList<TrackRecord> result;
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);

    const QString sql = QStringLiteral(
        "SELECT t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
        "       t.album_artist, "
        "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path, "
        "       COALESCE(t.rating, 0) AS rating "
        "FROM tracks t "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "LEFT JOIN genres g ON t.genre_id = g.id "
        "WHERE LOWER(t.file_path) LIKE '%.flac' "
        "   OR LOWER(t.file_path) LIKE '%.wav' "
        "   OR LOWER(t.file_path) LIKE '%.aiff' "
        "   OR LOWER(t.file_path) LIKE '%.aif' "
        "   OR LOWER(t.file_path) LIKE '%.alac' "
        "   OR LOWER(t.file_path) LIKE '%.ape' "
        "   OR LOWER(t.file_path) LIKE '%.wv' "
        "   OR LOWER(t.file_path) LIKE '%.dsf' "
        "   OR LOWER(t.file_path) LIKE '%.dff' "
        "ORDER BY t.title COLLATE NOCASE ASC;"
    );

    if (query.exec(sql)) {
        while (query.next()) {
            TrackRecord r;
            r.id = query.value(0).toInt();
            r.filePath = query.value(1).toString();
            r.title = query.value(2).toString();
            r.artist = query.value(3).toString();
            r.album = query.value(4).toString();
            r.genre = query.value(5).toString();
            r.albumArtist = query.value(6).toString();
            r.durationMs = query.value(7).toLongLong();
            r.trackNumber = query.value(8).toInt();
            r.year = query.value(9).toInt();
            r.fileSize = query.value(10).toLongLong();
            r.mtime = query.value(11).toLongLong();
            r.coverCachePath = query.value(12).toString();
            r.rating = query.value(13).toInt();
            result.append(r);
        }
    }
    return result;
}

QList<TrackRecord> DatabaseManager::getTracksWithoutCover() const
{
    QList<TrackRecord> result;
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);

    const QString sql = QStringLiteral(
        "SELECT t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
        "       t.album_artist, "
        "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
        "       '' AS cover_path, "
        "       COALESCE(t.rating, 0) AS rating "
        "FROM tracks t "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "LEFT JOIN genres g ON t.genre_id = g.id "
        "WHERE (t.cover_cache_path IS NULL OR t.cover_cache_path = '') "
        "  AND (al.cover_cache_path IS NULL OR al.cover_cache_path = '') "
        "ORDER BY t.title COLLATE NOCASE ASC;"
    );

    if (query.exec(sql)) {
        while (query.next()) {
            TrackRecord r;
            r.id = query.value(0).toInt();
            r.filePath = query.value(1).toString();
            r.title = query.value(2).toString();
            r.artist = query.value(3).toString();
            r.album = query.value(4).toString();
            r.genre = query.value(5).toString();
            r.albumArtist = query.value(6).toString();
            r.durationMs = query.value(7).toLongLong();
            r.trackNumber = query.value(8).toInt();
            r.year = query.value(9).toInt();
            r.fileSize = query.value(10).toLongLong();
            r.mtime = query.value(11).toLongLong();
            r.coverCachePath = query.value(12).toString();
            r.rating = query.value(13).toInt();
            result.append(r);
        }
    }
    return result;
}

TrackRecord DatabaseManager::getTrackByPath(const QString &filePath) const
{
    TrackRecord r;
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    const QString normPath = QDir::fromNativeSeparators(filePath);
    query.prepare(QStringLiteral(
        "SELECT t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
        "       t.album_artist, "
        "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path, "
        "       COALESCE(t.rating, 0) AS rating "
        "FROM tracks t "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "LEFT JOIN genres g ON t.genre_id = g.id "
        "WHERE t.file_path = :path COLLATE NOCASE LIMIT 1;"
    ));
    query.bindValue(QStringLiteral(":path"), normPath);

    if (query.exec() && query.next()) {
        r.id = query.value(0).toInt();
        r.filePath = query.value(1).toString();
        r.title = query.value(2).toString();
        r.artist = query.value(3).toString();
        r.album = query.value(4).toString();
        r.genre = query.value(5).toString();
        r.albumArtist = query.value(6).toString();
        r.durationMs = query.value(7).toLongLong();
        r.trackNumber = query.value(8).toInt();
        r.year = query.value(9).toInt();
        r.fileSize = query.value(10).toLongLong();
        r.mtime = query.value(11).toLongLong();
        r.coverCachePath = query.value(12).toString();
        r.rating = query.value(13).toInt();
    }
    return r;
}
QList<TrackRecord> DatabaseManager::getTracksByAlbum(int albumId) const
{
    QList<TrackRecord> result;
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    query.prepare(QStringLiteral(
        "SELECT t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
        "       t.album_artist, "
        "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path, "
        "       COALESCE(t.rating, 0) AS rating "
        "FROM tracks t "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "LEFT JOIN genres g ON t.genre_id = g.id "
        "WHERE t.album_id = :aid "
        "ORDER BY (CASE WHEN t.track_number > 0 THEN t.track_number ELSE 999999 END) ASC, t.title COLLATE NOCASE ASC;"
    ));
    query.bindValue(QStringLiteral(":aid"), albumId);

    if (query.exec()) {
        while (query.next()) {
            TrackRecord r;
            r.id = query.value(0).toInt();
            r.filePath = query.value(1).toString();
            r.title = query.value(2).toString();
            r.artist = query.value(3).toString();
            r.album = query.value(4).toString();
            r.genre = query.value(5).toString();
            r.albumArtist = query.value(6).toString();
            r.durationMs = query.value(7).toLongLong();
            r.trackNumber = query.value(8).toInt();
            r.year = query.value(9).toInt();
            r.fileSize = query.value(10).toLongLong();
            r.mtime = query.value(11).toLongLong();
            r.coverCachePath = query.value(12).toString();
            r.rating = query.value(13).toInt();
            result.append(r);
        }
    }
    return result;
}

bool DatabaseManager::deleteAlbum(int albumId, bool deleteFilesFromDisk)
{
    if (albumId <= 0) {
        return false;
    }

    // 1. Получаем список всех аудиофайлов этого альбома
    const QList<TrackRecord> tracks = getTracksByAlbum(albumId);

    // 2. Если запрошено физическое удаление файлов с диска (отправляем в Корзину)
    if (deleteFilesFromDisk) {
        for (const TrackRecord &tr : tracks) {
            if (!tr.filePath.isEmpty() && QFile::exists(tr.filePath)) {
                if (!QFile::moveToTrash(tr.filePath)) {
                    QFile::remove(tr.filePath);
                }
            }
        }
    }

    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);

    // 3. Удаляем связанные записи треков из плейлистов
    query.prepare(QStringLiteral("DELETE FROM playlist_tracks WHERE track_id IN (SELECT id FROM tracks WHERE album_id = :aid);"));
    query.bindValue(QStringLiteral(":aid"), albumId);
    query.exec();

    // 4. Удаляем записи о воспроизведениях треков этого альбома
    query.prepare(QStringLiteral("DELETE FROM plays WHERE track_id IN (SELECT id FROM tracks WHERE album_id = :aid);"));
    query.bindValue(QStringLiteral(":aid"), albumId);
    query.exec();

    // 5. Удаляем сами треки альбома
    query.prepare(QStringLiteral("DELETE FROM tracks WHERE album_id = :aid;"));
    query.bindValue(QStringLiteral(":aid"), albumId);
    query.exec();

    // 6. Удаляем сам альбом
    query.prepare(QStringLiteral("DELETE FROM albums WHERE id = :aid;"));
    query.bindValue(QStringLiteral(":aid"), albumId);
    const bool ok = query.exec();

    // 7. Очищаем исполнителей, у которых не осталось ни треков, ни альбомов
    query.exec(QStringLiteral("DELETE FROM artists WHERE id NOT IN (SELECT DISTINCT artist_id FROM tracks WHERE artist_id IS NOT NULL) "
                              "AND id NOT IN (SELECT DISTINCT artist_id FROM albums WHERE artist_id IS NOT NULL);"));

    // 8. Очищаем осиротевшие жанры
    query.exec(QStringLiteral("DELETE FROM genres WHERE id NOT IN (SELECT DISTINCT genre_id FROM tracks WHERE genre_id IS NOT NULL);"));

    if (ok) {
        emit databaseUpdated();
    }
    return ok;
}

QList<TrackRecord> DatabaseManager::getTracksByArtist(int artistId) const
{
    QList<TrackRecord> result;
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    query.prepare(QStringLiteral(
        "SELECT t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
        "       t.album_artist, "
        "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path, "
        "       COALESCE(t.rating, 0) AS rating "
        "FROM tracks t "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "LEFT JOIN genres g ON t.genre_id = g.id "
        "WHERE t.artist_id = :arid "
        "ORDER BY al.title COLLATE NOCASE ASC, (CASE WHEN t.track_number > 0 THEN t.track_number ELSE 999999 END) ASC, t.title COLLATE NOCASE ASC;"
    ));
    query.bindValue(QStringLiteral(":arid"), artistId);

    if (query.exec()) {
        while (query.next()) {
            TrackRecord r;
            r.id = query.value(0).toInt();
            r.filePath = query.value(1).toString();
            r.title = query.value(2).toString();
            r.artist = query.value(3).toString();
            r.album = query.value(4).toString();
            r.genre = query.value(5).toString();
            r.albumArtist = query.value(6).toString();
            r.durationMs = query.value(7).toLongLong();
            r.trackNumber = query.value(8).toInt();
            r.year = query.value(9).toInt();
            r.fileSize = query.value(10).toLongLong();
            r.mtime = query.value(11).toLongLong();
            r.coverCachePath = query.value(12).toString();
            r.rating = query.value(13).toInt();
            result.append(r);
        }
    }
    return result;
}

QList<AlbumRecord> DatabaseManager::getAlbumsByArtist(int artistId) const
{
    QList<AlbumRecord> list;
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);

    query.prepare(QStringLiteral(
        "SELECT al.id, al.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(MAX(t.year), 0) AS max_year, "
        "       COUNT(t.id) AS track_count, "
        "       COALESCE(al.cover_cache_path, MAX(t.cover_cache_path), '') AS cover_path "
        "FROM albums al "
        "LEFT JOIN artists ar ON al.artist_id = ar.id "
        "JOIN tracks t ON t.album_id = al.id "
        "WHERE al.artist_id = :aid OR t.artist_id = :tid "
        "GROUP BY al.id "
        "HAVING COUNT(t.id) > 0 "
        "ORDER BY (CASE WHEN MAX(t.year) > 0 THEN MAX(t.year) ELSE 0 END) DESC, al.title COLLATE NOCASE ASC;"
    ));
    query.bindValue(QStringLiteral(":aid"), artistId);
    query.bindValue(QStringLiteral(":tid"), artistId);

    if (query.exec()) {
        while (query.next()) {
            AlbumRecord r;
            r.id = query.value(0).toInt();
            r.title = query.value(1).toString();
            r.artist = query.value(2).toString();
            r.year = query.value(3).toInt();
            r.trackCount = query.value(4).toInt();
            r.coverCachePath = query.value(5).toString();
            list.append(r);
        }
        qDebug() << "DatabaseManager::getAlbumsByArtist artistId:" << artistId << "found" << list.size() << "albums";
    } else {
        qWarning() << "DatabaseManager::getAlbumsByArtist query error:" << query.lastError().text();
    }
    return list;
}

QList<AlbumRecord> DatabaseManager::getAllAlbums() const
{
    QList<AlbumRecord> list;
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);

    const QString sql = QStringLiteral(
        "SELECT al.id, al.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(MAX(t.year), 0) AS max_year, "
        "       COUNT(t.id) AS track_count, "
        "       COALESCE(al.cover_cache_path, MAX(t.cover_cache_path), '') AS cover_path "
        "FROM albums al "
        "LEFT JOIN artists ar ON al.artist_id = ar.id "
        "LEFT JOIN tracks t ON t.album_id = al.id "
        "GROUP BY al.id "
        "HAVING COUNT(t.id) > 0 "
        "ORDER BY al.title COLLATE NOCASE ASC;"
    );

    if (query.exec(sql)) {
        while (query.next()) {
            AlbumRecord r;
            r.id = query.value(0).toInt();
            r.title = query.value(1).toString();
            r.artist = query.value(2).toString();
            r.year = query.value(3).toInt();
            r.trackCount = query.value(4).toInt();
            r.coverCachePath = query.value(5).toString();
            list.append(r);
        }
    }
    return list;
}

QList<ArtistRecord> DatabaseManager::getAllArtists() const
{
    QList<ArtistRecord> list;
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);

    const QString sql = QStringLiteral(
        "SELECT ar.id, ar.name, "
        "       COUNT(DISTINCT al.id) AS album_count, "
        "       COUNT(t.id) AS track_count, "
        "       COALESCE(NULLIF(ar.photo_cache_path, ''), MAX(al.cover_cache_path), MAX(t.cover_cache_path), '') AS cover_path, "
        "       COALESCE(ar.photo_cache_path, '') AS photo_path "
        "FROM artists ar "
        "LEFT JOIN tracks t ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "GROUP BY ar.id "
        "HAVING COUNT(t.id) > 0 "
        "ORDER BY ar.name COLLATE NOCASE ASC;"
    );

    if (query.exec(sql)) {
        while (query.next()) {
            ArtistRecord r;
            r.id = query.value(0).toInt();
            r.name = query.value(1).toString();
            r.albumCount = query.value(2).toInt();
            r.trackCount = query.value(3).toInt();
            r.coverCachePath = query.value(4).toString();
            r.photoCachePath = query.value(5).toString();
            list.append(r);
        }
    }
    return list;
}

bool DatabaseManager::updateArtistPhoto(int artistId, const QString &photoCachePath)
{
    if (artistId <= 0) {
        return false;
    }
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral("UPDATE artists SET photo_cache_path = :path WHERE id = :id;"));
    q.bindValue(QStringLiteral(":path"), photoCachePath);
    q.bindValue(QStringLiteral(":id"), artistId);
    const bool ok = q.exec();
    if (ok) {
        // Не шлём databaseUpdated(), чтобы не перегружать все 2400+ треков и альбомов при каждом скачанном фото
        emit artistPhotoChanged(artistId, photoCachePath);
    }
    return ok;
}

QList<ArtistRecord> DatabaseManager::getArtistsWithoutPhotos() const
{
    QList<ArtistRecord> list;
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    const QString sql = QStringLiteral(
        "SELECT ar.id, ar.name "
        "FROM artists ar "
        "WHERE ar.photo_cache_path IS NULL OR ar.photo_cache_path = '' "
        "ORDER BY ar.name COLLATE NOCASE ASC;"
    );
    if (q.exec(sql)) {
        while (q.next()) {
            ArtistRecord r;
            r.id = q.value(0).toInt();
            r.name = q.value(1).toString();
            list.append(r);
        }
    }
    return list;
}

bool DatabaseManager::updateAlbumCover(int albumId, const QString &coverCachePath)
{
    if (albumId <= 0 || coverCachePath.isEmpty()) {
        return false;
    }
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral("UPDATE albums SET cover_cache_path = :path WHERE id = :id;"));
    q.bindValue(QStringLiteral(":path"), coverCachePath);
    q.bindValue(QStringLiteral(":id"), albumId);
    const bool ok = q.exec();
    if (ok) {
        QSqlQuery qt(db);
        qt.prepare(QStringLiteral(
            "UPDATE tracks SET cover_cache_path = :path "
            "WHERE album_id = :id AND (cover_cache_path IS NULL OR cover_cache_path = '');"
        ));
        qt.bindValue(QStringLiteral(":path"), coverCachePath);
        qt.bindValue(QStringLiteral(":id"), albumId);
        qt.exec();
        emit databaseUpdated();
    }
    return ok;
}

QList<AlbumRecord> DatabaseManager::getAlbumsWithoutCovers() const
{
    QList<AlbumRecord> list;
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    // Проверяем как пустой cover_cache_path, так и битые/удалённые файлы обложек на диске
    const QString sql = QStringLiteral(
        "SELECT al.id, al.title, COALESCE(ar.name, '') AS artist_name, COALESCE(al.cover_cache_path, '') AS cover_path "
        "FROM albums al "
        "LEFT JOIN artists ar ON al.artist_id = ar.id "
        "WHERE al.title IS NOT NULL AND al.title <> '' "
        "ORDER BY al.title COLLATE NOCASE ASC;"
    );
    if (q.exec(sql)) {
        while (q.next()) {
            const QString coverPath = q.value(3).toString().trimmed();
            if (!coverPath.isEmpty()) {
                const QFileInfo fi(coverPath);
                if (fi.exists() && fi.size() > 256) {
                    continue;
                }
            }
            AlbumRecord r;
            r.id = q.value(0).toInt();
            r.title = q.value(1).toString();
            r.artist = q.value(2).toString();
            list.append(r);
        }
    }
    return list;
}

QStringList DatabaseManager::getArtistTrackPaths(int artistId, int limit) const
{
    QStringList paths;
    if (artistId <= 0) return paths;

    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral("SELECT file_path FROM tracks WHERE artist_id = :aid LIMIT :lim;"));
    q.bindValue(QStringLiteral(":aid"), artistId);
    q.bindValue(QStringLiteral(":lim"), limit);
    if (q.exec()) {
        while (q.next()) {
            paths.append(q.value(0).toString());
        }
    }
    return paths;
}

void DatabaseManager::consolidateLibrary()
{
    QSqlDatabase db = getDatabase();

    // 1. Слияние дубликатов альбомов с одинаковым названием (регистронезависимо)
    QSqlQuery findDups(db);
    const QString dupsSql = QStringLiteral(
        "SELECT LOWER(TRIM(title)) AS norm_title, COUNT(*) AS cnt "
        "FROM albums "
        "GROUP BY LOWER(TRIM(title)) "
        "HAVING COUNT(*) > 1;"
    );

    if (findDups.exec(dupsSql)) {
        QStringList dupTitles;
        while (findDups.next()) {
            dupTitles.append(findDups.value(0).toString());
        }

        if (!dupTitles.isEmpty()) {
            db.transaction();
            for (const QString &title : dupTitles) {
                QSqlQuery fetch(db);
                fetch.prepare(QStringLiteral(
                    "SELECT id, artist_id, cover_cache_path, "
                    "       (SELECT COUNT(*) FROM tracks WHERE album_id = albums.id) AS tc "
                    "FROM albums WHERE LOWER(TRIM(title)) = :title "
                    "ORDER BY (CASE WHEN cover_cache_path IS NOT NULL AND cover_cache_path != '' THEN 1 ELSE 0 END) DESC, tc DESC, id ASC;"
                ));
                fetch.bindValue(QStringLiteral(":title"), title);

                if (fetch.exec() && fetch.next()) {
                    const int primaryId = fetch.value(0).toInt();
                    QString bestCover = fetch.value(2).toString();
                    int bestArtistId = fetch.value(1).toInt();

                    QList<int> toDeleteIds;
                    while (fetch.next()) {
                        const int dupId = fetch.value(0).toInt();
                        toDeleteIds.append(dupId);
                        if (bestCover.isEmpty() && !fetch.value(2).toString().isEmpty()) {
                            bestCover = fetch.value(2).toString();
                        }
                        if (bestArtistId <= 0 && fetch.value(1).toInt() > 0) {
                            bestArtistId = fetch.value(1).toInt();
                        }
                    }

                    // Перепривязываем все треки дублирующихся альбомов к первичному
                    for (int dupId : toDeleteIds) {
                        QSqlQuery rebind(db);
                        rebind.prepare(QStringLiteral("UPDATE tracks SET album_id = :primary WHERE album_id = :dup;"));
                        rebind.bindValue(QStringLiteral(":primary"), primaryId);
                        rebind.bindValue(QStringLiteral(":dup"), dupId);
                        rebind.exec();

                        QSqlQuery del(db);
                        del.prepare(QStringLiteral("DELETE FROM albums WHERE id = :id;"));
                        del.bindValue(QStringLiteral(":id"), dupId);
                        del.exec();
                    }

                    // Обновляем обложку и исполнителя первичного альбома
                    QSqlQuery updatePrimary(db);
                    updatePrimary.prepare(QStringLiteral("UPDATE albums SET cover_cache_path = :cover, artist_id = :aid WHERE id = :id;"));
                    updatePrimary.bindValue(QStringLiteral(":cover"), bestCover);
                    updatePrimary.bindValue(QStringLiteral(":aid"), bestArtistId > 0 ? QVariant(bestArtistId) : QVariant());
                    updatePrimary.bindValue(QStringLiteral(":id"), primaryId);
                    updatePrimary.exec();
                }
            }
            db.commit();
        }
    }

    // 2. Исправление составных имен исполнителей со слешами, гостевыми фитами и дублями
    QSqlQuery badArtists(db);
    if (badArtists.exec(QStringLiteral("SELECT id, name FROM artists;"))) {
        QList<QPair<int, QString>> toFix;
        while (badArtists.next()) {
            const int id = badArtists.value(0).toInt();
            const QString oldName = badArtists.value(1).toString().trimmed();
            const QString primaryArtist = LibraryScanner::parsePrimaryArtist(oldName);
            if (!primaryArtist.isEmpty() && primaryArtist.compare(oldName, Qt::CaseInsensitive) != 0) {
                toFix.append(qMakePair(id, primaryArtist));
            }
        }

        if (!toFix.isEmpty()) {
            db.transaction();
            for (const auto &pair : toFix) {
                const int oldArtistId = pair.first;
                const QString primaryArtist = pair.second;
                const int newArtistId = getOrCreateArtist(db, primaryArtist);
                if (newArtistId > 0 && newArtistId != oldArtistId) {
                    // Перепривязываем треки к основному исполнителю
                    QSqlQuery fixTracks(db);
                    fixTracks.prepare(QStringLiteral("UPDATE tracks SET artist_id = :newAid WHERE artist_id = :oldAid;"));
                    fixTracks.bindValue(QStringLiteral(":newAid"), newArtistId);
                    fixTracks.bindValue(QStringLiteral(":oldAid"), oldArtistId);
                    fixTracks.exec();

                    // Обрабатываем альбомы: проверяем конфликт уникальности (title, artist_id)
                    QSqlQuery oldAlbums(db);
                    oldAlbums.prepare(QStringLiteral("SELECT id, title, cover_cache_path FROM albums WHERE artist_id = :oldAid;"));
                    oldAlbums.bindValue(QStringLiteral(":oldAid"), oldArtistId);
                    if (oldAlbums.exec()) {
                        while (oldAlbums.next()) {
                            const int oldAlbId = oldAlbums.value(0).toInt();
                            const QString albTitle = oldAlbums.value(1).toString();
                            const QString albCover = oldAlbums.value(2).toString();

                            QSqlQuery checkTarget(db);
                            checkTarget.prepare(QStringLiteral("SELECT id, cover_cache_path FROM albums WHERE LOWER(TRIM(title)) = LOWER(TRIM(:title)) AND artist_id = :newAid LIMIT 1;"));
                            checkTarget.bindValue(QStringLiteral(":title"), albTitle);
                            checkTarget.bindValue(QStringLiteral(":newAid"), newArtistId);
                            if (checkTarget.exec() && checkTarget.next()) {
                                const int targetAlbId = checkTarget.value(0).toInt();
                                const QString targetCover = checkTarget.value(1).toString();

                                QSqlQuery moveTracks(db);
                                moveTracks.prepare(QStringLiteral("UPDATE tracks SET album_id = :targetId WHERE album_id = :oldId;"));
                                moveTracks.bindValue(QStringLiteral(":targetId"), targetAlbId);
                                moveTracks.bindValue(QStringLiteral(":oldId"), oldAlbId);
                                moveTracks.exec();

                                if (targetCover.isEmpty() && !albCover.isEmpty()) {
                                    QSqlQuery updCover(db);
                                    updCover.prepare(QStringLiteral("UPDATE albums SET cover_cache_path = :cov WHERE id = :id;"));
                                    updCover.bindValue(QStringLiteral(":cov"), albCover);
                                    updCover.bindValue(QStringLiteral(":id"), targetAlbId);
                                    updCover.exec();
                                }

                                QSqlQuery delAlb(db);
                                delAlb.prepare(QStringLiteral("DELETE FROM albums WHERE id = :id;"));
                                delAlb.bindValue(QStringLiteral(":id"), oldAlbId);
                                delAlb.exec();
                            } else {
                                QSqlQuery updAlb(db);
                                updAlb.prepare(QStringLiteral("UPDATE albums SET artist_id = :newAid WHERE id = :id;"));
                                updAlb.bindValue(QStringLiteral(":newAid"), newArtistId);
                                updAlb.bindValue(QStringLiteral(":id"), oldAlbId);
                                updAlb.exec();
                            }
                        }
                    }

                    // Удаляем запись составного/дублирующегося исполнителя
                    QSqlQuery delOld(db);
                    delOld.prepare(QStringLiteral("DELETE FROM artists WHERE id = :oldAid;"));
                    delOld.bindValue(QStringLiteral(":oldAid"), oldArtistId);
                    delOld.exec();
                }
            }
            db.commit();
        }
    }

    // 3. Очистка пустых альбомов и исполнителей без треков
    QSqlQuery cleanup(db);
    cleanup.exec(QStringLiteral("DELETE FROM albums WHERE id NOT IN (SELECT DISTINCT album_id FROM tracks WHERE album_id IS NOT NULL);"));
    cleanup.exec(QStringLiteral("DELETE FROM artists WHERE id NOT IN (SELECT DISTINCT artist_id FROM tracks WHERE artist_id IS NOT NULL) AND id NOT IN (SELECT DISTINCT artist_id FROM albums WHERE artist_id IS NOT NULL);"));

    // Оповещаем модели об изменениях, чтобы UI обновился после консолидации
    notifyDatabaseUpdated();
}

bool DatabaseManager::recordPlay(const PlayRecord &play)
{
    if (play.trackId <= 0) {
        return false;
    }

    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    query.prepare(QStringLiteral(
        "INSERT INTO plays (track_id, started_at, listened_ms, completed, skipped, source) "
        "VALUES (:tid, :started, :ms, :completed, :skipped, :source);"
    ));
    query.bindValue(QStringLiteral(":tid"), play.trackId);
    query.bindValue(QStringLiteral(":started"), play.startedAt > 0 ? play.startedAt : QDateTime::currentSecsSinceEpoch());
    query.bindValue(QStringLiteral(":ms"), play.listenedMs);
    query.bindValue(QStringLiteral(":completed"), play.completed ? 1 : 0);
    query.bindValue(QStringLiteral(":skipped"), play.skipped ? 1 : 0);
    query.bindValue(QStringLiteral(":source"), play.source.isEmpty() ? QStringLiteral("library") : play.source);

    if (query.exec()) {
        emit playRecorded();
        return true;
    }
    qWarning() << "Failed to record play:" << query.lastError().text();
    return false;
}

bool DatabaseManager::setTrackRating(int trackId, int rating)
{
    if (trackId <= 0) {
        return false;
    }

    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    query.prepare(QStringLiteral("UPDATE tracks SET rating = :rating WHERE id = :id;"));
    query.bindValue(QStringLiteral(":rating"), rating);
    query.bindValue(QStringLiteral(":id"), trackId);

    if (query.exec()) {
        emit trackRatingChanged(trackId, rating);
        // Не вызываем databaseUpdated(), чтобы не сбрасывать позицию скролла в списках треков
        return true;
    }
    return false;
}

int DatabaseManager::getTrackRating(int trackId) const
{
    if (trackId <= 0) {
        return 0;
    }

    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    query.prepare(QStringLiteral("SELECT rating FROM tracks WHERE id = :id;"));
    query.bindValue(QStringLiteral(":id"), trackId);

    if (query.exec() && query.next()) {
        return query.value(0).toInt();
    }
    return 0;
}

bool DatabaseManager::clearPlaybackHistory()
{
    QSqlDatabase db = getDatabase();
    QSqlQuery query(db);
    if (query.exec(QStringLiteral("DELETE FROM plays;"))) {
        emit playRecorded();
        emit databaseUpdated();
        return true;
    }
    return false;
}

StatsSummary DatabaseManager::getStatsSummary(int periodDays) const
{
    StatsSummary summary;
    QSqlDatabase db = getDatabase();

    const qint64 cutoffSec = periodDays > 0 
        ? (QDateTime::currentSecsSinceEpoch() - static_cast<qint64>(periodDays) * 86400)
        : 0;

    // 1. Общее время прослушивания, завершённые и пропущенные треки
    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT COALESCE(SUM(listened_ms), 0), "
        "       COUNT(CASE WHEN completed = 1 THEN 1 END), "
        "       COUNT(CASE WHEN skipped = 1 THEN 1 END) "
        "FROM plays "
        "WHERE (:cutoff = 0 OR started_at >= :cutoff);"
    ));
    q.bindValue(QStringLiteral(":cutoff"), cutoffSec);
    if (q.exec() && q.next()) {
        summary.totalListenedMs = q.value(0).toLongLong();
        summary.completedPlays = q.value(1).toInt();
        summary.skippedPlays = q.value(2).toInt();
    }

    // 2. Число треков библиотеки, которые не слушались ни разу
    QSqlQuery unplayedQ(db);
    if (unplayedQ.exec(QStringLiteral(
        "SELECT COUNT(*) FROM tracks "
        "WHERE id NOT IN (SELECT DISTINCT track_id FROM plays WHERE completed = 1);"
    )) && unplayedQ.next()) {
        summary.unplayedTracksCount = unplayedQ.value(0).toInt();
    }

    // 3. Любимое время суток (Утро: 6-11, День: 12-17, Вечер: 18-23, Ночь: 0-5)
    QSqlQuery timeQ(db);
    timeQ.prepare(QStringLiteral(
        "SELECT "
        "  CASE "
        "    WHEN CAST(strftime('%H', datetime(started_at, 'unixepoch', 'localtime')) AS INTEGER) BETWEEN 6 AND 11 THEN 'Утро' "
        "    WHEN CAST(strftime('%H', datetime(started_at, 'unixepoch', 'localtime')) AS INTEGER) BETWEEN 12 AND 17 THEN 'День' "
        "    WHEN CAST(strftime('%H', datetime(started_at, 'unixepoch', 'localtime')) AS INTEGER) BETWEEN 18 AND 23 THEN 'Вечер' "
        "    ELSE 'Ночь' "
        "  END AS tod, "
        "  COUNT(*) AS cnt "
        "FROM plays "
        "WHERE (:cutoff = 0 OR started_at >= :cutoff) "
        "GROUP BY tod "
        "ORDER BY cnt DESC LIMIT 1;"
    ));
    timeQ.bindValue(QStringLiteral(":cutoff"), cutoffSec);
    if (timeQ.exec() && timeQ.next()) {
        summary.favoriteTimeOfDay = timeQ.value(0).toString();
    } else {
        summary.favoriteTimeOfDay = QStringLiteral("—");
    }

    // 4. Серия дней подряд (streak)
    QSqlQuery streakQ(db);
    streakQ.prepare(QStringLiteral(
        "SELECT DISTINCT strftime('%Y-%m-%d', datetime(started_at, 'unixepoch', 'localtime')) AS d "
        "FROM plays WHERE completed = 1 ORDER BY d DESC;"
    ));
    if (streakQ.exec()) {
        QStringList dates;
        while (streakQ.next()) {
            dates.append(streakQ.value(0).toString());
        }

        if (!dates.isEmpty()) {
            const QDate today = QDate::currentDate();
            const QDate firstPlayDate = QDate::fromString(dates.first(), Qt::ISODate);

            if (firstPlayDate == today || firstPlayDate == today.addDays(-1)) {
                int streak = 1;
                QDate expected = firstPlayDate.addDays(-1);
                for (int i = 1; i < dates.size(); ++i) {
                    const QDate d = QDate::fromString(dates.at(i), Qt::ISODate);
                    if (d == expected) {
                        streak++;
                        expected = expected.addDays(-1);
                    } else if (d > expected) {
                        continue;
                    } else {
                        break;
                    }
                }
                summary.streakDays = streak;
            } else {
                summary.streakDays = 0;
            }
        }
    }

    return summary;
}

QVariantList DatabaseManager::getDailyListening(int periodDays) const
{
    QVariantList list;
    QSqlDatabase db = getDatabase();

    const int days = (periodDays <= 0) ? 30 : periodDays;
    const QDate today = QDate::currentDate();
    const QDate startDate = today.addDays(-days + 1);
    const qint64 cutoffSec = QDateTime(startDate.startOfDay()).toSecsSinceEpoch();

    QMap<QString, qint64> durationByDay;
    QMap<QString, int> countByDay;

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT strftime('%Y-%m-%d', datetime(started_at, 'unixepoch', 'localtime')) AS d, "
        "       SUM(listened_ms), COUNT(*) "
        "FROM plays "
        "WHERE started_at >= :cutoff "
        "GROUP BY d;"
    ));
    q.bindValue(QStringLiteral(":cutoff"), cutoffSec);
    if (q.exec()) {
        while (q.next()) {
            durationByDay[q.value(0).toString()] = q.value(1).toLongLong();
            countByDay[q.value(0).toString()] = q.value(2).toInt();
        }
    }

    for (int i = 0; i < days; ++i) {
        const QDate d = startDate.addDays(i);
        const QString dateStr = d.toString(QStringLiteral("yyyy-MM-dd"));
        const qint64 ms = durationByDay.value(dateStr, 0);
        const int cnt = countByDay.value(dateStr, 0);

        static const QString ruDayNames[7] = {
            QStringLiteral("Пн"), QStringLiteral("Вт"), QStringLiteral("Ср"),
            QStringLiteral("Чт"), QStringLiteral("Пт"), QStringLiteral("Сб"), QStringLiteral("Вс")
        };
        static const QLocale ruLocale(QLocale::Russian);
        const int dow = d.dayOfWeek() - 1;
        const QString dayLabel = (days <= 7)
            ? ((dow >= 0 && dow < 7) ? ruDayNames[dow] : QString())
            : ruLocale.toString(d, QStringLiteral("d MMM"));

        QVariantMap item;
        item[QStringLiteral("date")] = dateStr;
        item[QStringLiteral("dayLabel")] = dayLabel;
        item[QStringLiteral("durationMs")] = ms;
        item[QStringLiteral("durationMinutes")] = std::round(ms / 60000.0);
        item[QStringLiteral("count")] = cnt;
        list.append(item);
    }

    return list;
}

QVariantList DatabaseManager::getHeatmapData(int periodDays) const
{
    QVariantList list;
    QSqlDatabase db = getDatabase();

    const qint64 cutoffSec = periodDays > 0 
        ? (QDateTime::currentSecsSinceEpoch() - static_cast<qint64>(periodDays) * 86400)
        : 0;

    qint64 matrixMs[7][24] = {};
    int matrixCount[7][24] = {};
    qint64 maxMs = 0;

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT "
        "  CAST(strftime('%w', datetime(started_at, 'unixepoch', 'localtime')) AS INTEGER) AS dow, "
        "  CAST(strftime('%H', datetime(started_at, 'unixepoch', 'localtime')) AS INTEGER) AS hr, "
        "  SUM(listened_ms), COUNT(*) "
        "FROM plays "
        "WHERE (:cutoff = 0 OR started_at >= :cutoff) "
        "GROUP BY dow, hr;"
    ));
    q.bindValue(QStringLiteral(":cutoff"), cutoffSec);
    if (q.exec()) {
        while (q.next()) {
            const int sqliteDow = q.value(0).toInt(); // 0 = вс, 1 = пн, ..., 6 = сб
            const int dow = (sqliteDow + 6) % 7;       // 0 = пн, ..., 6 = вс
            const int hr = q.value(1).toInt();
            const qint64 ms = q.value(2).toLongLong();
            const int cnt = q.value(3).toInt();

            if (dow >= 0 && dow < 7 && hr >= 0 && hr < 24) {
                matrixMs[dow][hr] = ms;
                matrixCount[dow][hr] = cnt;
                if (ms > maxMs) {
                    maxMs = ms;
                }
            }
        }
    }

    static const QString dayNames[7] = {
        QStringLiteral("Пн"), QStringLiteral("Вт"), QStringLiteral("Ср"),
        QStringLiteral("Чт"), QStringLiteral("Пт"), QStringLiteral("Сб"), QStringLiteral("Вс")
    };

    for (int d = 0; d < 7; ++d) {
        for (int h = 0; h < 24; ++h) {
            const qint64 ms = matrixMs[d][h];
            const int cnt = matrixCount[d][h];
            const qreal intensity = (maxMs > 0) ? static_cast<qreal>(ms) / maxMs : 0.0;

            QVariantMap item;
            item[QStringLiteral("day")] = d;
            item[QStringLiteral("dayName")] = dayNames[d];
            item[QStringLiteral("hour")] = h;
            item[QStringLiteral("hourLabel")] = QStringLiteral("%1:00").arg(h, 2, 10, QLatin1Char('0'));
            item[QStringLiteral("durationMs")] = ms;
            item[QStringLiteral("durationMinutes")] = std::round(ms / 60000.0);
            item[QStringLiteral("count")] = cnt;
            item[QStringLiteral("intensity")] = intensity;
            list.append(item);
        }
    }

    return list;
}

QVariantList DatabaseManager::getTopTracks(int periodDays, int limit) const
{
    QVariantList list;
    QSqlDatabase db = getDatabase();

    const qint64 cutoffSec = periodDays > 0 
        ? (QDateTime::currentSecsSinceEpoch() - static_cast<qint64>(periodDays) * 86400)
        : 0;

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT t.id, t.title, COALESCE(ar.name, 'Неизвестный исполнитель') AS artist, "
        "       COALESCE(al.title, '') AS album, "
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path, "
        "       t.rating, "
        "       COUNT(p.id) AS play_count, "
        "       SUM(p.listened_ms) AS total_ms, "
        "       t.file_path, t.duration_ms AS duration "
        "FROM plays p "
        "JOIN tracks t ON p.track_id = t.id "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "WHERE (:cutoff = 0 OR p.started_at >= :cutoff) AND p.completed = 1 "
        "GROUP BY t.id "
        "ORDER BY play_count DESC, total_ms DESC "
        "LIMIT :limit;"
    ));
    q.bindValue(QStringLiteral(":cutoff"), cutoffSec);
    q.bindValue(QStringLiteral(":limit"), limit);

    if (q.exec()) {
        while (q.next()) {
            QVariantMap item;
            item[QStringLiteral("id")] = q.value(0).toInt();
            item[QStringLiteral("title")] = q.value(1).toString();
            item[QStringLiteral("artist")] = q.value(2).toString();
            item[QStringLiteral("album")] = q.value(3).toString();
            const QString coverPath = q.value(4).toString();
            item[QStringLiteral("coverUri")] = toCoverUri(coverPath);
            item[QStringLiteral("rating")] = q.value(5).toInt();
            item[QStringLiteral("playCount")] = q.value(6).toInt();
            item[QStringLiteral("totalMs")] = q.value(7).toLongLong();
            item[QStringLiteral("totalMinutes")] = std::round(q.value(7).toLongLong() / 60000.0);
            item[QStringLiteral("filePath")] = q.value(8).toString();
            item[QStringLiteral("duration")] = q.value(9).toLongLong();
            list.append(item);
        }
    }
    return list;
}

QVariantList DatabaseManager::getTopArtists(int periodDays, int limit) const
{
    QVariantList list;
    QSqlDatabase db = getDatabase();

    const qint64 cutoffSec = periodDays > 0 
        ? (QDateTime::currentSecsSinceEpoch() - static_cast<qint64>(periodDays) * 86400)
        : 0;

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT ar.id, ar.name, "
        "       COALESCE(NULLIF(ar.photo_cache_path, ''), MAX(al.cover_cache_path), MAX(t.cover_cache_path), '') AS cover_path, "
        "       COUNT(p.id) AS play_count, "
        "       SUM(p.listened_ms) AS total_ms "
        "FROM plays p "
        "JOIN tracks t ON p.track_id = t.id "
        "JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "WHERE (:cutoff = 0 OR p.started_at >= :cutoff) AND p.completed = 1 "
        "GROUP BY ar.id "
        "ORDER BY play_count DESC, total_ms DESC "
        "LIMIT :limit;"
    ));
    q.bindValue(QStringLiteral(":cutoff"), cutoffSec);
    q.bindValue(QStringLiteral(":limit"), limit);

    if (q.exec()) {
        while (q.next()) {
            QVariantMap item;
            item[QStringLiteral("id")] = q.value(0).toInt();
            item[QStringLiteral("name")] = q.value(1).toString();
            const QString coverPath = q.value(2).toString();
            item[QStringLiteral("coverUri")] = toCoverUri(coverPath);
            item[QStringLiteral("playCount")] = q.value(3).toInt();
            item[QStringLiteral("totalMs")] = q.value(4).toLongLong();
            item[QStringLiteral("totalMinutes")] = std::round(q.value(4).toLongLong() / 60000.0);
            list.append(item);
        }
    }
    return list;
}

QVariantList DatabaseManager::getTopAlbums(int periodDays, int limit) const
{
    QVariantList list;
    QSqlDatabase db = getDatabase();

    const qint64 cutoffSec = periodDays > 0 
        ? (QDateTime::currentSecsSinceEpoch() - static_cast<qint64>(periodDays) * 86400)
        : 0;

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT al.id, al.title, COALESCE(ar.name, '') AS artist, "
        "       COALESCE(al.cover_cache_path, MAX(t.cover_cache_path), '') AS cover_path, "
        "       COUNT(p.id) AS play_count, "
        "       SUM(p.listened_ms) AS total_ms, "
        "       COALESCE(MAX(t.year), 0) AS album_year "
        "FROM plays p "
        "JOIN tracks t ON p.track_id = t.id "
        "JOIN albums al ON t.album_id = al.id "
        "LEFT JOIN artists ar ON al.artist_id = ar.id "
        "WHERE (:cutoff = 0 OR p.started_at >= :cutoff) AND p.completed = 1 "
        "GROUP BY al.id "
        "ORDER BY play_count DESC, total_ms DESC "
        "LIMIT :limit;"
    ));
    q.bindValue(QStringLiteral(":cutoff"), cutoffSec);
    q.bindValue(QStringLiteral(":limit"), limit);

    if (q.exec()) {
        while (q.next()) {
            QVariantMap item;
            item[QStringLiteral("id")] = q.value(0).toInt();
            item[QStringLiteral("title")] = q.value(1).toString();
            item[QStringLiteral("artist")] = q.value(2).toString();
            const QString coverPath = q.value(3).toString();
            item[QStringLiteral("coverUri")] = toCoverUri(coverPath);
            item[QStringLiteral("playCount")] = q.value(4).toInt();
            item[QStringLiteral("totalMs")] = q.value(5).toLongLong();
            item[QStringLiteral("totalMinutes")] = std::round(q.value(5).toLongLong() / 60000.0);
            item[QStringLiteral("year")] = q.value(6).toInt();
            list.append(item);
        }
    }
    return list;
}

QVariantList DatabaseManager::getGenreShares(int periodDays, int limit) const
{
    QVariantList list;
    QSqlDatabase db = getDatabase();

    const qint64 cutoffSec = periodDays > 0 
        ? (QDateTime::currentSecsSinceEpoch() - static_cast<qint64>(periodDays) * 86400)
        : 0;

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT COALESCE(g.name, 'Без жанра') AS genre_name, "
        "       COUNT(p.id) AS play_count "
        "FROM plays p "
        "JOIN tracks t ON p.track_id = t.id "
        "LEFT JOIN genres g ON t.genre_id = g.id "
        "WHERE (:cutoff = 0 OR p.started_at >= :cutoff) AND p.completed = 1 "
        "GROUP BY genre_name "
        "ORDER BY play_count DESC "
        "LIMIT :limit;"
    ));
    q.bindValue(QStringLiteral(":cutoff"), cutoffSec);
    q.bindValue(QStringLiteral(":limit"), limit);

    int totalPlays = 0;
    QList<QPair<QString, int>> raw;
    if (q.exec()) {
        while (q.next()) {
            const QString name = q.value(0).toString();
            const int count = q.value(1).toInt();
            totalPlays += count;
            raw.append(qMakePair(name, count));
        }
    }

    for (const auto &pair : raw) {
        QVariantMap item;
        item[QStringLiteral("genre")] = pair.first;
        item[QStringLiteral("count")] = pair.second;
        item[QStringLiteral("percentage")] = totalPlays > 0 ? (pair.second * 100.0 / totalPlays) : 0.0;
        list.append(item);
    }

    return list;
}

QVariantMap DatabaseManager::getAudiophileStats(int periodDays) const
{
    QVariantMap map;
    QSqlDatabase db = getDatabase();
    const qint64 cutoffSec = periodDays > 0 
        ? (QDateTime::currentSecsSinceEpoch() - static_cast<qint64>(periodDays) * 86400)
        : 0;

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT "
        "  CASE "
        "    WHEN LOWER(t.file_path) LIKE '%.flac' THEN 'FLAC' "
        "    WHEN LOWER(t.file_path) LIKE '%.wav' THEN 'WAV' "
        "    WHEN LOWER(t.file_path) LIKE '%.aiff' OR LOWER(t.file_path) LIKE '%.aif' THEN 'AIFF' "
        "    WHEN LOWER(t.file_path) LIKE '%.alac' THEN 'ALAC' "
        "    WHEN LOWER(t.file_path) LIKE '%.wv' THEN 'WV' "
        "    WHEN LOWER(t.file_path) LIKE '%.ape' THEN 'APE' "
        "    WHEN LOWER(t.file_path) LIKE '%.tta' THEN 'TTA' "
        "    WHEN LOWER(t.file_path) LIKE '%.dsf' OR LOWER(t.file_path) LIKE '%.dff' THEN 'DSD' "
        "    WHEN LOWER(t.file_path) LIKE '%.m4a' THEN 'M4A' "
        "    WHEN LOWER(t.file_path) LIKE '%.aac' THEN 'AAC' "
        "    WHEN LOWER(t.file_path) LIKE '%.opus' THEN 'OPUS' "
        "    WHEN LOWER(t.file_path) LIKE '%.ogg' OR LOWER(t.file_path) LIKE '%.oga' THEN 'OGG' "
        "    WHEN LOWER(t.file_path) LIKE '%.wma' THEN 'WMA' "
        "    WHEN LOWER(t.file_path) LIKE '%.mpc' THEN 'MPC' "
        "    WHEN LOWER(t.file_path) LIKE '%.mp3' THEN 'MP3' "
        "    ELSE 'ДРУГОЕ' "
        "  END AS fmt, "
        "  COUNT(p.id) AS cnt, "
        "  SUM(p.listened_ms) AS ms "
        "FROM plays p "
        "JOIN tracks t ON p.track_id = t.id "
        "WHERE (:cutoff = 0 OR p.started_at >= :cutoff) "
        "GROUP BY fmt "
        "ORDER BY cnt DESC;"
    ));
    q.bindValue(QStringLiteral(":cutoff"), cutoffSec);

    qint64 totalPlays = 0;
    qint64 losslessPlays = 0;
    qint64 totalLosslessMs = 0;
    QVariantList formats;

    if (q.exec()) {
        QList<QPair<QString, QPair<int, qint64>>> rows;
        while (q.next()) {
            const QString fmt = q.value(0).toString();
            const int cnt = q.value(1).toInt();
            const qint64 ms = q.value(2).toLongLong();
            totalPlays += cnt;
            if (fmt == QStringLiteral("FLAC") || fmt == QStringLiteral("WAV")
                || fmt == QStringLiteral("AIFF") || fmt == QStringLiteral("ALAC")
                || fmt == QStringLiteral("WV") || fmt == QStringLiteral("APE")
                || fmt == QStringLiteral("TTA") || fmt == QStringLiteral("DSD")) {
                losslessPlays += cnt;
                totalLosslessMs += ms;
            }
            rows.append(qMakePair(fmt, qMakePair(cnt, ms)));
        }

        for (const auto &row : rows) {
            QVariantMap item;
            item[QStringLiteral("format")] = row.first;
            item[QStringLiteral("count")] = row.second.first;
            item[QStringLiteral("minutes")] = std::round(row.second.second / 60000.0);
            item[QStringLiteral("percentage")] = totalPlays > 0 ? std::round(row.second.first * 100.0 / totalPlays) : 0;
            formats.append(item);
        }
    }

    const int losslessPercent = totalPlays > 0 ? std::round(losslessPlays * 100.0 / totalPlays) : 0;
    map[QStringLiteral("losslessPercentage")] = losslessPercent;
    map[QStringLiteral("totalPlays")] = totalPlays;
    map[QStringLiteral("losslessPlays")] = losslessPlays;
    map[QStringLiteral("losslessMinutes")] = std::round(totalLosslessMs / 60000.0);
    map[QStringLiteral("formats")] = formats;

    QString qualityTitle;
    if (losslessPercent >= 80) {
        qualityTitle = QStringLiteral("Hi-Fi Аудиофил (Lossless)");
    } else if (losslessPercent >= 50) {
        qualityTitle = QStringLiteral("Ценитель чистого звука");
    } else {
        qualityTitle = QStringLiteral("Универсальный слушатель");
    }
    map[QStringLiteral("qualityTitle")] = qualityTitle;

    return map;
}

QVariantMap DatabaseManager::getPeakListeningDay(int periodDays) const
{
    QVariantMap map;
    QSqlDatabase db = getDatabase();
    const qint64 cutoffSec = periodDays > 0 
        ? (QDateTime::currentSecsSinceEpoch() - static_cast<qint64>(periodDays) * 86400)
        : 0;

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT "
        "  CAST(strftime('%w', datetime(started_at, 'unixepoch', 'localtime')) AS INTEGER) as dow, "
        "  COUNT(id) as cnt, "
        "  SUM(listened_ms) as ms "
        "FROM plays "
        "WHERE (:cutoff = 0 OR started_at >= :cutoff) "
        "GROUP BY dow "
        "ORDER BY ms DESC "
        "LIMIT 1;"
    ));
    q.bindValue(QStringLiteral(":cutoff"), cutoffSec);

    static const QStringList dayNames = {
        QStringLiteral("Воскресенье"),
        QStringLiteral("Понедельник"),
        QStringLiteral("Вторник"),
        QStringLiteral("Среда"),
        QStringLiteral("Четверг"),
        QStringLiteral("Пятница"),
        QStringLiteral("Суббота")
    };

    if (q.exec() && q.next()) {
        const int dow = q.value(0).toInt();
        const int count = q.value(1).toInt();
        const qint64 ms = q.value(2).toLongLong();
        const QString name = (dow >= 0 && dow < dayNames.size()) ? dayNames.at(dow) : QStringLiteral("—");
        const int mins = std::round(ms / 60000.0);

        map[QStringLiteral("dayName")] = name;
        map[QStringLiteral("playCount")] = count;
        map[QStringLiteral("minutes")] = mins;
        map[QStringLiteral("description")] = QStringLiteral("Ваш самый музыкальный день");
    } else {
        map[QStringLiteral("dayName")] = QStringLiteral("—");
        map[QStringLiteral("playCount")] = 0;
        map[QStringLiteral("minutes")] = 0;
        map[QStringLiteral("description")] = QString();
    }
    return map;
}

QVariantMap DatabaseManager::getMusicEraStats(int periodDays) const
{
    QVariantMap map;
    QSqlDatabase db = getDatabase();
    const qint64 cutoffSec = periodDays > 0 
        ? (QDateTime::currentSecsSinceEpoch() - static_cast<qint64>(periodDays) * 86400)
        : 0;

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT "
        "  CASE "
        "    WHEN t.year >= 2020 THEN '2020-е' "
        "    WHEN t.year >= 2010 THEN '2010-е' "
        "    WHEN t.year >= 2000 THEN '2000-е' "
        "    WHEN t.year >= 1990 THEN '90-е' "
        "    WHEN t.year >= 1980 THEN '80-е' "
        "    WHEN t.year > 0 THEN 'Ретро (до 80-х)' "
        "    ELSE 'Не указан' "
        "  END AS era, "
        "  COUNT(p.id) AS cnt, "
        "  MIN(CASE WHEN t.year > 0 THEN t.year END) AS min_y, "
        "  MAX(t.year) AS max_y "
        "FROM plays p "
        "JOIN tracks t ON p.track_id = t.id "
        "WHERE (:cutoff = 0 OR p.started_at >= :cutoff) "
        "GROUP BY era "
        "ORDER BY cnt DESC;"
    ));
    q.bindValue(QStringLiteral(":cutoff"), cutoffSec);

    int totalPlays = 0;
    QString topEra = QStringLiteral("2020-е");
    int topEraCount = 0;
    int oldestYear = 0;
    int newestYear = 0;
    QVariantList eras;

    if (q.exec()) {
        while (q.next()) {
            const QString era = q.value(0).toString();
            const int cnt = q.value(1).toInt();
            const int minY = q.value(2).toInt();
            const int maxY = q.value(3).toInt();

            totalPlays += cnt;
            if (cnt > topEraCount && era != QStringLiteral("Не указан")) {
                topEra = era;
                topEraCount = cnt;
            }
            if (minY > 0 && (oldestYear == 0 || minY < oldestYear)) {
                oldestYear = minY;
            }
            if (maxY > newestYear) {
                newestYear = maxY;
            }

            QVariantMap item;
            item[QStringLiteral("era")] = era;
            item[QStringLiteral("count")] = cnt;
            eras.append(item);
        }
    }

    for (int i = 0; i < eras.size(); ++i) {
        QVariantMap item = eras.at(i).toMap();
        const int cnt = item.value(QStringLiteral("count")).toInt();
        item[QStringLiteral("percentage")] = totalPlays > 0 ? std::round(cnt * 100.0 / totalPlays) : 0;
        eras[i] = item;
    }

    map[QStringLiteral("topEra")] = topEra;
    map[QStringLiteral("topEraPercentage")] = totalPlays > 0 ? std::round(topEraCount * 100.0 / totalPlays) : 0;
    map[QStringLiteral("oldestYear")] = oldestYear;
    map[QStringLiteral("newestYear")] = newestYear;
    map[QStringLiteral("eras")] = eras;

    return map;
}

QVariantMap DatabaseManager::getObsessionTrack(int periodDays) const
{
    QVariantMap map;
    QSqlDatabase db = getDatabase();
    const qint64 cutoffSec = periodDays > 0 
        ? (QDateTime::currentSecsSinceEpoch() - static_cast<qint64>(periodDays) * 86400)
        : 0;

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT t.id, t.title, COALESCE(ar.name, '') AS artist, COALESCE(al.title, '') AS album, "
        "       strftime('%Y-%m-%d', datetime(p.started_at, 'unixepoch', 'localtime')) AS play_day, "
        "       COUNT(p.id) AS repeats, "
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path "
        "FROM plays p "
        "JOIN tracks t ON p.track_id = t.id "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "WHERE (:cutoff = 0 OR p.started_at >= :cutoff) "
        "GROUP BY t.id, play_day "
        "ORDER BY repeats DESC "
        "LIMIT 1;"
    ));
    q.bindValue(QStringLiteral(":cutoff"), cutoffSec);

    if (q.exec() && q.next()) {
        map[QStringLiteral("id")] = q.value(0).toInt();
        map[QStringLiteral("title")] = q.value(1).toString();
        map[QStringLiteral("artist")] = q.value(2).toString();
        map[QStringLiteral("album")] = q.value(3).toString();

        const QString rawDay = q.value(4).toString();
        const QDate dayDate = QDate::fromString(rawDay, Qt::ISODate);
        static const QStringList months = {
            QStringLiteral("января"), QStringLiteral("февраля"), QStringLiteral("марта"),
            QStringLiteral("апреля"), QStringLiteral("мая"), QStringLiteral("июня"),
            QStringLiteral("июля"), QStringLiteral("августа"), QStringLiteral("сентября"),
            QStringLiteral("октября"), QStringLiteral("ноября"), QStringLiteral("декабря")
        };
        QString formattedDay;
        if (dayDate.isValid() && dayDate.month() >= 1 && dayDate.month() <= 12) {
            formattedDay = QStringLiteral("%1 %2").arg(dayDate.day()).arg(months.at(dayDate.month() - 1));
        } else {
            formattedDay = rawDay;
        }

        map[QStringLiteral("dayStr")] = formattedDay;
        map[QStringLiteral("repeats")] = q.value(5).toInt();
        const QString coverPath = q.value(6).toString();
        map[QStringLiteral("coverUri")] = toCoverUri(coverPath);
    } else {
        map[QStringLiteral("title")] = QStringLiteral("—");
        map[QStringLiteral("artist")] = QStringLiteral("—");
        map[QStringLiteral("album")] = QStringLiteral("—");
        map[QStringLiteral("repeats")] = 0;
        map[QStringLiteral("dayStr")] = QString();
        map[QStringLiteral("coverUri")] = QString();
    }
    return map;
}

QString DatabaseManager::getPeakHourFormatted(int periodDays) const
{
    QSqlDatabase db = getDatabase();
    const qint64 cutoffSec = periodDays > 0 
        ? (QDateTime::currentSecsSinceEpoch() - static_cast<qint64>(periodDays) * 86400)
        : 0;

    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT "
        "  CAST(strftime('%H', datetime(started_at, 'unixepoch', 'localtime')) AS INTEGER) as hr, "
        "  SUM(listened_ms) as ms "
        "FROM plays "
        "WHERE (:cutoff = 0 OR started_at >= :cutoff) "
        "GROUP BY hr "
        "ORDER BY ms DESC "
        "LIMIT 1;"
    ));
    q.bindValue(QStringLiteral(":cutoff"), cutoffSec);

    if (q.exec() && q.next()) {
        const int hr = q.value(0).toInt();
        return QStringLiteral("%1:00").arg(hr, 2, 10, QChar('0'));
    }
    return QStringLiteral("22:00");
}

int DatabaseManager::createPlaylist(const QString &name, bool isSystem)
{
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "INSERT INTO playlists (name, created_at, is_system) "
        "VALUES (:name, :created_at, :is_system);"
    ));
    q.bindValue(QStringLiteral(":name"), name.trimmed());
    q.bindValue(QStringLiteral(":created_at"), QDateTime::currentDateTime().toString(Qt::ISODate));
    q.bindValue(QStringLiteral(":is_system"), isSystem ? 1 : 0);
    if (q.exec()) {
        const int id = q.lastInsertId().toInt();
        emit databaseUpdated();
        return id;
    }
    return 0;
}

bool DatabaseManager::renamePlaylist(int playlistId, const QString &newName)
{
    if (playlistId <= 0 || newName.trimmed().isEmpty()) return false;
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral("UPDATE playlists SET name = :name WHERE id = :id;"));
    q.bindValue(QStringLiteral(":name"), newName.trimmed());
    q.bindValue(QStringLiteral(":id"), playlistId);
    if (q.exec()) {
        emit databaseUpdated();
        return true;
    }
    return false;
}

PlaylistRecord DatabaseManager::getPlaylist(int playlistId) const
{
    PlaylistRecord rec;
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT p.id, p.name, p.created_at, p.is_system, COUNT(pt.id) AS track_count, "
        "       COALESCE(SUM(t.duration_ms), 0) AS total_duration "
        "FROM playlists p "
        "LEFT JOIN playlist_tracks pt ON p.id = pt.playlist_id "
        "LEFT JOIN tracks t ON pt.track_id = t.id "
        "WHERE p.id = :id "
        "GROUP BY p.id;"
    ));
    q.bindValue(QStringLiteral(":id"), playlistId);
    if (q.exec() && q.next()) {
        rec.id = q.value(0).toInt();
        rec.name = q.value(1).toString();
        rec.createdAt = q.value(2).toString();
        rec.isSystem = q.value(3).toInt() == 1;
        rec.trackCount = q.value(4).toInt();
        rec.totalDurationMs = q.value(5).toLongLong();
    }
    return rec;
}

PlaylistRecord DatabaseManager::getPlaylistByName(const QString &name) const
{
    PlaylistRecord rec;
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT p.id, p.name, p.created_at, p.is_system, COUNT(pt.id) AS track_count, "
        "       COALESCE(SUM(t.duration_ms), 0) AS total_duration "
        "FROM playlists p "
        "LEFT JOIN playlist_tracks pt ON p.id = pt.playlist_id "
        "LEFT JOIN tracks t ON pt.track_id = t.id "
        "WHERE p.name = :name "
        "GROUP BY p.id "
        "ORDER BY p.is_system DESC, p.id DESC LIMIT 1;"
    ));
    q.bindValue(QStringLiteral(":name"), name.trimmed());
    if (q.exec() && q.next()) {
        rec.id = q.value(0).toInt();
        rec.name = q.value(1).toString();
        rec.createdAt = q.value(2).toString();
        rec.isSystem = q.value(3).toInt() == 1;
        rec.trackCount = q.value(4).toInt();
        rec.totalDurationMs = q.value(5).toLongLong();
    }
    return rec;
}

QList<PlaylistRecord> DatabaseManager::getAllPlaylists(bool includeSystem) const
{
    QList<PlaylistRecord> result;
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT p.id, p.name, p.created_at, p.is_system, COUNT(pt.id) AS track_count, "
        "       COALESCE(SUM(t.duration_ms), 0) AS total_duration "
        "FROM playlists p "
        "LEFT JOIN playlist_tracks pt ON p.id = pt.playlist_id "
        "LEFT JOIN tracks t ON pt.track_id = t.id "
        "WHERE (:inc_sys = 1 OR p.is_system = 0) "
        "GROUP BY p.id "
        "ORDER BY p.is_system DESC, p.name COLLATE NOCASE ASC;"
    ));
    q.bindValue(QStringLiteral(":inc_sys"), includeSystem ? 1 : 0);
    if (q.exec()) {
        while (q.next()) {
            PlaylistRecord r;
            r.id = q.value(0).toInt();
            r.name = q.value(1).toString();
            r.createdAt = q.value(2).toString();
            r.isSystem = q.value(3).toInt() == 1;
            r.trackCount = q.value(4).toInt();
            r.totalDurationMs = q.value(5).toLongLong();
            result.append(r);
        }
    }
    return result;
}

bool DatabaseManager::deletePlaylist(int playlistId)
{
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral("DELETE FROM playlists WHERE id = :id;"));
    q.bindValue(QStringLiteral(":id"), playlistId);
    if (q.exec()) {
        emit databaseUpdated();
        return true;
    }
    return false;
}

bool DatabaseManager::setPlaylistTracks(int playlistId, const QList<QPair<int, QString>> &trackReasons)
{
    QSqlDatabase db = getDatabase();
    db.transaction();

    QSqlQuery del(db);
    del.prepare(QStringLiteral("DELETE FROM playlist_tracks WHERE playlist_id = :pid;"));
    del.bindValue(QStringLiteral(":pid"), playlistId);
    if (!del.exec()) {
        db.rollback();
        return false;
    }

    QSqlQuery ins(db);
    ins.prepare(QStringLiteral(
        "INSERT INTO playlist_tracks (playlist_id, track_id, position, reason) "
        "VALUES (:pid, :tid, :pos, :reason);"
    ));

    for (int i = 0; i < trackReasons.size(); ++i) {
        ins.bindValue(QStringLiteral(":pid"), playlistId);
        ins.bindValue(QStringLiteral(":tid"), trackReasons.at(i).first);
        ins.bindValue(QStringLiteral(":pos"), i);
        ins.bindValue(QStringLiteral(":reason"), trackReasons.at(i).second);
        if (!ins.exec()) {
            db.rollback();
            return false;
        }
    }

    db.commit();
    emit databaseUpdated();
    return true;
}

bool DatabaseManager::addTrackToPlaylist(int playlistId, int trackId)
{
    return addTracksToPlaylist(playlistId, {trackId});
}

bool DatabaseManager::addTracksToPlaylist(int playlistId, const QList<int> &trackIds)
{
    if (playlistId <= 0 || trackIds.isEmpty()) return false;
    QSqlDatabase db = getDatabase();

    // Получаем текущие ID треков в плейлисте, чтобы исключить дублирование
    QSet<int> existingTrackIds;
    QSqlQuery checkQuery(db);
    checkQuery.prepare(QStringLiteral("SELECT track_id FROM playlist_tracks WHERE playlist_id = :pid;"));
    checkQuery.bindValue(QStringLiteral(":pid"), playlistId);
    if (checkQuery.exec()) {
        while (checkQuery.next()) {
            existingTrackIds.insert(checkQuery.value(0).toInt());
        }
    }

    // Определяем максимальную текущую позицию
    QSqlQuery countQuery(db);
    countQuery.prepare(QStringLiteral("SELECT COALESCE(MAX(position), -1) + 1 FROM playlist_tracks WHERE playlist_id = :pid;"));
    countQuery.bindValue(QStringLiteral(":pid"), playlistId);
    int nextPos = 0;
    if (countQuery.exec() && countQuery.next()) {
        nextPos = countQuery.value(0).toInt();
    }

    // Добавляем пачку треков в рамках единой транзакции (без 50-кратного reset моделей UI)
    db.transaction();
    QSqlQuery ins(db);
    ins.prepare(QStringLiteral("INSERT INTO playlist_tracks (playlist_id, track_id, position) VALUES (:pid, :tid, :pos);"));

    int insertedCount = 0;
    for (int tid : trackIds) {
        if (tid <= 0 || existingTrackIds.contains(tid)) continue;
        ins.bindValue(QStringLiteral(":pid"), playlistId);
        ins.bindValue(QStringLiteral(":tid"), tid);
        ins.bindValue(QStringLiteral(":pos"), nextPos++);
        if (ins.exec()) {
            existingTrackIds.insert(tid);
            insertedCount++;
        }
    }

    db.commit();

    if (insertedCount > 0) {
        // Оповещаем UI один раз для всей пачки
        emit databaseUpdated();
        return true;
    }
    return false;
}

QList<PlaylistTrackRecord> DatabaseManager::getPlaylistTracks(int playlistId) const
{
    QList<PlaylistTrackRecord> result;
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT pt.id, pt.playlist_id, pt.track_id, pt.position, COALESCE(pt.reason, ''), "
        "       t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
        "       t.album_artist, "
        "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path, "
        "       COALESCE(t.rating, 0) AS rating "
        "FROM playlist_tracks pt "
        "JOIN tracks t ON pt.track_id = t.id "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "LEFT JOIN genres g ON t.genre_id = g.id "
        "WHERE pt.playlist_id = :pid "
        "ORDER BY pt.position ASC;"
    ));
    q.bindValue(QStringLiteral(":pid"), playlistId);
    if (q.exec()) {
        while (q.next()) {
            PlaylistTrackRecord ptr;
            ptr.id = q.value(0).toInt();
            ptr.playlistId = q.value(1).toInt();
            ptr.trackId = q.value(2).toInt();
            ptr.position = q.value(3).toInt();
            ptr.reason = q.value(4).toString();

            TrackRecord &r = ptr.track;
            r.id = q.value(5).toInt();
            r.filePath = q.value(6).toString();
            r.title = q.value(7).toString();
            r.artist = q.value(8).toString();
            r.album = q.value(9).toString();
            r.genre = q.value(10).toString();
            r.albumArtist = q.value(11).toString();
            r.durationMs = q.value(12).toLongLong();
            r.trackNumber = q.value(13).toInt();
            r.year = q.value(14).toInt();
            r.fileSize = q.value(15).toLongLong();
            r.mtime = q.value(16).toLongLong();
            r.coverCachePath = q.value(17).toString();
            r.rating = q.value(18).toInt();

            result.append(ptr);
        }
    }
    return result;
}

bool DatabaseManager::removeTrackFromPlaylist(int playlistId, int trackId, int position)
{
    if (playlistId <= 0) return false;
    QSqlDatabase db = getDatabase();
    db.transaction();

    QSqlQuery q(db);
    if (position >= 0) {
        q.prepare(QStringLiteral("DELETE FROM playlist_tracks WHERE playlist_id = :pid AND position = :pos;"));
        q.bindValue(QStringLiteral(":pid"), playlistId);
        q.bindValue(QStringLiteral(":pos"), position);
    } else {
        q.prepare(QStringLiteral("DELETE FROM playlist_tracks WHERE playlist_id = :pid AND track_id = :tid;"));
        q.bindValue(QStringLiteral(":pid"), playlistId);
        q.bindValue(QStringLiteral(":tid"), trackId);
    }

    if (!q.exec()) {
        db.rollback();
        return false;
    }

    // Перенумеровываем позиции оставшихся треков подряд от 0
    QSqlQuery listQ(db);
    listQ.prepare(QStringLiteral("SELECT id FROM playlist_tracks WHERE playlist_id = :pid ORDER BY position ASC;"));
    listQ.bindValue(QStringLiteral(":pid"), playlistId);
    if (listQ.exec()) {
        QSqlQuery updateQ(db);
        updateQ.prepare(QStringLiteral("UPDATE playlist_tracks SET position = :pos WHERE id = :id;"));
        int newPos = 0;
        while (listQ.next()) {
            updateQ.bindValue(QStringLiteral(":pos"), newPos++);
            updateQ.bindValue(QStringLiteral(":id"), listQ.value(0).toInt());
            updateQ.exec();
        }
    }

    db.commit();
    emit databaseUpdated();
    return true;
}

bool DatabaseManager::reorderPlaylistTracks(int playlistId, int fromIndex, int toIndex)
{
    if (playlistId <= 0 || fromIndex == toIndex || fromIndex < 0 || toIndex < 0) return false;
    QSqlDatabase db = getDatabase();

    QSqlQuery q(db);
    q.prepare(QStringLiteral("SELECT id FROM playlist_tracks WHERE playlist_id = :pid ORDER BY position ASC;"));
    q.bindValue(QStringLiteral(":pid"), playlistId);
    if (!q.exec()) return false;

    QList<int> ids;
    while (q.next()) {
        ids.append(q.value(0).toInt());
    }

    if (fromIndex >= ids.size() || toIndex >= ids.size()) return false;

    int movingId = ids.takeAt(fromIndex);
    ids.insert(toIndex, movingId);

    db.transaction();
    QSqlQuery updateQ(db);
    updateQ.prepare(QStringLiteral("UPDATE playlist_tracks SET position = :pos WHERE id = :id;"));
    for (int i = 0; i < ids.size(); ++i) {
        updateQ.bindValue(QStringLiteral(":pos"), i);
        updateQ.bindValue(QStringLiteral(":id"), ids.at(i));
        if (!updateQ.exec()) {
            db.rollback();
            return false;
        }
    }
    db.commit();
    emit databaseUpdated();
    return true;
}

bool DatabaseManager::shufflePlaylistTracks(int playlistId)
{
    if (playlistId <= 0) return false;
    QSqlDatabase db = getDatabase();

    QSqlQuery q(db);
    q.prepare(QStringLiteral("SELECT id FROM playlist_tracks WHERE playlist_id = :pid ORDER BY position ASC;"));
    q.bindValue(QStringLiteral(":pid"), playlistId);
    if (!q.exec()) return false;

    QList<int> ids;
    while (q.next()) {
        ids.append(q.value(0).toInt());
    }

    if (ids.size() <= 1) return true;

    // Перемешивание алгоритмом Фишера — Йетса
    for (int i = ids.size() - 1; i > 0; --i) {
        int j = QRandomGenerator::global()->bounded(i + 1);
        ids.swapItemsAt(i, j);
    }

    db.transaction();
    QSqlQuery updateQ(db);
    updateQ.prepare(QStringLiteral("UPDATE playlist_tracks SET position = :pos WHERE id = :id;"));
    for (int i = 0; i < ids.size(); ++i) {
        updateQ.bindValue(QStringLiteral(":pos"), i);
        updateQ.bindValue(QStringLiteral(":id"), ids.at(i));
        if (!updateQ.exec()) {
            db.rollback();
            return false;
        }
    }
    db.commit();
    emit databaseUpdated();
    return true;
}

QList<QString> DatabaseManager::getPlaylistCovers(int playlistId, int limit) const
{
    QList<QString> covers;
    if (playlistId <= 0) return covers;

    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT DISTINCT COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cpath "
        "FROM playlist_tracks pt "
        "JOIN tracks t ON pt.track_id = t.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "WHERE pt.playlist_id = :pid AND ( "
        "   (t.cover_cache_path IS NOT NULL AND t.cover_cache_path != '') OR "
        "   (al.cover_cache_path IS NOT NULL AND al.cover_cache_path != '') "
        ") "
        "ORDER BY pt.position ASC LIMIT :limit;"
    ));
    q.bindValue(QStringLiteral(":pid"), playlistId);
    q.bindValue(QStringLiteral(":limit"), limit);
    if (q.exec()) {
        while (q.next()) {
            const QString path = q.value(0).toString().trimmed();
            if (!path.isEmpty()) {
                covers.append(toCoverUri(path));
            }
        }
    }
    return covers;
}

int DatabaseManager::duplicatePlaylist(int sourcePlaylistId, const QString &newName)
{
    const PlaylistRecord src = getPlaylist(sourcePlaylistId);
    if (src.id == 0) return 0;

    const QString finalName = newName.isEmpty() ? (src.name + QStringLiteral(" (Копия)")) : newName;
    const int newId = createPlaylist(finalName, false);
    if (newId <= 0) return 0;

    const auto tracks = getPlaylistTracks(sourcePlaylistId);
    QList<QPair<int, QString>> trackReasons;
    trackReasons.reserve(tracks.size());
    for (const auto &item : tracks) {
        trackReasons.append(qMakePair(item.trackId, item.reason));
    }
    setPlaylistTracks(newId, trackReasons);
    return newId;
}

bool DatabaseManager::recordDailyPlaylistHistory(const QList<int> &trackIds, const QString &dateStr)
{
    if (trackIds.isEmpty()) return true;

    QSqlDatabase db = getDatabase();
    db.transaction();
    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "INSERT INTO daily_playlist_history (track_id, generated_date) "
        "VALUES (:tid, :dt);"
    ));
    for (int tid : trackIds) {
        q.bindValue(QStringLiteral(":tid"), tid);
        q.bindValue(QStringLiteral(":dt"), dateStr);
        q.exec();
    }
    db.commit();
    return true;
}

QSet<int> DatabaseManager::getRecentDailyPlaylistTrackIds(int daysLimit, const QDate &referenceDate) const
{
    QSet<int> result;
    const QDate effectiveDate = referenceDate.isValid() ? referenceDate : QDate::currentDate();
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral(
        "SELECT DISTINCT track_id FROM daily_playlist_history "
        "WHERE generated_date >= date(:refDate, :mod) AND generated_date <= :refDate;"
    ));
    q.bindValue(QStringLiteral(":refDate"), effectiveDate.toString(QStringLiteral("yyyy-MM-dd")));
    q.bindValue(QStringLiteral(":mod"), QStringLiteral("-%1 days").arg(daysLimit));
    if (q.exec()) {
        while (q.next()) {
            result.insert(q.value(0).toInt());
        }
    }
    return result;
}

bool DatabaseManager::renameTrackFilePath(int trackId, const QString &oldPath, const QString &newPath)
{
    if (newPath.trimmed().isEmpty()) {
        return false;
    }
    QMutexLocker lock(&m_mutex);
    QSqlDatabase db = getDatabase();
    QSqlQuery q(db);
    if (trackId > 0) {
        q.prepare(QStringLiteral("UPDATE tracks SET file_path = :newPath WHERE id = :id;"));
        q.bindValue(QStringLiteral(":newPath"), QDir::fromNativeSeparators(newPath));
        q.bindValue(QStringLiteral(":id"), trackId);
    } else {
        q.prepare(QStringLiteral("UPDATE tracks SET file_path = :newPath WHERE file_path = :oldPath COLLATE NOCASE;"));
        q.bindValue(QStringLiteral(":newPath"), QDir::fromNativeSeparators(newPath));
        q.bindValue(QStringLiteral(":oldPath"), QDir::fromNativeSeparators(oldPath));
    }
    return q.exec();
}

