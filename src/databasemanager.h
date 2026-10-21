#pragma once

#include <QObject>
#include <QString>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QDateTime>

struct TrackRecord {
    int id{0};
    QString filePath;
    QString title;
    QString artist;
    QString album;
    QString genre;
    qint64 durationMs{0};
    int trackNumber{0};
    int year{0};
    qint64 fileSize{0};
    qint64 mtime{0};
    QString coverCachePath;
};

/**
 * @brief Менеджер базы данных SQLite для музыкальной библиотеки.
 */
class DatabaseManager : public QObject
{
    Q_OBJECT

public:
    static DatabaseManager& instance();

    bool init();
    void close();

    // Получение директории кэша миниатюр обложек
    QString coverCacheDirectory() const;

    // Сохранение уменьшенной обложки в файл кэша по хэшу и возврат пути
    QString saveCoverThumbnail(const QString &albumKey, const QByteArray &coverData);

    // Добавление или обновление трека
    int insertOrUpdateTrack(const TrackRecord &track);

    // Получение всех треков библиотеки
    QList<TrackRecord> getAllTracks() const;

    // Получение трека по id или пути
    TrackRecord getTrackByPath(const QString &filePath) const;

signals:
    void databaseUpdated();

private:
    explicit DatabaseManager(QObject *parent = nullptr);
    ~DatabaseManager() override;

    bool createTables();
    int getOrCreateArtist(const QString &name);
    int getOrCreateAlbum(const QString &title, int artistId, const QString &coverCachePath);
    int getOrCreateGenre(const QString &name);

    QSqlDatabase m_db;
    QString m_dbPath;
    QString m_coverCacheDir;
};
