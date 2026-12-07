#pragma once

#include <cmath>
#include <algorithm>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

/**
 * @brief Параметрический биквадратный IIR-фильтр (Peaking, Low-Shelf, High-Shelf).
 * Реализован по стандартным формулам Audio EQ Cookbook (Robert Bristow-Johnson).
 * Поддерживает 2 независимых стереоканала с сохранением фазовой когерентности.
 */
class BiquadFilter
{
public:
    BiquadFilter() = default;

    /**
     * @brief Перевод фильтра в прозрачный единичный режим (bypass).
     */
    void setUnity()
    {
        m_b0 = 1.0;
        m_b1 = 0.0;
        m_b2 = 0.0;
        m_a1 = 0.0;
        m_a2 = 0.0;
    }

    /**
     * @brief Настройка коэффициентов полосового фильтра Peaking EQ.
     * @param freq Центральная частота полосы в Гц
     * @param sampleRate Частота дискретизации аудиопотока в Гц
     * @param gainDb Усиление/ослабление полосы в дБ (-15.0 .. +15.0)
     * @param Q Добротность фильтра (ширина полосы)
     */
    void setupPeaking(double freq, double sampleRate, double gainDb, double Q = 1.4)
    {
        if (sampleRate <= 0.0 || std::abs(gainDb) < 1e-6) {
            setUnity();
            return;
        }

        // Защита от выхода за предел Найквиста
        freq = std::clamp(freq, 10.0, sampleRate * 0.48);
        Q = std::max(0.1, Q);

        const double A = std::pow(10.0, gainDb / 40.0);
        const double w0 = 2.0 * M_PI * freq / sampleRate;
        const double alpha = std::sin(w0) / (2.0 * Q);
        const double cosw = std::cos(w0);

        const double a0 = 1.0 + alpha / A;
        m_b0 = (1.0 + alpha * A) / a0;
        m_b1 = (-2.0 * cosw) / a0;
        m_b2 = (1.0 - alpha * A) / a0;
        m_a1 = (-2.0 * cosw) / a0;
        m_a2 = (1.0 - alpha / A) / a0;
    }

    /**
     * @brief Настройка низкочастотного полочного фильтра Low-Shelf (тембр Бас).
     * @param freq Частота среза полки в Гц
     * @param sampleRate Частота дискретизации в Гц
     * @param gainDb Усиление/ослабление в дБ
     * @param slope Крутизна полки (0.707 = максимально гладкая Баттерворта)
     */
    void setupLowShelf(double freq, double sampleRate, double gainDb, double slope = 0.707)
    {
        if (sampleRate <= 0.0 || std::abs(gainDb) < 1e-6) {
            setUnity();
            return;
        }

        freq = std::clamp(freq, 10.0, sampleRate * 0.48);
        slope = std::clamp(slope, 0.1, 1.0);

        const double A = std::pow(10.0, gainDb / 40.0);
        const double w0 = 2.0 * M_PI * freq / sampleRate;
        const double cosw = std::cos(w0);
        const double sinw = std::sin(w0);
        const double radical = std::max(0.0, (A + 1.0 / A) * (1.0 / slope - 1.0) + 2.0);
        const double alpha = (sinw / 2.0) * std::sqrt(radical);
        const double twoSqrtAAlpha = 2.0 * std::sqrt(A) * alpha;

        const double a0 = (A + 1.0) + (A - 1.0) * cosw + twoSqrtAAlpha;
        m_b0 = (A * ((A + 1.0) - (A - 1.0) * cosw + twoSqrtAAlpha)) / a0;
        m_b1 = (2.0 * A * ((A - 1.0) - (A + 1.0) * cosw)) / a0;
        m_b2 = (A * ((A + 1.0) - (A - 1.0) * cosw - twoSqrtAAlpha)) / a0;
        m_a1 = (-2.0 * ((A - 1.0) + (A + 1.0) * cosw)) / a0;
        m_a2 = ((A + 1.0) + (A - 1.0) * cosw - twoSqrtAAlpha) / a0;
    }

    /**
     * @brief Настройка высокочастотного полочного фильтра High-Shelf (тембр Высокие).
     * @param freq Частота среза полки в Гц
     * @param sampleRate Частота дискретизации в Гц
     * @param gainDb Усиление/ослабление в дБ
     * @param slope Крутизна полки (0.707 = максимально гладкая Баттерворта)
     */
    void setupHighShelf(double freq, double sampleRate, double gainDb, double slope = 0.707)
    {
        if (sampleRate <= 0.0 || std::abs(gainDb) < 1e-6) {
            setUnity();
            return;
        }

        freq = std::clamp(freq, 10.0, sampleRate * 0.48);
        slope = std::clamp(slope, 0.1, 1.0);

        const double A = std::pow(10.0, gainDb / 40.0);
        const double w0 = 2.0 * M_PI * freq / sampleRate;
        const double cosw = std::cos(w0);
        const double sinw = std::sin(w0);
        const double radical = std::max(0.0, (A + 1.0 / A) * (1.0 / slope - 1.0) + 2.0);
        const double alpha = (sinw / 2.0) * std::sqrt(radical);
        const double twoSqrtAAlpha = 2.0 * std::sqrt(A) * alpha;

        const double a0 = (A + 1.0) - (A - 1.0) * cosw + twoSqrtAAlpha;
        m_b0 = (A * ((A + 1.0) + (A - 1.0) * cosw + twoSqrtAAlpha)) / a0;
        m_b1 = (-2.0 * A * ((A - 1.0) + (A + 1.0) * cosw)) / a0;
        m_b2 = (A * ((A + 1.0) + (A - 1.0) * cosw - twoSqrtAAlpha)) / a0;
        m_a1 = (2.0 * ((A - 1.0) - (A + 1.0) * cosw)) / a0;
        m_a2 = ((A + 1.0) - (A - 1.0) * cosw - twoSqrtAAlpha) / a0;
    }

    void reset()
    {
        for (int ch = 0; ch < 2; ++ch) {
            m_x1[ch] = 0.0;
            m_x2[ch] = 0.0;
            m_y1[ch] = 0.0;
            m_y2[ch] = 0.0;
        }
    }

    inline double processDouble(double in, int ch)
    {
        ch = std::min(ch, 1);
        double out = m_b0 * in + m_b1 * m_x1[ch] + m_b2 * m_x2[ch]
                     - m_a1 * m_y1[ch] - m_a2 * m_y2[ch];
        // Защита от денормальных чисел при тишине в 64-битном тракте
        if (std::abs(out) < 1e-18) {
            out = 0.0;
        }

        m_x2[ch] = m_x1[ch];
        m_x1[ch] = in;
        m_y2[ch] = m_y1[ch];
        m_y1[ch] = out;

        return out;
    }

    inline float process(float in, int ch)
    {
        return static_cast<float>(processDouble(static_cast<double>(in), ch));
    }

private:
    double m_b0{1.0}, m_b1{0.0}, m_b2{0.0};
    double m_a1{0.0}, m_a2{0.0};

    double m_x1[2]{0.0, 0.0};
    double m_x2[2]{0.0, 0.0};
    double m_y1[2]{0.0, 0.0};
    double m_y2[2]{0.0, 0.0};
};
