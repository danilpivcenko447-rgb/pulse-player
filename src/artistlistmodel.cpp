#include "artistlistmodel.h"
#include <QFileInfo>

ArtistListModel::ArtistListModel(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(&DatabaseManager::instance(), &DatabaseManager::databaseUpdated,
            this, &ArtistListModel::onDatabaseUpdated);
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
        if (!artist.coverCachePath.isEmpty()) {
            return QStringLiteral("image://covers/") + QFileInfo(artist.coverCachePath).fileName();
        }
        return QString();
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

QVariantMap ArtistListModel::get(int index) const
{
    QVariantMap map;
    if (index >= 0 && index < m_filteredArtists.size()) {
        const ArtistRecord &artist = m_filteredArtists.at(index);
        map[QStringLiteral("id")] = artist.id;
        map[QStringLiteral("name")] = artist.name;
        map[QStringLiteral("albumCount")] = artist.albumCount;
        map[QStringLiteral("trackCount")] = artist.trackCount;
        map[QStringLiteral("hasPhoto")] = !artist.photoCachePath.isEmpty();
        map[QStringLiteral("coverUri")] = !artist.coverCachePath.isEmpty()
            ? (QStringLiteral("image://covers/") + QFileInfo(artist.coverCachePath).fileName())
            : QString();
    }
    return map;
}

QVariantMap ArtistListModel::getArtistByName(const QString &name) const
{
    const QString target = name.trimmed();
    if (target.isEmpty()) {
        return QVariantMap();
    }

    auto makeMap = [](const ArtistRecord &artist) {
        QVariantMap map;
        map[QStringLiteral("id")] = artist.id;
        map[QStringLiteral("name")] = artist.name;
        map[QStringLiteral("albumCount")] = artist.albumCount;
        map[QStringLiteral("trackCount")] = artist.trackCount;
        map[QStringLiteral("hasPhoto")] = !artist.photoCachePath.isEmpty();
        map[QStringLiteral("coverUri")] = !artist.coverCachePath.isEmpty()
            ? (QStringLiteral("image://covers/") + QFileInfo(artist.coverCachePath).fileName())
            : QString();
        return map;
    };

    // 1. Точное совпадение имени артиста без учёта регистра
    for (const ArtistRecord &artist : m_allArtists) {
        if (artist.name.compare(target, Qt::CaseInsensitive) == 0) {
            return makeMap(artist);
        }
    }

    // 2. Вхождение (если имя содержит разделители feat., &, соавторов)
    for (const ArtistRecord &artist : m_allArtists) {
        if (!artist.name.trimmed().isEmpty()) {
            if (target.contains(artist.name, Qt::CaseInsensitive) || artist.name.contains(target, Qt::CaseInsensitive)) {
                return makeMap(artist);
            }
        }
    }

    return QVariantMap();
}
