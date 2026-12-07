#include "audioequalizerdsp.h"
#include <QAudioFormat>
#include <array>
#include <cmath>
#include <cstring>
#include <algorithm>

namespace {

constexpr int kSubBlockFrames = 32;      // ~0.67 мс @ 48 кГц для плавной интерполяции коэффициентов
constexpr double kMaxStepDb = 0.25;      // Макс. шаг изменения дБ на подблок (~16 мс на скачок 6 дБ)
constexpr double kOctaveQ = 1.41;        // 1-октавная добротность ISO-полос
constexpr int kMaxInlineChannels = 8;

inline double softLimit(double x)
{
    if (x <= 0.85 && x >= -0.85) {
        return x;
    }
    if (x > 0.85) {
        return 0.85 + 0.15 * std::tanh((x - 0.85) / 0.15);
    }
    return -0.85 + 0.15 * std::tanh((x + 0.85) / 0.15);
}

inline double moveToward(double current, double target, double maxStep)
{
    const double diff = target - current;
    if (std::abs(diff) <= maxStep) {
        return target;
    }
    return current + (diff > 0.0 ? maxStep : -maxStep);
}

} // namespace

AudioEqualizerDsp::AudioEqualizerDsp()
{
    updateAllFiltersFromCurrentLocked();
}

void AudioEqualizerDsp::setEnabled(bool enabled)
{
    m_enabled.store(enabled, std::memory_order_release);
}

bool AudioEqualizerDsp::isEnabled() const
{
    return m_enabled.load(std::memory_order_acquire);
}

void AudioEqualizerDsp::setPreamp(double db)
{
    QMutexLocker locker(&m_mutex);
    m_preampDb = std::clamp(db, -12.0, 12.0);
    m_targetPreampLinear = std::pow(10.0, m_preampDb / 20.0);
}

double AudioEqualizerDsp::preamp() const
{
    QMutexLocker locker(&m_mutex);
    return m_preampDb;
}

void AudioEqualizerDsp::setBandGain(int index, double gainDb)
{
    if (index < 0 || index >= kNumBands) return;
    QMutexLocker locker(&m_mutex);
    m_targetGains[index] = std::clamp(gainDb, -15.0, 15.0);
}

void AudioEqualizerDsp::setAllGains(const std::vector<double> &gains)
{
    QMutexLocker locker(&m_mutex);
    for (int i = 0; i < kNumBands; ++i) {
        const double val = (static_cast<size_t>(i) < gains.size()) ? gains[i] : 0.0;
        m_targetGains[i] = std::clamp(val, -15.0, 15.0);
    }
}

void AudioEqualizerDsp::setBassGain(double gainDb)
{
    QMutexLocker locker(&m_mutex);
    m_targetBassDb = std::clamp(gainDb, -12.0, 12.0);
}

double AudioEqualizerDsp::bassGain() const
{
    QMutexLocker locker(&m_mutex);
    return m_targetBassDb;
}

void AudioEqualizerDsp::setTrebleGain(double gainDb)
{
    QMutexLocker locker(&m_mutex);
    m_targetTrebleDb = std::clamp(gainDb, -12.0, 12.0);
}

double AudioEqualizerDsp::trebleGain() const
{
    QMutexLocker locker(&m_mutex);
    return m_targetTrebleDb;
}

void AudioEqualizerDsp::setBalance(double balance)
{
    QMutexLocker locker(&m_mutex);
    m_balance = std::clamp(balance, -1.0, 1.0);
    m_targetLeftGain = (m_balance > 0.0) ? (1.0 - m_balance) : 1.0;
    m_targetRightGain = (m_balance < 0.0) ? (1.0 + m_balance) : 1.0;
}

double AudioEqualizerDsp::balance() const
{
    QMutexLocker locker(&m_mutex);
    return m_balance;
}

void AudioEqualizerDsp::setMono(bool mono)
{
    m_mono.store(mono, std::memory_order_release);
}

bool AudioEqualizerDsp::isMono() const
{
    return m_mono.load(std::memory_order_acquire);
}

