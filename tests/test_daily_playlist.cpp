#include <QtTest>
#include <QCoreApplication>
#include <QTemporaryDir>
#include <QFile>
#include "databasemanager.h"
#include "dailyplaylistgenerator.h"

class TestDailyPlaylist : public QObject {
    Q_OBJECT

private slots:
    void initTestCase();
    void cleanupTestCase();
    void init();
    void cleanup();

    void testDeterminism();
    void testDislikeExclusion();
    void testDiversityLimit();
    void testLowHistoryFallback();
    void testCooldownExclusion();

private:
    QTemporaryDir m_tempDir;
    QString m_dbPath;

    void populateSampleTracks(int count, const QString &artistPrefix = QStringLiteral("Artist_"));
};

void TestDailyPlaylist::initTestCase()
{
    QVERIFY(m_tempDir.isValid());
}

void TestDailyPlaylist::cleanupTestCase()
{
}

void TestDailyPlaylist::init()
{
    m_dbPath = m_tempDir.path() + QStringLiteral("/test_playlist.db");
    QFile::remove(m_dbPath);
    QVERIFY(DatabaseManager::instance().init(m_dbPath));
}

void TestDailyPlaylist::cleanup()
{
    DatabaseManager::instance().close();
    QFile::remove(m_dbPath);
}

void TestDailyPlaylist::populateSampleTracks(int count, const QString &artistPrefix)
{
    for (int i = 1; i <= count; ++i) {
        TrackRecord t;
        t.filePath = QStringLiteral("/test/music/track_%1.mp3").arg(i);
        t.title = QStringLiteral("Track %1").arg(i);
        t.artist = QStringLiteral("%1%2").arg(artistPrefix).arg((i % 10) + 1);
        t.album = QStringLiteral("Album %1").arg((i % 5) + 1);
        t.genre = QStringLiteral("Rock");
        t.durationMs = 180000;
        DatabaseManager::instance().insertOrUpdateTrack(t);
    }
}

void TestDailyPlaylist::testDeterminism()
{
    populateSampleTracks(30);

    DailyPlaylistConfig config;
    config.playlistSize = 15;

    const QDate today(2026, 10, 21);

    auto result1 = DailyPlaylistGenerator::generate(DatabaseManager::instance(), today, config);
    auto result2 = DailyPlaylistGenerator::generate(DatabaseManager::instance(), today, config);

    QCOMPARE(result1.size(), result2.size());
    QVERIFY(result1.size() > 0);

    // При одинаковой дате состав и порядок треков должны быть строго идентичны
    for (int i = 0; i < result1.size(); ++i) {
        QCOMPARE(result1[i].first, result2[i].first);
        QCOMPARE(result1[i].second, result2[i].second);
    }
}

void TestDailyPlaylist::testDislikeExclusion()
{
    populateSampleTracks(20);

    // Поставим дизлайк первым трем трекам
    auto allTracks = DatabaseManager::instance().getAllTracks();
    QVERIFY(allTracks.size() >= 5);

    const int dislikedId1 = allTracks[0].id;
    const int dislikedId2 = allTracks[1].id;
    const int dislikedId3 = allTracks[2].id;

    DatabaseManager::instance().setTrackRating(dislikedId1, -1);
    DatabaseManager::instance().setTrackRating(dislikedId2, -1);
    DatabaseManager::instance().setTrackRating(dislikedId3, -1);

    // Добавим им много прослушиваний, чтобы проверить, что дизлайк отсекает даже часто слушаемые треки
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    for (int i = 0; i < 50; ++i) {
        PlayRecord p;
        p.trackId = dislikedId1;
        p.startedAt = now - i * 3600;
        p.listenedMs = 180000;
        p.completed = true;
        DatabaseManager::instance().recordPlay(p);
    }

    DailyPlaylistConfig config;
    config.playlistSize = 15;

    auto result = DailyPlaylistGenerator::generate(DatabaseManager::instance(), QDate(2026, 10, 21), config);
    for (const auto &pair : result) {
        QVERIFY(pair.first != dislikedId1);
        QVERIFY(pair.first != dislikedId2);
        QVERIFY(pair.first != dislikedId3);
    }
}

