#include "albumlistmodel.h"
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QUrl>
#include <QUrlQuery>

namespace {
// Запрос к публичным API обложек по HTTP/1.1 с браузерным User-Agent (без сбоев HTTP/2 Schannel в Windows)
QNetworkRequest makeCoverApiRequest(const QUrl &url, int timeoutMs = 10000)
{
    QNetworkRequest req(url);
    req.setRawHeader("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36");
    req.setRawHeader("Accept", "application/json, image/*;q=0.9, */*;q=0.8");
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    req.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    req.setTransferTimeout(timeoutMs);
    return req;
}

QString cleanCoverSearchPart(QString s)
{
    static const QRegularExpression bracketNoise(
        QStringLiteral("\\s*[\\(\\[](?:deluxe[^\\)\\]]*|remaster[^\\)\\]]*|bonus[^\\)\\]]*|explicit|clean|official[^\\)\\]]*|single)[\\)\\]]"),
        QRegularExpression::CaseInsensitiveOption);
    s.remove(bracketNoise);
    return s.simplified();
}
} // namespace

AlbumListModel::AlbumListModel(QObject *parent)
    : QAbstractListModel(parent)
    , m_nam(new QNetworkAccessManager(this))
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
        return DatabaseManager::toCoverUri(album.coverCachePath);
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
        map[QStringLiteral("coverUri")] = DatabaseManager::toCoverUri(album.coverCachePath);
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
            map[QStringLiteral("coverUri")] = DatabaseManager::toCoverUri(album.coverCachePath);
            return map;
        }
    }
    return QVariantMap();
}

