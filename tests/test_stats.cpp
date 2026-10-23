#include <QtTest>
#include <QTemporaryDir>
#include <QDateTime>
#include "databasemanager.h"
#include "statsmanager.h"

/**
 * @brief Автотесты для учёта прослушиваний, правил засчёта, оценок и статистики.
 */
class TestStats : public QObject
{
    Q_OBJECT

private slots:
    void initTestCase();
    void cleanupTestCase();
    void init();
    void cleanup();

    void testPlaybackThresholdCalculation();
    void testTrackRatingsLikeAndDislike();
    void testPlayRecordingAndSummary();
    void testPeriodCutoffFiltering();
    void testStreakDaysCalculation();
    void testUnplayedMusicCount();
    void testClearPlaybackHistory();
    void testStatsManagerPeriodSwitch();

private:
    QTemporaryDir m_tempDir;
    QString m_dbPath;
    int m_testTrack1Id{0};
    int m_testTrack2Id{0};
    int m_shortTrackId{0};
};

void TestStats::initTestCase()
{
    QVERIFY(m_tempDir.isValid());
}

void TestStats::cleanupTestCase()
{
    DatabaseManager::instance().close();
}

void TestStats::init()
{
    DatabaseManager::instance().close();
    static int run = 0;
    m_dbPath = m_tempDir.filePath(QStringLiteral("test_stats_%1.sqlite").arg(++run));
    QVERIFY(DatabaseManager::instance().init(m_dbPath));

    // Создаем несколько тестовых треков
    TrackRecord t1;
    t1.filePath = QStringLiteral("C:/Music/test_long.mp3");
    t1.title = QStringLiteral("Long Track");
    t1.artist = QStringLiteral("Artist A");
    t1.album = QStringLiteral("Album A");
    t1.durationMs = 240000; // 4 мин (порог засчёта = 30 сек)
    DatabaseManager::instance().insertOrUpdateTrack(t1);
    m_testTrack1Id = DatabaseManager::instance().getTrackByPath(t1.filePath).id;

    TrackRecord t2;
    t2.filePath = QStringLiteral("C:/Music/test_mid.mp3");
    t2.title = QStringLiteral("Mid Track");
    t2.artist = QStringLiteral("Artist B");
    t2.album = QStringLiteral("Album B");
    t2.durationMs = 180000; // 3 мин (порог засчёта = 30 сек)
    DatabaseManager::instance().insertOrUpdateTrack(t2);
    m_testTrack2Id = DatabaseManager::instance().getTrackByPath(t2.filePath).id;

    TrackRecord t3;
    t3.filePath = QStringLiteral("C:/Music/test_short.mp3");
    t3.title = QStringLiteral("Short Intro");
    t3.artist = QStringLiteral("Artist A");
    t3.album = QStringLiteral("Album A");
    t3.durationMs = 20000; // 20 сек (порог засчёта 50% = 10 сек)
    DatabaseManager::instance().insertOrUpdateTrack(t3);
    m_shortTrackId = DatabaseManager::instance().getTrackByPath(t3.filePath).id;

    QVERIFY(m_testTrack1Id > 0);
    QVERIFY(m_testTrack2Id > 0);
    QVERIFY(m_shortTrackId > 0);
    QVERIFY(m_testTrack1Id != m_testTrack2Id);
    QVERIFY(m_testTrack2Id != m_shortTrackId);
}

void TestStats::cleanup()
{
    DatabaseManager::instance().close();
    if (QFile::exists(m_dbPath)) {
        QFile::remove(m_dbPath);
    }
}

void TestStats::testPlaybackThresholdCalculation()
{
    // Правило: трек играл не менее 30 секунд или не менее 50% длительности (что наступит раньше)
    auto calcThreshold = [](qint64 durationMs) -> qint64 {
        return std::min<qint64>(30000, durationMs > 0 ? (durationMs / 2) : 30000);
    };

    // Длинный трек (240 сек) -> порог 30 сек
    QCOMPARE(calcThreshold(240000), 30000);

    // Трек 50 сек -> 50% = 25 сек (< 30 сек) -> порог 25 сек
    QCOMPARE(calcThreshold(50000), 25000);

    // Короткий трек 20 сек -> 50% = 10 сек -> порог 10 сек
    QCOMPARE(calcThreshold(20000), 10000);

    // Трек 60 сек -> 50% = 30 сек -> порог 30 сек
    QCOMPARE(calcThreshold(60000), 30000);
}

