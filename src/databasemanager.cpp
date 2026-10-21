#include "databasemanager.h"

#include <QStandardPaths>
#include <QDir>
#include <QFileInfo>
#include <QSqlError>
#include <QCryptographicHash>
#include <QImage>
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

    m_db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"));
    m_db.setDatabaseName(m_dbPath);

    if (!m_db.open()) {
        qWarning() << "Failed to open SQLite database:" << m_db.lastError().text();
        return false;
    }

    // Включаем поддержку внешних ключей и режим WAL для высокой производительности
    QSqlQuery pragma(m_db);
    pragma.exec(QStringLiteral("PRAGMA foreign_keys = ON;"));
    pragma.exec(QStringLiteral("PRAGMA journal_mode = WAL;"));

    return createTables();
}

void DatabaseManager::close()
{
    if (m_db.isOpen()) {
        m_db.close();
    }
}

QString DatabaseManager::coverCacheDirectory() const
{
    return m_coverCacheDir;
}

bool DatabaseManager::createTables()
{
    QSqlQuery query(m_db);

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

    // Хэш от ключа альбома или байтов для уникальности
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

    // Масштабируем до удобного размера миниатюры (например, 256x256)
    QImage image;
    if (image.loadFromData(coverData)) {
        QImage thumb = image.scaled(256, 256, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
        if (thumb.save(destPath, "JPG", 85)) {
            return destPath;
        }
    }

    return QString();
}

int DatabaseManager::getOrCreateArtist(const QString &name)
{
    const QString trimmed = name.trimmed();
    if (trimmed.isEmpty()) {
        return 0;
    }

    QSqlQuery check(m_db);
    check.prepare(QStringLiteral("SELECT id FROM artists WHERE name = :name;"));
    check.bindValue(QStringLiteral(":name"), trimmed);
    if (check.exec() && check.next()) {
        return check.value(0).toInt();
    }

    QSqlQuery insert(m_db);
    insert.prepare(QStringLiteral("INSERT INTO artists (name) VALUES (:name);"));
    insert.bindValue(QStringLiteral(":name"), trimmed);
    if (insert.exec()) {
        return insert.lastInsertId().toInt();
    }
    return 0;
}

int DatabaseManager::getOrCreateAlbum(const QString &title, int artistId, const QString &coverCachePath)
{
    const QString trimmed = title.trimmed();
    if (trimmed.isEmpty()) {
        return 0;
    }

    QSqlQuery check(m_db);
    check.prepare(QStringLiteral("SELECT id, cover_cache_path FROM albums WHERE title = :title AND (artist_id = :aid OR (artist_id IS NULL AND :aid = 0));"));
    check.bindValue(QStringLiteral(":title"), trimmed);
    check.bindValue(QStringLiteral(":aid"), artistId);

    if (check.exec() && check.next()) {
        const int albumId = check.value(0).toInt();
        const QString existingCover = check.value(1).toString();
        // Обновляем обложку, если её ранее не было
        if (existingCover.isEmpty() && !coverCachePath.isEmpty()) {
            QSqlQuery updateCover(m_db);
            updateCover.prepare(QStringLiteral("UPDATE albums SET cover_cache_path = :cover WHERE id = :id;"));
            updateCover.bindValue(QStringLiteral(":cover"), coverCachePath);
            updateCover.bindValue(QStringLiteral(":id"), albumId);
            updateCover.exec();
        }
        return albumId;
    }

    QSqlQuery insert(m_db);
    insert.prepare(QStringLiteral("INSERT INTO albums (title, artist_id, cover_cache_path) VALUES (:title, :aid, :cover);"));
    insert.bindValue(QStringLiteral(":title"), trimmed);
    insert.bindValue(QStringLiteral(":aid"), artistId > 0 ? QVariant(artistId) : QVariant());
    insert.bindValue(QStringLiteral(":cover"), coverCachePath);

    if (insert.exec()) {
        return insert.lastInsertId().toInt();
    }
    return 0;
}

int DatabaseManager::getOrCreateGenre(const QString &name)
{
    const QString trimmed = name.trimmed();
    if (trimmed.isEmpty()) {
        return 0;
    }

    QSqlQuery check(m_db);
    check.prepare(QStringLiteral("SELECT id FROM genres WHERE name = :name;"));
    check.bindValue(QStringLiteral(":name"), trimmed);
    if (check.exec() && check.next()) {
        return check.value(0).toInt();
    }

    QSqlQuery insert(m_db);
    insert.prepare(QStringLiteral("INSERT INTO genres (name) VALUES (:name);"));
    insert.bindValue(QStringLiteral(":name"), trimmed);
    if (insert.exec()) {
        return insert.lastInsertId().toInt();
    }
    return 0;
}

int DatabaseManager::insertOrUpdateTrack(const TrackRecord &track)
{
    const int artistId = getOrCreateArtist(track.artist);
    const int albumId = getOrCreateAlbum(track.album, artistId, track.coverCachePath);
    const int genreId = getOrCreateGenre(track.genre);

    QSqlQuery query(m_db);
    query.prepare(QStringLiteral(
        "INSERT INTO tracks (file_path, title, artist_id, album_id, genre_id, duration_ms, track_number, year, file_size, mtime, cover_cache_path) "
        "VALUES (:path, :title, :artist_id, :album_id, :genre_id, :duration_ms, :track_num, :year, :size, :mtime, :cover) "
        "ON CONFLICT(file_path) DO UPDATE SET "
        "title = excluded.title, "
        "artist_id = excluded.artist_id, "
        "album_id = excluded.album_id, "
        "genre_id = excluded.genre_id, "
        "duration_ms = excluded.duration_ms, "
        "track_number = excluded.track_number, "
        "year = excluded.year, "
        "file_size = excluded.file_size, "
        "mtime = excluded.mtime, "
        "cover_cache_path = excluded.cover_cache_path;"
    ));

    query.bindValue(QStringLiteral(":path"), track.filePath);
    query.bindValue(QStringLiteral(":title"), track.title);
    query.bindValue(QStringLiteral(":artist_id"), artistId > 0 ? QVariant(artistId) : QVariant());
    query.bindValue(QStringLiteral(":album_id"), albumId > 0 ? QVariant(albumId) : QVariant());
    query.bindValue(QStringLiteral(":genre_id"), genreId > 0 ? QVariant(genreId) : QVariant());
    query.bindValue(QStringLiteral(":duration_ms"), track.durationMs);
    query.bindValue(QStringLiteral(":track_num"), track.trackNumber);
    query.bindValue(QStringLiteral(":year"), track.year);
    query.bindValue(QStringLiteral(":size"), track.fileSize);
    query.bindValue(QStringLiteral(":mtime"), track.mtime);
    query.bindValue(QStringLiteral(":cover"), track.coverCachePath);

    if (!query.exec()) {
        qWarning() << "Failed to insert/update track:" << query.lastError().text();
        return 0;
    }

    emit databaseUpdated();
    return query.lastInsertId().toInt();
}

QList<TrackRecord> DatabaseManager::getAllTracks() const
{
    QList<TrackRecord> result;

    QSqlQuery query(m_db);
    const QString sql = QStringLiteral(
        "SELECT t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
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
            r.durationMs = query.value(6).toLongLong();
            r.trackNumber = query.value(7).toInt();
            r.year = query.value(8).toInt();
            r.fileSize = query.value(9).toLongLong();
            r.mtime = query.value(10).toLongLong();
            r.coverCachePath = query.value(11).toString();
            result.append(r);
        }
    }

    return result;
}

TrackRecord DatabaseManager::getTrackByPath(const QString &filePath) const
{
    TrackRecord r;
    QSqlQuery query(m_db);
    query.prepare(QStringLiteral(
        "SELECT t.id, t.file_path, t.title, "
        "       COALESCE(ar.name, '') AS artist_name, "
        "       COALESCE(al.title, '') AS album_title, "
        "       COALESCE(g.name, '') AS genre_name, "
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
        r.durationMs = query.value(6).toLongLong();
        r.trackNumber = query.value(7).toInt();
        r.year = query.value(8).toInt();
        r.fileSize = query.value(9).toLongLong();
        r.mtime = query.value(10).toLongLong();
        r.coverCachePath = query.value(11).toString();
    }
    return r;
}
