#include <QtTest>
#include <QTemporaryDir>
#include <QFile>
#include <QSqlQuery>
#include <QSqlError>
#include "databasemanager.h"

/**
 * @brief Автотесты для DatabaseManager:
 * Схема БД, CRUD операций с треками, папками, отпечатками файлов,
 * транзакционная целостность и консолидация библиотеки.
 */
class TestDatabase : public QObject
{
    Q_OBJECT

private slots:
    void initTestCase();
    void cleanupTestCase();
    void init();
    void cleanup();

    void testSchemaCreation();
    void testInsertAndGetTrack();
    void testUpdateTrack();
    void testDeleteTrackViaFolder();
    void testBatchInsertTracks();
    void testFolderTracking();
    void testTrackFingerprints();
    void testConsolidateLibrary();
    void testThreadSafetyBasic();
    void testArtistPhotoManagement();
    void testPlaylistManagement();

private:
    QTemporaryDir m_tempDir;
    QString m_dbPath;
};

void TestDatabase::initTestCase()
{
    QVERIFY(m_tempDir.isValid());
}

void TestDatabase::cleanupTestCase()
{
    DatabaseManager::instance().close();
}

void TestDatabase::init()
{
    DatabaseManager::instance().close();
    static int runIndex = 0;
    m_dbPath = m_tempDir.filePath(QStringLiteral("test_db_%1.sqlite").arg(++runIndex));
    if (QFile::exists(m_dbPath)) {
        QFile::remove(m_dbPath);
    }
    const bool ok = DatabaseManager::instance().init(m_dbPath);
    QVERIFY(ok);
}

void TestDatabase::cleanup()
{
    DatabaseManager::instance().close();
    if (QFile::exists(m_dbPath)) {
        QFile::remove(m_dbPath);
    }
}

void TestDatabase::testSchemaCreation()
{
    QSqlDatabase db = DatabaseManager::instance().getDatabase();
    QVERIFY(db.isOpen());

    const QStringList tables = db.tables();
    QVERIFY(tables.contains(QStringLiteral("tracks")));
    QVERIFY(tables.contains(QStringLiteral("albums")));
    QVERIFY(tables.contains(QStringLiteral("artists")));
    QVERIFY(tables.contains(QStringLiteral("folders")));
    QVERIFY(tables.contains(QStringLiteral("genres")));
}

void TestDatabase::testInsertAndGetTrack()
{
    TrackRecord track;
    track.filePath = QStringLiteral("C:/Music/test_track_1.mp3");
    track.title = QStringLiteral("Test Song");
    track.artist = QStringLiteral("Test Artist");
    track.album = QStringLiteral("Test Album");
    track.durationMs = 185000;
    track.year = 2024;
    track.trackNumber = 1;
    track.fileSize = 4096000;
    track.mtime = 1700000000;

    const int trackId = DatabaseManager::instance().insertOrUpdateTrack(track);
    QVERIFY(trackId > 0);

    const TrackRecord fetched = DatabaseManager::instance().getTrackByPath(track.filePath);
    QCOMPARE(fetched.id, trackId);
    QCOMPARE(fetched.title, track.title);
    QCOMPARE(fetched.artist, track.artist);
    QCOMPARE(fetched.album, track.album);
    QCOMPARE(fetched.durationMs, track.durationMs);
    QCOMPARE(fetched.year, 2024);
}

void TestDatabase::testUpdateTrack()
{
    TrackRecord track;
    track.filePath = QStringLiteral("C:/Music/update_test.mp3");
    track.title = QStringLiteral("Initial Title");
    track.artist = QStringLiteral("Initial Artist");
    track.album = QStringLiteral("Initial Album");
    track.durationMs = 120000;
    track.fileSize = 1000;
    track.mtime = 1000;

    const int id1 = DatabaseManager::instance().insertOrUpdateTrack(track);
    QVERIFY(id1 > 0);

    // Обновляем название и альбом
    track.title = QStringLiteral("Updated Title");
    track.album = QStringLiteral("Updated Album");
    track.durationMs = 125000;

    const int id2 = DatabaseManager::instance().insertOrUpdateTrack(track);
    QCOMPARE(id1, id2); // ID должен остаться тем же

    const TrackRecord fetched = DatabaseManager::instance().getTrackByPath(track.filePath);
    QCOMPARE(fetched.title, QStringLiteral("Updated Title"));
    QCOMPARE(fetched.album, QStringLiteral("Updated Album"));
    QCOMPARE(fetched.durationMs, 125000);
}

