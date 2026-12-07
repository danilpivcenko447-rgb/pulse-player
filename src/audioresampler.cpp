#include "audioresampler.h"

#include <algorithm>
#include <cmath>
#include <cstring>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

double AudioResampler::besselI0(double x)
{
    double sum = 1.0;
    double term = 1.0;
    const double halfX = 0.5 * x;
    for (int k = 1; k <= 24; ++k) {
        const double r = halfX / static_cast<double>(k);
        term *= r * r;
        sum += term;
        if (term < 1e-12 * sum) {
            break;
        }
    }
    return sum;
}

void AudioResampler::configure(int inputRate, int outputRate, int channels)
{
    if (m_inputRate == inputRate && m_outputRate == outputRate && m_channels == channels && !m_kernel.empty()) {
        return;
    }

    m_inputRate = inputRate;
    m_outputRate = outputRate;
    m_channels = std::max(1, channels);
    m_step = (outputRate > 0 && inputRate > 0)
        ? (static_cast<double>(inputRate) / static_cast<double>(outputRate))
        : 1.0;

    buildKernel();
    reset();
}

void AudioResampler::reset()
{
    m_pos = static_cast<double>(kTaps);
    m_workBuffer.assign(static_cast<size_t>(kTaps) * static_cast<size_t>(std::max(1, m_channels)), 0.0f);
}

void AudioResampler::buildKernel()
{
    m_kernel.resize(static_cast<size_t>(kPhases + 1) * static_cast<size_t>(kTaps));
    if (m_inputRate <= 0 || m_outputRate <= 0 || m_inputRate == m_outputRate) {
        return;
    }

    const double ratio = static_cast<double>(m_outputRate) / static_cast<double>(m_inputRate);
    // При понижении частоты срезаем спектр чуть ниже нового Найквиста, чтобы исключить алиасинг
    const double cutoff = std::min(1.0, ratio) * 0.90;
    constexpr double kBeta = 7.0;
    const double invI0 = 1.0 / besselI0(kBeta);
    const double halfSpan = static_cast<double>(kTaps) * 0.5;
    constexpr int kCenterTap = kTaps / 2 - 1;

    for (int p = 0; p <= kPhases; ++p) {
        const double frac = static_cast<double>(p) / static_cast<double>(kPhases);
        double row[kTaps]{};
        double rowSum = 0.0;

        for (int k = 0; k < kTaps; ++k) {
            const double x = (static_cast<double>(k - kCenterTap)) - frac;
            const double wArg = x / halfSpan;
            double win = 0.0;
            if (std::abs(wArg) < 1.0) {
                win = besselI0(kBeta * std::sqrt(std::max(0.0, 1.0 - wArg * wArg))) * invI0;
            }

            double sincVal = 1.0;
            if (std::abs(x) > 1e-8) {
                const double piCx = M_PI * cutoff * x;
                sincVal = std::sin(piCx) / piCx;
            }
            const double tap = cutoff * sincVal * win;
            row[k] = tap;
            rowSum += tap;
        }

        const double invSum = (std::abs(rowSum) > 1e-12) ? (1.0 / rowSum) : 1.0;
        float *dst = m_kernel.data() + static_cast<size_t>(p) * static_cast<size_t>(kTaps);
        for (int k = 0; k < kTaps; ++k) {
            dst[k] = static_cast<float>(row[k] * invSum);
        }
    }
}

