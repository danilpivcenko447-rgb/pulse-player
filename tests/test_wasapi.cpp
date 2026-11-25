#include <QtTest/QtTest>
#include <QAudioFormat>
#include <QMediaDevices>
#include <QAudioDevice>
#include <vector>
#include "wasapiexclusiveengine.h"

class TestWasapi : public QObject
{
    Q_OBJECT

private slots:
    void testSamplePacking()
    {
        // Проверка упаковки Float32 -> 24-bit-in-32 MSB-justified
        const float src[2] = { 1.0f, -0.5f };
        uint8_t dst24in32[8]{};
        WasapiExclusiveEngine::packFloatToHardware(
            src, dst24in32, 2, WasapiExclusiveEngine::HardwareSampleType::Int32_24Valid, 1.0f);
        const qint32 *p32 = reinterpret_cast<const qint32 *>(dst24in32);
        QCOMPARE(p32[0], static_cast<qint32>(0x7FFFFF00));
        QCOMPARE(p32[1], static_cast<qint32>(-4194304 * 256));

        // Проверка упаковки Float32 -> 24-bit packed (3 байта)
        uint8_t dstPacked[6]{};
        WasapiExclusiveEngine::packFloatToHardware(
            src, dstPacked, 2, WasapiExclusiveEngine::HardwareSampleType::Int24_Packed, 1.0f);
        QCOMPARE(dstPacked[0], static_cast<uint8_t>(0xFF));
        QCOMPARE(dstPacked[1], static_cast<uint8_t>(0xFF));
        QCOMPARE(dstPacked[2], static_cast<uint8_t>(0x7F));

        // Проверка 16-bit с гейном 0.5
        uint8_t dst16[4]{};
        WasapiExclusiveEngine::packFloatToHardware(
            src, dst16, 2, WasapiExclusiveEngine::HardwareSampleType::Int16, 0.5f);
        const qint16 *p16 = reinterpret_cast<const qint16 *>(dst16);
        QCOMPARE(p16[0], static_cast<qint16>(16384));
    }

    void testExclusiveOpenAndRingBufferIfAvailable()
    {
        const QAudioDevice defDev = QMediaDevices::defaultAudioOutput();
        if (defDev.isNull()) {
            QSKIP("Нет доступного аудиоустройства в среде тестирования");
        }

        WasapiExclusiveEngine engine;
        QString err;
        // Пытаемся открыть стандартную частоту 48 кГц в Exclusive; если драйвер на тестовой машине запрещает — проверяем корректный отказ без падений
        const bool opened = engine.open(defDev, 48000, 2, 50, &err);
        if (!opened) {
            qInfo() << "Exclusive open skipped cleanly:" << err;
            QVERIFY(!err.isEmpty());
            QVERIFY(!engine.isOpen());
            return;
        }

        QVERIFY(engine.isOpen());
        QVERIFY(!engine.negotiatedFormatText().isEmpty());
        std::vector<float> silence(960 * 2, 0.0f);
        const int written = engine.writeFloatFrames(silence.data(), 960);
        QCOMPARE(written, 960);
        QVERIFY(engine.bufferedFrames() >= 0);
        engine.setPaused(true);
        engine.clearBuffers();
        QCOMPARE(engine.bufferedFrames(), 0);
        engine.close();
        QVERIFY(!engine.isOpen());
    }
};

QTEST_MAIN(TestWasapi)
#include "test_wasapi.moc"
