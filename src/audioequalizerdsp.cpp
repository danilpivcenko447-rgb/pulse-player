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

inline float softLimit(float x)
{
    if (x <= 0.85f && x >= -0.85f) {
        return x;
    }
    if (x > 0.85f) {
        return 0.85f + 0.15f * std::tanh((x - 0.85f) / 0.15f);
    }
    return -0.85f + 0.15f * std::tanh((x + 0.85f) / 0.15f);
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
    m_targetPreampLinear = std::pow(10.0, m_preampDb / 20.0);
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

void AudioEqualizerDsp::reset()
{
    QMutexLocker locker(&m_mutex);
    for (int i = 0; i < kNumBands; ++i) {
        m_filters[i].reset();
    }
    m_bassFilter.reset();
    m_trebleFilter.reset();
    m_limiterEnv = 0.0f;
    m_needsSnapOnFirstBuffer = true;
}

void AudioEqualizerDsp::snapCurrentToTargetLocked()
{
    for (int i = 0; i < kNumBands; ++i) {
        m_currentGains[i] = m_targetGains[i];
    }
    m_currentBassDb = m_targetBassDb;
    m_currentTrebleDb = m_targetTrebleDb;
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

    // Коэффициенты атаки (~0.5 мс) и восстановления (~85 мс) для плавного stereo-linked лимитера
    const float envAttack = static_cast<float>(1.0 - std::exp(-1.0 / (0.0005 * m_sampleRate)));
    const float envRelease = static_cast<float>(1.0 - std::exp(-1.0 / (0.085 * m_sampleRate)));
    // Коэффициент плавного экспоненциального сглаживания линейных гейнов на сэмпл (~12 мс)
    const double gainAlpha = 1.0 - std::exp(-1.0 / (0.012 * m_sampleRate));

    auto readSample = [&](int idx) -> float {
        if (sampleFmt == QAudioFormat::Float) {
            return reinterpret_cast<const float *>(srcRaw)[idx];
        }
        if (sampleFmt == QAudioFormat::Int16) {
            return reinterpret_cast<const qint16 *>(srcRaw)[idx] / 32768.0f;
        }
        return static_cast<float>(reinterpret_cast<const qint32 *>(srcRaw)[idx] / 2147483648.0);
    };

    auto writeSample = [&](int idx, float s) {
        if (sampleFmt == QAudioFormat::Float) {
            reinterpret_cast<float *>(dstRaw)[idx] = s;
        } else if (sampleFmt == QAudioFormat::Int16) {
            reinterpret_cast<qint16 *>(dstRaw)[idx] =
                static_cast<qint16>(std::clamp(s * 32767.0f, -32768.0f, 32767.0f));
        } else {
            reinterpret_cast<qint32 *>(dstRaw)[idx] =
                static_cast<qint32>(std::clamp(static_cast<double>(s) * 2147483647.0,
                                               -2147483648.0, 2147483647.0));
        }
    };

    std::array<float, kMaxInlineChannels> frameBuf{};
    const bool monoDownmix = m_mono.load(std::memory_order_acquire) && channels >= 2;

    int f = 0;
    while (f < frameCount) {
        // Каждые kSubBlockFrames (32 сэмпла) плавно двигаем коэффициенты активных фильтров к цели
        stepFiltersTowardTargetLocked();
        const int blockEnd = std::min(frameCount, f + kSubBlockFrames);

        for (; f < blockEnd; ++f) {
            m_currentPreampLinear += gainAlpha * (m_targetPreampLinear - m_currentPreampLinear);
            m_currentLeftGain += gainAlpha * (m_targetLeftGain - m_currentLeftGain);
            m_currentRightGain += gainAlpha * (m_targetRightGain - m_currentRightGain);

            const float preamp = static_cast<float>(m_currentPreampLinear);
            const float leftGain = static_cast<float>(m_currentLeftGain);
            const float rightGain = static_cast<float>(m_currentRightGain);

            const int baseIdx = f * channels;

            for (int c = 0; c < channels; ++c) {
                const int ch = std::min(c, 1);
                float s = readSample(baseIdx + c) * preamp;

                for (int b = 0; b < kNumBands; ++b) {
                    s = m_filters[b].process(s, ch);
                }
                s = m_bassFilter.process(s, ch);
                s = m_trebleFilter.process(s, ch);
                frameBuf[c] = s;
            }

            if (monoDownmix) {
                const float monoSample = 0.5f * (frameBuf[0] + frameBuf[1]);
                frameBuf[0] = monoSample;
                frameBuf[1] = monoSample;
            }

            frameBuf[0] *= leftGain;
            if (channels > 1) {
                frameBuf[1] *= rightGain;
            }

            float framePeak = 0.0f;
            for (int c = 0; c < channels; ++c) {
                const float absS = std::abs(frameBuf[c]);
                if (absS > framePeak) {
                    framePeak = absS;
                }
            }

            // Плавный stereo-linked лимитер сберегает баланс сцены и убирает хрип на перегрузе
            if (framePeak > m_limiterEnv) {
                m_limiterEnv += envAttack * (framePeak - m_limiterEnv);
            } else {
                m_limiterEnv += envRelease * (framePeak - m_limiterEnv);
            }

            const float limiterGain = (m_limiterEnv > 0.85f) ? (0.85f / m_limiterEnv) : 1.0f;
            for (int c = 0; c < channels; ++c) {
                writeSample(baseIdx + c, softLimit(frameBuf[c] * limiterGain));
            }
        }
    }

    return true;
}
