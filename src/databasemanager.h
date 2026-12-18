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
    int rating{0}; // 0 = нет оценки, 1 = нравится, -1 = не нравится
};

struct PlayRecord {
    int id{0};
    int trackId{0};
    qint64 startedAt{0}; // Unix timestamp в секундах
    qint64 listenedMs{0};
    bool completed{false};
    bool skipped{false};
    QString source{QStringLiteral("library")};
};

struct StatsSummary {
    qint64 totalListenedMs{0};
    int completedPlays{0};
    int skippedPlays{0};
    int streakDays{0};
    int unplayedTracksCount{0};
    QString favoriteTimeOfDay; // "Утро", "День", "Вечер", "Ночь"
};

struct PlaylistRecord {
    int id{0};
    QString name;
    QString createdAt;
    bool isSystem{false};
    int trackCount{0};
    qint64 totalDurationMs{0};
};

struct PlaylistTrackRecord {
    int id{0};
    int playlistId{0};
    int trackId{0};
    int position{0};
    QString reason; // "Любимое", "Давно не слушали", "Новое по вкусам", "Из библиотеки"
    TrackRecord track;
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
    QString coverCachePath; // Обложка: фото артиста, либо обложка альбома при отсутствии фото
    QString photoCachePath; // Локальный путь к настоящей фотографии артиста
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

    // Преобразует путь к кэшу или внешнему файлу обложки в URI image://covers/...
    static QString toCoverUri(const QString &coverPath);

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

    // Удаление отдельного трека из базы и опционально файла с диска
    bool deleteTrack(int trackId, bool deleteFileFromDisk = false);

    // Получение всех сохраненных путей треков с их mtime, file_size и наличием обложки для инкрементальной сверки
    QMap<QString, TrackFingerprint> getExistingTrackFingerprints(const QString &folderPrefix) const;

    // Получение всех треков библиотеки
    QList<TrackRecord> getAllTracks() const;

    // Получение избранных треков (с оценкой "нравится")
    QList<TrackRecord> getFavoriteTracks() const;

    // Получение умных выборок (Smart Filters)
    QList<TrackRecord> getForgottenFavoriteTracks(int daysLimit = 14, int limit = 100) const;
    QList<TrackRecord> getRecentlyAddedTracks(int limit = 100) const;
    QList<TrackRecord> getUnplayedTracks(int limit = 200) const;
    QList<TrackRecord> getLosslessTracks() const;
    QList<TrackRecord> getTracksWithoutCover() const;

    // Получение треков конкретного альбома
    QList<TrackRecord> getTracksByAlbum(int albumId) const;

    // Удаление альбома из медиатеки (и опционально файлов с диска в Корзину)
    bool deleteAlbum(int albumId, bool deleteFilesFromDisk = false);

    // Получение треков конкретного исполнителя
    QList<TrackRecord> getTracksByArtist(int artistId) const;

    // Получение всех альбомов конкретного исполнителя
    QList<AlbumRecord> getAlbumsByArtist(int artistId) const;

    // Получение всех альбомов со статистикой
    QList<AlbumRecord> getAllAlbums() const;

    // Получение всех исполнителей со статистикой
    QList<ArtistRecord> getAllArtists() const;

    // Обновление пути к фотографии исполнителя
    bool updateArtistPhoto(int artistId, const QString &photoCachePath);

    // Список артистов, для которых ещё не загружена фотография
    QList<ArtistRecord> getArtistsWithoutPhotos() const;

    // Обновление обложки альбома и треков альбома без обложки
    bool updateAlbumCover(int albumId, const QString &coverCachePath);

    // Список альбомов без обложки
    QList<AlbumRecord> getAlbumsWithoutCovers() const;

    // Получение путей файлов треков исполнителя (для поиска локальных обложек/фото)
    QStringList getArtistTrackPaths(int artistId, int limit = 3) const;

    // Получение трека по пути
    TrackRecord getTrackByPath(const QString &filePath) const;

    // Запись события воспроизведения в историю
    bool recordPlay(const PlayRecord &play);

    // Управление оценками (1 = like, -1 = dislike, 0 = neutral)
    bool setTrackRating(int trackId, int rating);
    int getTrackRating(int trackId) const;

    // Очистка истории прослушиваний
    bool clearPlaybackHistory();

    // Агрегированная статистика для экрана "Статистика" (periodDays: 0 = всё время, 7, 30)
    StatsSummary getStatsSummary(int periodDays) const;
    QVariantList getDailyListening(int periodDays) const;
    QVariantList getHeatmapData(int periodDays) const;
    QVariantList getTopTracks(int periodDays, int limit = 10) const;
    QVariantList getTopArtists(int periodDays, int limit = 10) const;
    QVariantList getTopAlbums(int periodDays, int limit = 10) const;
    QVariantList getGenreShares(int periodDays, int limit = 8) const;
    QVariantMap getAudiophileStats(int periodDays) const;
    QVariantMap getPeakListeningDay(int periodDays) const;
    QVariantMap getMusicEraStats(int periodDays) const;
    QVariantMap getObsessionTrack(int periodDays) const;
    QString getPeakHourFormatted(int periodDays) const;

    // Управление плейлистами
    int createPlaylist(const QString &name, bool isSystem = false);
    bool renamePlaylist(int playlistId, const QString &newName);
    PlaylistRecord getPlaylist(int playlistId) const;
    PlaylistRecord getPlaylistByName(const QString &name) const;
    QList<PlaylistRecord> getAllPlaylists(bool includeSystem = true) const;
    bool deletePlaylist(int playlistId);
    bool setPlaylistTracks(int playlistId, const QList<QPair<int, QString>> &trackReasons);
    bool addTrackToPlaylist(int playlistId, int trackId);
    bool addTracksToPlaylist(int playlistId, const QList<int> &trackIds);
    bool removeTrackFromPlaylist(int playlistId, int trackId, int position = -1);
    bool reorderPlaylistTracks(int playlistId, int fromIndex, int toIndex);
    bool shufflePlaylistTracks(int playlistId);
    QList<PlaylistTrackRecord> getPlaylistTracks(int playlistId) const;
    QList<QString> getPlaylistCovers(int playlistId, int limit = 4) const;
    int duplicatePlaylist(int sourcePlaylistId, const QString &newName);

    // История треков «Плейлиста дня» (для предотвращения повторов за последние N дней)
    bool recordDailyPlaylistHistory(const QList<int> &trackIds, const QString &dateStr);
    QSet<int> getRecentDailyPlaylistTrackIds(int daysLimit, const QDate &referenceDate = QDate::currentDate()) const;

    // Обновление пути файла трека в базе данных с сохранением id, оценок, истории и плейлистов
    bool renameTrackFilePath(int trackId, const QString &oldPath, const QString &newPath);

    // Принудительное оповещение об изменении данных
    void notifyDatabaseUpdated();

signals:
    void databaseUpdated();
    void foldersUpdated();
    void trackRatingChanged(int trackId, int rating);
    void artistPhotoChanged(int artistId, const QString &photoCachePath);
    void playRecorded();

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
