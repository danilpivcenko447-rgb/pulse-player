#include <QtTest>
#include <QTemporaryDir>
#include <QFile>
#include "libraryscanner.h"

/**
 * @brief Автотесты для LibraryScanner и утилит разбора исполнителей.
 */
class TestScanner : public QObject
{
    Q_OBJECT

private slots:
    void testArtistSplittingWithFeat();
    void testArtistSplittingWithAmpersand();
    void testArtistSplittingWithSlashAndSemicolon();
    void testArtistNameWithCommaPreserved();
    void testEmptyAndWhitespaceArtist();
    void testEmptyDirectoryScan();
    void testDirectoryWithNonAudioFiles();
};

void TestScanner::testArtistSplittingWithFeat()
{
    const QString raw1 = QStringLiteral("Kanye West feat. Rihanna");
    QCOMPARE(LibraryScanner::parsePrimaryArtist(raw1), QStringLiteral("Kanye West"));
    const QStringList parts1 = LibraryScanner::splitArtists(raw1);
    QCOMPARE(parts1.size(), 2);
    QCOMPARE(parts1[0], QStringLiteral("Kanye West"));
    QCOMPARE(parts1[1], QStringLiteral("Rihanna"));

    const QString raw2 = QStringLiteral("Eminem ft. Juice WRLD");
    QCOMPARE(LibraryScanner::parsePrimaryArtist(raw2), QStringLiteral("Eminem"));

    const QString raw3 = QStringLiteral("Travis Scott featuring Drake");
    QCOMPARE(LibraryScanner::parsePrimaryArtist(raw3), QStringLiteral("Travis Scott"));
}

void TestScanner::testArtistSplittingWithAmpersand()
{
    const QString raw = QStringLiteral("Drake & 21 Savage");
    QCOMPARE(LibraryScanner::parsePrimaryArtist(raw), QStringLiteral("Drake"));
    const QStringList parts = LibraryScanner::splitArtists(raw);
    QCOMPARE(parts.size(), 2);
    QCOMPARE(parts[0], QStringLiteral("Drake"));
    QCOMPARE(parts[1], QStringLiteral("21 Savage"));
}

void TestScanner::testArtistSplittingWithSlashAndSemicolon()
{
    const QString rawSlash = QStringLiteral("Queen / David Bowie");
    QCOMPARE(LibraryScanner::parsePrimaryArtist(rawSlash), QStringLiteral("Queen"));

    const QString rawSemi = QStringLiteral("Artist A; Artist B; Artist C");
    QCOMPARE(LibraryScanner::parsePrimaryArtist(rawSemi), QStringLiteral("Artist A"));
    const QStringList parts = LibraryScanner::splitArtists(rawSemi);
    QCOMPARE(parts.size(), 3);
    QCOMPARE(parts[0], QStringLiteral("Artist A"));
    QCOMPARE(parts[1], QStringLiteral("Artist B"));
    QCOMPARE(parts[2], QStringLiteral("Artist C"));
}

void TestScanner::testArtistNameWithCommaPreserved()
{
    // Важнейший кейс: Tyler, The Creator не должен разделяться по запятой
    const QString tyler = QStringLiteral("Tyler, The Creator");
    QCOMPARE(LibraryScanner::parsePrimaryArtist(tyler), QStringLiteral("Tyler, The Creator"));
    const QStringList parts = LibraryScanner::splitArtists(tyler);
    QCOMPARE(parts.size(), 1);
    QCOMPARE(parts[0], QStringLiteral("Tyler, The Creator"));
}

void TestScanner::testEmptyAndWhitespaceArtist()
{
    QCOMPARE(LibraryScanner::parsePrimaryArtist(QString()), QString());
    QCOMPARE(LibraryScanner::parsePrimaryArtist(QStringLiteral("   ")), QString());
    QVERIFY(LibraryScanner::splitArtists(QString()).isEmpty());
}

void TestScanner::testEmptyDirectoryScan()
{
    QTemporaryDir tempDir;
    QVERIFY(tempDir.isValid());

    // Создаем рабочий поток сканера
    ScannerWorker worker;
    QSignalSpy spyStarted(&worker, &ScannerWorker::scanStarted);
    QSignalSpy spyFinished(&worker, &ScannerWorker::scanFinished);

    worker.processFolder(tempDir.path());

    QCOMPARE(spyStarted.count(), 1);
    QCOMPARE(spyFinished.count(), 1);

    const QList<QVariant> args = spyFinished.takeFirst();
    const int addedOrUpdated = args.at(0).toInt();
    const int removed = args.at(1).toInt();
    QCOMPARE(addedOrUpdated, 0);
    QCOMPARE(removed, 0);
}

void TestScanner::testDirectoryWithNonAudioFiles()
{
    QTemporaryDir tempDir;
    QVERIFY(tempDir.isValid());

    // Создаем текстовые файлы и картинки (не аудиофайлы)
    QFile f1(tempDir.filePath(QStringLiteral("readme.txt")));
    QVERIFY(f1.open(QIODevice::WriteOnly));
    f1.write("test text");
    f1.close();

    QFile f2(tempDir.filePath(QStringLiteral("cover.jpg")));
    QVERIFY(f2.open(QIODevice::WriteOnly));
    f2.write("dummy image bytes");
    f2.close();

    ScannerWorker worker;
    QSignalSpy spyFinished(&worker, &ScannerWorker::scanFinished);

    worker.processFolder(tempDir.path());

    QCOMPARE(spyFinished.count(), 1);
    const QList<QVariant> args = spyFinished.takeFirst();
    QCOMPARE(args.at(0).toInt(), 0); // 0 треков
}

QTEST_MAIN(TestScanner)
#include "test_scanner.moc"
