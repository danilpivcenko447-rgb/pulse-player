#pragma once

#include <QAudioDevice>
#include <QAudioFormat>
#include <QMutex>
#include <QString>
#include <array>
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

    enum class PreferredFormat {
        Auto = 0,
        Bit16 = 1,
        Bit24 = 2,
        Bit32 = 3,
        Float32 = 4
    };

    WasapiExclusiveEngine() = default;
    ~WasapiExclusiveEngine();

    bool open(const QAudioDevice &qtDevice,
              int sampleRate,
              int channels,
              int bufferSizeMs,
              QString *errorOut = nullptr,
              bool raw24BitPassThrough = false,
              PreferredFormat preferredFormat = PreferredFormat::Auto,
              bool ditherEnabled = true);
    static int findBestSupportedSampleRate(const QAudioDevice &qtDevice, int desiredRate, int channels);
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

    void setDitherEnabled(bool enabled);
    bool ditherEnabled() const { return m_ditherEnabled.load(std::memory_order_acquire); }

    static void packFloatToHardware(const float *src,
                                    uint8_t *dst,
                                    int sampleCount,
                                    HardwareSampleType type,
                                    float linearGain,
                                    bool ditherEnabled = false,
                                    uint64_t *rngState = nullptr);

    // Упаковка Float32 -> 16-bit PCM с психоакустическим Shibata Noise Shaping + TPDF дитерингом
    static void packFloatTo16BitShibata(const float *src,
                                        qint16 *dst,
                                        int frameCount,
                                        int channels,
                                        float linearGain,
                                        bool ditherEnabled,
                                        uint64_t *rngState,
                                        std::array<double, 8> *errHistoryPerChannel);

private:
    void renderLoop(void *deviceHandleVoid, int bufferMs, bool *initOk, QString *initError);

    std::atomic<bool> m_isOpen{false};
    std::atomic<bool> m_rawPassThrough{false};
    std::atomic<bool> m_stopRequested{false};
    std::atomic<bool> m_isPaused{false};
    std::atomic<bool> m_ditherEnabled{true};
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
