#include <QtTest>
#include "lyricsmanager.h"

/**
 * @brief Автотесты для разбора .lrc файлов, нормализации строк и сопоставления текстов.
 */
class TestLyrics : public QObject
{
    Q_OBJECT

private slots:
    void testEmptyAndGarbageLrc();
    void testStandardLrcParsing();
    void testMultipleTimestampsPerLine();
    void testOffsetPositiveAndNegative();
    void testMetadataHeadersSkipped();
    void testFractionalSecondsFormats();
    void testChronologicalSorting();
    void testCleanArtistName();
    void testCleanTrackTitle();
    void testNormalizeText();
    void testKaraokeWordTimings();
    void testKaraokeHtmlFormatting();
    void testInstrumentalBreaks();
    void testEllipsisAsInstrumental();
    void testAvailableProvidersCatalog();
    void testSyllableGluing();
};

void TestLyrics::testEmptyAndGarbageLrc()
{
    QList<LyricLineEntry> lines;
    qint64 offset = 0;

    // Пустая строка
    QVERIFY(!LyricsManager::parseLrcString(QString(), lines, offset));
    QVERIFY(lines.isEmpty());

    // Только пробелы и переносы
    QVERIFY(!LyricsManager::parseLrcString(QStringLiteral("   \n\t  \n  "), lines, offset));
    QVERIFY(lines.isEmpty());

    // Мусорный текст без таймкодов
    const QString garbage = QStringLiteral(
        "This is just some random text.\n"
        "It does not contain any LRC timestamps.\n"
        "<html><body>404 Not Found</body></html>\n"
    );
    QVERIFY(!LyricsManager::parseLrcString(garbage, lines, offset));
    QVERIFY(lines.isEmpty());
}

void TestLyrics::testStandardLrcParsing()
{
    const QString lrc = QStringLiteral(
        "[00:05.50]First line\n"
        "[00:15.00]Second line\n"
        "[01:02.30]Third line\n"
    );

    QList<LyricLineEntry> lines;
    qint64 offset = 0;
    const bool ok = LyricsManager::parseLrcString(lrc, lines, offset);
    QVERIFY(ok);
    QCOMPARE(lines.size(), 3);
    QCOMPARE(offset, 0);

    QCOMPARE(lines[0].baseTimeMs, 5500);
    QCOMPARE(lines[0].text, QStringLiteral("First line"));

    QCOMPARE(lines[1].baseTimeMs, 15000);
    QCOMPARE(lines[1].text, QStringLiteral("Second line"));

    QCOMPARE(lines[2].baseTimeMs, 62300);
    QCOMPARE(lines[2].text, QStringLiteral("Third line"));
}

void TestLyrics::testMultipleTimestampsPerLine()
{
    // Несколько меток времени на одну строку (часто в припевах)
    const QString lrc = QStringLiteral(
        "[00:10.00][00:30.00][01:10.00]Chorus repeats here\n"
        "[00:20.00]Verse line\n"
    );

    QList<LyricLineEntry> lines;
    qint64 offset = 0;
    const bool ok = LyricsManager::parseLrcString(lrc, lines, offset);
    QVERIFY(ok);
    // Должно получиться 4 строки в правильном хронологическом порядке
    QCOMPARE(lines.size(), 4);

    QCOMPARE(lines[0].baseTimeMs, 10000);
    QCOMPARE(lines[0].text, QStringLiteral("Chorus repeats here"));

    QCOMPARE(lines[1].baseTimeMs, 20000);
    QCOMPARE(lines[1].text, QStringLiteral("Verse line"));

    QCOMPARE(lines[2].baseTimeMs, 30000);
    QCOMPARE(lines[2].text, QStringLiteral("Chorus repeats here"));

    QCOMPARE(lines[3].baseTimeMs, 70000);
    QCOMPARE(lines[3].text, QStringLiteral("Chorus repeats here"));
}

