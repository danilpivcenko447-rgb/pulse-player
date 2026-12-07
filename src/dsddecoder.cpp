#include "dsddecoder.h"

#include <QFileInfo>
#include <QtEndian>
#include <algorithm>
#include <cmath>
#include <cstring>

#include <tbytevector.h>
#include <tbytevectorstream.h>
#include <mpegfile.h>
#include <id3v2tag.h>
#include <attachedpictureframe.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

namespace {

inline quint32 readU32LE(const uchar *p) { return qFromLittleEndian<quint32>(p); }
inline quint64 readU64LE(const uchar *p) { return qFromLittleEndian<quint64>(p); }
inline quint16 readU16BE(const uchar *p) { return qFromBigEndian<quint16>(p); }
inline quint32 readU32BE(const uchar *p) { return qFromBigEndian<quint32>(p); }
inline quint64 readU64BE(const uchar *p) { return qFromBigEndian<quint64>(p); }

QString dsdRateLabel(int dsdRate)
{
    if (dsdRate <= 0) return QStringLiteral("DSD");
    const int mult = qRound(static_cast<double>(dsdRate) / 44100.0);
    if (mult >= 512) return QStringLiteral("DSD512");
    if (mult >= 256) return QStringLiteral("DSD256");
    if (mult >= 128) return QStringLiteral("DSD128");
    if (mult >= 64)  return QStringLiteral("DSD64");
    return QStringLiteral("DSD");
}

int chooseDecimationFactor(int dsdRate, int maxOutputRate)
{
    maxOutputRate = qBound(44100, maxOutputRate, 352800);
    // Подбираем кратную степень двойки (8, 16, 32, 64, 128...), чтобы попасть в maxOutputRate
    int factor = 8;
    while (factor < 256 && (dsdRate / factor) > maxOutputRate) {
        factor *= 2;
    }
    return factor;
}

} // namespace

