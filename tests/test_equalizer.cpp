#include <QtTest/QtTest>
#include <QAudioBuffer>
#include <QAudioFormat>
#include <QSettings>
#include <QTemporaryFile>
#include <QTextStream>
#include <cmath>
#include "audioequalizerdsp.h"
#include "equalizermanager.h"

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

namespace {

// Генерация тестового стерео PCM-буфера синусоиды заданной частоты и амплитуды
QAudioBuffer makeStereoSineBuffer(double freqHz, int sampleRate, int frames, float amplitude = 0.25f)
{
    QAudioFormat fmt;
    fmt.setSampleRate(sampleRate);
    fmt.setChannelCount(2);
    fmt.setSampleFormat(QAudioFormat::Float);

    QByteArray raw;
    raw.resize(frames * 2 * static_cast<int>(sizeof(float)));
    float *data = reinterpret_cast<float *>(raw.data());
    for (int i = 0; i < frames; ++i) {
        const float sample = amplitude * static_cast<float>(std::sin(2.0 * M_PI * freqHz * i / sampleRate));
        data[i * 2] = sample;
        data[i * 2 + 1] = sample;
    }
    return QAudioBuffer(raw, fmt);
}

// Расчёт RMS амплитуды указанного канала во второй половине буфера (после установления переходного процесса)
double channelRmsSteady(const QByteArray &pcm, int channel)
{
    const float *samples = reinterpret_cast<const float *>(pcm.constData());
    const int totalFrames = pcm.size() / static_cast<int>(2 * sizeof(float));
    const int startFrame = totalFrames / 2;
    double sumSq = 0.0;
    int count = 0;
    for (int f = startFrame; f < totalFrames; ++f) {
        const double v = samples[f * 2 + channel];
        sumSq += v * v;
        ++count;
    }
    return count > 0 ? std::sqrt(sumSq / count) : 0.0;
}

} // namespace

class TestEqualizer : public QObject
{
    Q_OBJECT

private slots:
    void initTestCase()
    {
        QCoreApplication::setOrganizationName(QStringLiteral("PulseTest"));
        QCoreApplication::setApplicationName(QStringLiteral("EqualizerUnitTest"));
        QSettings settings;
        settings.clear();
        settings.sync();
    }

    void testTenBandsPeakingBoostAndCut()
    {
        AudioEqualizerDsp dsp;
        // Плоский режим — уровень сигнала должен совпадать с входным
        QAudioBuffer buf1k = makeStereoSineBuffer(1000.0, 48000, 4800, 0.25f);
        QByteArray flatOut;
        QVERIFY(dsp.processAudioBuffer(buf1k, flatOut));
        const double flatRms = channelRmsSteady(flatOut, 0);

        // Усиление полосы 1 кГц (индекс 5 среди {31,62,125,250,500,1000,2000,4000,8000,16000}) на +6 дБ (~2x)
        std::vector<double> gains(AudioEqualizerDsp::kNumBands, 0.0);
        gains[5] = 6.0;
        dsp.configure(true, 0.0, gains, 0.0, 0.0, 0.0);
        QByteArray boostOut;
        QVERIFY(dsp.processAudioBuffer(buf1k, boostOut));
        const double boostRms = channelRmsSteady(boostOut, 0);
        QVERIFY2(boostRms > flatRms * 1.8 && boostRms < flatRms * 2.2,
                 qPrintable(QStringLiteral("Ожидался подъём ~+6 дБ (2x): flat=%1 boost=%2").arg(flatRms).arg(boostRms)));

        // На высокой частоте 16 кГц полоса 1 кГц практически не влияет
        QAudioBuffer buf16k = makeStereoSineBuffer(16000.0, 48000, 4800, 0.25f);
        QByteArray out16k;
        dsp.reset();
        QVERIFY(dsp.processAudioBuffer(buf16k, out16k));
        const double offBandRms = channelRmsSteady(out16k, 0);
        QVERIFY(std::abs(offBandRms - flatRms) < 0.02);
    }