void TestDatabase::testDeleteTrackViaFolder()
{
    const QString folderPath = QStringLiteral("C:/Music/SubFolder");
    const int folderId = DatabaseManager::instance().addFolder(folderPath);
    QVERIFY(folderId > 0);

    TrackRecord track;
    track.filePath = folderPath + QStringLiteral("/song.mp3");
    track.title = QStringLiteral("Folder Song");
    track.artist = QStringLiteral("Folder Artist");
    track.album = QStringLiteral("Folder Album");
    track.durationMs = 200000;
    track.fileSize = 2000;
    track.mtime = 2000;

    DatabaseManager::instance().insertOrUpdateTrack(track);

    TrackRecord fetched = DatabaseManager::instance().getTrackByPath(track.filePath);
    QVERIFY(fetched.id > 0);

    // Удаляем папку -> трек должен удалиться
    const bool removed = DatabaseManager::instance().removeFolder(folderId);
    QVERIFY(removed);

    fetched = DatabaseManager::instance().getTrackByPath(track.filePath);
    QCOMPARE(fetched.id, 0); // Не найден
}

void TestDatabase::testBatchInsertTracks()
{
    QList<TrackRecord> batch;
    for (int i = 0; i < 50; ++i) {
        TrackRecord t;
        t.filePath = QStringLiteral("C:/Music/Batch/song_%1.mp3").arg(i);
        t.title = QStringLiteral("Batch Song %1").arg(i);
        t.artist = QStringLiteral("Batch Artist");
        t.album = QStringLiteral("Batch Album");
        t.durationMs = 150000 + i * 1000;
        t.fileSize = 3000000;
        t.mtime = 1710000000 + i;
        batch.append(t);
    }

    const int inserted = DatabaseManager::instance().insertOrUpdateTracksBatch(batch, false);
    QCOMPARE(inserted, 50);

    const QList<TrackRecord> all = DatabaseManager::instance().getAllTracks();
    QCOMPARE(all.size(), 50);

    // Проверяем альбомы и исполнителей
    const QList<AlbumRecord> albums = DatabaseManager::instance().getAllAlbums();
    QCOMPARE(albums.size(), 1);
    QCOMPARE(albums.first().trackCount, 50);

    const QList<ArtistRecord> artists = DatabaseManager::instance().getAllArtists();
    QCOMPARE(artists.size(), 1);
    QCOMPARE(artists.first().trackCount, 50);
}

void TestDatabase::testFolderTracking()
{
    const QString f1 = QStringLiteral("C:/Music/Rock");
    const QString f2 = QStringLiteral("C:/Music/Jazz");

    const int id1 = DatabaseManager::instance().addFolder(f1);
    const int id2 = DatabaseManager::instance().addFolder(f2);
    QVERIFY(id1 > 0);
    QVERIFY(id2 > 0);
    QVERIFY(id1 != id2);

    // Повторное добавление той же папки возвращает существующий ID
    const int id1Repeat = DatabaseManager::instance().addFolder(f1);
    QCOMPARE(id1, id1Repeat);

    const QList<FolderRecord> folders = DatabaseManager::instance().getAllFolders();
    QCOMPARE(folders.size(), 2);
}

void TestDatabase::testTrackFingerprints()
{
    const QString prefix = QStringLiteral("C:/Music/Fingerprint");
    TrackRecord t1;
    t1.filePath = prefix + QStringLiteral("/t1.mp3");
    t1.title = QStringLiteral("T1");
    t1.artist = QStringLiteral("Artist");
    t1.album = QStringLiteral("Album");
    t1.mtime = 5000;
    t1.fileSize = 100000;
    DatabaseManager::instance().insertOrUpdateTrack(t1);

    const QMap<QString, TrackFingerprint> prints = DatabaseManager::instance().getExistingTrackFingerprints(prefix);
    QVERIFY(prints.contains(t1.filePath));
    QCOMPARE(prints.value(t1.filePath).mtime, 5000);
    QCOMPARE(prints.value(t1.filePath).fileSize, 100000);

    // Удаление треков, которых нет в списке путей
    QSet<QString> keep; // Пустой набор -> трек должен удалиться
    DatabaseManager::instance().removeTracksNotInPaths(prefix, keep);

    const QMap<QString, TrackFingerprint> afterPrune = DatabaseManager::instance().getExistingTrackFingerprints(prefix);
    QVERIFY(!afterPrune.contains(t1.filePath));
}

