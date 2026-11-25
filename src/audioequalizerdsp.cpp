#include "audioequalizerdsp.h"
#include <QAudioFormat>
#include <cmath>
#include <cstring>
#include <algorithm>

namespace {

// Высокоточный мягкий студийный лимитер (soft-knee saturation).
// Полная линейность без искажений в рабочем диапазоне (до 0.75 / -2.5 дБFS).
// Выше 0.75 — плавное скругление пиков через tanh с непрерывной первой производной.
inline float softLimit(float x)
{
    if (x <= 0.75f && x >= -0.75f) {
        return x;
    }
    if (x > 0.75f) {
        return 0.75f + 0.25f * std::tanh((x - 0.75f) / 0.25f);
    }
    return -0.75f + 0.25f * std::tanh((x + 0.75f) / 0.25f);
}

template <typename SampleT, typename ReadFn, typename WriteFn>
void processInterleavedFrames(const SampleT *src,
                            SampleT *dst,
                            int frameCount,
                            int channels,
                            float preamp,
                            float leftGain,
                            float rightGain,
                            BiquadFilter *bandFilters,
                            int numBands,
                            BiquadFilter &bassFilter,
                            BiquadFilter &trebleFilter,
                            ReadFn readSample,
                            WriteFn writeSample)
{
    for (int f = 0; f < frameCount; ++f) {
        const int baseIdx = f * channels;
        for (int c = 0; c < channels; ++c) {
            const int ch = std::min(c, 1);
            float s = readSample(src[baseIdx + c]) * preamp;

            for (int b = 0; b < numBands; ++b) {
                s = bandFilters[b].process(s, ch);
            }
            s = bassFilter.process(s, ch);
            s = trebleFilter.process(s, ch);

            if (c == 0) {
                s *= leftGain;
            } else if (c == 1) {
                s *= rightGain;
            }

            dst[baseIdx + c] = writeSample(softLimit(s));
        }
    }
}

} // namespace

AudioEqualizerDsp::AudioEqualizerDsp()
{
    updateFiltersLocked();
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
    m_preampLinear = std::pow(10.0, m_preampDb / 20.0);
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
    m_gains[index] = std::clamp(gainDb, -15.0, 15.0);
    updateFiltersLocked();
}

void AudioEqualizerDsp::setAllGains(const std::vector<double> &gains)
{
    QMutexLocker locker(&m_mutex);
    for (int i = 0; i < kNumBands; ++i) {
        const double val = (static_cast<size_t>(i) < gains.size()) ? gains[i] : 0.0;
        m_gains[i] = std::clamp(val, -15.0, 15.0);
    }
    updateFiltersLocked();
}

void AudioEqualizerDsp::setBassGain(double gainDb)
{
    QMutexLocker locker(&m_mutex);
    m_bassGainDb = std::clamp(gainDb, -12.0, 12.0);
    updateFiltersLocked();
}

double AudioEqualizerDsp::bassGain() const
{
    QMutexLocker locker(&m_mutex);
    return m_bassGainDb;
}

void AudioEqualizerDsp::setTrebleGain(double gainDb)
{
    QMutexLocker locker(&m_mutex);
    m_trebleGainDb = std::clamp(gainDb, -12.0, 12.0);
    updateFiltersLocked();
}

double AudioEqualizerDsp::trebleGain() const
{
    QMutexLocker locker(&m_mutex);
    return m_trebleGainDb;
}

void AudioEqualizerDsp::setBalance(double balance)
{
    QMutexLocker locker(&m_mutex);
    m_balance = std::clamp(balance, -1.0, 1.0);
}

double AudioEqualizerDsp::balance() const
{
    QMutexLocker locker(&m_mutex);
    return m_balance;
}