    void testBassAndTrebleShelves()
    {
        AudioEqualizerDsp dsp;
        std::vector<double> zeroGains(AudioEqualizerDsp::kNumBands, 0.0);
        dsp.configure(true, 0.0, zeroGains, 6.0, -6.0, 0.0);

        // НЧ-сигнал 40 Гц усиливается фильтром Bass Low-Shelf
        QAudioBuffer lowBuf = makeStereoSineBuffer(40.0, 48000, 9600, 0.2f);
        QByteArray lowOut;
        QVERIFY(dsp.processAudioBuffer(lowBuf, lowOut));
        const double lowRms = channelRmsSteady(lowOut, 0);
        const double refRms = 0.2 / std::sqrt(2.0);
        QVERIFY(lowRms > refRms * 1.7);

        // ВЧ-сигнал 15 кГц ослабляется фильтром Treble High-Shelf
        dsp.reset();
        QAudioBuffer highBuf = makeStereoSineBuffer(15000.0, 48000, 4800, 0.2f);
        QByteArray highOut;
        QVERIFY(dsp.processAudioBuffer(highBuf, highOut));
        const double highRms = channelRmsSteady(highOut, 0);
        QVERIFY(highRms < refRms * 0.65);
    }

    void testChannelBalanceAndSoftLimiter()
    {
        AudioEqualizerDsp dsp;
        std::vector<double> zeroGains(AudioEqualizerDsp::kNumBands, 0.0);
        // Сдвиг баланса полностью вправо (+1.0) должен заглушить левый канал
        dsp.configure(true, 0.0, zeroGains, 0.0, 0.0, 1.0);
        QAudioBuffer buf = makeStereoSineBuffer(500.0, 48000, 2400, 0.25f);
        QByteArray out;
        QVERIFY(dsp.processAudioBuffer(buf, out));
        QVERIFY(channelRmsSteady(out, 0) < 1e-5);
        QVERIFY(channelRmsSteady(out, 1) > 0.15);

        // Проверка плавности переключения параметров без скачка амплитуды (щелчка) на границе блока
        dsp.configure(true, 0.0, zeroGains, 0.0, 0.0, 0.0);
        QByteArray warmOut;
        QVERIFY(dsp.processAudioBuffer(buf, warmOut));
        const float *warmSamples = reinterpret_cast<const float *>(warmOut.constData());
        const float lastSampleBeforeChange = warmSamples[(buf.frameCount() - 1) * 2];

        std::vector<double> maxBoostGains(AudioEqualizerDsp::kNumBands, 0.0);
        maxBoostGains[2] = 12.0; // резкий скачок на +12 дБ на 125 Гц
        maxBoostGains[4] = 12.0; // и на 500 Гц (частота буфера buf)
        dsp.configure(true, 4.0, maxBoostGains, 8.0, 0.0, 0.0);
        QByteArray jumpOut;
        QVERIFY(dsp.processAudioBuffer(buf, jumpOut));
        const float *jumpSamples = reinterpret_cast<const float *>(jumpOut.constData());
        const float firstSampleAfterChange = jumpSamples[0];
        QVERIFY2(std::abs(firstSampleAfterChange - lastSampleBeforeChange) < 0.08f,
                 qPrintable(QStringLiteral("Обнаружен щелчок при изменении настроек: delta=%1")
                            .arg(std::abs(firstSampleAfterChange - lastSampleBeforeChange))));

        // Проверка мягкого лимитера: экстремальное предусиление (+12 дБ на громком сигнале) не выходит за [-1, 1]
        dsp.configure(true, 12.0, zeroGains, 12.0, 0.0, 0.0);
        QAudioBuffer hotBuf = makeStereoSineBuffer(60.0, 48000, 4800, 0.9f);
        QByteArray hotOut;
        QVERIFY(dsp.processAudioBuffer(hotBuf, hotOut));
        const float *samples = reinterpret_cast<const float *>(hotOut.constData());
        const int count = hotOut.size() / static_cast<int>(sizeof(float));
        for (int i = 0; i < count; ++i) {
            QVERIFY(samples[i] <= 1.0f && samples[i] >= -1.0f);
        }
    }