void AudioEqualizerDsp::configure(bool enabled,
                                  double preampDb,
                                  const std::vector<double> &gains,
                                  double bassDb,
                                  double trebleDb,
                                  double balance,
                                  bool mono)
{
    m_enabled.store(enabled, std::memory_order_release);
    m_mono.store(mono, std::memory_order_release);
    QMutexLocker locker(&m_mutex);
    m_preampDb = std::clamp(preampDb, -12.0, 12.0);
    m_targetPreampLinear = std::pow(10.0, (m_preampDb + m_peqPreampDb) / 20.0);
    for (int i = 0; i < kNumBands; ++i) {
        const double val = (static_cast<size_t>(i) < gains.size()) ? gains[i] : 0.0;
        m_targetGains[i] = std::clamp(val, -15.0, 15.0);
    }
    m_targetBassDb = std::clamp(bassDb, -12.0, 12.0);
    m_targetTrebleDb = std::clamp(trebleDb, -12.0, 12.0);
    m_balance = std::clamp(balance, -1.0, 1.0);
    m_targetLeftGain = (m_balance > 0.0) ? (1.0 - m_balance) : 1.0;
    m_targetRightGain = (m_balance < 0.0) ? (1.0 + m_balance) : 1.0;
}

void AudioEqualizerDsp::setAdvancedDsp(bool limiterEnabled,
                                       bool crossfeedEnabled,
                                       double crossfeedLevel,
                                       const std::vector<PeqBandSpec> &peqBands,
                                       double peqPreampDb,
                                       bool loudnessEnabled,
                                       double loudnessVolume,
                                       bool nightModeEnabled,
                                       double tubeWarmthLevel,
                                       double subHarmonicLevel)
{
    m_limiterEnabled.store(limiterEnabled, std::memory_order_release);
    m_crossfeedEnabled.store(crossfeedEnabled, std::memory_order_release);
    m_loudnessEnabled.store(loudnessEnabled, std::memory_order_release);
    m_nightModeEnabled.store(nightModeEnabled, std::memory_order_release);
    const double clampedWarmth = std::clamp(tubeWarmthLevel, 0.0, 1.0);
    const double clampedSubHarm = std::clamp(subHarmonicLevel, 0.0, 1.0);
    m_warmthActive.store(clampedWarmth > 0.001, std::memory_order_release);
    m_subHarmonicActive.store(clampedSubHarm > 0.001, std::memory_order_release);

    QMutexLocker locker(&m_mutex);
    m_crossfeedLevel = std::clamp(crossfeedLevel, 0.0, 1.0);
    m_tubeWarmthLevel = clampedWarmth;
    m_subHarmonicLevel = clampedSubHarm;
    m_peqPreampDb = std::clamp(peqPreampDb, -15.0, 6.0);
    m_targetPreampLinear = std::pow(10.0, (m_preampDb + m_peqPreampDb) / 20.0);

    m_loudnessVolume = std::clamp(loudnessVolume, 0.0, 1.0);
    if (loudnessEnabled) {
        // Контур Флетчера-Мэнсона: лёгкий тёплый баланс даже на 85-100% громкости и полный подъём на тихой
        const double t = std::clamp((0.85 - m_loudnessVolume) / 0.70, 0.0, 1.0);
        const double curve = std::pow(t, 1.05);
        m_targetLoudnessLowDb = 2.0 + 5.5 * curve;
        m_targetLoudnessHighDb = 1.0 + 3.2 * curve;
    } else {
        m_targetLoudnessLowDb = 0.0;
        m_targetLoudnessHighDb = 0.0;
    }

    m_peqSpecs.clear();
    const int count = std::min(static_cast<int>(peqBands.size()), kMaxPeqBands);
    m_peqSpecs.reserve(count);
    for (int i = 0; i < count; ++i) {
        m_peqSpecs.push_back(peqBands[i]);
    }
    for (int i = 0; i < kMaxPeqBands; ++i) {
        if (i < count) {
            const auto &sp = m_peqSpecs[i];
            if (sp.type == PeqLowShelf) {
                m_peqFilters[i].setupLowShelf(sp.freq, m_sampleRate, sp.gainDb, sp.q);
            } else if (sp.type == PeqHighShelf) {
                m_peqFilters[i].setupHighShelf(sp.freq, m_sampleRate, sp.gainDb, sp.q);
            } else {
                m_peqFilters[i].setupPeaking(sp.freq, m_sampleRate, sp.gainDb, sp.q);
            }
        } else {
            m_peqFilters[i].setUnity();
            m_peqFilters[i].reset();
        }
    }
}