void TestLyrics::testOffsetPositiveAndNegative()
{
    // Положительное смещение [offset: 500]
    const QString lrcPos = QStringLiteral(
        "[ti:Test Song]\n"
        "[offset: 500]\n"
        "[00:10.00]Line with positive offset\n"
    );
    QList<LyricLineEntry> lines;
    qint64 offset = 0;
    QVERIFY(LyricsManager::parseLrcString(lrcPos, lines, offset));
    QCOMPARE(offset, 500);
    QCOMPARE(lines.size(), 1);
    QCOMPARE(lines[0].baseTimeMs, 10000);
    // При offset = 500 timeMs сдвигается на +500
    QCOMPARE(lines[0].timeMs, 10500);

    // Отрицательное смещение [offset:-250]
    const QString lrcNeg = QStringLiteral(
        "[offset:-250]\n"
        "[00:10.00]Line with negative offset\n"
    );
    lines.clear();
    offset = 0;
    QVERIFY(LyricsManager::parseLrcString(lrcNeg, lines, offset));
    QCOMPARE(offset, -250);
    QCOMPARE(lines.size(), 1);
    QCOMPARE(lines[0].timeMs, 9750);
}

void TestLyrics::testMetadataHeadersSkipped()
{
    const QString lrc = QStringLiteral(
        "[ti:Sample Title]\n"
        "[ar:Sample Artist]\n"
        "[al:Sample Album]\n"
        "[by:Author]\n"
        "[length: 03:45]\n"
        "[re:LRC Creator]\n"
        "[ve:1.0]\n"
        "[00:01.00]Actual lyrics line\n"
    );

    QList<LyricLineEntry> lines;
    qint64 offset = 0;
    QVERIFY(LyricsManager::parseLrcString(lrc, lines, offset));
    // Только 1 реальная строка текста, метатеги не должны попадать в текст
    QCOMPARE(lines.size(), 1);
    QCOMPARE(lines[0].text, QStringLiteral("Actual lyrics line"));
}

void TestLyrics::testFractionalSecondsFormats()
{
    // 2 знака [00:01.50] = 1500мс
    // 3 знака [00:01.500] = 1500мс
    // 1 знак  [00:01.5] = 1500мс
    const QString lrc = QStringLiteral(
        "[00:01.5]One digit fraction\n"
        "[00:02.50]Two digits fraction\n"
        "[00:03.500]Three digits fraction\n"
    );

    QList<LyricLineEntry> lines;
    qint64 offset = 0;
    QVERIFY(LyricsManager::parseLrcString(lrc, lines, offset));
    QCOMPARE(lines.size(), 3);
    QCOMPARE(lines[0].baseTimeMs, 1500);
    QCOMPARE(lines[1].baseTimeMs, 2500);
    QCOMPARE(lines[2].baseTimeMs, 3500);
}

void TestLyrics::testChronologicalSorting()
{
    // Неупорядоченные строки в файле
    const QString lrc = QStringLiteral(
        "[00:40.00]Third line\n"
        "[00:10.00]First line\n"
        "[00:25.00]Second line\n"
    );

    QList<LyricLineEntry> lines;
    qint64 offset = 0;
    QVERIFY(LyricsManager::parseLrcString(lrc, lines, offset));
    QCOMPARE(lines.size(), 3);
    QCOMPARE(lines[0].text, QStringLiteral("First line"));
    QCOMPARE(lines[1].text, QStringLiteral("Second line"));
    QCOMPARE(lines[2].text, QStringLiteral("Third line"));
}

void TestLyrics::testCleanArtistName()
{
    // Должен сохранять Tyler, The Creator (запятая не делит имя артиста)
    QCOMPARE(LyricsManager::cleanArtistName(QStringLiteral("Tyler, The Creator")),
             QStringLiteral("Tyler, The Creator"));

    // Должен выделять основного исполнителя из feat./ft./featuring
    QCOMPARE(LyricsManager::cleanArtistName(QStringLiteral("Kanye West feat. Rihanna")),
             QStringLiteral("Kanye West"));
    QCOMPARE(LyricsManager::cleanArtistName(QStringLiteral("Eminem ft. Rihanna")),
             QStringLiteral("Eminem"));
    QCOMPARE(LyricsManager::cleanArtistName(QStringLiteral("Artist featuring Guest")),
             QStringLiteral("Artist"));

    // Разделители & и /
    QCOMPARE(LyricsManager::cleanArtistName(QStringLiteral("Drake & 21 Savage")),
             QStringLiteral("Drake"));
    QCOMPARE(LyricsManager::cleanArtistName(QStringLiteral("Artist1 / Artist2")),
             QStringLiteral("Artist1"));
}