DsdDecoder::ParseInfo DsdDecoder::parseContainer(QIODevice &file, const QString &filePath)
{
    ParseInfo info;
    if (!file.isOpen()) {
        return info;
    }
    file.seek(0);
    const QByteArray head = file.read(128);
    if (head.size() < 16) {
        return info;
    }

    const uchar *h = reinterpret_cast<const uchar *>(head.constData());

    // 1. Sony DSF ("DSD ")
    if (std::memcmp(h, "DSD ", 4) == 0 && head.size() >= 80) {
        const quint64 dsdChunkSize = readU64LE(h + 4);
        const quint64 metadataOffset = readU64LE(h + 20);
        const qint64 fmtPos = static_cast<qint64>(dsdChunkSize);
        if (fmtPos < 28 || !file.seek(fmtPos)) {
            return info;
        }
        const QByteArray fmtData = file.read(52);
        if (fmtData.size() < 52) {
            return info;
        }
        const uchar *f = reinterpret_cast<const uchar *>(fmtData.constData());
        if (std::memcmp(f, "fmt ", 4) != 0) {
            return info;
        }

        const quint64 fmtChunkSize = readU64LE(f + 4);
        const quint32 formatId = readU32LE(f + 16);
        if (formatId != 0) {
            return info;
        }

        const quint32 channels = readU32LE(f + 24);
        const quint32 sampleRate = readU32LE(f + 28);
        const quint32 bitsPerSample = readU32LE(f + 32);
        const quint64 sampleCount = readU64LE(f + 36);
        const quint32 blockSize = readU32LE(f + 44);

        if (channels == 0 || channels > 8 || sampleRate < 44100 || blockSize == 0) {
            return info;
        }

        const qint64 dataPos = fmtPos + static_cast<qint64>(fmtChunkSize);
        if (!file.seek(dataPos)) {
            return info;
        }
        const QByteArray dataHdr = file.read(12);
        if (dataHdr.size() < 12 || std::memcmp(dataHdr.constData(), "data", 4) != 0) {
            return info;
        }
        const quint64 dataChunkSize = readU64LE(reinterpret_cast<const uchar *>(dataHdr.constData() + 4));

        info.valid = true;
        info.type = ContainerType::Dsf;
        info.channels = static_cast<int>(channels);
        info.dsdSampleRate = static_cast<int>(sampleRate);
        info.lsbFirst = (bitsPerSample == 1);
        info.sampleCount = sampleCount;
        info.dsfBlockSize = blockSize;
        info.dataOffset = dataPos + 12;
        info.dataBytes = (dataChunkSize > 12) ? (dataChunkSize - 12) : 0;

        if (metadataOffset > static_cast<quint64>(info.dataOffset) && metadataOffset < static_cast<quint64>(file.size())) {
            info.id3Offset = static_cast<qint64>(metadataOffset);
            info.id3Size = static_cast<quint64>(file.size()) - metadataOffset;
        }
        return info;
    }

    // 2. Philips DSDIFF ("FRM8" ... "DSD ")
    if (std::memcmp(h, "FRM8", 4) == 0 && std::memcmp(h + 12, "DSD ", 4) == 0) {
        const quint64 formSize = readU64BE(h + 4);
        const qint64 formEnd = std::min<qint64>(file.size(), static_cast<qint64>(formSize + 12));
        qint64 cursor = 16;

        info.type = ContainerType::Dff;
        info.lsbFirst = false; // DSDIFF всегда хранит байты в MSB-first

        while (cursor + 12 <= formEnd) {
            if (!file.seek(cursor)) break;
            const QByteArray chHdr = file.read(12);
            if (chHdr.size() < 12) break;
            const uchar *c = reinterpret_cast<const uchar *>(chHdr.constData());
            const quint64 chunkSize = readU64BE(c + 4);
            const qint64 payloadPos = cursor + 12;

            if (std::memcmp(c, "PROP", 4) == 0 && chunkSize >= 4) {
                const qint64 propEnd = std::min<qint64>(formEnd, payloadPos + static_cast<qint64>(chunkSize));
                file.seek(payloadPos);
                if (file.read(4) == "SND ") {
                    qint64 sub = payloadPos + 4;
                    while (sub + 12 <= propEnd) {
                        if (!file.seek(sub)) break;
                        const QByteArray subHdr = file.read(12);
                        if (subHdr.size() < 12) break;
                        const uchar *sc = reinterpret_cast<const uchar *>(subHdr.constData());
                        const quint64 subSize = readU64BE(sc + 4);

                        if (std::memcmp(sc, "FS  ", 4) == 0 && subSize >= 4) {
                            const QByteArray d = file.read(4);
                            if (d.size() == 4) {
                                info.dsdSampleRate = static_cast<int>(readU32BE(reinterpret_cast<const uchar *>(d.constData())));
                            }
                        } else if (std::memcmp(sc, "CHNL", 4) == 0 && subSize >= 2) {
                            const QByteArray d = file.read(2);
                            if (d.size() == 2) {
                                info.channels = static_cast<int>(readU16BE(reinterpret_cast<const uchar *>(d.constData())));
                            }
                        } else if (std::memcmp(sc, "CMPR", 4) == 0 && subSize >= 4) {
                            const QByteArray cmpr = file.read(4);
                            if (cmpr == "DST ") {
                                info.compressedDst = true;
                            }
                        }

                        const qint64 paddedSub = static_cast<qint64>(subSize + (subSize & 1ULL));
                        sub += 12 + paddedSub;
                    }
                }
            } else if (std::memcmp(c, "DSD ", 4) == 0) {
                info.dataOffset = payloadPos;
                info.dataBytes = chunkSize;
            } else if (std::memcmp(c, "ID3 ", 4) == 0) {
                info.id3Offset = payloadPos;
                info.id3Size = chunkSize;
            }

            const qint64 padded = static_cast<qint64>(chunkSize + (chunkSize & 1ULL));
            if (padded < 0) break;
            cursor += 12 + padded;
        }

        if (info.channels > 0 && info.channels <= 8 && info.dsdSampleRate >= 44100 && info.dataOffset > 0 && info.dataBytes > 0) {
            info.valid = !info.compressedDst;
            info.sampleCount = (info.dataBytes / static_cast<quint64>(info.channels)) * 8ULL;
        }
        return info;
    }

    Q_UNUSED(filePath);
    return info;
}

