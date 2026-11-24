#include "audioequalizerdsp.h"
#include <QAudioFormat>
#include <cmath>
#include <algorithm>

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
    for (size_t i = 0; i < gains.size() && i < static_cast<size_t>(kNumBands); ++i) {
        m_gains[i] = std::clamp(gains[i], -15.0, 15.0);
    }
    updateFiltersLocked();
}

void AudioEqualizerDsp::reset()
{
    QMutexLocker locker(&m_mutex);
    for (int i = 0; i < kNumBands; ++i) {
        m_filters[i].reset();
    }
}

void AudioEqualizerDsp::updateFiltersLocked()
{
    const double qFactors[kNumBands] = { 1.0, 1.2, 1.4, 1.4, 1.2 };
    for (int i = 0; i < kNumBands; ++i) {
        m_filters[i].setupPeaking(m_frequencies[i], m_sampleRate, m_gains[i], qFactors[i]);
    }
}

// Высокоточный мягкий студийный лимитер (soft-knee saturation).
// Полная линейность без искажений в рабочем диапазоне (до 0.75 / -2.5 дБFS).
// Выше 0.75 — плавное непрерывное скругление пиков через tanh с непрерывной первой производной (C^1).
// Гарантирует строгое непревышение [-1.0, 1.0] без разрывов фазы, скачков и клиппинга.
static inline float softLimit(float x)
{
    if (x <= 0.75f && x >= -0.75f) {
        return x;
    }
    if (x > 0.75f) {
        return 0.75f + 0.25f * std::tanh((x - 0.75f) / 0.25f);
    } else {
        return -0.75f + 0.25f * std::tanh((x + 0.75f) / 0.25f);
    }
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

    // Если частота дискретизации изменилась — пересчитываем коэффициенты фильтра
    if (std::abs(m_sampleRate - sRate) > 1.0) {
        m_sampleRate = sRate > 0 ? sRate : 44100.0;
        updateFiltersLocked();
    }

    outBuffer.resize(inBuffer.byteCount());
    const void *srcRaw = inBuffer.constData<void>();
    void *dstRaw = outBuffer.data();

    const float preamp = static_cast<float>(m_preampLinear);

    if (format.sampleFormat() == QAudioFormat::Float) {
        const float *src = reinterpret_cast<const float*>(srcRaw);
        float *dst = reinterpret_cast<float*>(dstRaw);

        for (int f = 0; f < frameCount; ++f) {
            for (int c = 0; c < channels; ++c) {
                float s = src[f * channels + c] * preamp;
                // Прогон через все 5 частотных полос фильтра
                for (int b = 0; b < kNumBands; ++b) {
                    s = m_filters[b].process(s, std::min(c, 1));
                }
                dst[f * channels + c] = softLimit(s);
            }
        }
    } else if (format.sampleFormat() == QAudioFormat::Int16) {
        const qint16 *src = reinterpret_cast<const qint16*>(srcRaw);
        qint16 *dst = reinterpret_cast<qint16*>(dstRaw);

        for (int f = 0; f < frameCount; ++f) {
            for (int c = 0; c < channels; ++c) {
                float s = (src[f * channels + c] / 32768.0f) * preamp;
                for (int b = 0; b < kNumBands; ++b) {
                    s = m_filters[b].process(s, std::min(c, 1));
                }
                s = softLimit(s);
                dst[f * channels + c] = static_cast<qint16>(std::clamp(s * 32767.0f, -32768.0f, 32767.0f));
            }
        }
    } else if (format.sampleFormat() == QAudioFormat::Int32) {
        const qint32 *src = reinterpret_cast<const qint32*>(srcRaw);
        qint32 *dst = reinterpret_cast<qint32*>(dstRaw);

        for (int f = 0; f < frameCount; ++f) {
            for (int c = 0; c < channels; ++c) {
                float s = static_cast<float>(src[f * channels + c] / 2147483648.0) * preamp;
                for (int b = 0; b < kNumBands; ++b) {
                    s = m_filters[b].process(s, std::min(c, 1));
                }
                s = softLimit(s);
                dst[f * channels + c] = static_cast<qint32>(std::clamp(static_cast<double>(s) * 2147483647.0, -2147483648.0, 2147483647.0));
            }
        }
    } else {
        // Неизвестный формат — прямое копирование байт без изменений
        memcpy(dstRaw, srcRaw, inBuffer.byteCount());
    }

    return true;
}