    void testManagerPresetsAndLegacyMigration()
    {
        // Имитируем старый профиль QSettings с 5 полосами и пресетом Rock
        {
            QSettings s;
            s.beginGroup(QStringLiteral("Equalizer"));
            s.setValue(QStringLiteral("enabled"), true);
            s.setValue(QStringLiteral("preset"), QStringLiteral("Рок (Rock)"));
            s.setValue(QStringLiteral("preamp"), 2.0);
            s.setValue(QStringLiteral("gains"), QVariantList{4.5, 2.0, -1.0, 3.0, 4.0});
            s.endGroup();
            s.sync();
        }

        EqualizerManager mgr;
        QCOMPARE(mgr.bands().size(), 10);
        QCOMPARE(mgr.isEnabled(), true);
        QCOMPARE(mgr.preamp(), 2.0);
        QCOMPARE(mgr.gainsList().at(0).toDouble(), 4.5);

        mgr.setBass(3.5);
        mgr.setTreble(-2.0);
        mgr.setBalance(-0.25);
        mgr.setMono(true);
        QCOMPARE(mgr.bass(), 3.5);
        QCOMPARE(mgr.treble(), -2.0);
        QCOMPARE(mgr.balance(), -0.25);
        QCOMPARE(mgr.isMono(), true);

        // Проверка моно-суммирования в DSP: левый и правый каналы становятся идентичными
        AudioEqualizerDsp monoDsp;
        std::vector<double> zeroGains(AudioEqualizerDsp::kNumBands, 0.0);
        monoDsp.configure(true, 0.0, zeroGains, 0.0, 0.0, 0.0, true);
        QAudioFormat fmt;
        fmt.setSampleRate(48000);
        fmt.setChannelCount(2);
        fmt.setSampleFormat(QAudioFormat::Float);
        QByteArray stereoRaw(4 * 2 * static_cast<int>(sizeof(float)), '\0');
        float *sPtr = reinterpret_cast<float *>(stereoRaw.data());
        sPtr[0] = 0.6f; sPtr[1] = -0.2f; // L=0.6, R=-0.2 -> Mono=0.2
        sPtr[2] = 0.4f; sPtr[3] = 0.0f;  // L=0.4, R=0.0  -> Mono=0.2
        QAudioBuffer stereoBuf(stereoRaw, fmt);
        QByteArray monoOut;
        QVERIFY(monoDsp.processAudioBuffer(stereoBuf, monoOut));
        const float *mPtr = reinterpret_cast<const float *>(monoOut.constData());
        QVERIFY(std::abs(mPtr[0] - 0.2f) < 1e-4f);
        QVERIFY(std::abs(mPtr[1] - 0.2f) < 1e-4f);
        QVERIFY(std::abs(mPtr[2] - 0.2f) < 1e-4f);
        QVERIFY(std::abs(mPtr[3] - 0.2f) < 1e-4f);

        mgr.resetToFlat();
        QCOMPARE(mgr.preamp(), 0.0);
        QCOMPARE(mgr.bass(), 0.0);
        QCOMPARE(mgr.treble(), 0.0);
        QCOMPARE(mgr.balance(), 0.0);
        QCOMPARE(mgr.isMono(), false);
        for (const QVariant &v : mgr.gainsList()) {
            QCOMPARE(v.toDouble(), 0.0);
        }

        // Проверка пресетов для Bowers & Wilkins Px7 S2e
        const QStringList bwPresets = {
            QStringLiteral("B&W Px7 S2e (Нейтральный / Harman)"),
            QStringLiteral("B&W Px7 S2e (Чистый бас / Punch)"),
            QStringLiteral("B&W Px7 S2e (Вокал и детали)"),
            QStringLiteral("B&W Px7 S2e (Тёплый / Вечерний)")
        };
        for (const QString &name : bwPresets) {
            QVERIFY(mgr.presets().contains(name));
            mgr.setPreset(name);
            QCOMPARE(mgr.currentPreset(), name);
            QCOMPARE(mgr.gainsList().size(), 10);
        }
        mgr.resetToFlat();

        // Проверка Crossfeed и параметрического AutoEQ в AudioEqualizerDsp
        AudioEqualizerDsp advDsp;
        std::vector<AudioEqualizerDsp::PeqBandSpec> peq = {
            { AudioEqualizerDsp::PeqPeaking, 1000.0, -6.0, 2.0 }
        };
        advDsp.configure(true, 0.0, zeroGains, 0.0, 0.0, 0.0, false);
        advDsp.setAdvancedDsp(true, true, 0.5, peq, 0.0);

        QAudioBuffer test1k = makeStereoSineBuffer(1000.0, 48000, 4800, 0.25f);
        QByteArray peqOut;
        QVERIFY(advDsp.processAudioBuffer(test1k, peqOut));
        // На частоте 1 кГц фильтр -6 дБ должен ослабить сигнал примерно в ~2 раза
        const double peqRms = channelRmsSteady(peqOut, 0);
        QVERIFY(peqRms < 0.14);
    }

