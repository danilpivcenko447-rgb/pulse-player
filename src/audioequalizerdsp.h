#pragma once

#include "biquadfilter.h"
#include <QAudioBuffer>
#include <QByteArray>
#include <QMutex>
#include <atomic>
#include <vector>

/**
 * @brief 10-полосный программный DSP-эквалайзер для аудиоплеера Pulse.
 * Выполняет цифровую IIR-фильтрацию звукового потока:
 * - 10 октавных полос ISO (31 Гц .. 16 кГц)
 * - Регуляторы тембра Bass (Low-Shelf 90 Гц) и Treble (High-Shelf 10 кГц)
 * - Предусиление (Preamp), баланс каналов (L/R) и мягкий лимитер (soft-knee)
 */
class AudioEqualizerDsp
{
public:
    static constexpr int kNumBands = 10;

    AudioEqualizerDsp();

    void setEnabled(bool enabled);
    bool isEnabled() const;

    void setPreamp(double db);
    double preamp() const;

    void setBandGain(int index, double gainDb);
    void setAllGains(const std::vector<double> &gains);

    void setBassGain(double gainDb);
    double bassGain() const;

    void setTrebleGain(double gainDb);
    double trebleGain() const;

    void setBalance(double balance);
    double balance() const;

    // Пакетное обновление всех параметров эквалайзера под одним захватом мьютекса
    void configure(bool enabled,
                   double preampDb,
                   const std::vector<double> &gains,
                   double bassDb,
                   double trebleDb,
                   double balance);

    // Обработка входного QAudioBuffer с фильтрацией и записью в outBuffer для QAudioSink
    bool processAudioBuffer(const QAudioBuffer &inBuffer, QByteArray &outBuffer);

    void reset();

private:
    void updateFiltersLocked();

    const double m_frequencies[kNumBands] = {
        31.0, 62.0, 125.0, 250.0, 500.0,
        1000.0, 2000.0, 4000.0, 8000.0, 16000.0
    };

    mutable QMutex m_mutex;
    std::atomic<bool> m_enabled{false};
    double m_preampDb{0.0};
    double m_preampLinear{1.0};
    double m_gains[kNumBands]{};
    double m_bassGainDb{0.0};
    double m_trebleGainDb{0.0};
    double m_balance{0.0}; // -1.0 (левый) .. +1.0 (правый)
    double m_sampleRate{44100.0};

    BiquadFilter m_filters[kNumBands];
    BiquadFilter m_bassFilter;
    BiquadFilter m_trebleFilter;
};
