#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>
#include "databasemanager.h"
#include "dailyplaylistgenerator.h"

class AudioPlayer;

/**
 * @brief Контроллер для работы с «Плейлистом дня» и пользовательскими плейлистами в QML.
 */
class PlaylistManager : public QObject {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(int dailyTrackCount READ dailyTrackCount NOTIFY dailyPlaylistChanged)
    Q_PROPERTY(QString dailyDurationFormatted READ dailyDurationFormatted NOTIFY dailyPlaylistChanged)
    Q_PROPERTY(QString dailyDateFormatted READ dailyDateFormatted NOTIFY dailyPlaylistChanged)
    Q_PROPERTY(QVariantList dailyCovers READ dailyCovers NOTIFY dailyPlaylistChanged)
    Q_PROPERTY(QVariantList dailyTracks READ dailyTracks NOTIFY dailyPlaylistChanged)
    Q_PROPERTY(QVariantList allPlaylists READ allPlaylists NOTIFY playlistsChanged)

public:
    explicit PlaylistManager(QObject *parent = nullptr);
    ~PlaylistManager() override = default;

    int dailyTrackCount() const;
    QString dailyDurationFormatted() const;
    QString dailyDateFormatted() const;
    QVariantList dailyCovers() const;
    QVariantList dailyTracks() const;
    QVariantList allPlaylists() const;

    // Загрузка или генерация «Плейлиста дня» (forceNewSeed = true для кнопки «Обновить»)
    Q_INVOKABLE void refreshDailyPlaylist(bool forceNewSeed = false);

    // Воспроизведение «Плейлиста дня»
    Q_INVOKABLE void playDailyPlaylist(AudioPlayer *player);

    // Воспроизведение конкретного трека из «Плейлиста дня»
    Q_INVOKABLE void playTrackAt(int index, AudioPlayer *player);

    // Перемешивание и запуск «Плейлиста дня»
    Q_INVOKABLE void shuffleDailyPlaylist(AudioPlayer *player);

    // Сохранение копии системного «Плейлиста дня» в виде обычного плейлиста
    Q_INVOKABLE bool saveDailyPlaylistCopy(const QString &customName = QString());

    // Получение треков любого плейлиста
    Q_INVOKABLE QVariantList getPlaylistTracks(int playlistId) const;

    // Удаление пользовательского плейлиста
    Q_INVOKABLE bool deleteUserPlaylist(int playlistId);

    // Переименование плейлиста
    Q_INVOKABLE bool renamePlaylist(int playlistId, const QString &newName);

    // Удаление трека из плейлиста
    Q_INVOKABLE bool removeTrackFromPlaylist(int playlistId, int trackId, int position = -1);

    // Перемещение трека внутри плейлиста (вверх/вниз)
    Q_INVOKABLE bool moveTrackInPlaylist(int playlistId, int fromIndex, int toIndex);

    // Перетасовка порядка треков внутри плейлиста
    Q_INVOKABLE bool shufflePlaylistTracks(int playlistId);

    // Воспроизведение пользовательского плейлиста
    Q_INVOKABLE void playPlaylist(int playlistId, AudioPlayer *player, int startIndex = 0);

    // Воспроизведение пользовательского плейлиста в случайном порядке
    Q_INVOKABLE void shufflePlayPlaylist(int playlistId, AudioPlayer *player);

    // Получение информации и метаданных плейлиста
    Q_INVOKABLE QVariantMap getPlaylistDetails(int playlistId) const;

    // Получение обложек треков плейлиста (до 4 шт.)
    Q_INVOKABLE QVariantList getPlaylistCovers(int playlistId) const;

    // Добавление трека в плейлист
    Q_INVOKABLE bool addTrackToPlaylist(int playlistId, int trackId);

    // Создание нового пользовательского плейлиста
    Q_INVOKABLE int createPlaylist(const QString &name);

    // Экспорт плейлиста в стандартный формат .m3u8
    Q_INVOKABLE bool exportPlaylistToM3u(int playlistId, const QUrl &fileUrl);

    // Импорт плейлиста из файла .m3u / .m3u8
    Q_INVOKABLE int importPlaylistFromM3u(const QUrl &fileUrl);

    // Принудительное обновление списка плейлистов для UI
    Q_INVOKABLE void refreshPlaylists() { emit playlistsChanged(); }

signals:
    void dailyPlaylistChanged();
    void playlistsChanged();

private slots:
    void onDatabaseUpdated();

private:
    void loadOrCreateDailyPlaylist(bool forceNewSeed = false);
    QVariantMap trackRecordToMap(const PlaylistTrackRecord &item) const;
    static QString formatDuration(qint64 ms);

    int m_dailyPlaylistId{0};
    QString m_dailyDate;
    QVariantList m_dailyTracks;
    QVariantList m_dailyCovers;
    qint64 m_dailyTotalDurationMs{0};
    DailyPlaylistConfig m_config;
};