    void testPerDeviceProfilesAndAutoEqIsolation()
    {
        QSettings settings;
        settings.clear();
        settings.sync();

        EqualizerManager mgr;
        mgr.setDeviceProfilesEnabled(true);

        // 1. Первое устройство — наушники с Рок-пресетом, Crossfeed и AutoEQ
        mgr.onAudioDeviceChanged(QStringLiteral("dev_hp"), QStringLiteral("USB Headphones"));
        mgr.setEnabled(true);
        mgr.setPreset(QStringLiteral("Рок (Rock)"));
        mgr.setCrossfeedEnabled(true);

        QTemporaryFile autoEqFile;
        QVERIFY(autoEqFile.open());
        {
            QTextStream ts(&autoEqFile);
            ts << "Preamp: -3.5 dB\n";
            ts << "Filter 1: ON PK Fc 1000 Hz Gain -4.0 dB Q 1.5\n";
        }
        autoEqFile.close();
        QVERIFY(mgr.importAutoEqFile(QUrl::fromLocalFile(autoEqFile.fileName())));
        QVERIFY(mgr.hasAutoEq());
        QCOMPARE(mgr.autoEqBandCount(), 1);

        // 2. Переключаемся на новое устройство (динамики) — настройки наушников не должны протекать
        mgr.onAudioDeviceChanged(QStringLiteral("dev_spk"), QStringLiteral("Desktop Speakers"));
        QCOMPARE(mgr.isEnabled(), false);
        QCOMPARE(mgr.currentPreset(), QStringLiteral("Обычный (Flat)"));
        QCOMPARE(mgr.hasAutoEq(), false);
        QCOMPARE(mgr.isCrossfeedEnabled(), false);

        mgr.setEnabled(true);
        mgr.setPreset(QStringLiteral("Джаз (Jazz)"));

        // Проверяем сводку неактивного профиля (наушники)
        const QString hpSummary = mgr.deviceEqSummary(QStringLiteral("dev_hp"));
        QVERIFY(hpSummary.contains(QStringLiteral("Рок")));
        QVERIFY(hpSummary.contains(QStringLiteral("AutoEQ")));

        // 3. Возвращаемся на наушники — должны восстановиться Рок, Crossfeed и AutoEQ
        mgr.onAudioDeviceChanged(QStringLiteral("dev_hp"), QStringLiteral("USB Headphones"));
        QCOMPARE(mgr.isEnabled(), true);
        QCOMPARE(mgr.currentPreset(), QStringLiteral("Рок (Rock)"));
        QCOMPARE(mgr.isCrossfeedEnabled(), true);
        QCOMPARE(mgr.hasAutoEq(), true);
        QCOMPARE(mgr.autoEqBandCount(), 1);
        QCOMPARE(mgr.autoEqPreamp(), -3.5);

        // 4. Сброс профиля наушников очищает только наушники
        mgr.resetCurrentDeviceProfile();
        QCOMPARE(mgr.isEnabled(), false);
        QCOMPARE(mgr.hasAutoEq(), false);

        mgr.onAudioDeviceChanged(QStringLiteral("dev_spk"), QStringLiteral("Desktop Speakers"));
        QCOMPARE(mgr.isEnabled(), true);
        QCOMPARE(mgr.currentPreset(), QStringLiteral("Джаз (Jazz)"));

        // 5. Проверка параметрического редактирования PEQ и авто-преампа
        mgr.loadDefaultPeqTemplate();
        QCOMPARE(mgr.autoEqBandCount(), 4);
        QCOMPARE(mgr.peqBandsList().size(), 4);

        mgr.addPeqBand(0, 3200.0, 4.5, 1.8);
        QCOMPARE(mgr.autoEqBandCount(), 5);
        mgr.updatePeqBand(4, 2, 8000.0, 2.5, 0.71);
        const QVariantMap updated = mgr.peqBandsList().at(4).toMap();
        QCOMPARE(updated.value(QStringLiteral("type")).toInt(), 2);
        QCOMPARE(updated.value(QStringLiteral("freq")).toDouble(), 8000.0);
        QCOMPARE(updated.value(QStringLiteral("gain")).toDouble(), 2.5);

        mgr.removePeqBand(4);
        QCOMPARE(mgr.autoEqBandCount(), 4);

        mgr.setPreset(QStringLiteral("Усиление басов (Bass Boost)"));
        mgr.autoAdjustPreamp();
        QVERIFY(mgr.preamp() < 0.0);
    }