void TestLyrics::testCleanTrackTitle()
{
    // Удаление скобок (Explicit), (Album Version), [Official Video]
    QCOMPARE(LyricsManager::cleanTrackTitle(QStringLiteral("Blood On The Leaves (Explicit)")),
             QStringLiteral("Blood On The Leaves"));
    QCOMPARE(LyricsManager::cleanTrackTitle(QStringLiteral("Song (Album Version)")),
             QStringLiteral("Song"));
    QCOMPARE(LyricsManager::cleanTrackTitle(QStringLiteral("Track [Official Video]")),
             QStringLiteral("Track"));

    // Удаление хвостов ремастеров
    QCOMPARE(LyricsManager::cleanTrackTitle(QStringLiteral("Comfortably Numb - Remastered 2011")),
             QStringLiteral("Comfortably Numb"));
    QCOMPARE(LyricsManager::cleanTrackTitle(QStringLiteral("Hotel California - 2013 Remaster")),
             QStringLiteral("Hotel California"));
    QCOMPARE(LyricsManager::cleanTrackTitle(QStringLiteral("Song - Live")),
             QStringLiteral("Song"));

    // Если всё название состоит из скобок или знаков, оно не должно превращаться в пустую строку
    QCOMPARE(LyricsManager::cleanTrackTitle(QStringLiteral("[Intro]")),
             QStringLiteral("[Intro]"));
    QCOMPARE(LyricsManager::cleanTrackTitle(QStringLiteral("?")),
             QStringLiteral("?"));
}

void TestLyrics::testNormalizeText()
{
    // Приведение к нижнему регистру, удаление пунктуации и лишних пробелов
    QCOMPARE(LyricsManager::normalizeText(QStringLiteral("Hello, World! 123")),
             QStringLiteral("hello world 123"));
    // Текст в круглых скобках должен удаляться (для удаления "(feat. ...)", "(Remastered)")
    QCOMPARE(LyricsManager::normalizeText(QStringLiteral("Song (feat. Guest)")),
             QStringLiteral("song"));
    QCOMPARE(LyricsManager::normalizeText(QStringLiteral("  Spaces   and   TABS\t")),
             QStringLiteral("spaces and tabs"));

    // Защита от опустошения при названиях из спецсимволов или скобок
    QCOMPARE(LyricsManager::normalizeText(QStringLiteral("?")),
             QStringLiteral("?"));
    QCOMPARE(LyricsManager::normalizeText(QStringLiteral("[Intro]")),
             QStringLiteral("intro"));
}

void TestLyrics::testKaraokeWordTimings()
{
    const QString lrc = QStringLiteral(
        "[00:02.00]Even if one of them sounds\n"
        "[00:06.00]Second line here\n"
    );

    QList<LyricLineEntry> lines;
    qint64 offset = 0;
    QVERIFY(LyricsManager::parseLrcString(lrc, lines, offset));
    QCOMPARE(lines.size(), 2);

    // В первой строке 6 слов: Even, if, one, of, them, sounds
    const auto &words = lines[0].words;
    QCOMPARE(words.size(), 6);
    QCOMPARE(words[0].word, QStringLiteral("Even"));
    QCOMPARE(words[5].word, QStringLiteral("sounds"));

    // Проверяем непрерывность и хронологию таймингов слов
    QCOMPARE(words[0].startTimeMs, 2000);
    for (int i = 0; i < words.size(); ++i) {
        QVERIFY(words[i].startTimeMs < words[i].endTimeMs);
        if (i > 0) {
            QCOMPARE(words[i].startTimeMs, words[i - 1].endTimeMs);
        }
    }
    QCOMPARE(words.last().endTimeMs, lines[0].endTimeMs);
}