void TestStats::testTrackRatingsLikeAndDislike()
{
    // По умолчанию 0
    QCOMPARE(DatabaseManager::instance().getTrackRating(m_testTrack1Id), 0);

    // Выставляем Like (+1)
    QVERIFY(DatabaseManager::instance().setTrackRating(m_testTrack1Id, 1));
    QCOMPARE(DatabaseManager::instance().getTrackRating(m_testTrack1Id), 1);

    TrackRecord tr = DatabaseManager::instance().getTrackByPath(QStringLiteral("C:/Music/test_long.mp3"));
    QCOMPARE(tr.rating, 1);

    // Выставляем Dislike (-1)
    QVERIFY(DatabaseManager::instance().setTrackRating(m_testTrack1Id, -1));
    QCOMPARE(DatabaseManager::instance().getTrackRating(m_testTrack1Id), -1);

    // Сбрасываем в 0 (нейтрально)
    QVERIFY(DatabaseManager::instance().setTrackRating(m_testTrack1Id, 0));
    QCOMPARE(DatabaseManager::instance().getTrackRating(m_testTrack1Id), 0);
}

void TestStats::testPlayRecordingAndSummary()
{
    const qint64 now = QDateTime::currentSecsSinceEpoch();

    // 1. Засчитанное прослушивание трека 1 (играл 45 секунд)
    PlayRecord p1;
    p1.trackId = m_testTrack1Id;
    p1.startedAt = now - 3600;
    p1.listenedMs = 45000;
    p1.completed = true;
    p1.skipped = false;
    QVERIFY(DatabaseManager::instance().recordPlay(p1));

    // 2. Пропущенный трек 2 (играл 12 секунд при пороге 30 сек)
    PlayRecord p2;
    p2.trackId = m_testTrack2Id;
    p2.startedAt = now - 1800;
    p2.listenedMs = 12000;
    p2.completed = false;
    p2.skipped = true;
    QVERIFY(DatabaseManager::instance().recordPlay(p2));

    // 3. Засчитанное прослушивание короткого трека 3 (играл 11 секунд при пороге 10 сек)
    PlayRecord p3;
    p3.trackId = m_shortTrackId;
    p3.startedAt = now - 600;
    p3.listenedMs = 11000;
    p3.completed = true;
    p3.skipped = false;
    QVERIFY(DatabaseManager::instance().recordPlay(p3));

    // Проверяем общую сводку
    StatsSummary sum = DatabaseManager::instance().getStatsSummary(7);
    QCOMPARE(sum.totalListenedMs, 45000 + 12000 + 11000);
    QCOMPARE(sum.completedPlays, 2);
    QCOMPARE(sum.skippedPlays, 1);

    // Топ треки
    QVariantList topTracks = DatabaseManager::instance().getTopTracks(7, 10);
    QCOMPARE(topTracks.size(), 2); // Только completed треки
    QCOMPARE(topTracks.first().toMap().value(QStringLiteral("id")).toInt(), m_testTrack1Id);

    // Топ артисты
    QVariantList topArtists = DatabaseManager::instance().getTopArtists(7, 10);
    QVERIFY(!topArtists.isEmpty());
    QVERIFY(topArtists.first().toMap().contains(QStringLiteral("coverUri")));

    // Топ альбомы
    QVariantList topAlbums = DatabaseManager::instance().getTopAlbums(7, 10);
    QVERIFY(!topAlbums.isEmpty());
}

