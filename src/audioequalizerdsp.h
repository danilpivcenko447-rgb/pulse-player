#pragma once

#include "biquadfilter.h"
#include <QAudioBuffer>
#include <QByteArray>
#include <QMutex>
#include <array>
#include <atomic>
#include <vector>

/**
 * @brief 10-полосный программный DSP-эквалайзер для аудиоплеера Pulse.
 * Выполняет цифровую IIR-фильтрацию звукового потока с плавным сглаживанием (ramping)
 * всех параметров в реальном времени (без щелчков и «пердежа» при движении ползунков):
 * - 10 октавных полос ISO (31 Гц .. 16 кГц) + до 16 параметрических полос AutoEQ (PEQ)
 * - Регуляторы тембра Bass (Low-Shelf 90 Гц) и Treble (High-Shelf 10 кГц)
 * - Bauer/Meier Crossfeed для естественной сцены в наушниках
 * - Предусиление (Preamp), баланс каналов (L/R), отключаемый stereo-linked лимитер и soft-knee
 */
class AudioEqualizerDsp
{
public:
    static constexpr int kNumBands = 10;
    static constexpr int kMaxPeqBands = 16;

    enum PeqType {
        PeqPeaking = 0,
        PeqLowShelf = 1,
        PeqHighShelf = 2
    };

    struct PeqBandSpec {
        int type{PeqPeaking};
        double freq{1000.0};
        double gainDb{0.0};
        double q{1.4};
    };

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

    void setMono(bool mono);
    bool isMono() const;

    // Пакетное обновление всех целевых параметров эквалайзера под одним захватом мьютекса
    void configure(bool enabled,
                   double preampDb,
                   const std::vector<double> &gains,
                   double bassDb,
                   double trebleDb,
                   double balance,
                   bool mono = false);

    // Настройка расширенных DSP-функций (лимитер, Crossfeed для наушников и параметрические фильтры AutoEQ)
    void setAdvancedDsp(bool limiterEnabled,
                        bool crossfeedEnabled,
                        double crossfeedLevel,
                        const std::vector<PeqBandSpec> &peqBands,
                        double peqPreampDb);

    // Обработка входного QAudioBuffer с фильтрацией и записью в outBuffer для QAudioSink
    bool processAudioBuffer(const QAudioBuffer &inBuffer, QByteArray &outBuffer);

    void reset();

private:
    void snapCurrentToTargetLocked();
    void updateAllFiltersFromCurrentLocked();
    bool stepFiltersTowardTargetLocked();

    const double m_frequencies[kNumBands] = {
        31.0, 62.0, 125.0, 250.0, 500.0,
        1000.0, 2000.0, 4000.0, 8000.0, 16000.0
    };

    mutable QMutex m_mutex;
    std::atomic<bool> m_enabled{false};
    std::atomic<bool> m_mono{false};

    // Целевые значения (обновляются из UI мгновенно)
    double m_preampDb{0.0};
    double m_targetPreampLinear{1.0};
    double m_targetGains[kNumBands]{};
    double m_targetBassDb{0.0};
    double m_targetTrebleDb{0.0};
    double m_balance{0.0}; // -1.0 (левый) .. +1.0 (правый)
    double m_targetLeftGain{1.0};
    double m_targetRightGain{1.0};

    // Текущие сглаженные значения (плавно догоняют целевые без разрыва фазы)
    double m_currentPreampLinear{1.0};
    double m_currentGains[kNumBands]{};
    double m_currentBassDb{0.0};
    double m_currentTrebleDb{0.0};
    double m_currentLeftGain{1.0};
    double m_currentRightGain{1.0};
    bool m_needsSnapOnFirstBuffer{true};

    // Огибающая stereo-linked лимитера для предотвращения перегруза при подъёме баса
    std::atomic<bool> m_limiterEnabled{true};
    std::atomic<bool> m_crossfeedEnabled{false};
    double m_crossfeedLevel{0.35};
    float m_cfLpL{0.0f};
    float m_cfLpR{0.0f};
    static constexpr int kCrossfeedBufSize = 128;
    std::array<float, kCrossfeedBufSize> m_cfDelayL{};
    std::array<float, kCrossfeedBufSize> m_cfDelayR{};
    int m_cfDelayIdx{0};

    float m_limiterEnv{0.0f};
    double m_sampleRate{44100.0};

    BiquadFilter m_filters[kNumBands];
    BiquadFilter m_bassFilter;
    BiquadFilter m_trebleFilter;

    // Параметрические полосы AutoEQ (EqualizerAPO)
    std::vector<PeqBandSpec> m_peqSpecs;
    BiquadFilter m_peqFilters[kMaxPeqBands];
    double m_peqPreampDb{0.0};
};