void DsdDecoder::extractId3Tags(QIODevice &file, qint64 offset, quint64 size, DsdMetadata &outMeta)
{
    if (offset < 0 || size < 10 || size > 32 * 1024 * 1024) {
        return;
    }
    if (!file.seek(offset)) {
        return;
    }
    const QByteArray rawTag = file.read(static_cast<qint64>(size));
    if (rawTag.size() < 10 || !rawTag.startsWith("ID3")) {
        return;
    }

    TagLib::ByteVector bv(rawTag.constData(), static_cast<unsigned int>(rawTag.size()));
    TagLib::ByteVectorStream stream(bv);
    TagLib::MPEG::File mpegFile(&stream, false);
    TagLib::ID3v2::Tag *tag = mpegFile.ID3v2Tag(false);
    if (!tag) {
        return;
    }

    outMeta.title = QString::fromStdWString(tag->title().toWString()).trimmed();
    outMeta.artist = QString::fromStdWString(tag->artist().toWString()).trimmed();
    outMeta.album = QString::fromStdWString(tag->album().toWString()).trimmed();

    const auto &frameMap = tag->frameListMap();
    if (frameMap.contains("APIC") && !frameMap["APIC"].isEmpty()) {
        auto *pic = dynamic_cast<TagLib::ID3v2::AttachedPictureFrame *>(frameMap["APIC"].front());
        if (pic && !pic->picture().isEmpty()) {
            outMeta.coverData = QByteArray(pic->picture().data(), static_cast<int>(pic->picture().size()));
            outMeta.coverMime = QString::fromStdWString(pic->mimeType().toWString());
        }
    }
}

DsdMetadata DsdDecoder::readMetadata(const QString &filePath)
{
    DsdMetadata meta;
    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly)) {
        return meta;
    }

    const ParseInfo info = parseContainer(file, filePath);
    meta.compressedDst = info.compressedDst;
    if (!info.valid) {
        return meta;
    }

    meta.valid = true;
    meta.dsdSampleRate = info.dsdSampleRate;
    meta.pcmSampleRate = info.dsdSampleRate / chooseDecimationFactor(info.dsdSampleRate, 88200);
    meta.channels = info.channels;
    meta.dsdSampleCount = info.sampleCount;
    meta.formatLabel = dsdRateLabel(info.dsdSampleRate);
    meta.durationMs = (info.dsdSampleRate > 0)
        ? static_cast<qint64>((info.sampleCount * 1000ULL) / static_cast<quint64>(info.dsdSampleRate))
        : 0;

    if (info.id3Offset >= 0 && info.id3Size > 0) {
        extractId3Tags(file, info.id3Offset, info.id3Size, meta);
    }

    if (meta.title.isEmpty()) {
        meta.title = QFileInfo(filePath).completeBaseName();
    }
    return meta;
}

void DsdDecoder::buildDecimationLut(int decimationFactor, bool lsbFirst)
{
    constexpr int totalTaps = kFirBytes * 8; // 128 отсчётов
    const double cutoff = 0.40 / static_cast<double>(decimationFactor);

    std::array<double, totalTaps> taps{};
    double sum = 0.0;
    const double mid = (totalTaps - 1) * 0.5;

    for (int n = 0; n < totalTaps; ++n) {
        const double x = static_cast<double>(n) - mid;
        const double sinc = (std::abs(x) < 1e-9)
            ? (2.0 * cutoff)
            : (std::sin(2.0 * M_PI * cutoff * x) / (M_PI * x));

        // Окно Блэкмана подавляет ультразвуковой шум модулятора >95 дБ
        const double w = 0.42
            - 0.50 * std::cos(2.0 * M_PI * n / (totalTaps - 1))
            + 0.08 * std::cos(4.0 * M_PI * n / (totalTaps - 1));
        taps[n] = sinc * w;
        sum += taps[n];
    }

    // Компенсация стандарта SACD Scarlet Book (+3 дБ без клиппинга)
    const double norm = (sum > 0.0) ? (1.4 / sum) : 1.0;
    for (double &t : taps) {
        t *= norm;
    }

    // Предрасчёт свёртки каждого из 256 возможных значений байта для каждой группы из 8 бит
    for (int byteIdx = 0; byteIdx < kFirBytes; ++byteIdx) {
        for (int val = 0; val < 256; ++val) {
            double acc = 0.0;
            for (int bit = 0; bit < 8; ++bit) {
                const int bitShift = lsbFirst ? bit : (7 - bit);
                const float bitLevel = ((val >> bitShift) & 1) ? 1.0f : -1.0f;
                acc += static_cast<double>(bitLevel) * taps[byteIdx * 8 + bit];
            }
            m_lut[byteIdx][val] = static_cast<float>(acc);
        }
    }
}

QIODevice *DsdDecoder::activeDevice()
{
    return m_inMemory ? static_cast<QIODevice *>(&m_memBuffer) : static_cast<QIODevice *>(&m_file);
}

