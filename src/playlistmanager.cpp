#include "playlistmanager.h"
#include "audioplayer.h"
#include <QFileInfo>
#include <QDate>
#include <QRandomGenerator>

PlaylistManager::PlaylistManager(QObject *parent)
    : QObject(parent)
{
    connect(&DatabaseManager::instance(), &DatabaseManager::databaseUpdated,
            this, &PlaylistManager::onDatabaseUpdated);

    loadOrCreateDailyPlaylist(false);
}

int PlaylistManager::dailyTrackCount() const
{
    return m_dailyTracks.size();
}

QString PlaylistManager::dailyDurationFormatted() const
{
    return formatDuration(m_dailyTotalDurationMs);
}

QString PlaylistManager::dailyDateFormatted() const
{
    return m_dailyDate.isEmpty() ? QDate::currentDate().toString(QStringLiteral("d MMMM yyyy")) : m_dailyDate;
}

QVariantList PlaylistManager::dailyCovers() const
{
    return m_dailyCovers;
}

QVariantList PlaylistManager::dailyTracks() const
{
    return m_dailyTracks;
}

QVariantList PlaylistManager::allPlaylists() const
{
    QVariantList list;
    const auto playlists = DatabaseManager::instance().getAllPlaylists(false); // Только пользовательские
    for (const auto &p : playlists) {
        QVariantMap map;
        map[QStringLiteral("id")] = p.id;
        map[QStringLiteral("name")] = p.name;
        map[QStringLiteral("createdAt")] = p.createdAt;
        map[QStringLiteral("trackCount")] = p.trackCount;
        list.append(map);
    }
    return list;
}

void PlaylistManager::refreshDailyPlaylist(bool forceNewSeed)
{
    loadOrCreateDailyPlaylist(forceNewSeed);
}

void PlaylistManager::playDailyPlaylist(AudioPlayer *player)
{
    if (!player || m_dailyTracks.isEmpty()) return;
    player->setQueue(m_dailyTracks, 0);
}

void PlaylistManager::playTrackAt(int index, AudioPlayer *player)
{
    if (!player || index < 0 || index >= m_dailyTracks.size()) return;
    player->setQueue(m_dailyTracks, index);
}

void PlaylistManager::shuffleDailyPlaylist(AudioPlayer *player)
{
    if (!player || m_dailyTracks.isEmpty()) return;
    player->setShuffle(true);
    player->setQueue(m_dailyTracks, 0);
}

bool PlaylistManager::saveDailyPlaylistCopy(const QString &customName)
{
    if (m_dailyPlaylistId <= 0) return false;

    const QString defaultName = QStringLiteral("Плейлист дня (%1)")
        .arg(QDate::currentDate().toString(QStringLiteral("dd.MM.yyyy")));
    const QString finalName = customName.trimmed().isEmpty() ? defaultName : customName.trimmed();

    const int newId = DatabaseManager::instance().duplicatePlaylist(m_dailyPlaylistId, finalName);
    if (newId > 0) {
        emit playlistsChanged();
        return true;
    }
    return false;
}

QVariantList PlaylistManager::getPlaylistTracks(int playlistId) const
{
    QVariantList list;
    const auto items = DatabaseManager::instance().getPlaylistTracks(playlistId);
    for (const auto &item : items) {
        list.append(trackRecordToMap(item));
    }
    return list;
}

bool PlaylistManager::deleteUserPlaylist(int playlistId)
{
    const bool ok = DatabaseManager::instance().deletePlaylist(playlistId);
    if (ok) {
        emit playlistsChanged();
    }
    return ok;
}

void PlaylistManager::onDatabaseUpdated()
{
    emit playlistsChanged();
}