void TestLyrics::testKaraokeHtmlFormatting()
{
    LyricsManager manager;
    const QString lrc = QStringLiteral(
        "[00:02.00]Hello world\n"
        "[00:06.00]Next line\n"
    );

    QList<LyricLineEntry> lines;
    qint64 offset = 0;
    LyricsManager::parseLrcString(lrc, lines, offset);

    // Проверяем через loadLrcFromFile или прямой вызов applyLyrics
    // По таймингам: 2000..6000
    // Слово "Hello" начинается в 2000, "world" идет следом.
    // Если позиция 2100 (во время "Hello"):
    // "Hello" должно быть с акцентным цветом, а "world" с приглушенным
    QVERIFY(!lines[0].words.isEmpty());
    const qint64 midHello = (lines[0].words[0].startTimeMs + lines[0].words[0].endTimeMs) / 2;

    // Проверим formatKaraokeLineHtml, симулируя загрузку в менеджер
    // Используем приватный метод через публичный updatePosition/lines
    // Проверим генерацию HTML напрямую:
    QColor accent(100, 180, 255);
    QColor primary(255, 255, 255);
    QColor dim(120, 120, 120);

    // Добавим строки в менеджер через файл или метод
    QTemporaryFile tempFile;
    QVERIFY(tempFile.open());
    tempFile.write(lrc.toUtf8());
    tempFile.close();

    manager.loadLrcFromFile(QUrl::fromLocalFile(tempFile.fileName()));
    QVERIFY(manager.hasLyrics());
    QVERIFY(manager.isSynced());

    QString htmlAtHello = manager.formatKaraokeLineHtml(0, midHello, accent, primary, dim);
    QVERIFY(htmlAtHello.contains(accent.name()));
    // При плавном посимвольном караоке слово "Hello" содержит спетое начало и неспетое окончание
    QVERIFY(htmlAtHello.contains(QStringLiteral("He")));
    QVERIFY(htmlAtHello.contains(QStringLiteral("lo")));
    QVERIFY(htmlAtHello.contains(dim.name()));
    QVERIFY(htmlAtHello.contains(QStringLiteral("world")));
}

void TestLyrics::testInstrumentalBreaks()
{
    // LRC с длинным интро (10 сек) и длинным проигрышем между строками (20 сек)
    const QString lrc = QStringLiteral(
        "[00:10.00]First line of song\n"
        "[00:35.00]Second line after long solo\n"
    );

    QList<LyricLineEntry> lines;
    qint64 offset = 0;
    QVERIFY(LyricsManager::parseLrcString(lrc, lines, offset));
    QCOMPARE(lines.size(), 2);

    // Добавляем автоматические инструментальные проигрыши (длительность трека 60 сек)
    LyricsManager::insertInstrumentalBreaks(lines, 60000);

    // Ожидаем:
    // 1. Интро проигрыш: 0 .. 10000 мс (isInstrumental = true)
    // 2. Первая строка: 10000 .. (isInstrumental = false)
    // 3. Соло между строками: ~12500 .. 35000 мс (isInstrumental = true)
    // 4. Вторая строка: 35000 .. (isInstrumental = false)
    // 5. Аутро проигрыш: ~37500 .. 60000 мс (isInstrumental = true)
    QCOMPARE(lines.size(), 5);

    // 1. Интро
    QVERIFY(lines[0].isInstrumental);
    QCOMPARE(lines[0].timeMs, 0);
    QCOMPARE(lines[0].endTimeMs, 10000);

    // 2. Первая вокальная строка
    QVERIFY(!lines[1].isInstrumental);
    QCOMPARE(lines[1].timeMs, 10000);
    QCOMPARE(lines[1].text, QStringLiteral("First line of song"));

    // 3. Соло / интерлюдия
    QVERIFY(lines[2].isInstrumental);
    QVERIFY(lines[2].timeMs >= 10000);
    QCOMPARE(lines[2].endTimeMs, 35000);

    // 4. Вторая вокальная строка
    QVERIFY(!lines[3].isInstrumental);
    QCOMPARE(lines[3].timeMs, 35000);

    // 5. Аутро
    QVERIFY(lines[4].isInstrumental);
    QCOMPARE(lines[4].endTimeMs, 60000);
}