    void testLoudnessNightModeAndLimiterReduction()
    {
        QSettings settings;
        settings.clear();
        settings.sync();

        std::vector<double> zeroGains(AudioEqualizerDsp::kNumBands, 0.0);
        std::vector<AudioEqualizerDsp::PeqBandSpec> noPeq;

        // 1. Тонкомпенсация должна работать даже при выключенном 10-полосном EQ
        AudioEqualizerDsp loudDsp;
        loudDsp.configure(false, 0.0, zeroGains, 0.0, 0.0, 0.0, false);
        QVERIFY(!loudDsp.isAnyDspActive());

        loudDsp.setAdvancedDsp(true, false, 0.35, noPeq, 0.0, true, 0.20, false);
        QVERIFY(loudDsp.isAnyDspActive());

        QAudioBuffer subBuf = makeStereoSineBuffer(60.0, 48000, 4800, 0.15f);
        QByteArray loudLowOut;
        QVERIFY(loudDsp.processAudioBuffer(subBuf, loudLowOut));
        const double bassBoostedRms = channelRmsSteady(loudLowOut, 0);

        // На высокой громкости (85%) тонкомпенсация автоматически уходит в ноль (байпас кривой)
        loudDsp.setAdvancedDsp(true, false, 0.35, noPeq, 0.0, true, 0.85, false);
        loudDsp.reset();
        QByteArray loudFlatOut;
        QVERIFY(loudDsp.processAudioBuffer(subBuf, loudFlatOut));
        const double bassFlatRms = channelRmsSteady(loudFlatOut, 0);
        QVERIFY(bassBoostedRms > bassFlatRms * 1.25);

        // 2. Ночной режим (DRC) поднимает тихие фрагменты и мягко сжимает пики
        AudioEqualizerDsp drcDsp;
        drcDsp.configure(false, 0.0, zeroGains, 0.0, 0.0, 0.0, false);
        drcDsp.setAdvancedDsp(true, false, 0.35, noPeq, 0.0, false, 1.0, true);
        QVERIFY(drcDsp.isAnyDspActive());

        QAudioBuffer quietBuf = makeStereoSineBuffer(1000.0, 48000, 4800, 0.03f);
        QByteArray quietDrcOut;
        QVERIFY(drcDsp.processAudioBuffer(quietBuf, quietDrcOut));
        const double quietBoostedRms = channelRmsSteady(quietDrcOut, 0);
        const QByteArray quietRaw(quietBuf.constData<const char>(), quietBuf.byteCount());
        QVERIFY(quietBoostedRms > channelRmsSteady(quietRaw, 0) * 1.4);

        // 3. Индикатор срабатывания лимитера (Gain Reduction в дБ)
        AudioEqualizerDsp limDsp;
        limDsp.configure(true, 0.0, zeroGains, 0.0, 0.0, 0.0, false);
        limDsp.setAdvancedDsp(true, false, 0.35, noPeq, 0.0, false, 1.0, false);
        QByteArray quietOut;
        QVERIFY(limDsp.processAudioBuffer(quietBuf, quietOut));
        QCOMPARE(limDsp.limiterReductionDb(), 0.0f);

        limDsp.configure(true, 12.0, zeroGains, 0.0, 0.0, 0.0, false);
        QAudioBuffer hotBuf = makeStereoSineBuffer(120.0, 48000, 4800, 0.90f);
        QByteArray hotOut;
        QVERIFY(limDsp.processAudioBuffer(hotBuf, hotOut));
        QVERIFY(limDsp.limiterReductionDb() > 1.0f);

        // 4. Проверка сохранения Loudness и NightMode в EqualizerManager
        EqualizerManager mgr;
        mgr.setDeviceProfilesEnabled(true);
        mgr.onAudioDeviceChanged(QStringLiteral("hp1"), QStringLiteral("Headphones"));
        mgr.setLoudnessEnabled(true);
        mgr.setNightModeEnabled(true);
        QCOMPARE(mgr.isLoudnessEnabled(), true);
        QCOMPARE(mgr.isNightModeEnabled(), true);

        mgr.onAudioDeviceChanged(QStringLiteral("spk1"), QStringLiteral("Speakers"));
        QCOMPARE(mgr.isLoudnessEnabled(), false);
        QCOMPARE(mgr.isNightModeEnabled(), false);

        mgr.onAudioDeviceChanged(QStringLiteral("hp1"), QStringLiteral("Headphones"));
        QCOMPARE(mgr.isLoudnessEnabled(), true);
        QCOMPARE(mgr.isNightModeEnabled(), true);
    }