bool DsdDecoder::open(const QString &filePath, int maxOutputRate, bool memoryPlay)
{
    close();

    m_file.setFileName(filePath);
    if (!m_file.open(QIODevice::ReadOnly)) {
        return false;
    }

    // Memory Play для DSD: целиком загружаем файл (до 512 МБ) в RAM и отпускаем диск
    constexpr qint64 kMaxMemoryPlayBytes = 512LL * 1024 * 1024;
    if (memoryPlay && m_file.size() > 0 && m_file.size() <= kMaxMemoryPlayBytes) {
        m_memBytes = m_file.readAll();
        if (!m_memBytes.isEmpty()) {
            m_file.close();
            m_memBuffer.setBuffer(&m_memBytes);
            if (m_memBuffer.open(QIODevice::ReadOnly)) {
                m_inMemory = true;
            } else {
                m_memBytes.clear();
                if (!m_file.open(QIODevice::ReadOnly)) {
                    return false;
                }
            }
        }
    }

    QIODevice *dev = activeDevice();
    m_info = parseContainer(*dev, filePath);
    if (!m_info.valid) {
        close();
        return false;
    }

    m_decimationFactor = chooseDecimationFactor(m_info.dsdSampleRate, maxOutputRate);
    m_bytesPerPcmFrame = std::max(1, m_decimationFactor / 8);

    m_metadata.valid = true;
    m_metadata.compressedDst = m_info.compressedDst;
    m_metadata.dsdSampleRate = m_info.dsdSampleRate;
    m_metadata.pcmSampleRate = m_info.dsdSampleRate / m_decimationFactor;
    m_metadata.channels = m_info.channels;
    m_metadata.dsdSampleCount = m_info.sampleCount;
    m_metadata.formatLabel = dsdRateLabel(m_info.dsdSampleRate);
    m_metadata.durationMs = (m_info.dsdSampleRate > 0)
        ? static_cast<qint64>((m_info.sampleCount * 1000ULL) / static_cast<quint64>(m_info.dsdSampleRate))
        : 0;

    if (m_info.id3Offset >= 0 && m_info.id3Size > 0) {
        extractId3Tags(*dev, m_info.id3Offset, m_info.id3Size, m_metadata);
    }
    if (m_metadata.title.isEmpty()) {
        m_metadata.title = QFileInfo(filePath).completeBaseName();
    }

    // Общее число полезных байт на канал (не выходим за sampleCount и размер data-чанка)
    const quint64 bytesFromSamples = (m_info.sampleCount + 7ULL) / 8ULL;
    const quint64 bytesFromData = m_info.dataBytes / static_cast<quint64>(m_info.channels);
    m_totalDsdBytesPerChannel = std::min(bytesFromSamples, bytesFromData);

    buildDecimationLut(m_decimationFactor, m_info.lsbFirst);

    m_ring.assign(static_cast<size_t>(m_info.channels), std::array<uint8_t, kRingSize>{});
    for (auto &chRing : m_ring) {
        chRing.fill(0x69); // Стандартный DSD-паттерн тишины (чередование 0 и 1)
    }
    m_ringHead = 0;

    m_channelChunk.assign(static_cast<size_t>(m_info.channels), QByteArray());
    m_chunkPos = 0;
    m_chunkLen = 0;
    m_currentDsdByteIndex = 0;

    if (!dev->seek(m_info.dataOffset)) {
        close();
        return false;
    }

    m_isOpen = true;
    return true;
}

void DsdDecoder::close()
{
    m_isOpen = false;
    m_inMemory = false;
    if (m_memBuffer.isOpen()) {
        m_memBuffer.close();
    }
    m_memBytes.clear();
    if (m_file.isOpen()) {
        m_file.close();
    }
    m_info = ParseInfo{};
    m_metadata = DsdMetadata{};
    m_channelChunk.clear();
    m_ring.clear();
    m_chunkPos = 0;
    m_chunkLen = 0;
    m_currentDsdByteIndex = 0;
    m_totalDsdBytesPerChannel = 0;
}

QAudioFormat DsdDecoder::outputPcmFormat() const
{
    QAudioFormat fmt;
    fmt.setSampleRate(m_metadata.pcmSampleRate > 0 ? m_metadata.pcmSampleRate : 88200);
    fmt.setChannelCount(m_metadata.channels > 0 ? m_metadata.channels : 2);
    fmt.setSampleFormat(QAudioFormat::Float);
    return fmt;
}