bool AudioEqualizerDsp::isAnyDspActive() const
{
    return m_enabled.load(std::memory_order_acquire)
        || m_loudnessEnabled.load(std::memory_order_acquire)
        || m_nightModeEnabled.load(std::memory_order_acquire)
        || m_warmthActive.load(std::memory_order_acquire)
        || m_subHarmonicActive.load(std::memory_order_acquire);
}

void AudioEqualizerDsp::reset()
{
    QMutexLocker locker(&m_mutex);
    for (int i = 0; i < kNumBands; ++i) {
        m_filters[i].reset();
    }
    for (int i = 0; i < kMaxPeqBands; ++i) {
        m_peqFilters[i].reset();
    }
    m_bassFilter.reset();
    m_trebleFilter.reset();
    m_loudnessLowFilter.reset();
    m_loudnessHighFilter.reset();
    m_cfLpL = 0.0;
    m_cfLpR = 0.0;
    m_cfDelayL.fill(0.0);
    m_cfDelayR.fill(0.0);
    m_cfDelayIdx = 0;
    m_tubeDc.fill(0.0);
    m_tubeWarmthLp.fill(0.0);
    m_subLpLow.fill(0.0);
    m_subLpHigh.fill(0.0);
    m_subHarmLp.fill(0.0);
    m_subHarmDc.fill(0.0);
    for (auto &hist : m_tpHist) {
        hist.fill(0.0);
    }
    m_limiterEnv = 0.0;
    m_drcEnv = 0.0;
    m_limiterReductionDb.store(0.0f, std::memory_order_release);
    m_needsSnapOnFirstBuffer = true;
}

void AudioEqualizerDsp::snapCurrentToTargetLocked()
{
    for (int i = 0; i < kNumBands; ++i) {
        m_currentGains[i] = m_targetGains[i];
    }
    m_currentBassDb = m_targetBassDb;
    m_currentTrebleDb = m_targetTrebleDb;
    m_currentLoudnessLowDb = m_targetLoudnessLowDb;
    m_currentLoudnessHighDb = m_targetLoudnessHighDb;
    m_currentPreampLinear = m_targetPreampLinear;
    m_currentLeftGain = m_targetLeftGain;
    m_currentRightGain = m_targetRightGain;
    m_needsSnapOnFirstBuffer = false;
    updateAllFiltersFromCurrentLocked();
}

void AudioEqualizerDsp::updateAllFiltersFromCurrentLocked()
{
    for (int i = 0; i < kNumBands; ++i) {
        m_filters[i].setupPeaking(m_frequencies[i], m_sampleRate, m_currentGains[i], kOctaveQ);
    }
    m_bassFilter.setupLowShelf(90.0, m_sampleRate, m_currentBassDb, 0.707);
    m_trebleFilter.setupHighShelf(10000.0, m_sampleRate, m_currentTrebleDb, 0.707);
    m_loudnessLowFilter.setupLowShelf(85.0, m_sampleRate, m_currentLoudnessLowDb, 0.707);
    m_loudnessHighFilter.setupHighShelf(10000.0, m_sampleRate, m_currentLoudnessHighDb, 0.707);
    const int peqCount = std::min(static_cast<int>(m_peqSpecs.size()), kMaxPeqBands);
    for (int i = 0; i < peqCount; ++i) {
        const auto &sp = m_peqSpecs[i];
        if (sp.type == PeqLowShelf) {
            m_peqFilters[i].setupLowShelf(sp.freq, m_sampleRate, sp.gainDb, sp.q);
        } else if (sp.type == PeqHighShelf) {
            m_peqFilters[i].setupHighShelf(sp.freq, m_sampleRate, sp.gainDb, sp.q);
        } else {
            m_peqFilters[i].setupPeaking(sp.freq, m_sampleRate, sp.gainDb, sp.q);
        }
    }
}

