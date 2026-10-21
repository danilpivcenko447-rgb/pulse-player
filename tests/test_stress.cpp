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
    void testLyricsMockNetworkRapidCancellationAndRetry();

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

#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>

class MockReply : public QNetworkReply {
    Q_OBJECT
public:
    MockReply(const QByteArray &data, const QNetworkRequest &request, QObject *parent = nullptr)
        : QNetworkReply(parent), m_data(data)
    {
        setRequest(request);
        setUrl(request.url());
        setOperation(QNetworkAccessManager::GetOperation);
        open(QIODevice::ReadOnly);
        setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
        setAttribute(QNetworkRequest::HttpStatusCodeAttribute, 200);
        QTimer::singleShot(2, this, [this]() {
            if (!isRunning()) return;
            setFinished(true);
            emit readyRead();
            emit finished();
        });
    }

    void abort() override {
        close();
        setError(QNetworkReply::OperationCanceledError, "Aborted");
        emit errorOccurred(QNetworkReply::OperationCanceledError);
        setFinished(true);
        QTimer::singleShot(0, this, [this]() {
            emit finished();
        });
    }

    qint64 bytesAvailable() const override {
        return m_data.size() - m_offset + QNetworkReply::bytesAvailable();
    }

protected:
    qint64 readData(char *data, qint64 maxlen) override {
        const qint64 available = m_data.size() - m_offset;
        const qint64 bytesToRead = qMin(maxlen, available);
        if (bytesToRead <= 0) return 0;
        memcpy(data, m_data.constData() + m_offset, bytesToRead);
        m_offset += bytesToRead;
        return bytesToRead;
    }

private:
    QByteArray m_data;
    qint64 m_offset{0};
};

class MockNetworkManager : public QNetworkAccessManager {
    Q_OBJECT
public:
    explicit MockNetworkManager(QObject *parent = nullptr) : QNetworkAccessManager(parent) {}

protected:
    QNetworkReply *createRequest(Operation op, const QNetworkRequest &request, QIODevice *outgoingData) override {
        Q_UNUSED(op);
        Q_UNUSED(outgoingData);
        const QByteArray dummyJson = "{\"id\":999,\"trackName\":\"Stress Track\",\"artistName\":\"Stress Artist\",\"duration\":180,\"syncedLyrics\":\"[00:01.00]Line 1\\n[00:05.00]Line 2\"}";
        return new MockReply(dummyJson, request, this);
    }
};

void TestStress::testLyricsMockNetworkRapidCancellationAndRetry()
{
    LyricsManager lyricsManager;
    auto *mockNam = new MockNetworkManager(&lyricsManager);
    lyricsManager.setNetworkAccessManager(mockNam);
    lyricsManager.setFetchOnline(true);

    QElapsedTimer timer;
    timer.start();

    // 250 быстрых переключений треков с активным mock-сетевым клиентом
    for (int i = 0; i < 250; ++i) {
        lyricsManager.loadLyricsForTrack(
            QStringLiteral("C:/Music/stress_online_%1.mp3").arg(i),
            QStringLiteral("Artist %1").arg(i % 10),
            QStringLiteral("Title %1").arg(i),
            QStringLiteral("Album %1").arg(i % 5),
            180000
        );

        if (i % 3 == 0) {
            lyricsManager.retrySearch();
        }

        if (i % 4 == 0) {
            lyricsManager.clear();
        }

        if (i % 5 == 0) {
            QCoreApplication::processEvents();
        }
    }

    // Даем завершиться всем отложенным событиям таймеров
    QTest::qWait(50);
    qDebug() << "250 mock network lyrics rapid cancel/retry iterations completed in" << timer.elapsed() << "ms";
    QVERIFY(true);
}

QTEST_MAIN(TestStress)
#include "test_stress.moc"