bool DsdDecoder::seekMs(qint64 positionMs)
{
    if (!m_isOpen || m_info.dsdSampleRate <= 0) {
        return false;
    }
    positionMs = std::max<qint64>(0, positionMs);
    const quint64 targetBit = (static_cast<quint64>(positionMs) * static_cast<quint64>(m_info.dsdSampleRate)) / 1000ULL;
    quint64 targetByte = targetBit / 8ULL;
    targetByte -= (targetByte % static_cast<quint64>(m_bytesPerPcmFrame));
    if (targetByte > m_totalDsdBytesPerChannel) {
        targetByte = m_totalDsdBytesPerChannel;
    }

    if (m_info.type == ContainerType::Dsf) {
        const quint64 blockSize = m_info.dsfBlockSize;
        const quint64 blockIdx = targetByte / blockSize;
        const quint64 byteInBlock = targetByte % blockSize;
        const qint64 blockOffset = m_info.dataOffset
            + static_cast<qint64>(blockIdx * blockSize * static_cast<quint64>(m_info.channels));
        if (!activeDevice()->seek(blockOffset)) {
            return false;
        }
        m_currentDsdByteIndex = blockIdx * blockSize;
        m_chunkPos = 0;
        m_chunkLen = 0;
        if (!refillDsdChannelsChunk()) {
            return false;
        }
        m_chunkPos = static_cast<int>(std::min<quint64>(byteInBlock, static_cast<quint64>(m_chunkLen)));
        m_currentDsdByteIndex = blockIdx * blockSize + static_cast<quint64>(m_chunkPos);
    } else {
        const qint64 byteOffset = m_info.dataOffset
            + static_cast<qint64>(targetByte * static_cast<quint64>(m_info.channels));
        if (!activeDevice()->seek(byteOffset)) {
            return false;
        }
        m_currentDsdByteIndex = targetByte;
        m_chunkPos = 0;
        m_chunkLen = 0;
    }

    for (auto &chRing : m_ring) {
        chRing.fill(0x69);
    }
    m_ringHead = 0;
    return true;
}

qint64 DsdDecoder::positionMs() const
{
    if (!m_isOpen || m_info.dsdSampleRate <= 0) {
        return 0;
    }
    return static_cast<qint64>((m_currentDsdByteIndex * 8000ULL) / static_cast<quint64>(m_info.dsdSampleRate));
}

bool DsdDecoder::refillDsdChannelsChunk()
{
    const quint64 remainingBytes = (m_currentDsdByteIndex < m_totalDsdBytesPerChannel)
        ? (m_totalDsdBytesPerChannel - m_currentDsdByteIndex)
        : 0;
    if (remainingBytes == 0) {
        m_chunkPos = 0;
        m_chunkLen = 0;
        return false;
    }

    const int channels = m_info.channels;
    if (m_info.type == ContainerType::Dsf) {
        const qint64 blockBytesAll = static_cast<qint64>(m_info.dsfBlockSize) * channels;
        const QByteArray raw = activeDevice()->read(blockBytesAll);
        if (raw.size() < channels) {
            m_chunkPos = 0;
            m_chunkLen = 0;
            return false;
        }
        const int blockChBytes = static_cast<int>(m_info.dsfBlockSize);
        const int usablePerCh = static_cast<int>(std::min<quint64>(
            static_cast<quint64>(raw.size() / channels), remainingBytes));
        if (usablePerCh <= 0) {
            m_chunkPos = 0;
            m_chunkLen = 0;
            return false;
        }
        for (int c = 0; c < channels; ++c) {
            const int srcOff = c * blockChBytes;
            if (srcOff + usablePerCh <= raw.size()) {
                m_channelChunk[c] = QByteArray(raw.constData() + srcOff, usablePerCh);
            } else {
                m_channelChunk[c].fill(0x69, usablePerCh);
            }
        }
        m_chunkPos = 0;
        m_chunkLen = usablePerCh;
        return true;
    }

    // DFF: байтовое чередование [ch0][ch1]...
    constexpr int framesPerRead = 4096;
    const quint64 readChBytes = std::min<quint64>(framesPerRead, remainingBytes);
    const QByteArray raw = activeDevice()->read(static_cast<qint64>(readChBytes) * channels);
    const int gotFrames = raw.size() / channels;
    if (gotFrames <= 0) {
        m_chunkPos = 0;
        m_chunkLen = 0;
        return false;
    }
    for (int c = 0; c < channels; ++c) {
        m_channelChunk[c].resize(gotFrames);
    }
    const uchar *src = reinterpret_cast<const uchar *>(raw.constData());
    for (int i = 0; i < gotFrames; ++i) {
        for (int c = 0; c < channels; ++c) {
            m_channelChunk[c][i] = static_cast<char>(src[i * channels + c]);
        }
    }
    m_chunkPos = 0;
    m_chunkLen = gotFrames;
    return true;
}

