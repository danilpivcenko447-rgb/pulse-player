#include <QtTest>
#include "playbackqueue.h"

/**
 * @brief Автотесты для PlaybackQueue:
 * Навигация, режимы повтора (Off, All, One), перемешивание (Shuffle),
 * и безопасное удаление треков в различных сценариях.
 */
class TestQueue : public QObject
{
    Q_OBJECT

private slots:
    void testEmptyQueue();
    void testSequentialPlayback();
    void testRepeatModes();
    void testShufflePreservesCurrentTrack();
    void testShuffleContainsAllIndices();
    void testSafeTrackRemovalBeforeCurrent();
    void testSafeTrackRemovalAfterCurrent();
    void testSafeTrackRemovalCurrentMiddle();
    void testSafeTrackRemovalCurrentLast();
    void testSafeTrackRemovalSingleItem();
    void testSafeTrackRemovalInvalidIndex();
    void testSafeRemovalWhileShuffled();
    void testDisplayTracksShuffled();
    void testPlayAndRemoveDisplayIndex();
    void testMoveTrack();
    void testMoveDisplayIndexShuffled();

private:
    QVariantList createSampleTracks(int count);
};

QVariantList TestQueue::createSampleTracks(int count)
{
    QVariantList list;
    for (int i = 0; i < count; ++i) {
        QVariantMap item;
        item[QStringLiteral("filePath")] = QStringLiteral("C:/Music/track_%1.mp3").arg(i);
        item[QStringLiteral("title")] = QStringLiteral("Title %1").arg(i);
        item[QStringLiteral("artist")] = QStringLiteral("Artist");
        list.append(item);
    }
    return list;
}

void TestQueue::testEmptyQueue()
{
    PlaybackQueue queue;
    QCOMPARE(queue.count(), 0);
    QVERIFY(queue.isEmpty());
    QCOMPARE(queue.currentIndex(), -1);
    QVERIFY(!queue.playNext());
    QVERIFY(!queue.playPrevious());
    QVERIFY(!queue.removeTrack(0));
    QVERIFY(!queue.removeCurrentTrack());
}

void TestQueue::testSequentialPlayback()
{
    PlaybackQueue queue;
    queue.setTracks(createSampleTracks(3), 0);

    QCOMPARE(queue.count(), 3);
    QCOMPARE(queue.currentIndex(), 0);

    // 0 -> 1
    QVERIFY(queue.playNext());
    QCOMPARE(queue.currentIndex(), 1);

    // 1 -> 2
    QVERIFY(queue.playNext());
    QCOMPARE(queue.currentIndex(), 2);

    // На конце очереди при RepeatMode::Off
    QVERIFY(!queue.playNext());
    QCOMPARE(queue.currentIndex(), 2);

    // 2 -> 1
    QVERIFY(queue.playPrevious());
    QCOMPARE(queue.currentIndex(), 1);

    // 1 -> 0
    QVERIFY(queue.playPrevious());
    QCOMPARE(queue.currentIndex(), 0);
}

void TestQueue::testRepeatModes()
{
    PlaybackQueue queue;
    queue.setTracks(createSampleTracks(3), 2); // Старт с последнего трека (2)

    // 1. RepeatMode::Off - остановка
    queue.setRepeatMode(PlaybackQueue::RepeatMode::Off);
    QVERIFY(!queue.playNext());
    QCOMPARE(queue.currentIndex(), 2);

    // 2. RepeatMode::All - зацикливание в начало
    queue.setRepeatMode(PlaybackQueue::RepeatMode::All);
    QVERIFY(queue.playNext());
    QCOMPARE(queue.currentIndex(), 0);

    // 3. RepeatMode::One - автоповтор того же трека
    queue.setRepeatMode(PlaybackQueue::RepeatMode::One);
    // При вызове playNext(true) (окончание трека) трек повторяется
    QVERIFY(queue.playNext(true));
    QCOMPARE(queue.currentIndex(), 0);
}

void TestQueue::testShufflePreservesCurrentTrack()
{
    PlaybackQueue queue;
    queue.setTracks(createSampleTracks(5), 2); // Текущий = 2

    queue.setShuffle(true);
    QVERIFY(queue.isShuffle());
    // Текущий трек должен оставаться выбранным
    QCOMPARE(queue.currentIndex(), 2);

    const QList<int> shuffled = queue.shuffledIndices();
    QCOMPARE(shuffled.size(), 5);
    // Текущий трек должен быть первой позицией в перемешанном порядке
    QCOMPARE(shuffled.first(), 2);
}

