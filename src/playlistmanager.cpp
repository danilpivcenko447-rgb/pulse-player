#include "playlistmanager.h"
#include "audioplayer.h"
#include <QFileInfo>
#include <QDate>
#include <QRandomGenerator>
#include <QFile>
#include <QTextStream>
#include <QDir>
#include <QStringConverter>
#include <tag.h>
#include <fileref.h>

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
        map[QStringLiteral("totalDurationMs")] = p.totalDurationMs;
        map[QStringLiteral("durationFormatted")] = formatDuration(p.totalDurationMs);

        const auto covers = DatabaseManager::instance().getPlaylistCovers(p.id, 4);
        QVariantList coversList;
        for (const auto &c : covers) {
            coversList.append(c);
        }
        map[QStringLiteral("covers")] = coversList;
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
    player->play();
}

void PlaylistManager::playTrackAt(int index, AudioPlayer *player)
{
    if (!player || index < 0 || index >= m_dailyTracks.size()) return;
    player->setQueue(m_dailyTracks, index);
    player->play();
}

void PlaylistManager::shuffleDailyPlaylist(AudioPlayer *player)
{
    if (!player || m_dailyTracks.isEmpty()) return;
    player->setShuffle(true);
    player->setQueue(m_dailyTracks, 0);
    player->play();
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

bool PlaylistManager::renamePlaylist(int playlistId, const QString &newName)
{
    const bool ok = DatabaseManager::instance().renamePlaylist(playlistId, newName);
    if (ok) {
        emit playlistsChanged();
    }
    return ok;
}

bool PlaylistManager::removeTrackFromPlaylist(int playlistId, int trackId, int position)
{
    const bool ok = DatabaseManager::instance().removeTrackFromPlaylist(playlistId, trackId, position);
    if (ok) {
        emit playlistsChanged();
    }
    return ok;
}

bool PlaylistManager::moveTrackInPlaylist(int playlistId, int fromIndex, int toIndex)
{
    const bool ok = DatabaseManager::instance().reorderPlaylistTracks(playlistId, fromIndex, toIndex);
    if (ok) {
        emit playlistsChanged();
    }
    return ok;
}

bool PlaylistManager::shufflePlaylistTracks(int playlistId)
{
    const bool ok = DatabaseManager::instance().shufflePlaylistTracks(playlistId);
    if (ok) {
        emit playlistsChanged();
    }
    return ok;
}

void PlaylistManager::playPlaylist(int playlistId, AudioPlayer *player, int startIndex)
{
    if (!player) return;
    const QVariantList tracks = getPlaylistTracks(playlistId);
    if (tracks.isEmpty()) return;
    int idx = qBound(0, startIndex, tracks.size() - 1);
    player->setQueue(tracks, idx);
    player->play();
}

void PlaylistManager::shufflePlayPlaylist(int playlistId, AudioPlayer *player)
{
    if (!player) return;
    const QVariantList tracks = getPlaylistTracks(playlistId);
    if (tracks.isEmpty()) return;
    player->setShuffle(true);
    player->setQueue(tracks, 0);
    player->play();
}

QVariantMap PlaylistManager::getPlaylistDetails(int playlistId) const
{
    QVariantMap map;
    const auto p = DatabaseManager::instance().getPlaylist(playlistId);
    if (p.id <= 0) return map;
    map[QStringLiteral("id")] = p.id;
    map[QStringLiteral("name")] = p.name;
    map[QStringLiteral("createdAt")] = p.createdAt;
    map[QStringLiteral("trackCount")] = p.trackCount;
    map[QStringLiteral("totalDurationMs")] = p.totalDurationMs;
    map[QStringLiteral("durationFormatted")] = formatDuration(p.totalDurationMs);
    const auto covers = DatabaseManager::instance().getPlaylistCovers(p.id, 4);
    QVariantList coversList;
    for (const auto &c : covers) coversList.append(c);
    map[QStringLiteral("covers")] = coversList;
    return map;
}

QVariantList PlaylistManager::getPlaylistCovers(int playlistId) const
{
    const auto covers = DatabaseManager::instance().getPlaylistCovers(playlistId, 4);
    QVariantList list;
    for (const auto &c : covers) list.append(c);
    return list;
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

bool PlaylistManager::exportPlaylistToM3u(int playlistId, const QUrl &fileUrl)
{
    QString localPath = fileUrl.isLocalFile() ? fileUrl.toLocalFile() : fileUrl.toString();
    if (localPath.isEmpty()) {
        return false;
    }

    QFile file(localPath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text | QIODevice::Truncate)) {
        qWarning() << "Failed to open M3U file for writing:" << localPath;
        return false;
    }

    QTextStream out(&file);
    out.setEncoding(QStringConverter::Utf8);
    out << "#EXTM3U\n";

    const auto items = DatabaseManager::instance().getPlaylistTracks(playlistId);
    for (const auto &item : items) {
        const TrackRecord &t = item.track;
        const int sec = static_cast<int>(t.durationMs / 1000);
        const QString artist = t.artist.isEmpty() ? QStringLiteral("Unknown") : t.artist;
        const QString title = t.title.isEmpty() ? QFileInfo(t.filePath).completeBaseName() : t.title;
        out << QStringLiteral("#EXTINF:%1,%2 - %3\n").arg(sec).arg(artist, title);
        out << QDir::toNativeSeparators(t.filePath) << "\n";
    }

    file.close();
    return true;
}

int PlaylistManager::importPlaylistFromM3u(const QUrl &fileUrl)
{
    QString localPath = fileUrl.isLocalFile() ? fileUrl.toLocalFile() : fileUrl.toString();
    if (localPath.isEmpty() || !QFile::exists(localPath)) {
        return -1;
    }

    QFile file(localPath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        qWarning() << "Failed to open M3U file for reading:" << localPath;
        return -1;
    }

    const QFileInfo playlistFileInfo(localPath);
    const QDir playlistDir = playlistFileInfo.dir();
    QString playlistName = playlistFileInfo.completeBaseName();
    if (playlistName.isEmpty()) {
        playlistName = QStringLiteral("Импортированный плейлист");
    }

    const int playlistId = DatabaseManager::instance().createPlaylist(playlistName, false);
    if (playlistId <= 0) {
        return -1;
    }

    QTextStream in(&file);
    in.setEncoding(QStringConverter::Utf8);

    QList<int> tracksToInsert;
    while (!in.atEnd()) {
        QString line = in.readLine().trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#'))) {
            continue;
        }

        // line - это путь к треку (абсолютный или относительный к плейлисту)
        QString trackPath = line;
        if (QFileInfo(trackPath).isRelative()) {
            trackPath = playlistDir.absoluteFilePath(trackPath);
        }
        trackPath = QDir::cleanPath(trackPath);

        if (!QFile::exists(trackPath)) {
            continue;
        }

        TrackRecord tr = DatabaseManager::instance().getTrackByPath(trackPath);
        if (tr.id <= 0) {
            tr.filePath = trackPath;
            const std::wstring widePath = QDir::toNativeSeparators(trackPath).toStdWString();
            TagLib::FileName tagFileName(widePath.c_str());
            TagLib::FileRef fileRef(tagFileName);
            if (!fileRef.isNull()) {
                if (fileRef.tag()) {
                    TagLib::Tag *tag = fileRef.tag();
                    tr.title = QString::fromStdWString(tag->title().toWString()).trimmed();
                    tr.artist = QString::fromStdWString(tag->artist().toWString()).trimmed();
                    tr.album = QString::fromStdWString(tag->album().toWString()).trimmed();
                    tr.year = static_cast<int>(tag->year());
                    tr.trackNumber = static_cast<int>(tag->track());
                }
                if (fileRef.audioProperties()) {
                    tr.durationMs = fileRef.audioProperties()->lengthInMilliseconds();
                }
            }
            if (tr.title.isEmpty()) {
                tr.title = QFileInfo(trackPath).completeBaseName();
            }
            tr.id = DatabaseManager::instance().insertOrUpdateTrack(tr);
        }

        if (tr.id > 0) {
            tracksToInsert.append(tr.id);
        }
    }

    if (!tracksToInsert.isEmpty()) {
        DatabaseManager::instance().addTracksToPlaylist(playlistId, tracksToInsert);
    }

    file.close();
    emit playlistsChanged();
    return playlistId;
}
