#pragma once

#include "biquadfilter.h"
#include <QAudioBuffer>
#include <QByteArray>
#include <QMutex>
#include <atomic>
#include <vector>

/**
 * @brief 5-полосный программный DSP-эквалайзер для аудиоплеера Pulse.
 * Выполняет реальную цифровую фильтрацию звукового потока (бас, средние, высокие частоты, предусиление).
 * Работает в фоновом декодирующем потоке QtMultimedia без влияния на UI.
 */
class AudioEqualizerDsp
{
public:
    AudioEqualizerDsp();

    void setEnabled(bool enabled);
    bool isEnabled() const;

    void setPreamp(double db);
    double preamp() const;

    void setBandGain(int index, double gainDb);
    void setAllGains(const std::vector<double> &gains);

    // Обработка входного QAudioBuffer с фильтрацией и записью в outBuffer для QAudioSink
    bool processAudioBuffer(const QAudioBuffer &inBuffer, QByteArray &outBuffer);

    void reset();

private:
    void updateFiltersLocked();

    static constexpr int kNumBands = 5;
    const double m_frequencies[kNumBands] = { 60.0, 230.0, 910.0, 3600.0, 14000.0 };

    mutable QMutex m_mutex;
    std::atomic<bool> m_enabled{false};
    double m_preampDb{0.0};
    double m_preampLinear{1.0};
    double m_gains[kNumBands]{0.0, 0.0, 0.0, 0.0, 0.0};
    double m_sampleRate{44100.0};

    BiquadFilter m_filters[kNumBands];
};