void PlaylistManager::loadOrCreateDailyPlaylist(bool forceNewSeed)
{
    const QString todayStr = QDate::currentDate().toString(QStringLiteral("yyyy-MM-dd"));
    m_dailyDate = QDate::currentDate().toString(QStringLiteral("d MMMM yyyy"));

    auto existing = DatabaseManager::instance().getPlaylistByName(QStringLiteral("Плейлист дня"));
    if (existing.id == 0) {
        m_dailyPlaylistId = DatabaseManager::instance().createPlaylist(QStringLiteral("Плейлист дня"), true);
    } else {
        m_dailyPlaylistId = existing.id;
    }

    bool needRegenerate = forceNewSeed || existing.trackCount == 0 || (existing.createdAt != todayStr);

    if (needRegenerate) {
        const quint32 customSeed = forceNewSeed ? QRandomGenerator::global()->generate() : 0;
        const auto generated = DailyPlaylistGenerator::generate(
            DatabaseManager::instance(),
            QDate::currentDate(),
            m_config,
            customSeed
        );

        if (!generated.isEmpty()) {
            // Обновляем дату в таблице playlists
            QSqlDatabase db = DatabaseManager::instance().getDatabase();
            QSqlQuery updateDate(db);
            updateDate.prepare(QStringLiteral("UPDATE playlists SET created_at = :dt WHERE id = :id;"));
            updateDate.bindValue(QStringLiteral(":dt"), todayStr);
            updateDate.bindValue(QStringLiteral(":id"), m_dailyPlaylistId);
            updateDate.exec();

            DatabaseManager::instance().setPlaylistTracks(m_dailyPlaylistId, generated);

            // Сохраняем в историю генераций для предотвращения повторов в ближайшие дни
            QList<int> trackIds;
            trackIds.reserve(generated.size());
            for (const auto &pair : generated) {
                trackIds.append(pair.first);
            }
            DatabaseManager::instance().recordDailyPlaylistHistory(trackIds, todayStr);
        }
    }

    // Загружаем актуальные треки
    m_dailyTracks.clear();
    m_dailyCovers.clear();
    m_dailyTotalDurationMs = 0;

    const auto items = DatabaseManager::instance().getPlaylistTracks(m_dailyPlaylistId);
    QSet<QString> seenCovers;

    for (const auto &item : items) {
        m_dailyTracks.append(trackRecordToMap(item));
        m_dailyTotalDurationMs += item.track.durationMs;

        if (!item.track.coverCachePath.isEmpty()) {
            const QString coverUri = QStringLiteral("image://covers/") + QFileInfo(item.track.coverCachePath).fileName();
            if (!seenCovers.contains(coverUri) && m_dailyCovers.size() < 4) {
                seenCovers.insert(coverUri);
                m_dailyCovers.append(coverUri);
            }
        }
    }

    emit dailyPlaylistChanged();
    emit playlistsChanged();
}

QVariantMap PlaylistManager::trackRecordToMap(const PlaylistTrackRecord &item) const
{
    QVariantMap map;
    const TrackRecord &t = item.track;
    map[QStringLiteral("id")] = t.id;
    map[QStringLiteral("filePath")] = t.filePath;
    map[QStringLiteral("title")] = t.title;
    map[QStringLiteral("artist")] = t.artist;
    map[QStringLiteral("album")] = t.album;
    map[QStringLiteral("genre")] = t.genre;
    map[QStringLiteral("durationMs")] = t.durationMs;
    map[QStringLiteral("durationText")] = formatDuration(t.durationMs);
    map[QStringLiteral("trackNumber")] = t.trackNumber;
    map[QStringLiteral("coverUri")] = !t.coverCachePath.isEmpty()
        ? (QStringLiteral("image://covers/") + QFileInfo(t.coverCachePath).fileName())
        : QString();
    map[QStringLiteral("rating")] = t.rating;
    map[QStringLiteral("reason")] = item.reason;
    map[QStringLiteral("position")] = item.position;
    return map;
}

QString PlaylistManager::formatDuration(qint64 ms)
{
    if (ms <= 0) return QStringLiteral("00:00");
    qint64 totalSec = ms / 1000;
    qint64 minutes = totalSec / 60;
    qint64 hours = minutes / 60;
    minutes = minutes % 60;
    qint64 seconds = totalSec % 60;

    if (hours > 0) {
        return QStringLiteral("%1 ч %2 мин").arg(hours).arg(minutes);
    }
    return QStringLiteral("%1:%2")
        .arg(minutes, 2, 10, QLatin1Char('0'))
        .arg(seconds, 2, 10, QLatin1Char('0'));
}

bool PlaylistManager::addTrackToPlaylist(int playlistId, int trackId)
{
    const bool ok = DatabaseManager::instance().addTrackToPlaylist(playlistId, trackId);
    if (ok) {
        emit playlistsChanged();
    }
    return ok;
}

int PlaylistManager::createPlaylist(const QString &name)
{
    const int newId = DatabaseManager::instance().createPlaylist(name, false);
    if (newId > 0) {
        emit playlistsChanged();
    }
    return newId;
}
