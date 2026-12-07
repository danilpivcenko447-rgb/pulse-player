#pragma once

#include <QAudioFormat>
#include <QBuffer>
#include <QByteArray>
#include <QFile>
#include <QIODevice>
#include <QString>
#include <array>
#include <cstdint>
#include <vector>

/**
 * @brief Метаданные и параметры DSD-файла (.dsf / .dff).
 */
struct DsdMetadata
{
    bool valid{false};
    bool compressedDst{false};
    QString formatLabel;   // DSD64, DSD128, DSD256, DSD512
    int dsdSampleRate{0};  // 2822400, 5644800, 11289600 ...
    int pcmSampleRate{0};  // Выходная частота PCM после децимации (обычно 88200 Гц)
    int channels{2};
    quint64 dsdSampleCount{0};
    qint64 durationMs{0};

    QString title;
    QString artist;
    QString album;
    QByteArray coverData;
    QString coverMime;
};

/**
 * @brief Встроенный потоковый декодер DSD (.dsf / .dff -> Hi-Res PCM Float32).
 *
 * Реализует:
 * - Чтение контейнеров Sony DSF (блочный с LSB-first/MSB-first и ID3v2 в конце файла)
 *   и Philips DSDIFF / DFF (big-endian чередование байт + опциональный чанк ID3).
 * - Быструю линейно-фазовую FIR-децимацию (128-отсчётный фильтр Блэкмана через 8x256 LUT)
 *   с минимальным расходом ОЗУ и мгновенной перемоткой по смещению в файле.
 */
class DsdDecoder
{
public:
    DsdDecoder() = default;
    ~DsdDecoder() = default;

    // Быстрое чтение заголовка и ID3v2-метаданных без декодирования всего файла
    static DsdMetadata readMetadata(const QString &filePath);

    bool open(const QString &filePath, int maxOutputRate = 88200, bool memoryPlay = false);
    void close();
    bool isOpen() const { return m_isOpen; }
    bool isInMemory() const { return m_inMemory; }
    qint64 memoryBytes() const { return m_memBytes.size(); }

    DsdMetadata metadata() const { return m_metadata; }
    QAudioFormat outputPcmFormat() const;

    bool seekMs(qint64 positionMs);
    qint64 positionMs() const;
    qint64 durationMs() const { return m_metadata.durationMs; }

    // Возвращает количество записанных PCM-фреймов, 0 в конце файла, -1 при ошибке
    int readPcmFrames(float *interleavedOut, int maxFrames);

    // Частота PCM-контейнера для DSD-over-PCM (DoP v1.1): dsdSampleRate / 16 (176400 для DSD64)
    int dopSampleRate() const { return m_info.dsdSampleRate > 0 ? (m_info.dsdSampleRate / 16) : 0; }

    // Упаковка сырых 1-битных DSD-потоков в 24-bit DoP (выровненные в старшие 24 бита int32: << 8)
    // с чередующимися маркерами 0x05 / 0xFA в старшем байте [31:24] (MSB-aligned 24-in-32).
    int readDopFrames(int32_t *interleaved24In32Out, int maxFrames);

private:
    enum class ContainerType {
        None,
        Dsf,
        Dff
    };

    struct ParseInfo {
        bool valid{false};
        bool compressedDst{false};
        ContainerType type{ContainerType::None};
        int dsdSampleRate{0};
        int channels{2};
        bool lsbFirst{false};
        quint64 sampleCount{0};
        qint64 dataOffset{0};
        quint64 dataBytes{0};
        quint32 dsfBlockSize{4096};
        qint64 id3Offset{-1};
        quint64 id3Size{0};
    };

    static ParseInfo parseContainer(QIODevice &file, const QString &filePath);
    static void extractId3Tags(QIODevice &file, qint64 offset, quint64 size, DsdMetadata &outMeta);
    QIODevice *activeDevice();
    void buildDecimationLut(int decimationFactor, bool lsbFirst);
    bool refillDsdChannelsChunk();

    static constexpr int kFirBytes = 16;   // 16 байт = 128 отсчётов 1-битного DSD
    static constexpr int kRingSize = 64;   // Степень двойки >= kFirBytes + stepBytes
    static constexpr int kRingMask = kRingSize - 1;

    bool m_isOpen{false};
    bool m_inMemory{false};
    QFile m_file;
    QByteArray m_memBytes;
    QBuffer m_memBuffer;
    ParseInfo m_info;
    DsdMetadata m_metadata;

    int m_decimationFactor{32};
    int m_bytesPerPcmFrame{4};
    quint64 m_currentDsdByteIndex{0};
    quint64 m_totalDsdBytesPerChannel{0};

    // Буфер прочитанных DSD-байтов по каналам
    std::vector<QByteArray> m_channelChunk;
    int m_chunkPos{0};
    int m_chunkLen{0};

    // Кольцевой буфер истории и таблица предрасчитанного FIR-свёртки [kFirBytes][256]
    std::vector<std::array<uint8_t, kRingSize>> m_ring;
    int m_ringHead{0};
    std::array<std::array<float, 256>, kFirBytes> m_lut{};
    bool m_dopMarkerPhase{false}; // Чередование маркеров DoP: false -> 0x05, true -> 0xFA
};
