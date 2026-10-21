#include "databasemanager.h"

#include <QStandardPaths>
#include <QDir>
#include <QFileInfo>
#include <QSqlError>
#include <QCryptographicHash>
#include <QImage>
#include <QThread>
#include <QCoreApplication>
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

bool DatabaseManager::init()
{
    const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir dir(appData);
    if (!dir.exists()) {
        dir.mkpath(QStringLiteral("."));
    }

    m_coverCacheDir = dir.filePath(QStringLiteral("covers"));
    QDir().mkpath(m_coverCacheDir);

    m_dbPath = dir.filePath(QStringLiteral("music_player.db"));

    return createTables();
}

void DatabaseManager::close()
{
    QMutexLocker locker(&m_mutex);
    const QStringList connNames = QSqlDatabase::connectionNames();
    for (const QString &name : connNames) {
        if (name.startsWith(QStringLiteral("db_conn_"))) {
            QSqlDatabase::database(name, false).close();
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
    } else {
        qWarning() << "Failed to open SQLite database for thread" << connName << ":" << db.lastError().text();
    }

    return db;
}

QString DatabaseManager::coverCacheDirectory() const
{
    return m_coverCacheDir;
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
            "  cover_cache_path TEXT"
            ");"
        ),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_tracks_file_path ON tracks(file_path);"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_tracks_artist_id ON tracks(artist_id);"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_tracks_album_id ON tracks(album_id);")
    };

    for (const QString &stmt : statements) {
        if (!query.exec(stmt)) {
            qWarning() << "Database setup error:" << query.lastError().text() << "Query:" << stmt;
            return false;
        }
    }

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
    if (QFileInfo::exists(destPath)) {
        return destPath;
    }

    QImage image;
    if (image.loadFromData(coverData)) {
        QImage thumb = image.scaled(300, 300, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
        if (thumb.save(destPath, "JPG", 85)) {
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
    check.prepare(QStringLiteral("SELECT id FROM artists WHERE name = :name;"));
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

int DatabaseManager::getOrCreateAlbum(QSqlDatabase &db, const QString &title, int artistId, const QString &coverCachePath)
{
    const QString trimmed = title.trimmed();
    if (trimmed.isEmpty()) {
        return 0;
    }

    QSqlQuery check(db);
    check.prepare(QStringLiteral("SELECT id, cover_cache_path FROM albums WHERE title = :title AND (artist_id = :aid OR (artist_id IS NULL AND :aid = 0));"));
    check.bindValue(QStringLiteral(":title"), trimmed);
    check.bindValue(QStringLiteral(":aid"), artistId);

    if (check.exec() && check.next()) {
        const int albumId = check.value(0).toInt();
        const QString existingCover = check.value(1).toString();
        if (existingCover.isEmpty() && !coverCachePath.isEmpty()) {
            QSqlQuery updateCover(db);
            updateCover.prepare(QStringLiteral("UPDATE albums SET cover_cache_path = :cover WHERE id = :id;"));
            updateCover.bindValue(QStringLiteral(":cover"), coverCachePath);
            updateCover.bindValue(QStringLiteral(":id"), albumId);
            updateCover.exec();
        }
        return albumId;
    }

    QSqlQuery insert(db);
    insert.prepare(QStringLiteral("INSERT INTO albums (title, artist_id, cover_cache_path) VALUES (:title, :aid, :cover);"));
    insert.bindValue(QStringLiteral(":title"), trimmed);
    insert.bindValue(QStringLiteral(":aid"), artistId > 0 ? QVariant(artistId) : QVariant());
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
    return insertOrUpdateTracksBatch({track}, true);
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
        const int artistId = getOrCreateArtist(db, track.artist);
        const int albumId = getOrCreateAlbum(db, track.album, artistId, track.coverCachePath);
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
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path "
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
    query.prepare(QStringLiteral(
        "SELECT t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
        "       t.album_artist, "
        "       t.duration_ms, t.track_number, t.year, t.file_size, t.mtime, "
        "       COALESCE(t.cover_cache_path, al.cover_cache_path, '') AS cover_path "
        "FROM tracks t "
        "LEFT JOIN artists ar ON t.artist_id = ar.id "
        "LEFT JOIN albums al ON t.album_id = al.id "
        "LEFT JOIN genres g ON t.genre_id = g.id "
        "WHERE t.file_path = :path LIMIT 1;"
    ));
    query.bindValue(QStringLiteral(":path"), filePath);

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
    }
    return r;
}