void TestQueue::testShuffleContainsAllIndices()
{
    PlaybackQueue queue;
    const int count = 20;
    queue.setTracks(createSampleTracks(count), 0);
    queue.setShuffle(true);

    const QList<int> shuffled = queue.shuffledIndices();
    QCOMPARE(shuffled.size(), count);

    // Проверяем, что каждый индекс от 0 до count-1 присутствует ровно 1 раз
    QSet<int> seen;
    for (int idx : shuffled) {
        QVERIFY(idx >= 0 && idx < count);
        QVERIFY(!seen.contains(idx));
        seen.insert(idx);
    }
    QCOMPARE(seen.size(), count);
}

void TestQueue::testSafeTrackRemovalBeforeCurrent()
{
    PlaybackQueue queue;
    queue.setTracks(createSampleTracks(4), 2); // Текущий индекс = 2 ("Title 2")

    // Удаляем элемент 0 (до текущего)
    QVERIFY(queue.removeTrack(0));
    QCOMPARE(queue.count(), 3);
    // Индекс текущего трека должен уменьшиться на 1
    QCOMPARE(queue.currentIndex(), 1);
    QCOMPARE(queue.currentItem().value(QStringLiteral("title")).toString(), QStringLiteral("Title 2"));
}

void TestQueue::testSafeTrackRemovalAfterCurrent()
{
    PlaybackQueue queue;
    queue.setTracks(createSampleTracks(4), 1); // Текущий = 1

    // Удаляем элемент 3 (после текущего)
    QVERIFY(queue.removeTrack(3));
    QCOMPARE(queue.count(), 3);
    // Индекс текущего трека не меняется
    QCOMPARE(queue.currentIndex(), 1);
    QCOMPARE(queue.currentItem().value(QStringLiteral("title")).toString(), QStringLiteral("Title 1"));
}

void TestQueue::testSafeTrackRemovalCurrentMiddle()
{
    PlaybackQueue queue;
    queue.setTracks(createSampleTracks(4), 1); // Текущий = 1 ("Title 1")

    // Удаляем текущий трек (1)
    QVERIFY(queue.removeCurrentTrack());
    QCOMPARE(queue.count(), 3);
    // Индекс остается 1, но теперь указывает на следующий ("Title 2")
    QCOMPARE(queue.currentIndex(), 1);
    QCOMPARE(queue.currentItem().value(QStringLiteral("title")).toString(), QStringLiteral("Title 2"));
}

void TestQueue::testSafeTrackRemovalCurrentLast()
{
    PlaybackQueue queue;
    queue.setTracks(createSampleTracks(3), 2); // Текущий = 2 ("Title 2", последний)

    // Удаляем последний текущий трек
    QVERIFY(queue.removeCurrentTrack());
    QCOMPARE(queue.count(), 2);
    // Индекс должен сместиться на новый последний (1, "Title 1")
    QCOMPARE(queue.currentIndex(), 1);
    QCOMPARE(queue.currentItem().value(QStringLiteral("title")).toString(), QStringLiteral("Title 1"));
}

void TestQueue::testSafeTrackRemovalSingleItem()
{
    PlaybackQueue queue;
    queue.setTracks(createSampleTracks(1), 0);

    QVERIFY(queue.removeCurrentTrack());
    QCOMPARE(queue.count(), 0);
    QVERIFY(queue.isEmpty());
    QCOMPARE(queue.currentIndex(), -1);
}

void TestQueue::testSafeTrackRemovalInvalidIndex()
{
    PlaybackQueue queue;
    queue.setTracks(createSampleTracks(3), 0);

    QVERIFY(!queue.removeTrack(-1));
    QVERIFY(!queue.removeTrack(10));
    QCOMPARE(queue.count(), 3);
}

void TestQueue::testSafeRemovalWhileShuffled()
{
    PlaybackQueue queue;
    queue.setTracks(createSampleTracks(5), 2);
    queue.setShuffle(true);

    // Удаляем трек и проверяем, что индексы перемешивания не содержат удаленный
    QVERIFY(queue.removeTrack(0));
    QCOMPARE(queue.count(), 4);

    const QList<int> shuffled = queue.shuffledIndices();
    QCOMPARE(shuffled.size(), 4);
    for (int idx : shuffled) {
        QVERIFY(idx >= 0 && idx < 4);
    }
}

