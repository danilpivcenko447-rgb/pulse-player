#include "artistlistmodel.h"
#include <QFileInfo>

ArtistListModel::ArtistListModel(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(&DatabaseManager::instance(), &DatabaseManager::databaseUpdated,
            this, &ArtistListModel::onDatabaseUpdated);
    connect(&DatabaseManager::instance(), &DatabaseManager::artistPhotoChanged,
            this, &ArtistListModel::onArtistPhotoChanged);
    reload();
}

int ArtistListModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid()) {
        return 0;
    }
    return m_filteredArtists.size();
}

QVariant ArtistListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_filteredArtists.size()) {
        return QVariant();
    }

    const ArtistRecord &artist = m_filteredArtists.at(index.row());

    switch (role) {
    case IdRole:
        return artist.id;
    case NameRole:
        return artist.name;
    case AlbumCountRole:
        return artist.albumCount;
    case TrackCountRole:
        return artist.trackCount;
    case CoverUriRole:
        return DatabaseManager::toCoverUri(artist.coverCachePath);
    case HasPhotoRole:
        return !artist.photoCachePath.isEmpty();
    default:
        return QVariant();
    }
}

QHash<int, QByteArray> ArtistListModel::roleNames() const
{
    static const QHash<int, QByteArray> roles = {
        { IdRole, "id" },
        { NameRole, "name" },
        { AlbumCountRole, "albumCount" },
        { TrackCountRole, "trackCount" },
        { CoverUriRole, "coverUri" },
        { HasPhotoRole, "hasPhoto" }
    };
    return roles;
}

int ArtistListModel::count() const
{
    return m_filteredArtists.size();
}

QString ArtistListModel::filterText() const
{
    return m_filterText;
}

void ArtistListModel::setFilterText(const QString &filter)
{
    if (m_filterText != filter) {
        m_filterText = filter;
        applyFilter();
        emit filterTextChanged();
    }
}

void ArtistListModel::applyFilter()
{
    beginResetModel();
    if (m_filterText.trimmed().isEmpty()) {
        m_filteredArtists = m_allArtists;
    } else {
        const QString lower = m_filterText.trimmed().toLower();
        m_filteredArtists.clear();
        for (const ArtistRecord &artist : m_allArtists) {
            if (artist.name.toLower().contains(lower)) {
                m_filteredArtists.append(artist);
            }
        }
    }
    endResetModel();
    emit countChanged();
}

void ArtistListModel::reload()
{
    m_allArtists = DatabaseManager::instance().getAllArtists();
    applyFilter();
}

void ArtistListModel::onDatabaseUpdated()
{
    reload();
}

void ArtistListModel::onArtistPhotoChanged(int artistId, const QString &photoCachePath)
{
    for (int i = 0; i < m_allArtists.size(); ++i) {
        if (m_allArtists[i].id == artistId) {
            m_allArtists[i].photoCachePath = photoCachePath;
            if (!photoCachePath.isEmpty()) {
                m_allArtists[i].coverCachePath = photoCachePath;
            }
            break;
        }
    }
    for (int i = 0; i < m_filteredArtists.size(); ++i) {
        if (m_filteredArtists[i].id == artistId) {
            m_filteredArtists[i].photoCachePath = photoCachePath;
            if (!photoCachePath.isEmpty()) {
                m_filteredArtists[i].coverCachePath = photoCachePath;
            }
            const QModelIndex idx = index(i);
            emit dataChanged(idx, idx, { CoverUriRole, HasPhotoRole });
            break;
        }
    }
}

static QVariantMap artistRecordToVariantMap(const ArtistRecord &artist)
{
    QVariantMap map;
    map[QStringLiteral("id")] = artist.id;
    map[QStringLiteral("name")] = artist.name;
    map[QStringLiteral("albumCount")] = artist.albumCount;
    map[QStringLiteral("trackCount")] = artist.trackCount;
    map[QStringLiteral("hasPhoto")] = !artist.photoCachePath.isEmpty();
    map[QStringLiteral("coverUri")] = DatabaseManager::toCoverUri(artist.coverCachePath);
    return map;
}

QVariantMap ArtistListModel::get(int index) const
{
    if (index >= 0 && index < m_filteredArtists.size()) {
        return artistRecordToVariantMap(m_filteredArtists.at(index));
    }
    return QVariantMap();
}

QVariantMap ArtistListModel::getArtistById(int artistId) const
{
    for (const ArtistRecord &artist : m_allArtists) {
        if (artist.id == artistId) {
            return artistRecordToVariantMap(artist);
        }
    }
    return QVariantMap();
}

int ArtistListModel::indexOfId(int artistId) const
{
    for (int i = 0; i < m_filteredArtists.size(); ++i) {
        if (m_filteredArtists.at(i).id == artistId) {
            return i;
        }
    }
    return -1;
}

QVariantMap ArtistListModel::getArtistByName(const QString &name) const
{
    const QString target = name.trimmed();
    if (target.isEmpty()) {
        return QVariantMap();
    }

    // 1. Точное совпадение имени артиста без учёта регистра
    for (const ArtistRecord &artist : m_allArtists) {
        if (artist.name.compare(target, Qt::CaseInsensitive) == 0) {
            return artistRecordToVariantMap(artist);
        }
    }

    // 2. Вхождение (если имя содержит разделители feat., &, соавторов)
    for (const ArtistRecord &artist : m_allArtists) {
        if (!artist.name.trimmed().isEmpty()) {
            if (target.contains(artist.name, Qt::CaseInsensitive) || artist.name.contains(target, Qt::CaseInsensitive)) {
                return artistRecordToVariantMap(artist);
            }
        }
    }

    return QVariantMap();
}
