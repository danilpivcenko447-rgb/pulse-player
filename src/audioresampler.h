#pragma once

#include <cstdint>
#include <vector>

/**
 * @brief Потоковый полифазный ресемплер (Kaiser-windowed Sinc, 24 отсчёта × 256 фаз).
 *
 * Предназначен для качественного преобразования частоты дискретизации в реальном времени
 * (44.1 ↔ 48 ↔ 96 ↔ 192 ↔ 384 кГц) без разрывов фазы между буферами и без сторонних зависимостей.
 */
class AudioResampler
{
public:
    void configure(int inputRate, int outputRate, int channels);
    void reset();

    bool isBypass() const { return m_inputRate <= 0 || m_outputRate <= 0 || m_inputRate == m_outputRate; }
    int inputRate() const { return m_inputRate; }
    int outputRate() const { return m_outputRate; }
    int channels() const { return m_channels; }

    /**
     * @brief Преобразует входной interleaved Float32 блок в выходную частоту.
     * @return Количество сформированных выходных фреймов.
     */
    int process(const float *inputInterleaved, int inputFrames, std::vector<float> &outputInterleaved);

private:
    static constexpr int kTaps = 24;
    static constexpr int kPhases = 256;

    void buildKernel();
    static double besselI0(double x);

    int m_inputRate{0};
    int m_outputRate{0};
    int m_channels{0};

    double m_step{1.0};
    double m_pos{0.0};

    // Таблица коэффициентов [(kPhases + 1) * kTaps]
    std::vector<float> m_kernel;
    // Кольцевой/сдвиговый буфер истории и входного блока для бесшовных стыков
    std::vector<float> m_workBuffer;
};