void TestQueue::testDisplayTracksShuffled()
{
    PlaybackQueue queue;
    const int count = 10;
    queue.setTracks(createSampleTracks(count), 3); // Старт с "Title 3"

    // Без shuffle: displayTracks совпадает с tracks, displayIndex равен currentIndex (3)
    QCOMPARE(queue.displayIndex(), 3);
    QCOMPARE(queue.displayTracks().size(), count);
    QCOMPARE(queue.displayTracks().at(3).toMap().value(QStringLiteral("title")).toString(), QStringLiteral("Title 3"));

    // Включаем shuffle
    queue.setShuffle(true);
    QVERIFY(queue.isShuffle());

    // В режиме перемешивания displayTracks возвращает треки в случайном порядке,
    // но первым идет текущий играющий трек ("Title 3"), а displayIndex равен 0
    QCOMPARE(queue.displayIndex(), 0);
    const QVariantList dispTracks = queue.displayTracks();
    QCOMPARE(dispTracks.size(), count);
    QCOMPARE(dispTracks.at(0).toMap().value(QStringLiteral("title")).toString(), QStringLiteral("Title 3"));

    // Переход к следующему треку в shuffle
    QVERIFY(queue.playNext());
    QCOMPARE(queue.displayIndex(), 1);
    QCOMPARE(queue.currentItem().value(QStringLiteral("title")).toString(),
             dispTracks.at(1).toMap().value(QStringLiteral("title")).toString());

    // Выключаем shuffle: displayIndex возвращается к индексу в исходном списке
    queue.setShuffle(false);
    QCOMPARE(queue.displayIndex(), queue.currentIndex());
    QCOMPARE(queue.displayTracks().at(queue.displayIndex()).toMap().value(QStringLiteral("title")).toString(),
             queue.currentItem().value(QStringLiteral("title")).toString());
}

void TestQueue::testPlayAndRemoveDisplayIndex()
{
    PlaybackQueue queue;
    const int count = 8;
    queue.setTracks(createSampleTracks(count), 0);
    queue.setShuffle(true);

    const QVariantList dispTracks = queue.displayTracks();
    QCOMPARE(dispTracks.size(), count);

    // Воспроизведение трека по отображаемому индексу 4
    const QString targetTitle = dispTracks.at(4).toMap().value(QStringLiteral("title")).toString();
    QVERIFY(queue.playDisplayIndex(4));
    QCOMPARE(queue.displayIndex(), 4);
    QCOMPARE(queue.currentItem().value(QStringLiteral("title")).toString(), targetTitle);

    // Удаление трека по отображаемому индексу 2 (до текущего)
    QVERIFY(queue.removeDisplayIndex(2));
    QCOMPARE(queue.count(), count - 1);
    // Текущий отображаемый индекс должен стать 3, а трек остаться прежним
    QCOMPARE(queue.displayIndex(), 3);
    QCOMPARE(queue.currentItem().value(QStringLiteral("title")).toString(), targetTitle);
}

void TestQueue::testMoveTrack()
{
    PlaybackQueue queue;
    queue.setTracks(createSampleTracks(5), 1); // Current is "Title 1" at index 1

    // Перемещение элемента 3 на позицию 0: [0, 1, 2, 3, 4] -> [3, 0, 1, 2, 4]
    QVERIFY(queue.moveTrack(3, 0));
    // Текущий элемент "Title 1" теперь должен сдвинуться на индекс 2
    QCOMPARE(queue.currentIndex(), 2);
    QCOMPARE(queue.currentItem().value(QStringLiteral("title")).toString(), QStringLiteral("Title 1"));
    QCOMPARE(queue.tracks().at(0).toMap().value(QStringLiteral("title")).toString(), QStringLiteral("Title 3"));

    // Перемещение текущего трека с индекса 2 на индекс 4
    QVERIFY(queue.moveTrack(2, 4));
    QCOMPARE(queue.currentIndex(), 4);
    QCOMPARE(queue.currentItem().value(QStringLiteral("title")).toString(), QStringLiteral("Title 1"));
}

void TestQueue::testMoveDisplayIndexShuffled()
{
    PlaybackQueue queue;
    queue.setTracks(createSampleTracks(6), 0);
    queue.setShuffle(true);

    QVERIFY(queue.playDisplayIndex(2));
    const QString curTitle = queue.currentItem().value(QStringLiteral("title")).toString();
    const QVariantList before = queue.displayTracks();
    const QString movedTitle = before.at(4).toMap().value(QStringLiteral("title")).toString();

    // Перемещаем элемент 4 сразу после текущего (индекс 3)
    QVERIFY(queue.moveDisplayIndex(4, 3));
    const QVariantList after = queue.displayTracks();
    QCOMPARE(after.at(3).toMap().value(QStringLiteral("title")).toString(), movedTitle);
    QCOMPARE(queue.displayIndex(), 2);
    QCOMPARE(queue.currentItem().value(QStringLiteral("title")).toString(), curTitle);

    // Перемещаем элемент 0 (до текущего) на индекс 2 (после текущего -> текущий сдвигается на 1)
    const QString earlyTitle = after.at(0).toMap().value(QStringLiteral("title")).toString();
    QVERIFY(queue.moveDisplayIndex(0, 2));
    QCOMPARE(queue.displayIndex(), 1);
    QCOMPARE(queue.displayTracks().at(2).toMap().value(QStringLiteral("title")).toString(), earlyTitle);
    QCOMPARE(queue.currentItem().value(QStringLiteral("title")).toString(), curTitle);
}

QTEST_MAIN(TestQueue)
#include "test_queue.moc"
