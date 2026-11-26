#include "tracklistmodel.h"
#include <QFileInfo>

TrackListModel::TrackListModel(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(&DatabaseManager::instance(), &DatabaseManager::databaseUpdated,
            this, &TrackListModel::onDatabaseUpdated);
    connect(&DatabaseManager::instance(), &DatabaseManager::trackRatingChanged,
            this, &TrackListModel::onTrackRatingChanged);
    connect(&DatabaseManager::instance(), &DatabaseManager::playRecorded, this, [this]() {
        if (m_mode == ViewMode::Unplayed || m_mode == ViewMode::Forgotten) {
            reload();
        }
    });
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

void TrackListModel::setSortMode(const QString &mode)
{
    if (m_sortMode != mode) {
        m_sortMode = mode;
        applyFilter();
        emit sortModeChanged();
    }
}

void TrackListModel::applyFilter()
{
    // Сохраняем старые данные для сравнения — если ничего не изменилось,
    // не вызываем beginResetModel()/endResetModel(), чтобы не сбрасывать скролл
    const QList<TrackRecord> oldFiltered = m_filteredTracks;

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

    // Применение выбранного режима сортировки
    if (m_sortMode == QLatin1String("title")) {
        std::stable_sort(m_filteredTracks.begin(), m_filteredTracks.end(), [](const TrackRecord &a, const TrackRecord &b) {
            return QString::localeAwareCompare(a.title, b.title) < 0;
        });
    } else if (m_sortMode == QLatin1String("artist")) {
        std::stable_sort(m_filteredTracks.begin(), m_filteredTracks.end(), [](const TrackRecord &a, const TrackRecord &b) {
            return QString::localeAwareCompare(a.artist, b.artist) < 0;
        });
    } else if (m_sortMode == QLatin1String("album")) {
        std::stable_sort(m_filteredTracks.begin(), m_filteredTracks.end(), [](const TrackRecord &a, const TrackRecord &b) {
            return QString::localeAwareCompare(a.album, b.album) < 0;
        });
    } else if (m_sortMode == QLatin1String("duration")) {
        std::stable_sort(m_filteredTracks.begin(), m_filteredTracks.end(), [](const TrackRecord &a, const TrackRecord &b) {
            return a.durationMs < b.durationMs;
        });
    } else if (m_sortMode == QLatin1String("newest")) {
        std::stable_sort(m_filteredTracks.begin(), m_filteredTracks.end(), [](const TrackRecord &a, const TrackRecord &b) {
            return a.mtime > b.mtime;
        });
    }

    // Если данные не изменились — пропускаем reset модели, чтобы сохранить позицию скролла
    if (oldFiltered.size() == m_filteredTracks.size()) {
        bool same = true;
        for (int i = 0; i < m_filteredTracks.size(); ++i) {
            if (oldFiltered.at(i).id != m_filteredTracks.at(i).id
                || oldFiltered.at(i).filePath != m_filteredTracks.at(i).filePath
                || oldFiltered.at(i).rating != m_filteredTracks.at(i).rating) {
                same = false;
                break;
            }
        }
        if (same) {
            emit countChanged();
            return;
        }
    }

    beginResetModel();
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
    } else if (m_mode == ViewMode::Forgotten) {
        m_baseTracks = DatabaseManager::instance().getForgottenFavoriteTracks();
    } else if (m_mode == ViewMode::RecentlyAdded) {
        m_baseTracks = DatabaseManager::instance().getRecentlyAddedTracks();
    } else if (m_mode == ViewMode::Unplayed) {
        m_baseTracks = DatabaseManager::instance().getUnplayedTracks();
    } else if (m_mode == ViewMode::Lossless) {
        m_baseTracks = DatabaseManager::instance().getLosslessTracks();
    } else if (m_mode == ViewMode::NoCover) {
        m_baseTracks = DatabaseManager::instance().getTracksWithoutCover();
    } else {
        m_baseTracks = DatabaseManager::instance().getAllTracks();
    }
    applyFilter();
}


void TrackListModel::showFavoriteTracks()
{
    m_mode = ViewMode::Favorites;
    m_filterId = 0;
    emit smartFilterChanged();
    reload();
}

void TrackListModel::showAllTracks()
{
    m_mode = ViewMode::All;
    m_filterId = 0;
    emit smartFilterChanged();
    reload();
}

void TrackListModel::showForgottenFavorites()
{
    m_mode = ViewMode::Forgotten;
    m_filterId = 0;
    emit smartFilterChanged();
    reload();
}

void TrackListModel::showRecentlyAddedTracks()
{
    m_mode = ViewMode::RecentlyAdded;
    m_filterId = 0;
    emit smartFilterChanged();
    reload();
}

void TrackListModel::showUnplayedTracks()
{
    m_mode = ViewMode::Unplayed;
    m_filterId = 0;
    emit smartFilterChanged();
    reload();
}

void TrackListModel::showLosslessTracks()
{
    m_mode = ViewMode::Lossless;
    m_filterId = 0;
    emit smartFilterChanged();
    reload();
}

void TrackListModel::showTracksWithoutCover()
{
    m_mode = ViewMode::NoCover;
    m_filterId = 0;
    emit smartFilterChanged();
    reload();
}

QString TrackListModel::smartFilter() const
{
    switch (m_mode) {
    case ViewMode::Forgotten: return QStringLiteral("forgotten");
    case ViewMode::RecentlyAdded: return QStringLiteral("recent");
    case ViewMode::Unplayed: return QStringLiteral("unplayed");
    case ViewMode::Favorites: return QStringLiteral("favorites");
    case ViewMode::Lossless: return QStringLiteral("lossless");
    case ViewMode::NoCover: return QStringLiteral("nocover");
    default: return QStringLiteral("all");
    }
}

void TrackListModel::setSmartFilter(const QString &filter)
{
    if (filter == QLatin1String("forgotten")) {
        showForgottenFavorites();
    } else if (filter == QLatin1String("recent")) {
        showRecentlyAddedTracks();
    } else if (filter == QLatin1String("unplayed")) {
        showUnplayedTracks();
    } else if (filter == QLatin1String("favorites")) {
        showFavoriteTracks();
    } else if (filter == QLatin1String("lossless")) {
        showLosslessTracks();
    } else if (filter == QLatin1String("nocover")) {
        showTracksWithoutCover();
    } else {
        showAllTracks();
    }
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

void TrackListModel::onTrackRatingChanged(int trackId, int rating)
{
    for (TrackRecord &t : m_baseTracks) {
        if (t.id == trackId) {
            t.rating = rating;
            break;
        }
    }

    if (m_mode == ViewMode::Favorites) {
        reload();
        return;
    }

    for (int i = 0; i < m_filteredTracks.size(); ++i) {
        if (m_filteredTracks.at(i).id == trackId) {
            m_filteredTracks[i].rating = rating;
            const QModelIndex idx = index(i, 0);
            emit dataChanged(idx, idx, {RatingRole});
            break;
        }
    }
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