void TestLyrics::testEllipsisAsInstrumental()
{
    // Проверка распознавания строк с многоточиями как инструментальных пауз
    QVERIFY(LyricsManager::isInstrumentalLineText(QStringLiteral("...")));
    QVERIFY(LyricsManager::isInstrumentalLineText(QStringLiteral("…")));
    QVERIFY(LyricsManager::isInstrumentalLineText(QStringLiteral(". . .")));
    QVERIFY(LyricsManager::isInstrumentalLineText(QStringLiteral("♪ ♪ ♪")));
    QVERIFY(LyricsManager::isInstrumentalLineText(QStringLiteral("[Instrumental]")));

    // Обычные слова не должны считаться инструменталом
    QVERIFY(!LyricsManager::isInstrumentalLineText(QStringLiteral("Hello world")));
    QVERIFY(!LyricsManager::isInstrumentalLineText(QStringLiteral("Wait for me...")));

    const QString lrc = QStringLiteral(
        "[00:05.00]First line of song\n"
        "[00:15.00]...\n"
        "[00:25.00]Line after instrumental\n"
    );

    QList<LyricLineEntry> lines;
    qint64 offset = 0;
    QVERIFY(LyricsManager::parseLrcString(lrc, lines, offset));
    QCOMPARE(lines.size(), 3);

    QVERIFY(!lines[0].isInstrumental);
    QVERIFY(lines[1].isInstrumental);
    QVERIFY(!lines[2].isInstrumental);

    // computeWordTimings не должен создавать слова для строки с "..."
    LyricsManager::computeWordTimings(lines);
    QVERIFY(!lines[0].words.isEmpty());
    QVERIFY(lines[1].words.isEmpty());
    QCOMPARE(lines[1].endTimeMs, 25000);
    QVERIFY(!lines[2].words.isEmpty());
}

void TestLyrics::testAvailableProvidersCatalog()
{
    LyricsManager mgr;
    const QVariantList providers = mgr.availableProviders();
    QCOMPARE(providers.size(), 10);

    QSet<QString> ids;
    for (const QVariant &v : providers) {
        const QVariantMap m = v.toMap();
        const QString id = m.value(QStringLiteral("id")).toString();
        QVERIFY(!id.isEmpty());
        QVERIFY(!m.value(QStringLiteral("name")).toString().isEmpty());
        ids.insert(id);
    }

    QVERIFY(ids.contains(QStringLiteral("lrccx")));
    QVERIFY(ids.contains(QStringLiteral("netease")));
    QVERIFY(ids.contains(QStringLiteral("qqmusic")));
    QVERIFY(ids.contains(QStringLiteral("kugou")));
    QVERIFY(ids.contains(QStringLiteral("lrclib")));
    QVERIFY(ids.contains(QStringLiteral("lyricsovh")));
    QVERIFY(ids.contains(QStringLiteral("tags")));
    QVERIFY(ids.contains(QStringLiteral("local_file")));
    QVERIFY(ids.contains(QStringLiteral("whisper")));
    QVERIFY(ids.contains(QStringLiteral("instrumental")));
}

void TestLyrics::testSyllableGluing()
{
    // Проверяем склейку слогов Enhanced LRC без пробела в единое слово с массивом LyricSyllableEntry
    const QString elrc = QStringLiteral(
        "[00:31.83]<00:31.83>e<00:31.99>nough <00:32.50>now\n"
    );
    QList<LyricLineEntry> lines;
    qint64 offset = 0;
    QVERIFY(LyricsManager::parseLrcString(elrc, lines, offset));
    QCOMPARE(lines.size(), 1);
    QCOMPARE(lines[0].words.size(), 2);

    const auto &firstWord = lines[0].words[0];
    QCOMPARE(firstWord.word, QStringLiteral("enough"));
    QCOMPARE(firstWord.startTimeMs, 31830);
    QCOMPARE(firstWord.syllables.size(), 2);
    QCOMPARE(firstWord.syllables[0].startChar, 0);
    QCOMPARE(firstWord.syllables[0].endChar, 1);
    QCOMPARE(firstWord.syllables[0].startTimeMs, 31830);
    QCOMPARE(firstWord.syllables[0].endTimeMs, 31990);
    QCOMPARE(firstWord.syllables[1].startChar, 1);
    QCOMPARE(firstWord.syllables[1].endChar, 6);
    QCOMPARE(firstWord.syllables[1].startTimeMs, 31990);

    const auto &secondWord = lines[0].words[1];
    QCOMPARE(secondWord.word, QStringLiteral("now"));
    QVERIFY(secondWord.syllables.isEmpty());
}

QTEST_MAIN(TestLyrics)
#include "test_lyrics.moc"