void TestDatabase::testConsolidateLibrary()
{
    // Тест слияния альбомов с одинаковым названием у одного артиста
    TrackRecord t1;
    t1.filePath = QStringLiteral("C:/Music/Consolidate/t1.mp3");
    t1.title = QStringLiteral("Song 1");
    t1.artist = QStringLiteral("Tyler, The Creator");
    t1.album = QStringLiteral("IGOR");
    t1.durationMs = 180000;
    t1.mtime = 100;
    t1.fileSize = 1000;
    DatabaseManager::instance().insertOrUpdateTrack(t1);

    TrackRecord t2;
    t2.filePath = QStringLiteral("C:/Music/Consolidate/t2.mp3");
    t2.title = QStringLiteral("Song 2");
    t2.artist = QStringLiteral("Tyler, The Creator");
    t2.album = QStringLiteral("IGOR");
    t2.durationMs = 210000;
    t2.mtime = 200;
    t2.fileSize = 1000;
    DatabaseManager::instance().insertOrUpdateTrack(t2);

    DatabaseManager::instance().consolidateLibrary();

    const QList<AlbumRecord> albums = DatabaseManager::instance().getAllAlbums();
    QCOMPARE(albums.size(), 1);
    QCOMPARE(albums.first().title, QStringLiteral("IGOR"));
    QCOMPARE(albums.first().trackCount, 2);
}

void TestDatabase::testThreadSafetyBasic()
{
    // Проверка открытия подключений из разных потоков
    QSqlDatabase dbMain = DatabaseManager::instance().getDatabase();
    QVERIFY(dbMain.isOpen());

    QThread *thread = QThread::create([]() {
        QSqlDatabase dbThread = DatabaseManager::instance().getDatabase();
        QVERIFY(dbThread.isOpen());
        QSqlQuery q(dbThread);
        QVERIFY(q.exec(QStringLiteral("SELECT count(*) FROM tracks;")));
    });

    thread->start();
    thread->wait();
    delete thread;
}

void TestDatabase::testArtistPhotoManagement()
{
    TrackRecord t;
    t.filePath = QStringLiteral("C:/Music/test_denzel.mp3");
    t.title = QStringLiteral("SIRENS");
    t.artist = QStringLiteral("Denzel Curry");
    t.album = QStringLiteral("TA13OO");
    t.coverCachePath = QStringLiteral("C:/Covers/album_art.jpg");
    QVERIFY(DatabaseManager::instance().insertOrUpdateTrack(t));

    // До загрузки фото: артист есть в списке без фото
    QList<ArtistRecord> withoutPhotos = DatabaseManager::instance().getArtistsWithoutPhotos();
    QCOMPARE(withoutPhotos.size(), 1);
    QCOMPARE(withoutPhotos.first().name, QStringLiteral("Denzel Curry"));
    const int artistId = withoutPhotos.first().id;
    QVERIFY(artistId > 0);

    // До обновления: coverCachePath берется из альбома/трека
    QList<ArtistRecord> artistsBefore = DatabaseManager::instance().getAllArtists();
    QCOMPARE(artistsBefore.size(), 1);
    QCOMPARE(artistsBefore.first().coverCachePath, QStringLiteral("C:/Covers/album_art.jpg"));
    QVERIFY(artistsBefore.first().photoCachePath.isEmpty());

    // Обновляем фото артиста
    const QString artistPhoto = QStringLiteral("C:/Covers/artist_denzel.jpg");
    QVERIFY(DatabaseManager::instance().updateArtistPhoto(artistId, artistPhoto));

    // Теперь coverCachePath берет фото артиста, а не обложку альбома
    QList<ArtistRecord> artistsAfter = DatabaseManager::instance().getAllArtists();
    QCOMPARE(artistsAfter.size(), 1);
    QCOMPARE(artistsAfter.first().photoCachePath, artistPhoto);
    QCOMPARE(artistsAfter.first().coverCachePath, artistPhoto);

    // Артист больше не значится в списке без фото
    QList<ArtistRecord> withoutPhotosAfter = DatabaseManager::instance().getArtistsWithoutPhotos();
    QCOMPARE(withoutPhotosAfter.size(), 0);
}

