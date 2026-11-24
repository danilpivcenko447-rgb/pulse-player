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
            const bool matchesYear = (album.year > 0 && QString::number(album.year) == lower);
            if (album.title.toLower().contains(lower) || album.artist.toLower().contains(lower) || matchesYear) {
                m_filteredAlbums.append(album);
            }
        }
    }
    endResetModel();
    emit countChanged();
}

void AlbumListModel::showAllAlbums()
{
    m_mode = ViewMode::All;
    m_artistId = -1;
    reload();
}

void AlbumListModel::showArtistAlbums(int artistId)
{
    m_mode = ViewMode::Artist;
    m_artistId = artistId;
    qDebug() << "AlbumListModel::showArtistAlbums set artistId:" << artistId;
    reload();
}

void AlbumListModel::reload()
{
    if (m_mode == ViewMode::Artist && m_artistId > 0) {
        m_allAlbums = DatabaseManager::instance().getAlbumsByArtist(m_artistId);
        qDebug() << "AlbumListModel::reload (Artist mode," << m_artistId << ") loaded:" << m_allAlbums.size() << "albums";
    } else {
        m_allAlbums = DatabaseManager::instance().getAllAlbums();
    }
    applyFilter();
}

void AlbumListModel::onDatabaseUpdated()
{
    if (m_ignoreNextDatabaseUpdate) {
        return;
    }
    reload();
}

static QString formatDuration(qint64 ms)
{
    const qint64 totalSec = ms / 1000;
    const qint64 m = totalSec / 60;
    const qint64 s = totalSec % 60;
    return QStringLiteral("%1:%2").arg(m).arg(s, 2, 10, QLatin1Char('0'));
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

QVariantMap AlbumListModel::getById(int albumId) const
{
    for (const AlbumRecord &album : m_allAlbums) {
        if (album.id == albumId) {
            QVariantMap map;
            map[QStringLiteral("id")] = album.id;
            map[QStringLiteral("title")] = album.title;
            map[QStringLiteral("artist")] = album.artist;
            map[QStringLiteral("year")] = album.year;
            map[QStringLiteral("trackCount")] = album.trackCount;
            map[QStringLiteral("coverUri")] = !album.coverCachePath.isEmpty()
                ? (QStringLiteral("image://covers/") + QFileInfo(album.coverCachePath).fileName())
                : QString();
            return map;
        }
    }
    return QVariantMap();
}

QVariantMap AlbumListModel::getAlbumByName(const QString &albumTitle, const QString &artistName) const
{
    const QString cleanTitle = albumTitle.trimmed();
    if (cleanTitle.isEmpty()) {
        return QVariantMap();
    }
    const QString cleanArtist = artistName.trimmed();

    // 1. Точное совпадение по названию альбома и исполнителю
    if (!cleanArtist.isEmpty()) {
        for (const AlbumRecord &album : m_allAlbums) {
            if (album.title.compare(cleanTitle, Qt::CaseInsensitive) == 0 &&
                album.artist.compare(cleanArtist, Qt::CaseInsensitive) == 0) {
                return getById(album.id);
            }
        }
    }

    // 2. Точное совпадение по названию альбома
    for (const AlbumRecord &album : m_allAlbums) {
        if (album.title.compare(cleanTitle, Qt::CaseInsensitive) == 0) {
            return getById(album.id);
        }
    }

    // 3. Частичное совпадение названий
    for (const AlbumRecord &album : m_allAlbums) {
        if (album.title.contains(cleanTitle, Qt::CaseInsensitive) ||
            cleanTitle.contains(album.title, Qt::CaseInsensitive)) {
            return getById(album.id);
        }
    }

    return QVariantMap();
}

QVariantMap AlbumListModel::getAlbumByTrackId(int trackId) const
{
    if (trackId <= 0) {
        return QVariantMap();
    }
    QSqlDatabase db = DatabaseManager::instance().getDatabase();
    QSqlQuery q(db);
    q.prepare(QStringLiteral("SELECT album_id FROM tracks WHERE id = :id"));
    q.bindValue(QStringLiteral(":id"), trackId);
    if (q.exec() && q.next()) {
        const int albumId = q.value(0).toInt();
        if (albumId > 0) {
            return getById(albumId);
        }
    }
    return QVariantMap();
}

QVariantList AlbumListModel::getTracksForAlbum(int albumId) const
{
    QVariantList list;
    const QList<TrackRecord> tracks = DatabaseManager::instance().getTracksByAlbum(albumId);
    list.reserve(tracks.size());
    for (const TrackRecord &track : tracks) {
        QVariantMap map;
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
        list.append(map);
    }
    return list;
}

bool AlbumListModel::deleteAlbum(int albumId, bool deleteFiles)
{
    // Находим индекс удаляемого альбома в видимом списке
    int filteredIdx = -1;
    for (int i = 0; i < m_filteredAlbums.size(); ++i) {
        if (m_filteredAlbums.at(i).id == albumId) {
            filteredIdx = i;
            break;
        }
    }

    // Удаляем из полного списка альбомов
    for (int i = 0; i < m_allAlbums.size(); ++i) {
        if (m_allAlbums.at(i).id == albumId) {
            m_allAlbums.removeAt(i);
            break;
        }
    }

    // Точечное удаление строки модели (не сбрасывает скролл GridView)
    if (filteredIdx >= 0) {
        beginRemoveRows(QModelIndex(), filteredIdx, filteredIdx);
        m_filteredAlbums.removeAt(filteredIdx);
        endRemoveRows();
        emit countChanged();
    }

    // Игнорируем сигнал databaseUpdated от этого удаления, чтобы избежать сброса скролла через beginResetModel
    m_ignoreNextDatabaseUpdate = true;
    const bool ok = DatabaseManager::instance().deleteAlbum(albumId, deleteFiles);
    m_ignoreNextDatabaseUpdate = false;

    if (!ok) {
        reload();
    }

    return ok;
}
