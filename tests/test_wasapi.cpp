#include <QtTest/QtTest>
#include <QAudioFormat>
#include <QMediaDevices>
#include <QAudioDevice>
#include <cmath>
#include <vector>
#include "wasapiexclusiveengine.h"
#include "audioresampler.h"

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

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

    void testPolyphaseResampler441To96And48()
    {
        AudioResampler resampler;
        resampler.configure(44100, 96000, 2);
        QVERIFY(!resampler.isBypass());

        // Генерируем 2 последовательных блока 1 кГц синусоиды (всего 4410 кадров = 100 мс)
        const int chunk1Frames = 2205;
        const int chunk2Frames = 2205;
        std::vector<float> in1(chunk1Frames * 2);
        std::vector<float> in2(chunk2Frames * 2);
        for (int i = 0; i < chunk1Frames; ++i) {
            const float s = 0.5f * std::sin(2.0f * static_cast<float>(M_PI) * 1000.0f * i / 44100.0f);
            in1[i * 2] = s;
            in1[i * 2 + 1] = s;
        }
        for (int i = 0; i < chunk2Frames; ++i) {
            const int g = chunk1Frames + i;
            const float s = 0.5f * std::sin(2.0f * static_cast<float>(M_PI) * 1000.0f * g / 44100.0f);
            in2[i * 2] = s;
            in2[i * 2 + 1] = s;
        }

        std::vector<float> out1;
        std::vector<float> out2;
        const int f1 = resampler.process(in1.data(), chunk1Frames, out1);
        const int f2 = resampler.process(in2.data(), chunk2Frames, out2);
        const int totalOut = f1 + f2;

        // Ожидаем ~9600 кадров на выходе (с точностью до половины окна 24-tap фильтра на старте)
        QVERIFY(totalOut >= 9540 && totalOut <= 9620);

        // Проверяем установившуюся RMS во втором блоке: sin амплитуды 0.5 -> RMS = 0.5 / sqrt(2) ~= 0.3535
        double sumSq = 0.0;
        for (int i = 0; i < f2; ++i) {
            const double v = out2[static_cast<size_t>(i) * 2];
            sumSq += v * v;
        }
        const double rms = std::sqrt(sumSq / f2);
        QVERIFY2(std::abs(rms - 0.35355) < 0.015,
                 qPrintable(QStringLiteral("RMS после ресемплинга 44.1->96 исказился: %1").arg(rms)));

        // Проверяем отсутствие щелчка на стыке двух блоков
        const float lastL = out1[static_cast<size_t>(f1 - 1) * 2];
        const float firstL = out2[0];
        QVERIFY2(std::abs(firstL - lastL) < 0.08f,
                 qPrintable(QStringLiteral("Обнаружен скачок на границе чанков: %1 -> %2").arg(lastL).arg(firstL)));

        // Даунсемплинг 96 -> 48 кГц
        resampler.configure(96000, 48000, 2);
        std::vector<float> in96(4800 * 2, 0.25f);
        std::vector<float> out48;
        const int f48 = resampler.process(in96.data(), 4800, out48);
        QVERIFY(f48 >= 2370 && f48 <= 2410);
        // DC-усиление должно оставаться ~0.25 в установившемся режиме
        QVERIFY(std::abs(out48[static_cast<size_t>(f48 / 2) * 2] - 0.25f) < 0.005f);
    }

    void testTpdfDitherRange()
    {
        std::vector<float> src(256, 0.25f);
        std::vector<uint8_t> dst16(256 * 2, 0);
        uint64_t rng = 0x123456789ABCDEF0ULL;
        WasapiExclusiveEngine::packFloatToHardware(
            src.data(), dst16.data(), 256,
            WasapiExclusiveEngine::HardwareSampleType::Int16, 1.0f, true, &rng);
        const qint16 *p16 = reinterpret_cast<const qint16 *>(dst16.data());
        const qint16 ideal = static_cast<qint16>(std::llround(0.25 * 32767.0));
        for (int i = 0; i < 256; ++i) {
            QVERIFY(std::abs(p16[i] - ideal) <= 2);
        }
    }

    void testShibata16BitNoiseShaping()
    {
        // Проверяем стабильность Shibata 5-го порядка на тихом сигнале и на 0 dBFS синусоиде
        const int frames = 1024;
        std::vector<float> src(frames * 2, 0.0f);
        for (int i = 0; i < frames; ++i) {
            src[i * 2] = 0.0001f; // очень тихий сигнал в левом канале
            src[i * 2 + 1] = 0.99f * std::sin(2.0f * static_cast<float>(M_PI) * 1000.0f * i / 48000.0f);
        }
        std::vector<qint16> out(frames * 2, 0);
        uint64_t rng = 0x9E3779B97F4A7C15ULL;
        std::array<double, 8> errHist[2]{};
        WasapiExclusiveEngine::packFloatTo16BitShibata(
            src.data(), out.data(), frames, 2, 1.0f, true, &rng, errHist);

        // Проверяем, что фильтр не ушёл в автогенерацию/перегруз и среднее на DC близко к 0.0001 * 32767 (~3.28)
        double sumLeft = 0.0;
        for (int i = 128; i < frames; ++i) {
            QVERIFY(std::abs(out[i * 2]) <= 12);
            sumLeft += out[i * 2];
        }
        const double meanLeft = sumLeft / static_cast<double>(frames - 128);
        QVERIFY(std::abs(meanLeft - 0.0001 * 32767.0) < 0.35);
    }
};

QTEST_MAIN(TestWasapi)
#include "test_wasapi.moc"