    void test64BitFiltersTruePeakAndHarmonics()
    {
        std::vector<double> zeroGains(AudioEqualizerDsp::kNumBands, 0.0);
        std::vector<AudioEqualizerDsp::PeqBandSpec> noPeq;

        // 1. Проверка 64-битного каскада BiquadFilter::processDouble (нет накопления ошибки округления)
        BiquadFilter f64;
        f64.setupPeaking(25.0, 48000.0, 6.0, 4.0);
        double acc = 0.0;
        for (int i = 0; i < 4000; ++i) {
            const double sample = 0.1 * std::sin(2.0 * M_PI * 25.0 * i / 48000.0);
            acc = f64.processDouble(sample, 0);
        }
        QVERIFY(std::isfinite(acc));

        // 2. Проверка 2x True-Peak Oversampling: межсэмпловый пик на Fs/4 (сэмплы +/-0.72 дают пик ~1.02)
        AudioEqualizerDsp tpDsp;
        tpDsp.configure(false, 0.0, zeroGains, 0.0, 0.0, 0.0, false);
        tpDsp.setAdvancedDsp(true, false, 0.35, noPeq, 0.0, false, 1.0, false, 0.0, 0.0);
        QAudioFormat fmt;
        fmt.setSampleRate(48000);
        fmt.setChannelCount(2);
        fmt.setSampleFormat(QAudioFormat::Float);
        QByteArray interRaw(2048 * 2 * static_cast<int>(sizeof(float)), '\0');
        float *tpSamples = reinterpret_cast<float *>(interRaw.data());
        for (int i = 0; i < 2048; ++i) {
            // Частота ~Fs/4 со сдвигом фазы pi/4: сэмплы равны +-0.90 / sqrt(2) * 1.4 = +-0.89,
            // но истинный межсэмпловый пик на 45 град достигает 0.89 * sqrt(2) ~= 1.26 > 0.94!
            const float val = (i % 4 == 0) ? 0.89f : ((i % 4 == 1) ? 0.89f : -0.89f);
            tpSamples[i * 2] = val;
            tpSamples[i * 2 + 1] = val;
        }
        QAudioBuffer tpBuf(interRaw, fmt);
        QByteArray tpOut;
        QVERIFY(tpDsp.processAudioBuffer(tpBuf, tpOut));
        QVERIFY(tpDsp.limiterReductionDb() > 0.4f);

        // 3. Проверка ламповой сатурации 2-й гармоники (без смещения DC) и суб-гармоник
        AudioEqualizerDsp harmDsp;
        harmDsp.configure(false, 0.0, zeroGains, 0.0, 0.0, 0.0, false);
        harmDsp.setAdvancedDsp(true, false, 0.35, noPeq, 0.0, false, 1.0, false, 0.85, 0.80);
        QVERIFY(harmDsp.isAnyDspActive());

        // 100 Гц, 24000 сэмплов (500 мс @ 48 кГц): ровно целое число периодов (25 во второй половине) после прогрева DC-фильтра
        QAudioBuffer bassBuf = makeStereoSineBuffer(100.0, 48000, 24000, 0.25f);
        QByteArray harmOut;
        QVERIFY(harmDsp.processAudioBuffer(bassBuf, harmOut));
        const float *hPtr = reinterpret_cast<const float *>(harmOut.constData());
        double dcSum = 0.0;
        const int hFrames = harmOut.size() / (2 * static_cast<int>(sizeof(float)));
        for (int i = hFrames / 2; i < hFrames; ++i) {
            dcSum += hPtr[i * 2];
        }
        const double meanDc = std::abs(dcSum / (hFrames - hFrames / 2));
        QVERIFY(meanDc < 0.002); // DC-смещение полностью подавлено
        QVERIFY(channelRmsSteady(harmOut, 0) > 0.16);

        // 4. Проверка сохранения Warmth и SubHarmonic в EqualizerManager
        QSettings s;
        s.clear();
        s.sync();
        EqualizerManager mgr;
        mgr.setWarmthEnabled(true);
        mgr.setWarmthLevel(0.65);
        mgr.setSubHarmonicEnabled(true);
        mgr.setSubHarmonicLevel(0.50);
        QCOMPARE(mgr.isWarmthEnabled(), true);
        QCOMPARE(mgr.warmthLevel(), 0.65);
        QCOMPARE(mgr.isSubHarmonicEnabled(), true);
        QCOMPARE(mgr.subHarmonicLevel(), 0.50);
    }
};

QTEST_MAIN(TestEqualizer)
#include "test_equalizer.moc"