void TestDatabase::testPlaylistManagement()
{
    // 1. Создание тестовых треков
    TrackRecord t1, t2, t3;
    t1.filePath = QStringLiteral("C:/Music/t1.mp3");
    t1.title = QStringLiteral("Track One");
    t1.durationMs = 120000;
    t1.coverCachePath = QStringLiteral("C:/Covers/c1.jpg");
    int id1 = DatabaseManager::instance().insertOrUpdateTrack(t1);

    t2.filePath = QStringLiteral("C:/Music/t2.mp3");
    t2.title = QStringLiteral("Track Two");
    t2.durationMs = 180000;
    t2.coverCachePath = QStringLiteral("C:/Covers/c2.jpg");
    int id2 = DatabaseManager::instance().insertOrUpdateTrack(t2);

    t3.filePath = QStringLiteral("C:/Music/t3.mp3");
    t3.title = QStringLiteral("Track Three");
    t3.durationMs = 240000;
    int id3 = DatabaseManager::instance().insertOrUpdateTrack(t3);

    // 2. Создание плейлиста
    int plId = DatabaseManager::instance().createPlaylist(QStringLiteral("My Favorites"));
    QVERIFY(plId > 0);

    // 3. Переименование
    QVERIFY(DatabaseManager::instance().renamePlaylist(plId, QStringLiteral("Chill Beats")));
    PlaylistRecord pl = DatabaseManager::instance().getPlaylist(plId);
    QCOMPARE(pl.name, QStringLiteral("Chill Beats"));

    // 4. Добавление треков
    QVERIFY(DatabaseManager::instance().addTrackToPlaylist(plId, id1));
    QVERIFY(DatabaseManager::instance().addTrackToPlaylist(plId, id2));
    QVERIFY(DatabaseManager::instance().addTrackToPlaylist(plId, id3));

    auto tracks = DatabaseManager::instance().getPlaylistTracks(plId);
    QCOMPARE(tracks.size(), 3);
    QCOMPARE(tracks[0].trackId, id1);
    QCOMPARE(tracks[1].trackId, id2);
    QCOMPARE(tracks[2].trackId, id3);

    // 5. Проверка обложек
    auto covers = DatabaseManager::instance().getPlaylistCovers(plId, 4);
    QCOMPARE(covers.size(), 2); // t1 и t2 имеют обложки

    // 6. Перемещение треков: перемещаем трек 0 на позицию 2
    QVERIFY(DatabaseManager::instance().reorderPlaylistTracks(plId, 0, 2));
    tracks = DatabaseManager::instance().getPlaylistTracks(plId);
    QCOMPARE(tracks[0].trackId, id2);
    QCOMPARE(tracks[1].trackId, id3);
    QCOMPARE(tracks[2].trackId, id1);

    // 7. Перетасовка плейлиста
    QVERIFY(DatabaseManager::instance().shufflePlaylistTracks(plId));
    tracks = DatabaseManager::instance().getPlaylistTracks(plId);
    QCOMPARE(tracks.size(), 3);

    // 8. Удаление трека из плейлиста
    QVERIFY(DatabaseManager::instance().removeTrackFromPlaylist(plId, id3));
    tracks = DatabaseManager::instance().getPlaylistTracks(plId);
    QCOMPARE(tracks.size(), 2);
    QCOMPARE(tracks[0].position, 0);
    QCOMPARE(tracks[1].position, 1);

    // 9. Удаление плейлиста
    QVERIFY(DatabaseManager::instance().deletePlaylist(plId));
    pl = DatabaseManager::instance().getPlaylist(plId);
    QCOMPARE(pl.id, 0);
}

QTEST_MAIN(TestDatabase)
#include "test_database.moc"
