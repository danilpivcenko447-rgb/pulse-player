#include "albumlistmodel.h"
#include <QFileInfo>

AlbumListModel::AlbumListModel(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(&DatabaseManager::instance(), &DatabaseManager::databaseUpdated,
            this, &AlbumListModel::onDatabaseUpdated);
    reload();
}

int AlbumListModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid()) {
        return 0;
    }
    return m_filteredAlbums.size();
}

QVariant AlbumListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_filteredAlbums.size()) {
        return QVariant();
    }

    const AlbumRecord &album = m_filteredAlbums.at(index.row());

    switch (role) {
    case IdRole:
        return album.id;
    case TitleRole:
        return album.title;
    case ArtistRole:
        return album.artist;
    case YearRole:
        return album.year;
    case TrackCountRole:
        return album.trackCount;
    case CoverUriRole:
        if (!album.coverCachePath.isEmpty()) {
            return QStringLiteral("image://covers/") + QFileInfo(album.coverCachePath).fileName();
        }
        return QString();
    default:
        return QVariant();
    }
}

QHash<int, QByteArray> AlbumListModel::roleNames() const
{
    static const QHash<int, QByteArray> roles = {
        { IdRole, "id" },
        { TitleRole, "title" },
        { ArtistRole, "artist" },
        { YearRole, "year" },
        { TrackCountRole, "trackCount" },
        { CoverUriRole, "coverUri" }
    };
    return roles;
}

int AlbumListModel::count() const
{
    return m_filteredAlbums.size();
}

QString AlbumListModel::filterText() const
{
    return m_filterText;
}

void AlbumListModel::setFilterText(const QString &filter)
{
    if (m_filterText != filter) {
        m_filterText = filter;
        applyFilter();
        emit filterTextChanged();
    }
}

void AlbumListModel::applyFilter()
{
    beginResetModel();
    if (m_filterText.trimmed().isEmpty()) {
        m_filteredAlbums = m_allAlbums;
    } else {
        const QString lower = m_filterText.trimmed().toLower();
        m_filteredAlbums.clear();
        for (const AlbumRecord &album : m_allAlbums) {
            if (album.title.toLower().contains(lower) || album.artist.toLower().contains(lower)) {
                m_filteredAlbums.append(album);
            }
        }
    }
    endResetModel();
    emit countChanged();
}

void AlbumListModel::reload()
{
    m_allAlbums = DatabaseManager::instance().getAllAlbums();
    applyFilter();
}

void AlbumListModel::onDatabaseUpdated()
{
    reload();
}

QVariantMap AlbumListModel::get(int index) const
{
    QVariantMap map;
    if (index >= 0 && index < m_filteredAlbums.size()) {
        const AlbumRecord &album = m_filteredAlbums.at(index);
        map[QStringLiteral("id")] = album.id;
        map[QStringLiteral("title")] = album.title;
        map[QStringLiteral("artist")] = album.artist;
        map[QStringLiteral("year")] = album.year;
        map[QStringLiteral("trackCount")] = album.trackCount;
        map[QStringLiteral("coverUri")] = !album.coverCachePath.isEmpty()
            ? (QStringLiteral("image://covers/") + QFileInfo(album.coverCachePath).fileName())
            : QString();
    }
    return map;
}