int AlbumListModel::indexOfId(int albumId) const
{
    for (int i = 0; i < m_filteredAlbums.size(); ++i) {
        if (m_filteredAlbums.at(i).id == albumId) {
            return i;
        }
    }
    return -1;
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
        map[QStringLiteral("coverUri")] = DatabaseManager::toCoverUri(track.coverCachePath);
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

void AlbumListModel::fetchMissingCovers()
{
    if (m_fetchingCovers) {
        return;
    }

    m_coverQueue = DatabaseManager::instance().getAlbumsWithoutCovers();
    if (m_coverQueue.isEmpty()) {
        finishCoverFetch(QStringLiteral("Все обложки уже загружены"));
        return;
    }

    m_coverTotal = m_coverQueue.size();
    m_coverProcessed = 0;
    m_coverFound = 0;
    m_fetchingCovers = true;
    m_coverFetchStatus = QStringLiteral("Поиск обложек: 0 / %1").arg(m_coverTotal);
    emit coverFetchStateChanged();

    processNextCoverFetch();
}

void AlbumListModel::cancelCoverFetch()
{
    if (!m_fetchingCovers) {
        return;
    }
    m_coverQueue.clear();
    if (m_activeCoverReply) {
        m_activeCoverReply->abort();
        m_activeCoverReply->deleteLater();
        m_activeCoverReply = nullptr;
    }
    finishCoverFetch(QStringLiteral("Поиск остановлен (найдено %1 из %2)").arg(m_coverFound).arg(m_coverProcessed));
}

void AlbumListModel::finishCoverFetch(const QString &status)
{
    m_fetchingCovers = false;
    m_coverFetchStatus = status;
    emit coverFetchStateChanged();
}

void AlbumListModel::processNextCoverFetch()
{
    if (!m_fetchingCovers) {
        return;
    }
    if (m_coverQueue.isEmpty()) {
        if (m_coverFound > 0) {
            DatabaseManager::instance().notifyDatabaseUpdated();
        }
        finishCoverFetch(QStringLiteral("Готово: найдено %1 из %2 обложек").arg(m_coverFound).arg(m_coverTotal));
        return;
    }

    const AlbumRecord album = m_coverQueue.takeFirst();
    ++m_coverProcessed;
    m_coverFetchStatus = QStringLiteral("Поиск обложек: %1 / %2 (найдено %3)")
                             .arg(m_coverProcessed).arg(m_coverTotal).arg(m_coverFound);
    emit coverFetchStateChanged();

    const QString rawAlbumTitle = album.title.trimmed();
    const bool isUnknownAlbum = rawAlbumTitle.isEmpty()
        || rawAlbumTitle.compare(QStringLiteral("Неизвестный альбом"), Qt::CaseInsensitive) == 0
        || rawAlbumTitle.compare(QStringLiteral("Unknown Album"), Qt::CaseInsensitive) == 0
        || rawAlbumTitle.compare(QStringLiteral("Spotify"), Qt::CaseInsensitive) == 0;

    QString cleanArtist = album.artist.trimmed();
    if (cleanArtist.compare(QStringLiteral("Неизвестный исполнитель"), Qt::CaseInsensitive) == 0
        || cleanArtist.compare(QStringLiteral("Unknown Artist"), Qt::CaseInsensitive) == 0) {
        cleanArtist.clear();
    }

    QString searchTerm;
    if (isUnknownAlbum) {
        // Для треков без тега альбома берём название и артиста первого трека этого альбома
        const QVariantList tracks = getTracksForAlbum(album.id);
        if (!tracks.isEmpty()) {
            const QVariantMap firstTrack = tracks.first().toMap();
            const QString trTitle = cleanCoverSearchPart(firstTrack.value(QStringLiteral("title")).toString());
            QString trArtist = firstTrack.value(QStringLiteral("artist")).toString().trimmed();
            if (trArtist.compare(QStringLiteral("Неизвестный исполнитель"), Qt::CaseInsensitive) == 0
                || trArtist.compare(QStringLiteral("Unknown Artist"), Qt::CaseInsensitive) == 0) {
                trArtist = cleanArtist;
            }
            searchTerm = (!trArtist.isEmpty() ? (trArtist + QLatin1Char(' ') + trTitle) : trTitle).simplified();
        } else {
            searchTerm = cleanArtist;
        }
    } else {
        const QString cleanTitle = cleanCoverSearchPart(rawAlbumTitle);
        searchTerm = (!cleanArtist.isEmpty() ? (cleanArtist + QLatin1Char(' ') + cleanTitle) : cleanTitle).simplified();
    }

    if (searchTerm.isEmpty()) {
        processNextCoverFetch();
        return;
    }

    // Этап 1: Поиск обложки в каталоге Deezer (быстрый ответ по HTTP/1.1, отличное покрытие русскоязычных и мировых релизов)
    QUrl deezerUrl(isUnknownAlbum
        ? QStringLiteral("https://api.deezer.com/search")
        : QStringLiteral("https://api.deezer.com/search/album"));
    QUrlQuery dzQuery;
    dzQuery.addQueryItem(QStringLiteral("q"), searchTerm);
    dzQuery.addQueryItem(QStringLiteral("limit"), QStringLiteral("5"));
    deezerUrl.setQuery(dzQuery);

    QNetworkReply *reply = m_nam->get(makeCoverApiRequest(deezerUrl, 8000));
    m_activeCoverReply = reply;

    connect(reply, &QNetworkReply::finished, this, [this, reply, album, searchTerm, isUnknownAlbum]() {
        if (m_activeCoverReply == reply) {
            m_activeCoverReply = nullptr;
        }
        reply->deleteLater();

        if (!m_fetchingCovers) {
            return;
        }

        QString artworkUrl;
        if (reply->error() == QNetworkReply::NoError) {
            const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
            const QJsonArray data = doc.object().value(QStringLiteral("data")).toArray();
            for (const QJsonValue &val : data) {
                const QJsonObject item = val.toObject();
                const QJsonObject albObj = isUnknownAlbum ? item.value(QStringLiteral("album")).toObject() : item;
                QString cand = albObj.value(QStringLiteral("cover_xl")).toString();
                if (cand.isEmpty()) cand = albObj.value(QStringLiteral("cover_big")).toString();
                if (cand.isEmpty()) cand = albObj.value(QStringLiteral("cover_medium")).toString();
                if (!cand.isEmpty()) {
                    artworkUrl = cand;
                    break;
                }
            }
        }

        if (!artworkUrl.isEmpty()) {
            downloadAndSaveAlbumCover(album, artworkUrl);
            return;
        }

        // Этап 2: Фолбэк на каталог Apple iTunes
        tryItunesCoverFallback(album, searchTerm, isUnknownAlbum);
    });
}

void AlbumListModel::tryItunesCoverFallback(const AlbumRecord &album, const QString &searchTerm, bool isUnknownAlbum)
{
    if (!m_fetchingCovers) {
        return;
    }

    QUrl url(QStringLiteral("https://itunes.apple.com/search"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("entity"), isUnknownAlbum ? QStringLiteral("song") : QStringLiteral("album"));
    query.addQueryItem(QStringLiteral("limit"), QStringLiteral("5"));
    query.addQueryItem(QStringLiteral("term"), searchTerm);
    url.setQuery(query);

    QNetworkReply *reply = m_nam->get(makeCoverApiRequest(url, 10000));
    m_activeCoverReply = reply;

    connect(reply, &QNetworkReply::finished, this, [this, reply, album]() {
        if (m_activeCoverReply == reply) {
            m_activeCoverReply = nullptr;
        }
        reply->deleteLater();

        if (!m_fetchingCovers) {
            return;
        }

        QString artworkUrl;
        if (reply->error() == QNetworkReply::NoError) {
            const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
            const QJsonArray results = doc.object().value(QStringLiteral("results")).toArray();
            for (const QJsonValue &val : results) {
                const QString u = val.toObject().value(QStringLiteral("artworkUrl100")).toString();
                if (!u.isEmpty()) {
                    artworkUrl = u;
                    artworkUrl.replace(QStringLiteral("100x100bb"), QStringLiteral("1000x1000bb"));
                    break;
                }
            }
        }

        if (artworkUrl.isEmpty()) {
            processNextCoverFetch();
            return;
        }

        downloadAndSaveAlbumCover(album, artworkUrl);
    });
}

void AlbumListModel::downloadAndSaveAlbumCover(const AlbumRecord &album, const QString &artworkUrl)
{
    QNetworkReply *imgReply = m_nam->get(makeCoverApiRequest(QUrl(artworkUrl), 12000));
    m_activeCoverReply = imgReply;

    connect(imgReply, &QNetworkReply::finished, this, [this, imgReply, album]() {
        if (m_activeCoverReply == imgReply) {
            m_activeCoverReply = nullptr;
        }
        imgReply->deleteLater();

        if (!m_fetchingCovers) {
            return;
        }

        if (imgReply->error() == QNetworkReply::NoError) {
            const QByteArray bytes = imgReply->readAll();
            if (bytes.size() >= 512) {
                const QString key = QStringLiteral("%1_%2_%3").arg(album.id).arg(album.artist, album.title);
                const QString savedPath = DatabaseManager::instance().saveCoverThumbnail(key, bytes);
                if (!savedPath.isEmpty()) {
                    // Обновляем БД без полного beginResetModel, чтобы сетка альбомов не прыгала вверх
                    m_ignoreNextDatabaseUpdate = true;
                    const bool updated = DatabaseManager::instance().updateAlbumCover(album.id, savedPath);
                    m_ignoreNextDatabaseUpdate = false;

                    if (updated) {
                        ++m_coverFound;
                        for (int i = 0; i < m_allAlbums.size(); ++i) {
                            if (m_allAlbums[i].id == album.id) {
                                m_allAlbums[i].coverCachePath = savedPath;
                                break;
                            }
                        }
                        for (int i = 0; i < m_filteredAlbums.size(); ++i) {
                            if (m_filteredAlbums[i].id == album.id) {
                                m_filteredAlbums[i].coverCachePath = savedPath;
                                const QModelIndex idx = index(i, 0);
                                emit dataChanged(idx, idx, { CoverUriRole });
                                break;
                            }
                        }
                    }
                }
            }
        }
        processNextCoverFetch();
    });
}
