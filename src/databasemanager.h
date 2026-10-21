#pragma once

#include <QObject>
#include <QString>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QDateTime>
#include <QSet>
#include <QMutex>

struct TrackRecord {
    int id{0};
    QString filePath;
    QString title;
    QString artist;
    QString album;
    QString albumArtist;
    QString genre;
    qint64 durationMs{0};
    int trackNumber{0};
    int year{0};
    qint64 fileSize{0};
    qint64 mtime{0};
    QString coverCachePath;
};

struct TrackFingerprint {
    qint64 mtime{0};
    qint64 fileSize{0};
    bool hasCover{false};
};

struct AlbumRecord {
    int id{0};
    QString title;
    QString artist;
    int year{0};
    int trackCount{0};
    QString coverCachePath;
};

struct ArtistRecord {
    int id{0};
    QString name;
    int albumCount{0};
    int trackCount{0};
    QString coverCachePath;
};

struct FolderRecord {
    int id{0};
    QString path;
};

/**
 * @brief Потокобезопасный менеджер базы данных SQLite для музыкальной библиотеки.
 * Поддерживает многопоточность: каждый поток получает свое подключение к SQLite.
 */
class DatabaseManager : public QObject
{
    Q_OBJECT

public:
    static DatabaseManager& instance();

    bool init(const QString &customDbPath = QString());
    void close();

    // Получение подключения SQLite, изолированного для текущего потока
    QSqlDatabase getDatabase() const;

    // Нормализация и валидация базы: слияние дубликатов альбомов и очистка артистов
    void consolidateLibrary();

    QString coverCacheDirectory() const;

    // Сохранение уменьшенной обложки в файл кэша по хэшу
    QString saveCoverThumbnail(const QString &albumKey, const QByteArray &coverData);

    // Добавление папки в библиотеку
    int addFolder(const QString &folderPath);

    // Удаление папки и связанных треков
    bool removeFolder(int folderId);

    // Получение списка всех отслеживаемых папок
    QList<FolderRecord> getAllFolders() const;

    // Добавление или обновление одного трека
    int insertOrUpdateTrack(const TrackRecord &track);

    // Пакетная вставка/обновление треков в транзакции
    int insertOrUpdateTracksBatch(const QList<TrackRecord> &tracks, bool emitNotify = true);

    // Удаление отсутствующих на диске треков
    void removeTracksNotInPaths(const QString &folderPrefix, const QSet<QString> &existingPaths);

    // Получение всех сохраненных путей треков с их mtime, file_size и наличием обложки для инкрементальной сверки
    QMap<QString, TrackFingerprint> getExistingTrackFingerprints(const QString &folderPrefix) const;

    // Получение всех треков библиотеки
    QList<TrackRecord> getAllTracks() const;

    // Получение треков конкретного альбома
    QList<TrackRecord> getTracksByAlbum(int albumId) const;

    // Получение треков конкретного исполнителя
    QList<TrackRecord> getTracksByArtist(int artistId) const;

    // Получение всех альбомов со статистикой
    QList<AlbumRecord> getAllAlbums() const;

    // Получение всех исполнителей со статистикой
    QList<ArtistRecord> getAllArtists() const;

    // Получение трека по пути
    TrackRecord getTrackByPath(const QString &filePath) const;

    // Принудительное оповещение об изменении данных
    void notifyDatabaseUpdated();

signals:
    void databaseUpdated();
    void foldersUpdated();

private:
    explicit DatabaseManager(QObject *parent = nullptr);
    ~DatabaseManager() override;

    bool createTables();
    int getOrCreateArtist(QSqlDatabase &db, const QString &name);
    int getOrCreateAlbum(QSqlDatabase &db, const QString &title, int artistId, const QString &albumArtist, const QString &coverCachePath);
    int getOrCreateGenre(QSqlDatabase &db, const QString &name);

    QString m_dbPath;
    QString m_coverCacheDir;
    mutable QMutex m_mutex;
};
