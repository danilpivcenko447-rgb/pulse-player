#include "tracklistmodel.h"
#include <QFileInfo>

TrackListModel::TrackListModel(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(&DatabaseManager::instance(), &DatabaseManager::databaseUpdated,
            this, &TrackListModel::onDatabaseUpdated);
    reload();
}

int TrackListModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid()) {
        return 0;
    }
    return m_tracks.size();
}

QVariant TrackListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_tracks.size()) {
        return QVariant();
    }

    const TrackRecord &track = m_tracks.at(index.row());

    switch (role) {
    case IdRole:
        return track.id;
    case FilePathRole:
        return track.filePath;
    case TitleRole:
        return track.title;
    case ArtistRole:
        return track.artist;
    case AlbumRole:
        return track.album;
    case GenreRole:
        return track.genre;
    case DurationMsRole:
        return track.durationMs;
    case DurationTextRole:
        return formatDuration(track.durationMs);
    case CoverUriRole:
        if (!track.coverCachePath.isEmpty()) {
            return QStringLiteral("image://covers/") + QFileInfo(track.coverCachePath).fileName();
        }
        return QString();
    default:
        return QVariant();
    }
}

QHash<int, QByteArray> TrackListModel::roleNames() const
{
    static const QHash<int, QByteArray> roles = {
        { IdRole, "id" },
        { FilePathRole, "filePath" },
        { TitleRole, "title" },
        { ArtistRole, "artist" },
        { AlbumRole, "album" },
        { GenreRole, "genre" },
        { DurationMsRole, "durationMs" },
        { DurationTextRole, "durationText" },
        { CoverUriRole, "coverUri" }
    };
    return roles;
}

int TrackListModel::count() const
{
    return m_tracks.size();
}

void TrackListModel::reload()
{
    beginResetModel();
    m_tracks = DatabaseManager::instance().getAllTracks();
    endResetModel();
    emit countChanged();
}

QVariantMap TrackListModel::get(int index) const
{
    QVariantMap map;
    if (index >= 0 && index < m_tracks.size()) {
        const TrackRecord &track = m_tracks.at(index);
        map[QStringLiteral("id")] = track.id;
        map[QStringLiteral("filePath")] = track.filePath;
        map[QStringLiteral("title")] = track.title;
        map[QStringLiteral("artist")] = track.artist;
        map[QStringLiteral("album")] = track.album;
        map[QStringLiteral("genre")] = track.genre;
        map[QStringLiteral("durationMs")] = track.durationMs;
        map[QStringLiteral("durationText")] = formatDuration(track.durationMs);
        map[QStringLiteral("coverUri")] = !track.coverCachePath.isEmpty()
            ? (QStringLiteral("image://covers/") + QFileInfo(track.coverCachePath).fileName())
            : QString();
    }
    return map;
}

void TrackListModel::onDatabaseUpdated()
{
    reload();
}

QString TrackListModel::formatDuration(qint64 ms)
{
    if (ms <= 0) {
        return QStringLiteral("00:00");
    }
    const qint64 totalSeconds = ms / 1000;
    const qint64 minutes = totalSeconds / 60;
    const qint64 seconds = totalSeconds % 60;
    return QStringLiteral("%1:%2")
        .arg(minutes, 2, 10, QChar('0'))
        .arg(seconds, 2, 10, QChar('0'));
}
