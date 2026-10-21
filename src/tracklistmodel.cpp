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
    return m_filteredTracks.size();
}

QVariant TrackListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_filteredTracks.size()) {
        return QVariant();
    }

    const TrackRecord &track = m_filteredTracks.at(index.row());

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
    case TrackNumberRole:
        return track.trackNumber;
    case RatingRole:
        return track.rating;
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
        { CoverUriRole, "coverUri" },
        { TrackNumberRole, "trackNumber" },
        { RatingRole, "rating" }
    };
    return roles;
}

int TrackListModel::count() const
{
    return m_filteredTracks.size();
}

QString TrackListModel::filterText() const
{
    return m_filterText;
}

void TrackListModel::setFilterText(const QString &text)
{
    if (m_filterText != text) {
        m_filterText = text;
        applyFilter();
        emit filterTextChanged();
    }
}

void TrackListModel::applyFilter()
{
    beginResetModel();
    if (m_filterText.trimmed().isEmpty()) {
        m_filteredTracks = m_baseTracks;
    } else {
        const QString query = m_filterText.trimmed().toLower();
        m_filteredTracks.clear();
        for (const TrackRecord &t : m_baseTracks) {
            if (t.title.toLower().contains(query)
                || t.artist.toLower().contains(query)
                || t.album.toLower().contains(query)) {
                m_filteredTracks.append(t);
            }
        }
    }
    endResetModel();
    emit countChanged();
}

void TrackListModel::reload()
{
    if (m_mode == ViewMode::Album) {
        m_baseTracks = DatabaseManager::instance().getTracksByAlbum(m_filterId);
    } else if (m_mode == ViewMode::Artist) {
        m_baseTracks = DatabaseManager::instance().getTracksByArtist(m_filterId);
    } else if (m_mode == ViewMode::Favorites) {
        m_baseTracks = DatabaseManager::instance().getFavoriteTracks();
    } else {
        m_baseTracks = DatabaseManager::instance().getAllTracks();
    }
    applyFilter();
}


void TrackListModel::showFavoriteTracks()
{
    m_mode = ViewMode::Favorites;
    m_filterId = 0;
    reload();
}

void TrackListModel::showAllTracks()
{
    m_mode = ViewMode::All;
    m_filterId = 0;
    reload();
}

void TrackListModel::showAlbumTracks(int albumId)
{
    m_mode = ViewMode::Album;
    m_filterId = albumId;
    reload();
}

void TrackListModel::showArtistTracks(int artistId)
{
    m_mode = ViewMode::Artist;
    m_filterId = artistId;
    reload();
}

QVariantMap TrackListModel::get(int index) const
{
    QVariantMap map;
    if (index >= 0 && index < m_filteredTracks.size()) {
        const TrackRecord &track = m_filteredTracks.at(index);
        map[QStringLiteral("id")] = track.id;
        map[QStringLiteral("filePath")] = track.filePath;
        map[QStringLiteral("title")] = track.title;
        map[QStringLiteral("artist")] = track.artist;
        map[QStringLiteral("album")] = track.album;
        map[QStringLiteral("genre")] = track.genre;
        map[QStringLiteral("durationMs")] = track.durationMs;
        map[QStringLiteral("durationText")] = formatDuration(track.durationMs);
        map[QStringLiteral("trackNumber")] = track.trackNumber;
        map[QStringLiteral("coverUri")] = !track.coverCachePath.isEmpty()
            ? (QStringLiteral("image://covers/") + QFileInfo(track.coverCachePath).fileName())
            : QString();
        map[QStringLiteral("rating")] = track.rating;
    }
    return map;
}

void TrackListModel::setTrackRating(int trackId, int rating)
{
    DatabaseManager::instance().setTrackRating(trackId, rating);
}

QVariantList TrackListModel::getAllTracksAsList() const
{
    QVariantList list;
    list.reserve(m_filteredTracks.size());
    for (int i = 0; i < m_filteredTracks.size(); ++i) {
        list.append(get(i));
    }
    return list;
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
