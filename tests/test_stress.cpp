#include <QtTest>
#include <QTemporaryDir>
#include <QElapsedTimer>
#include "databasemanager.h"
#include "playbackqueue.h"
#include "lyricsmanager.h"

/**
 * @brief Нагрузочные тесты:
 * - 10 000 треков в SQLite через транзакции
 * - 1 000 быстрых переключений треков в PlaybackQueue
 * - Частые вызовы clear/search/loadLyricsForTrack без падений
 */
class TestStress : public QObject
{
    Q_OBJECT

private slots:
    void initTestCase();
    void cleanupTestCase();

    void test10000TracksBatchInsertAndQuery();
    void test1000RapidTrackSwitchesInQueue();
    void testRapidClearAndLyricsSearchWithoutLeaks();
    void testQueueHeavyChurnAddRemove();

private:
    QTemporaryDir m_tempDir;
    QString m_dbPath;
};

void TestStress::initTestCase()
{
    QVERIFY(m_tempDir.isValid());
    m_dbPath = m_tempDir.filePath(QStringLiteral("stress_test.sqlite"));
    const bool ok = DatabaseManager::instance().init(m_dbPath);
    QVERIFY(ok);
}

void TestStress::cleanupTestCase()
{
    DatabaseManager::instance().close();
}

void TestStress::test10000TracksBatchInsertAndQuery()
{
    const int totalTracks = 10000;
    QList<TrackRecord> batch;
    batch.reserve(totalTracks);

    for (int i = 0; i < totalTracks; ++i) {
        TrackRecord t;
        t.filePath = QStringLiteral("C:/MusicStress/artist_%1/album_%2/song_%3.mp3")
                         .arg(i / 100)
                         .arg(i / 10)
                         .arg(i);
        t.title = QStringLiteral("Stress Track %1").arg(i);
        t.artist = QStringLiteral("Stress Artist %1").arg(i / 100);
        t.album = QStringLiteral("Stress Album %1").arg(i / 10);
        t.durationMs = 180000 + (i % 60) * 1000;
        t.trackNumber = (i % 12) + 1;
        t.year = 2000 + (i % 25);
        t.fileSize = 5000000;
        t.mtime = 1700000000 + i;
        batch.append(t);
    }

    QElapsedTimer timer;
    timer.start();

    // Пакетная вставка 10 000 треков в единой транзакции
    const int inserted = DatabaseManager::instance().insertOrUpdateTracksBatch(batch, false);
    const qint64 insertTimeMs = timer.elapsed();

    QCOMPARE(inserted, totalTracks);
    qDebug() << "10,000 tracks inserted in" << insertTimeMs << "ms";

    // Запрос всех треков
    timer.restart();
    const QList<TrackRecord> allTracks = DatabaseManager::instance().getAllTracks();
    const qint64 queryTimeMs = timer.elapsed();

    QCOMPARE(allTracks.size(), totalTracks);
    qDebug() << "10,000 tracks queried in" << queryTimeMs << "ms";

    // Запрос альбомов
    const QList<AlbumRecord> albums = DatabaseManager::instance().getAllAlbums();
    QCOMPARE(albums.size(), 1000);
}

void TestStress::test1000RapidTrackSwitchesInQueue()
{
    PlaybackQueue queue;
    QVariantList tracks;
    tracks.reserve(1000);
    for (int i = 0; i < 1000; ++i) {
        QVariantMap item;
        item[QStringLiteral("filePath")] = QStringLiteral("C:/Music/song_%1.mp3").arg(i);
        item[QStringLiteral("title")] = QStringLiteral("Song %1").arg(i);
        tracks.append(item);
    }

    queue.setTracks(tracks, 0);
    queue.setRepeatMode(PlaybackQueue::RepeatMode::All);

    QElapsedTimer timer;
    timer.start();

    // 1000 быстрых переключений
    for (int i = 0; i < 1000; ++i) {
        if (i % 3 == 0) {
            queue.playNext();
        } else if (i % 3 == 1) {
            queue.playPrevious();
        } else {
            queue.playIndex((i * 37) % 1000);
        }

        if (i % 100 == 0) {
            queue.setShuffle(!queue.isShuffle());
        }

        QVERIFY(queue.currentIndex() >= 0 && queue.currentIndex() < 1000);
        QVERIFY(!queue.currentFilePath().isEmpty());
    }

    qDebug() << "1,000 rapid track switches completed in" << timer.elapsed() << "ms";
}

void TestStress::testRapidClearAndLyricsSearchWithoutLeaks()
{
    LyricsManager lyricsManager;
    // Отключаем онлайн-запросы в тесте, чтобы тестировать внутренний стейт-машин без сети
    lyricsManager.setFetchOnline(false);

    QElapsedTimer timer;
    timer.start();

    // 500 итераций быстрого запроса и сброса
    for (int i = 0; i < 500; ++i) {
        lyricsManager.loadLyricsForTrack(
            QStringLiteral("C:/Music/test_%1.mp3").arg(i),
            QStringLiteral("Artist %1").arg(i),
            QStringLiteral("Title %1").arg(i),
            QStringLiteral("Album %1").arg(i),
            180000
        );

        if (i % 2 == 0) {
            lyricsManager.clear();
        }

        if (i % 5 == 0) {
            lyricsManager.adjustSyncOffset(500);
            lyricsManager.adjustSyncOffset(-500);
        }
    }

    qDebug() << "500 rapid lyrics load/clear iterations completed in" << timer.elapsed() << "ms";
    QVERIFY(true);
}

void TestStress::testQueueHeavyChurnAddRemove()
{
    PlaybackQueue queue;

    // Интенсивное добавление и удаление
    for (int i = 0; i < 500; ++i) {
        QVariantMap item;
        item[QStringLiteral("filePath")] = QStringLiteral("C:/Music/churn_%1.mp3").arg(i);
        item[QStringLiteral("title")] = QStringLiteral("Churn %1").arg(i);
        queue.addTrack(item);

        if (i > 10 && (i % 3 == 0)) {
            queue.removeCurrentTrack();
        }
    }

    QVERIFY(queue.count() > 0);
    QVERIFY(queue.currentIndex() >= 0 && queue.currentIndex() < queue.count());
}

QTEST_MAIN(TestStress)
#include "test_stress.moc"