bool AudioEqualizerDsp::stepFiltersTowardTargetLocked()
{
    bool anyStepped = false;
    for (int i = 0; i < kNumBands; ++i) {
        if (std::abs(m_currentGains[i] - m_targetGains[i]) > 1e-4) {
            m_currentGains[i] = moveToward(m_currentGains[i], m_targetGains[i], kMaxStepDb);
            m_filters[i].setupPeaking(m_frequencies[i], m_sampleRate, m_currentGains[i], kOctaveQ);
            anyStepped = true;
        }
    }
    if (std::abs(m_currentBassDb - m_targetBassDb) > 1e-4) {
        m_currentBassDb = moveToward(m_currentBassDb, m_targetBassDb, kMaxStepDb);
        m_bassFilter.setupLowShelf(90.0, m_sampleRate, m_currentBassDb, 0.707);
        anyStepped = true;
    }
    if (std::abs(m_currentTrebleDb - m_targetTrebleDb) > 1e-4) {
        m_currentTrebleDb = moveToward(m_currentTrebleDb, m_targetTrebleDb, kMaxStepDb);
        m_trebleFilter.setupHighShelf(10000.0, m_sampleRate, m_currentTrebleDb, 0.707);
        anyStepped = true;
    }
    if (std::abs(m_currentLoudnessLowDb - m_targetLoudnessLowDb) > 1e-4) {
        m_currentLoudnessLowDb = moveToward(m_currentLoudnessLowDb, m_targetLoudnessLowDb, kMaxStepDb);
        m_loudnessLowFilter.setupLowShelf(85.0, m_sampleRate, m_currentLoudnessLowDb, 0.707);
        anyStepped = true;
    }
    if (std::abs(m_currentLoudnessHighDb - m_targetLoudnessHighDb) > 1e-4) {
        m_currentLoudnessHighDb = moveToward(m_currentLoudnessHighDb, m_targetLoudnessHighDb, kMaxStepDb);
        m_loudnessHighFilter.setupHighShelf(10000.0, m_sampleRate, m_currentLoudnessHighDb, 0.707);
        anyStepped = true;
    }
    return anyStepped;
}

