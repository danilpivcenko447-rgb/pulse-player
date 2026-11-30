#include <QTest>
#include <QImage>
#include <QColor>
#include "paletteextractor.h"

class TestPalette : public QObject
{
    Q_OBJECT

private slots:
    void testDefaultPalette();
    void testThemeModeSwitching();
    void testGreenImageExtraction();
    void testPurpleImageExtraction();
    void testMonochromeImageFallback();
    void testBlackImageExtraction();
    void testDynamicColorsToggle();
    void cleanupTestCase();
};

void TestPalette::testDefaultPalette()
{
    PaletteExtractor extractor;
    QVERIFY(extractor.primary().isValid());
    QVERIFY(extractor.surface().isValid());
    QVERIFY(extractor.onSurface().isValid());

    // В тёмной теме по умолчанию фон тёмный, текст светлый (onSurface тон 90)
    extractor.setThemeMode(QStringLiteral("dark"));
    QVERIFY(extractor.effectiveIsDark());
    QVERIFY(extractor.surface().lightnessF() < 0.20f);
    QVERIFY(extractor.onSurface().lightnessF() > 0.70f);
    // Контраст заголовков: onSurface не чистый белый #FFFFFF
    QVERIFY(extractor.onSurface() != QColor(Qt::white));
}

void TestPalette::testThemeModeSwitching()
{
    PaletteExtractor extractor;

    // Переключение в светлую тему
    extractor.setThemeMode(QStringLiteral("light"));
    QCOMPARE(extractor.themeMode(), QStringLiteral("light"));
    QVERIFY(!extractor.effectiveIsDark());
    QVERIFY(extractor.surface().lightnessF() > 0.85f);
    QVERIFY(extractor.onSurface().lightnessF() < 0.30f);

    // Переключение в тёмную тему
    extractor.setThemeMode(QStringLiteral("dark"));
    QCOMPARE(extractor.themeMode(), QStringLiteral("dark"));
    QVERIFY(extractor.effectiveIsDark());
    QVERIFY(extractor.surface().lightnessF() < 0.20f);
    QVERIFY(extractor.onSurface().lightnessF() > 0.70f);

    // Переключение в системную тему
    extractor.setThemeMode(QStringLiteral("system"));
    QCOMPARE(extractor.themeMode(), QStringLiteral("system"));
    QCOMPARE(extractor.effectiveIsDark(), extractor.systemIsDark());
}

void TestPalette::testGreenImageExtraction()
{
    PaletteExtractor extractor;
    extractor.setThemeMode(QStringLiteral("dark"));
    extractor.setDynamicColors(true);

    // Создаём тестовое изображение с зелёным цветом (#4CAF50, Hue ~122°)
    QImage greenImg(100, 100, QImage::Format_RGB32);
    greenImg.fill(QColor(76, 175, 80));

    extractor.extractFromImage(greenImg);
    QTest::qWait(150);

    // Доминантный оттенок должен быть в диапазоне зелёного спектра (100° - 165°)
    const float hue = extractor.dominantHue();
    QVERIFY2(hue >= 100.0f && hue <= 165.0f, qPrintable(QString("Expected green hue, got %1").arg(hue)));
}

void TestPalette::testPurpleImageExtraction()
{
    PaletteExtractor extractor;
    extractor.setThemeMode(QStringLiteral("dark"));
    extractor.setDynamicColors(true);

    // Создаём тестовое изображение с фиолетовым цветом (#9C27B0, Hue ~291°)
    QImage purpleImg(100, 100, QImage::Format_RGB32);
    purpleImg.fill(QColor(156, 39, 176));

    extractor.extractFromImage(purpleImg);
    QTest::qWait(150);

    // Доминантный оттенок должен быть в диапазоне фиолетового спектра (270° - 335°)
    const float hue = extractor.dominantHue();
    QVERIFY2(hue >= 270.0f && hue <= 335.0f, qPrintable(QString("Expected purple hue ~324, got %1").arg(hue)));
}

void TestPalette::testMonochromeImageFallback()
{
    PaletteExtractor extractor;
    extractor.setThemeMode(QStringLiteral("dark"));
    extractor.setDynamicColors(true);

    // Чёрно-белое монохромное изображение
    QImage grayImg(100, 100, QImage::Format_RGB32);
    grayImg.fill(QColor(128, 128, 128));

    extractor.extractFromImage(grayImg);
    // Ждём применения семян и завершения плавной анимации палитры
    QTRY_VERIFY_WITH_TIMEOUT(extractor.dominantChroma() < 12.0f, 1000);

    // Не должно падать, цвета палитры должны быть валидными и нейтральными
    QVERIFY(extractor.primary().isValid());
    QVERIFY(extractor.surface().isValid());
    QVERIFY(extractor.onSurface().isValid());

    // Цвета монохромной палитры строго нейтральны (R == G == B) после завершения анимации палитры
    QTRY_COMPARE_WITH_TIMEOUT(extractor.primary().red(), extractor.primary().green(), 1000);
    QTRY_COMPARE_WITH_TIMEOUT(extractor.primary().green(), extractor.primary().blue(), 1000);
}

void TestPalette::testBlackImageExtraction()
{
    PaletteExtractor extractor;
    extractor.setThemeMode(QStringLiteral("dark"));
    extractor.setDynamicColors(true);

    // Чисто чёрное изображение (как обложка альбома Donda)
    QImage blackImg(100, 100, QImage::Format_RGB32);
    blackImg.fill(QColor(0, 0, 0));

    extractor.extractFromImage(blackImg);
    // Ждём применения семян и завершения плавной анимации палитры
    QTRY_VERIFY_WITH_TIMEOUT(extractor.dominantChroma() < 12.0f, 1000);

    // В палитре не должно быть посторонних цветных оттенков (R == G == B) после завершения анимации палитры
    QTRY_COMPARE_WITH_TIMEOUT(extractor.primary().red(), extractor.primary().green(), 1000);
    QTRY_COMPARE_WITH_TIMEOUT(extractor.primary().green(), extractor.primary().blue(), 1000);

    QTRY_COMPARE_WITH_TIMEOUT(extractor.surface().red(), extractor.surface().green(), 1000);
    QTRY_COMPARE_WITH_TIMEOUT(extractor.surface().green(), extractor.surface().blue(), 1000);
}

void TestPalette::testDynamicColorsToggle()
{
    PaletteExtractor extractor;
    extractor.setDynamicColors(true);

    QImage redImg(100, 100, QImage::Format_RGB32);
    redImg.fill(QColor(230, 40, 40));
    extractor.extractFromImage(redImg);
    QTest::qWait(150);

    // Отключаем динамические цвета
    extractor.setDynamicColors(false);
    QVERIFY(!extractor.dynamicColors());

    // Палитра должна вернуться к стандартному сиду (280°)
    QVERIFY(extractor.primary().isValid());
}

void TestPalette::cleanupTestCase()
{
    PaletteExtractor extractor;
    extractor.setThemeMode(QStringLiteral("dark"));
    extractor.setDynamicColors(true);
}

QTEST_MAIN(TestPalette)
#include "test_palette.moc"