int DsdDecoder::readPcmFrames(float *interleavedOut, int maxFrames)
{
    if (!m_isOpen || !interleavedOut || maxFrames <= 0) {
        return -1;
    }

    const int channels = m_info.channels;
    int produced = 0;

    while (produced < maxFrames) {
        if (m_chunkPos >= m_chunkLen) {
            if (!refillDsdChannelsChunk()) {
                break; // EOF
            }
        }

        if (m_currentDsdByteIndex + static_cast<quint64>(m_bytesPerPcmFrame) > m_totalDsdBytesPerChannel) {
            break;
        }

        // Подаём очередные m_bytesPerPcmFrame байт DSD для получения 1 PCM-фрейма
        for (int s = 0; s < m_bytesPerPcmFrame; ++s) {
            if (m_chunkPos >= m_chunkLen) {
                if (!refillDsdChannelsChunk()) {
                    return produced;
                }
            }
            const int writeIdx = m_ringHead & kRingMask;
            for (int c = 0; c < channels; ++c) {
                m_ring[c][writeIdx] = static_cast<uint8_t>(m_channelChunk[c][m_chunkPos]);
            }
            ++m_chunkPos;
            ++m_currentDsdByteIndex;
            ++m_ringHead;
        }

        // Свёртка 16 последних байт (128 бит) через таблицу LUT
        const int latestIdx = m_ringHead - 1;
        for (int c = 0; c < channels; ++c) {
            float sample = 0.0f;
            const auto &ringC = m_ring[c];
            for (int k = 0; k < kFirBytes; ++k) {
                const uint8_t b = ringC[(latestIdx - k) & kRingMask];
                sample += m_lut[k][b];
            }
            interleavedOut[produced * channels + c] = std::clamp(sample, -1.0f, 1.0f);
        }
        ++produced;
    }

    return produced;
}

int DsdDecoder::readDopFrames(int32_t *interleaved24In32Out, int maxFrames)
{
    if (!m_isOpen || !interleaved24In32Out || maxFrames <= 0) {
        return -1;
    }

    auto reverseBits = [](uint8_t b) -> uint8_t {
        b = static_cast<uint8_t>((b & 0xF0u) >> 4 | (b & 0x0Fu) << 4);
        b = static_cast<uint8_t>((b & 0xCCu) >> 2 | (b & 0x33u) << 2);
        b = static_cast<uint8_t>((b & 0xAAu) >> 1 | (b & 0x55u) << 1);
        return b;
    };

    const int channels = m_info.channels;
    const bool lsb = m_info.lsbFirst;
    int produced = 0;

    while (produced < maxFrames) {
        if (m_currentDsdByteIndex + 2ULL > m_totalDsdBytesPerChannel) {
            break; // Достигнут конец DSD-потока
        }

        uint8_t b0[8]{};
        uint8_t b1[8]{};

        for (int byteStep = 0; byteStep < 2; ++byteStep) {
            if (m_chunkPos >= m_chunkLen) {
                if (!refillDsdChannelsChunk()) {
                    return produced;
                }
            }
            for (int c = 0; c < channels; ++c) {
                const uint8_t raw = static_cast<uint8_t>(m_channelChunk[c][m_chunkPos]);
                const uint8_t ordered = lsb ? reverseBits(raw) : raw;
                if (byteStep == 0) {
                    b0[c] = ordered;
                } else {
                    b1[c] = ordered;
                }
            }
            ++m_chunkPos;
            ++m_currentDsdByteIndex;
        }

        // Маркер DoP v1.1 чередуется каждый фрейм: 0x05, 0xFA, 0x05, 0xFA ...
        const uint32_t marker = m_dopMarkerPhase ? 0xFAu : 0x05u;
        m_dopMarkerPhase = !m_dopMarkerPhase;

        for (int c = 0; c < channels; ++c) {
            // Упаковка MSB-aligned 24-in-32: [31:24]=marker, [23:16]=b0 (ранний), [15:8]=b1, [7:0]=0
            const uint32_t word = (marker << 24)
                                | (static_cast<uint32_t>(b0[c]) << 16)
                                | (static_cast<uint32_t>(b1[c]) << 8);
            interleaved24In32Out[produced * channels + c] = static_cast<int32_t>(word);
        }
        ++produced;
    }

    return produced;
}