void TestStats::testPeriodCutoffFiltering()
{
    const qint64 now = QDateTime::currentSecsSinceEpoch();

    // Старая запись: 40 дней назад
    PlayRecord oldPlay;
    oldPlay.trackId = m_testTrack1Id;
    oldPlay.startedAt = now - 40 * 86400;
    oldPlay.listenedMs = 50000;
    oldPlay.completed = true;
    oldPlay.skipped = false;
    QVERIFY(DatabaseManager::instance().recordPlay(oldPlay));

    // Свежая запись: сегодня
    PlayRecord newPlay;
    newPlay.trackId = m_testTrack2Id;
    newPlay.startedAt = now - 3600;
    newPlay.listenedMs = 40000;
    newPlay.completed = true;
    newPlay.skipped = false;
    QVERIFY(DatabaseManager::instance().recordPlay(newPlay));

    // За 7 дней: только новая запись
    StatsSummary sum7 = DatabaseManager::instance().getStatsSummary(7);
    QCOMPARE(sum7.completedPlays, 1);
    QCOMPARE(sum7.totalListenedMs, 40000);

    // За 30 дней: тоже только новая запись
    StatsSummary sum30 = DatabaseManager::instance().getStatsSummary(30);
    QCOMPARE(sum30.completedPlays, 1);
    QCOMPARE(sum30.totalListenedMs, 40000);

    // За всё время (period = 0): обе записи
    StatsSummary sumAll = DatabaseManager::instance().getStatsSummary(0);
    QCOMPARE(sumAll.completedPlays, 2);
    QCOMPARE(sumAll.totalListenedMs, 90000);
}

void TestStats::testStreakDaysCalculation()
{
    const QDate today = QDate::currentDate();

    // Слушали сегодня, вчера и позавчера (серия 3 дня)
    for (int daysAgo : {0, 1, 2}) {
        PlayRecord p;
        p.trackId = m_testTrack1Id;
        p.startedAt = QDateTime(today.addDays(-daysAgo).startOfDay().addSecs(3600)).toSecsSinceEpoch();
        p.listenedMs = 40000;
        p.completed = true;
        p.skipped = false;
        DatabaseManager::instance().recordPlay(p);
    }

    StatsSummary sum = DatabaseManager::instance().getStatsSummary(7);
    QCOMPARE(sum.streakDays, 3);
}

void TestStats::testUnplayedMusicCount()
{
    // В базе 3 трека. Ни один ещё не слушался (completed = 0)
    StatsSummary sum = DatabaseManager::instance().getStatsSummary(0);
    QCOMPARE(sum.unplayedTracksCount, 3);

    // Слушаем трек 1
    PlayRecord p;
    p.trackId = m_testTrack1Id;
    p.startedAt = QDateTime::currentSecsSinceEpoch();
    p.listenedMs = 35000;
    p.completed = true;
    DatabaseManager::instance().recordPlay(p);

    // Теперь не слушались только 2 трека
    sum = DatabaseManager::instance().getStatsSummary(0);
    QCOMPARE(sum.unplayedTracksCount, 2);
}

void TestStats::testClearPlaybackHistory()
{
    PlayRecord p;
    p.trackId = m_testTrack1Id;
    p.startedAt = QDateTime::currentSecsSinceEpoch();
    p.listenedMs = 50000;
    p.completed = true;
    DatabaseManager::instance().recordPlay(p);

    StatsSummary sumBefore = DatabaseManager::instance().getStatsSummary(0);
    QCOMPARE(sumBefore.completedPlays, 1);

    // Очистка
    QVERIFY(DatabaseManager::instance().clearPlaybackHistory());

    StatsSummary sumAfter = DatabaseManager::instance().getStatsSummary(0);
    QCOMPARE(sumAfter.completedPlays, 0);
    QCOMPARE(sumAfter.totalListenedMs, 0);
}

void TestStats::testStatsManagerPeriodSwitch()
{
    StatsManager sm;
    QCOMPARE(sm.period(), 7);
    QCOMPARE(sm.periodTitle(), QStringLiteral("За 7 дней"));

    sm.setPeriod(30);
    QCOMPARE(sm.period(), 30);
    QCOMPARE(sm.periodTitle(), QStringLiteral("За 30 дней"));

    sm.setPeriod(0);
    QCOMPARE(sm.period(), 0);
    QCOMPARE(sm.periodTitle(), QStringLiteral("За всё время"));
}

QTEST_MAIN(TestStats)
#include "test_stats.moc"