bool AudioEqualizerDsp::processAudioBuffer(const QAudioBuffer &inBuffer, QByteArray &outBuffer)
{
    if (!inBuffer.isValid() || inBuffer.byteCount() <= 0) {
        return false;
    }

    const QAudioFormat format = inBuffer.format();
    const int frameCount = inBuffer.frameCount();
    const int channels = format.channelCount();
    const double sRate = static_cast<double>(format.sampleRate());

    if (frameCount <= 0 || channels <= 0) {
        return false;
    }

    outBuffer.resize(inBuffer.byteCount());
    const void *srcRaw = inBuffer.constData<void>();
    void *dstRaw = outBuffer.data();

    const QAudioFormat::SampleFormat sampleFmt = format.sampleFormat();
    if ((sampleFmt != QAudioFormat::Float && sampleFmt != QAudioFormat::Int16 && sampleFmt != QAudioFormat::Int32)
        || channels > kMaxInlineChannels) {
        std::memcpy(dstRaw, srcRaw, inBuffer.byteCount());
        return true;
    }

    QMutexLocker locker(&m_mutex);

    if (std::abs(m_sampleRate - sRate) > 1.0) {
        m_sampleRate = sRate > 0.0 ? sRate : 44100.0;
        updateAllFiltersFromCurrentLocked();
    }

    if (m_needsSnapOnFirstBuffer) {
        snapCurrentToTargetLocked();
    }

    // Коэффициенты атаки (~0.5 мс) и восстановления (~140 мс) для плавного stereo-linked лимитера
    const double envAttack = 1.0 - std::exp(-1.0 / (0.0005 * m_sampleRate));
    const double envRelease = 1.0 - std::exp(-1.0 / (0.140 * m_sampleRate));
    // Коэффициент плавного экспоненциального сглаживания линейных гейнов на сэмпл (~12 мс)
    const double gainAlpha = 1.0 - std::exp(-1.0 / (0.012 * m_sampleRate));

    auto readSampleDouble = [&](int idx) -> double {
        if (sampleFmt == QAudioFormat::Float) {
            return static_cast<double>(reinterpret_cast<const float *>(srcRaw)[idx]);
        }
        if (sampleFmt == QAudioFormat::Int16) {
            return static_cast<double>(reinterpret_cast<const qint16 *>(srcRaw)[idx]) / 32768.0;
        }
        return static_cast<double>(reinterpret_cast<const qint32 *>(srcRaw)[idx]) / 2147483648.0;
    };

    auto writeSampleDouble = [&](int idx, double s) {
        if (sampleFmt == QAudioFormat::Float) {
            reinterpret_cast<float *>(dstRaw)[idx] = static_cast<float>(s);
        } else if (sampleFmt == QAudioFormat::Int16) {
            reinterpret_cast<qint16 *>(dstRaw)[idx] =
                static_cast<qint16>(std::clamp(s * 32767.0, -32768.0, 32767.0));
        } else {
            reinterpret_cast<qint32 *>(dstRaw)[idx] =
                static_cast<qint32>(std::clamp(s * 2147483647.0, -2147483648.0, 2147483647.0));
        }
    };

    // Весь звуковой конвейер (EQ/PEQ, тембр, гармоники, crossfeed, DRC, True-Peak) работает в 64-битном double
    std::array<double, kMaxInlineChannels> frameBuf{};
    const bool eqEnabled = m_enabled.load(std::memory_order_acquire);
    const bool monoDownmix = eqEnabled && m_mono.load(std::memory_order_acquire) && channels >= 2;
    const bool useCrossfeed = eqEnabled && m_crossfeedEnabled.load(std::memory_order_acquire) && !monoDownmix && channels >= 2;
    const bool useLoudness = m_loudnessEnabled.load(std::memory_order_acquire);
    const bool useNightMode = m_nightModeEnabled.load(std::memory_order_acquire);
    const bool useWarmth = (m_tubeWarmthLevel > 0.001);
    const bool useSubHarmonic = (m_subHarmonicLevel > 0.001);
    const bool useLimiter = m_limiterEnabled.load(std::memory_order_acquire) || useNightMode;
    const int peqCount = eqEnabled ? std::min(static_cast<int>(m_peqSpecs.size()), kMaxPeqBands) : 0;

    // Огибающая ночного компрессора (атака ~8 мс, релиз ~180 мс)
    const double drcAttack = 1.0 - std::exp(-1.0 / (0.008 * m_sampleRate));
    const double drcRelease = 1.0 - std::exp(-1.0 / (0.180 * m_sampleRate));
    constexpr double kDrcThreshold = 0.1585; // -16 dBFS
    constexpr double kDrcMakeup = 2.3714;     // +7.5 dB
    double minLimiterGainInBuffer = 1.0;

    // Коэффициенты психоакустического суб-гармонического генератора (полоса основы 35..140 Гц -> саб + обертона)
    const double subLpLowAlpha = 1.0 - std::exp(-2.0 * M_PI * 35.0 / m_sampleRate);
    const double subLpHighAlpha = 1.0 - std::exp(-2.0 * M_PI * 140.0 / m_sampleRate);
    const double subHarmLpAlpha = 1.0 - std::exp(-2.0 * M_PI * 240.0 / m_sampleRate);
    const double dcBlockAlpha = 1.0 - std::exp(-2.0 * M_PI * 15.0 / m_sampleRate);
    const double subPunchMix = 0.38 * m_subHarmonicLevel;
    const double subMix = 0.68 * m_subHarmonicLevel;
    const double tubeDrive = 0.45 * m_tubeWarmthLevel;
    const double tubeComp = 1.0 - 0.06 * m_tubeWarmthLevel;
    const double tubeCutFreq = 16000.0 - 7000.0 * m_tubeWarmthLevel;
    const double tubeLpAlpha = 1.0 - std::exp(-2.0 * M_PI * tubeCutFreq / m_sampleRate);
    const double tubeSilkMix = 0.28 * m_tubeWarmthLevel;

    // Параметры Bauer/Meier Crossfeed (~700 Гц LP + ~300 мкс межканальная задержка)
    const double cfLpAlpha = 1.0 - std::exp(-2.0 * M_PI * 700.0 / m_sampleRate);
    const int cfDelaySamples = std::clamp(static_cast<int>(std::round(0.0003 * m_sampleRate)), 1, kCrossfeedBufSize - 1);
    const double cfFeed = m_crossfeedLevel * 0.42;
    const double cfDirect = 1.0 - cfFeed * 0.45;

    int f = 0;
    while (f < frameCount) {
        // Каждые kSubBlockFrames (32 сэмпла) плавно двигаем коэффициенты активных фильтров к цели
        stepFiltersTowardTargetLocked();
        const int blockEnd = std::min(frameCount, f + kSubBlockFrames);

        for (; f < blockEnd; ++f) {
            m_currentPreampLinear += gainAlpha * (m_targetPreampLinear - m_currentPreampLinear);
            m_currentLeftGain += gainAlpha * (m_targetLeftGain - m_currentLeftGain);
            m_currentRightGain += gainAlpha * (m_targetRightGain - m_currentRightGain);

            const double preamp = eqEnabled ? m_currentPreampLinear : 1.0;
            const double leftGain = eqEnabled ? m_currentLeftGain : 1.0;
            const double rightGain = eqEnabled ? m_currentRightGain : 1.0;

            const int baseIdx = f * channels;

            for (int c = 0; c < channels; ++c) {
                const int ch = std::min(c, 1);
                double s = readSampleDouble(baseIdx + c) * preamp;

                if (eqEnabled) {
                    for (int b = 0; b < kNumBands; ++b) {
                        s = m_filters[b].processDouble(s, ch);
                    }
                    for (int p = 0; p < peqCount; ++p) {
                        s = m_peqFilters[p].processDouble(s, ch);
                    }
                    s = m_bassFilter.processDouble(s, ch);
                    s = m_trebleFilter.processDouble(s, ch);
                }
                if (useLoudness || std::abs(m_currentLoudnessLowDb) > 0.02 || std::abs(m_currentLoudnessHighDb) > 0.02) {
                    s = m_loudnessLowFilter.processDouble(s, ch);
                    s = m_loudnessHighFilter.processDouble(s, ch);
                }

                // Психоакустический генератор суб-гармоник (саб-фундамент 35..140 Гц + тёплая 2-я октава)
                if (useSubHarmonic && c < 2) {
                    m_subLpLow[ch] += subLpLowAlpha * (s - m_subLpLow[ch]);
                    m_subLpHigh[ch] += subLpHighAlpha * (s - m_subLpHigh[ch]);
                    const double bassBand = m_subLpHigh[ch] - m_subLpLow[ch];
                    const double rect = std::abs(bassBand);
                    m_subHarmDc[ch] += dcBlockAlpha * (rect - m_subHarmDc[ch]);
                    const double acHarm = rect - m_subHarmDc[ch];
                    m_subHarmLp[ch] += subHarmLpAlpha * (acHarm - m_subHarmLp[ch]);
                    s += bassBand * subPunchMix + m_subHarmLp[ch] * subMix;
                }

                // Ламповая сатурация 2-й гармоники (асимметричный триод + удаление DC только на нелинейном члене + шёлк ВЧ)
                if (useWarmth && c < 2) {
                    const double harm = tubeDrive * (s * s);
                    m_tubeDc[ch] += dcBlockAlpha * (harm - m_tubeDc[ch]);
                    const double saturated = s * tubeComp + (harm - m_tubeDc[ch]);
                    m_tubeWarmthLp[ch] += tubeLpAlpha * (saturated - m_tubeWarmthLp[ch]);
                    s = saturated * (1.0 - tubeSilkMix) + m_tubeWarmthLp[ch] * tubeSilkMix;
                }

                frameBuf[c] = s;
            }

            if (monoDownmix) {
                const double monoSample = 0.5 * (frameBuf[0] + frameBuf[1]);
                frameBuf[0] = monoSample;
                frameBuf[1] = monoSample;
            } else if (useCrossfeed) {
                // Кольцевой буфер задержки + НЧ-фильтрация для естественной сцены в наушниках
                m_cfDelayL[m_cfDelayIdx] = frameBuf[0];
                m_cfDelayR[m_cfDelayIdx] = frameBuf[1];
                const int readIdx = (m_cfDelayIdx - cfDelaySamples + kCrossfeedBufSize) % kCrossfeedBufSize;
                m_cfLpL += cfLpAlpha * (m_cfDelayL[readIdx] - m_cfLpL);
                m_cfLpR += cfLpAlpha * (m_cfDelayR[readIdx] - m_cfLpR);
                m_cfDelayIdx = (m_cfDelayIdx + 1) % kCrossfeedBufSize;

                frameBuf[0] = frameBuf[0] * cfDirect + m_cfLpR * cfFeed;
                frameBuf[1] = frameBuf[1] * cfDirect + m_cfLpL * cfFeed;
            }

            frameBuf[0] *= leftGain;
            if (channels > 1) {
                frameBuf[1] *= rightGain;
            }

            // Ночной режим: мягкий широкополосный компрессор динамического диапазона (Ratio 3.2:1)
            if (useNightMode) {
                double drcPeak = 0.0;
                for (int c = 0; c < channels; ++c) {
                    drcPeak = std::max(drcPeak, std::abs(frameBuf[c]));
                }
                if (drcPeak > m_drcEnv) {
                    m_drcEnv += drcAttack * (drcPeak - m_drcEnv);
                } else {
                    m_drcEnv += drcRelease * (drcPeak - m_drcEnv);
                }
                double drcGain = kDrcMakeup;
                if (m_drcEnv > kDrcThreshold) {
                    drcGain *= std::pow(kDrcThreshold / m_drcEnv, 0.714);
                }
                for (int c = 0; c < channels; ++c) {
                    frameBuf[c] *= drcGain;
                }
            }

            if (useLimiter) {
                double framePeak = 0.0;
                for (int c = 0; c < channels; ++c) {
                    const double x0 = frameBuf[c];
                    const double x1 = m_tpHist[c][0];
                    const double x2 = m_tpHist[c][1];
                    const double x3 = m_tpHist[c][2];
                    // True-Peak Oversampling 2x: 4-точечная симметричная интерполяция межсэмплового пика
                    const double midPeak = (-x3 + 9.0 * x2 + 9.0 * x1 - x0) * (1.0 / 16.0);
                    m_tpHist[c][2] = x2;
                    m_tpHist[c][1] = x1;
                    m_tpHist[c][0] = x0;

                    framePeak = std::max({framePeak, std::abs(x0), std::abs(midPeak)});
                }

                // Плавный stereo-linked True-Peak лимитер (порог -0.54 dBFS)
                if (framePeak > m_limiterEnv) {
                    m_limiterEnv += envAttack * (framePeak - m_limiterEnv);
                } else {
                    m_limiterEnv += envRelease * (framePeak - m_limiterEnv);
                }

                const double limiterGain = (m_limiterEnv > 0.94) ? (0.94 / m_limiterEnv) : 1.0;
                if (limiterGain < minLimiterGainInBuffer) {
                    minLimiterGainInBuffer = limiterGain;
                }
                for (int c = 0; c < channels; ++c) {
                    writeSampleDouble(baseIdx + c, softLimit(frameBuf[c] * limiterGain));
                }
            } else {
                for (int c = 0; c < channels; ++c) {
                    writeSampleDouble(baseIdx + c, std::clamp(frameBuf[c], -1.0, 1.0));
                }
            }
        }
    }

    const float instantGrDb = (useLimiter && minLimiterGainInBuffer < 0.995)
        ? static_cast<float>(-20.0 * std::log10(std::max(0.01, minLimiterGainInBuffer)))
        : 0.0f;
    const float prevGrDb = m_limiterReductionDb.load(std::memory_order_acquire);
    const float smoothedGrDb = (instantGrDb >= prevGrDb) ? instantGrDb : std::max(0.0f, prevGrDb * 0.82f);
    m_limiterReductionDb.store(smoothedGrDb, std::memory_order_release);

    return true;
}