void AudioEqualizerDsp::configure(bool enabled,
                                  double preampDb,
                                  const std::vector<double> &gains,
                                  double bassDb,
                                  double trebleDb,
                                  double balance)
{
    m_enabled.store(enabled, std::memory_order_release);
    QMutexLocker locker(&m_mutex);
    m_preampDb = std::clamp(preampDb, -12.0, 12.0);
    m_preampLinear = std::pow(10.0, m_preampDb / 20.0);
    for (int i = 0; i < kNumBands; ++i) {
        const double val = (static_cast<size_t>(i) < gains.size()) ? gains[i] : 0.0;
        m_gains[i] = std::clamp(val, -15.0, 15.0);
    }
    m_bassGainDb = std::clamp(bassDb, -12.0, 12.0);
    m_trebleGainDb = std::clamp(trebleDb, -12.0, 12.0);
    m_balance = std::clamp(balance, -1.0, 1.0);
    updateFiltersLocked();
}

void AudioEqualizerDsp::reset()
{
    QMutexLocker locker(&m_mutex);
    for (int i = 0; i < kNumBands; ++i) {
        m_filters[i].reset();
    }
    m_bassFilter.reset();
    m_trebleFilter.reset();
}

void AudioEqualizerDsp::updateFiltersLocked()
{
    // Добротность Q = 1.41 (~1 октава) даёт гладкое суммирование соседних ISO-полос
    constexpr double kOctaveQ = 1.41;
    for (int i = 0; i < kNumBands; ++i) {
        m_filters[i].setupPeaking(m_frequencies[i], m_sampleRate, m_gains[i], kOctaveQ);
    }
    m_bassFilter.setupLowShelf(90.0, m_sampleRate, m_bassGainDb, 0.707);
    m_trebleFilter.setupHighShelf(10000.0, m_sampleRate, m_trebleGainDb, 0.707);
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

    QMutexLocker locker(&m_mutex);

    // Если частота дискретизации изменилась — пересчитываем коэффициенты фильтров
    if (std::abs(m_sampleRate - sRate) > 1.0) {
        m_sampleRate = sRate > 0 ? sRate : 44100.0;
        updateFiltersLocked();
    }

    outBuffer.resize(inBuffer.byteCount());
    const void *srcRaw = inBuffer.constData<void>();
    void *dstRaw = outBuffer.data();

    const float preamp = static_cast<float>(m_preampLinear);
    const float leftGain = (m_balance > 0.0) ? static_cast<float>(1.0 - m_balance) : 1.0f;
    const float rightGain = (m_balance < 0.0) ? static_cast<float>(1.0 + m_balance) : 1.0f;

    if (format.sampleFormat() == QAudioFormat::Float) {
        processInterleavedFrames(
            reinterpret_cast<const float*>(srcRaw),
            reinterpret_cast<float*>(dstRaw),
            frameCount, channels, preamp, leftGain, rightGain,
            m_filters, kNumBands, m_bassFilter, m_trebleFilter,
            [](float s) { return s; },
            [](float s) { return s; }
        );
    } else if (format.sampleFormat() == QAudioFormat::Int16) {
        processInterleavedFrames(
            reinterpret_cast<const qint16*>(srcRaw),
            reinterpret_cast<qint16*>(dstRaw),
            frameCount, channels, preamp, leftGain, rightGain,
            m_filters, kNumBands, m_bassFilter, m_trebleFilter,
            [](qint16 s) { return s / 32768.0f; },
            [](float s) {
                return static_cast<qint16>(std::clamp(s * 32767.0f, -32768.0f, 32767.0f));
            }
        );
    } else if (format.sampleFormat() == QAudioFormat::Int32) {
        processInterleavedFrames(
            reinterpret_cast<const qint32*>(srcRaw),
            reinterpret_cast<qint32*>(dstRaw),
            frameCount, channels, preamp, leftGain, rightGain,
            m_filters, kNumBands, m_bassFilter, m_trebleFilter,
            [](qint32 s) { return static_cast<float>(s / 2147483648.0); },
            [](float s) {
                return static_cast<qint32>(std::clamp(static_cast<double>(s) * 2147483647.0,
                                                      -2147483648.0, 2147483647.0));
            }
        );
    } else {
        // Неподдерживаемый формат семплов — прямое копирование без изменений
        std::memcpy(dstRaw, srcRaw, inBuffer.byteCount());
    }

    return true;
}