int AudioResampler::process(const float *inputInterleaved, int inputFrames, std::vector<float> &outputInterleaved)
{
    if (!inputInterleaved || inputFrames <= 0 || m_channels <= 0) {
        outputInterleaved.clear();
        return 0;
    }

    if (isBypass()) {
        const size_t totalSamples = static_cast<size_t>(inputFrames) * static_cast<size_t>(m_channels);
        outputInterleaved.resize(totalSamples);
        std::memcpy(outputInterleaved.data(), inputInterleaved, totalSamples * sizeof(float));
        return inputFrames;
    }

    const int ch = m_channels;
    const size_t histSamples = static_cast<size_t>(kTaps) * static_cast<size_t>(ch);
    if (m_workBuffer.size() < histSamples) {
        m_workBuffer.assign(histSamples, 0.0f);
    }

    const int totalFrames = kTaps + inputFrames;
    m_workBuffer.resize(static_cast<size_t>(totalFrames) * static_cast<size_t>(ch));
    std::memcpy(m_workBuffer.data() + histSamples,
                inputInterleaved,
                static_cast<size_t>(inputFrames) * static_cast<size_t>(ch) * sizeof(float));

    const int estOutFrames = static_cast<int>(std::ceil(static_cast<double>(inputFrames) / m_step)) + 8;
    outputInterleaved.resize(static_cast<size_t>(estOutFrames) * static_cast<size_t>(ch));

    constexpr int kCenterTap = kTaps / 2 - 1;
    const int limitFrame = totalFrames - (kTaps / 2) - 1;
    int outFrames = 0;

    while (true) {
        const int iPos = static_cast<int>(std::floor(m_pos));
        if (iPos > limitFrame) {
            break;
        }
        const int baseFrame = iPos - kCenterTap;
        if (baseFrame < 0 || (baseFrame + kTaps) > totalFrames) {
            break;
        }

        const double frac = m_pos - static_cast<double>(iPos);
        const double phaseF = frac * static_cast<double>(kPhases);
        const int phaseIdx = std::clamp(static_cast<int>(phaseF), 0, kPhases - 1);
        const float alpha = static_cast<float>(phaseF - static_cast<double>(phaseIdx));

        const float *k0 = m_kernel.data() + static_cast<size_t>(phaseIdx) * static_cast<size_t>(kTaps);
        const float *k1 = m_kernel.data() + static_cast<size_t>(phaseIdx + 1) * static_cast<size_t>(kTaps);

        if (outFrames >= estOutFrames) {
            outputInterleaved.resize(static_cast<size_t>(outFrames + 64) * static_cast<size_t>(ch));
        }

        float *outPtr = outputInterleaved.data() + static_cast<size_t>(outFrames) * static_cast<size_t>(ch);
        const float *srcBase = m_workBuffer.data() + static_cast<size_t>(baseFrame) * static_cast<size_t>(ch);

        if (ch == 2) {
            double accL = 0.0;
            double accR = 0.0;
            for (int t = 0; t < kTaps; ++t) {
                const float w = k0[t] + alpha * (k1[t] - k0[t]);
                accL += static_cast<double>(srcBase[t * 2]) * static_cast<double>(w);
                accR += static_cast<double>(srcBase[t * 2 + 1]) * static_cast<double>(w);
            }
            outPtr[0] = static_cast<float>(accL);
            outPtr[1] = static_cast<float>(accR);
        } else {
            for (int c = 0; c < ch; ++c) {
                double acc = 0.0;
                for (int t = 0; t < kTaps; ++t) {
                    const float w = k0[t] + alpha * (k1[t] - k0[t]);
                    acc += static_cast<double>(srcBase[t * ch + c]) * static_cast<double>(w);
                }
                outPtr[c] = static_cast<float>(acc);
            }
        }

        ++outFrames;
        m_pos += m_step;
    }

    outputInterleaved.resize(static_cast<size_t>(outFrames) * static_cast<size_t>(ch));

    // Сдвигаем последние kTaps фреймов в начало рабочего буфера для бесшовного следующего вызова
    const size_t tailOffset = static_cast<size_t>(inputFrames) * static_cast<size_t>(ch);
    std::memmove(m_workBuffer.data(), m_workBuffer.data() + tailOffset, histSamples * sizeof(float));
    m_workBuffer.resize(histSamples);
    m_pos -= static_cast<double>(inputFrames);

    return outFrames;
}
