#pragma once

#include <QAudioDevice>
#include <QAudioFormat>
#include <QMutex>
#include <QString>
#include <atomic>
#include <cstdint>
#include <thread>
#include <vector>

/**
 * @brief Низкоуровневый движок прямого вывода звука Windows WASAPI Exclusive (IAudioClient).
 *
 * Особенности:
 * - Работает в режиме AUDCLNT_SHAREMODE_EXCLUSIVE (минуя системный микшер Windows audiodg.exe).
 * - Автоматически согласует с ЦАП родную частоту (44.1..384 кГц) и разрядность (24-in-32, 32-bit, 24-bit packed, Float, 16-bit).
 * - Event-driven поток реального времени с приоритетом MMCSS "Pro Audio" (avrt.dll).
 * - Корректно обрабатывает AUDCLNT_E_BUFFER_SIZE_NOT_ALIGNED и плавную регулировку громкости (при 100% — чистый bit-perfect).
 */
class WasapiExclusiveEngine
{
public:
    enum class HardwareSampleType {
        Unknown,
        Int32_24Valid, // 32-bit контейнер, старшие 24 бита значащие (MSB aligned)
        Int32_32Valid, // Полноразрядный 32-bit PCM
        Int24_Packed,  // Упакованный 24-bit PCM (3 байта/семпл)
        Float32,       // IEEE Float 32-bit
        Int16          // 16-bit PCM
    };

    WasapiExclusiveEngine() = default;
    ~WasapiExclusiveEngine();

    bool open(const QAudioDevice &qtDevice,
              int sampleRate,
              int channels,
              int bufferSizeMs,
              QString *errorOut = nullptr,
              bool raw24BitPassThrough = false);
    void close();
    bool isOpen() const { return m_isOpen.load(std::memory_order_acquire); }
    bool isRawPassThrough() const { return m_rawPassThrough.load(std::memory_order_acquire); }

    void setPaused(bool paused);
    bool isPaused() const { return m_isPaused.load(std::memory_order_acquire); }

    // Мгновенный сброс аппаратного и кольцевого буфера (при перемотке / стопе)
    void clearBuffers();

    // Потокобезопасная запись интерливированных Float32 фреймов [-1.0..1.0].
    // Возвращает число принятых фреймов (не блокирует надолго).
    int writeFloatFrames(const float *interleavedSamples, int frameCount);
    // Прямая bit-exact запись 24-bit слов (выровненных в старшие 24 бита int32: << 8), напр. для DoP
    int writeRaw24In32Frames(const int32_t *interleaved24In32Samples, int frameCount);
    int freeFrames() const;
    int bufferedFrames() const;
    int capacityFrames() const { return m_ringCapacityFrames; }

    void setVolume(float linearGain);
    float volume() const { return m_volume.load(std::memory_order_acquire); }

    int sampleRate() const { return m_sampleRate; }
    int channels() const { return m_channels; }
    HardwareSampleType hardwareSampleType() const { return m_hwType; }
    QString negotiatedFormatText() const;

    static void packFloatToHardware(const float *src,
                                    uint8_t *dst,
                                    int sampleCount,
                                    HardwareSampleType type,
                                    float linearGain);

private:
    void renderLoop(void *deviceHandleVoid, int bufferMs, bool *initOk, QString *initError);

    std::atomic<bool> m_isOpen{false};
    std::atomic<bool> m_rawPassThrough{false};
    std::atomic<bool> m_stopRequested{false};
    std::atomic<bool> m_isPaused{false};
    std::atomic<float> m_volume{1.0f};

    int m_sampleRate{44100};
    int m_channels{2};
    HardwareSampleType m_hwType{HardwareSampleType::Unknown};
    QString m_negotiatedFormatText;

    // Кольцевой буфер Float32 или Raw 24-in-32 семплов (защищён лёгким мьютексом)
    mutable QMutex m_ringMutex;
    std::vector<float> m_ring;
    std::vector<int32_t> m_rawRing;
    int m_ringCapacityFrames{0};
    int m_ringReadPos{0};
    int m_ringWritePos{0};
    int m_ringBufferedFrames{0};

    std::thread m_renderThread;
    void *m_wakeEvent{nullptr};
    void *m_pauseChangedEvent{nullptr};
};