void TestDailyPlaylist::testDiversityLimit()
{
    // Создаем 10 треков одного исполнителя "SoloArtist"
    for (int i = 1; i <= 10; ++i) {
        TrackRecord t;
        t.filePath = QStringLiteral("/test/music/solo_%1.mp3").arg(i);
        t.title = QStringLiteral("Solo Song %1").arg(i);
        t.artist = QStringLiteral("SoloArtist");
        t.album = QStringLiteral("Solo Album");
        t.durationMs = 200000;
        DatabaseManager::instance().insertOrUpdateTrack(t);
    }

    // И еще 20 треков других исполнителей
    for (int i = 1; i <= 20; ++i) {
        TrackRecord t;
        t.filePath = QStringLiteral("/test/music/other_%1.mp3").arg(i);
        t.title = QStringLiteral("Other Song %1").arg(i);
        t.artist = QStringLiteral("OtherArtist_%1").arg(i);
        t.album = QStringLiteral("Other Album");
        t.durationMs = 200000;
        DatabaseManager::instance().insertOrUpdateTrack(t);
    }

    DailyPlaylistConfig config;
    config.playlistSize = 20;
    config.maxTracksPerArtist = 2; // Не более 2 треков на артиста

    auto result = DailyPlaylistGenerator::generate(DatabaseManager::instance(), QDate(2026, 10, 21), config);
    QVERIFY(result.size() >= 15);

    int soloArtistCount = 0;
    auto allTracks = DatabaseManager::instance().getAllTracks();
    QMap<int, QString> trackArtistMap;
    for (const auto &tr : allTracks) {
        trackArtistMap[tr.id] = tr.artist;
    }

    for (const auto &pair : result) {
        if (trackArtistMap.value(pair.first) == QStringLiteral("SoloArtist")) {
            soloArtistCount++;
        }
    }

    // Должно быть не более 2 треков от SoloArtist
    QVERIFY(soloArtistCount <= config.maxTracksPerArtist);
}

void TestDailyPlaylist::testLowHistoryFallback()
{
    populateSampleTracks(25);

    // Добавляем всего 5 прослушиваний (< 100)
    auto allTracks = DatabaseManager::instance().getAllTracks();
    QVERIFY(allTracks.size() >= 5);

    // Поставим одному треку лайк
    const int likedId = allTracks[4].id;
    DatabaseManager::instance().setTrackRating(likedId, 1);

    const qint64 now = QDateTime::currentSecsSinceEpoch();
    for (int i = 0; i < 5; ++i) {
        PlayRecord p;
        p.trackId = allTracks[i].id;
        p.startedAt = now - i * 3600;
        p.listenedMs = 180000;
        p.completed = true;
        DatabaseManager::instance().recordPlay(p);
    }

    DailyPlaylistConfig config;
    config.playlistSize = 10;
    config.minHistoryThreshold = 100;

    auto result = DailyPlaylistGenerator::generate(DatabaseManager::instance(), QDate(2026, 10, 21), config);
    // Должен набрать 10 треков, используя добор из библиотеки
    QCOMPARE(result.size(), 10);

    bool foundLiked = false;
    for (const auto &pair : result) {
        if (pair.first == likedId) {
            foundLiked = true;
            QCOMPARE(pair.second, QStringLiteral("Любимое"));
        }
    }
    QVERIFY(foundLiked);
}

void TestDailyPlaylist::testCooldownExclusion()
{
    populateSampleTracks(40);

    DailyPlaylistConfig config;
    config.playlistSize = 10;
    config.cooldownDays = 3;

    const QString todayStr = QDate(2026, 10, 21).toString(QStringLiteral("yyyy-MM-dd"));
    auto resultDay1 = DailyPlaylistGenerator::generate(DatabaseManager::instance(), QDate(2026, 10, 21), config);
    QCOMPARE(resultDay1.size(), 10);

    // Фиксируем историю за сегодня
    QList<int> day1TrackIds;
    for (const auto &pair : resultDay1) {
        day1TrackIds.append(pair.first);
    }
    DatabaseManager::instance().recordDailyPlaylistHistory(day1TrackIds, todayStr);

    // Генерируем на следующий день
    auto resultDay2 = DailyPlaylistGenerator::generate(DatabaseManager::instance(), QDate(2026, 10, 22), config);
    QCOMPARE(resultDay2.size(), 10);

    // Треки из Day1 не должны попасть в Day2, так как cooldownDays = 3
    for (const auto &pair : resultDay2) {
        QVERIFY(!day1TrackIds.contains(pair.first));
    }
}

QTEST_MAIN(TestDailyPlaylist)
#include "test_daily_playlist.moc"
