#include <QtTest/QtTest>
#include <QTemporaryFile>
#include <QtEndian>
#include <cmath>
#include "dsddecoder.h"

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

namespace {

void appendU32LE(QByteArray &out, quint32 v)
{
    char buf[4];
    qToLittleEndian(v, buf);
    out.append(buf, 4);
}

void appendU64LE(QByteArray &out, quint64 v)
{
    char buf[8];
    qToLittleEndian(v, buf);
    out.append(buf, 8);
}

void appendU16BE(QByteArray &out, quint16 v)
{
    char buf[2];
    qToBigEndian(v, buf);
    out.append(buf, 2);
}

void appendU32BE(QByteArray &out, quint32 v)
{
    char buf[4];
    qToBigEndian(v, buf);
    out.append(buf, 4);
}

void appendU64BE(QByteArray &out, quint64 v)
{
    char buf[8];
    qToBigEndian(v, buf);
    out.append(buf, 8);
}

// Генерация тестового DSD64 файла (1-й порядок сигма-дельта модуляции синуса 1 кГц) в формате DSF
QByteArray buildTestDsf(double sineFreqHz, int durationMs)
{
    constexpr quint32 sampleRate = 2822400;
    constexpr quint32 channels = 2;
    constexpr quint32 blockSize = 4096;
    const quint64 sampleCount = (static_cast<quint64>(sampleRate) * durationMs) / 1000ULL;
    const quint64 bytesPerCh = (sampleCount + 7ULL) / 8ULL;
    const quint64 numBlocks = (bytesPerCh + blockSize - 1ULL) / blockSize;
    const quint64 dataBytes = numBlocks * blockSize * channels;

    // Минимальный ID3v2.3 тег с TIT2 ("DSD Sine") и TPE1 ("Pulse Synth")
    QByteArray id3Payload;
    auto appendTextFrame = [&](const char *id, const QByteArray &text) {
        id3Payload.append(id, 4);
        appendU32BE(id3Payload, static_cast<quint32>(1 + text.size()));
        appendU16BE(id3Payload, 0);
        id3Payload.append('\x03'); // UTF-8
        id3Payload.append(text);
    };
    appendTextFrame("TIT2", "DSD Sine");
    appendTextFrame("TPE1", "Pulse Synth");
    appendTextFrame("TALB", "DSD Test Album");

    QByteArray id3Tag;
    id3Tag.append("ID3", 3);
    id3Tag.append('\x03');
    id3Tag.append('\x00');
    id3Tag.append('\x00');
    // Synchsafe 28-bit размер
    const quint32 sz = static_cast<quint32>(id3Payload.size());
    id3Tag.append(static_cast<char>((sz >> 21) & 0x7F));
    id3Tag.append(static_cast<char>((sz >> 14) & 0x7F));
    id3Tag.append(static_cast<char>((sz >> 7) & 0x7F));
    id3Tag.append(static_cast<char>(sz & 0x7F));
    id3Tag.append(id3Payload);

    const quint64 metadataOffset = 28ULL + 52ULL + 12ULL + dataBytes;
    const quint64 totalFileSize = metadataOffset + static_cast<quint64>(id3Tag.size());

    QByteArray dsf;
    dsf.reserve(static_cast<int>(totalFileSize));

    // "DSD " чанк (28 байт)
    dsf.append("DSD ", 4);
    appendU64LE(dsf, 28);
    appendU64LE(dsf, totalFileSize);
    appendU64LE(dsf, metadataOffset);

    // "fmt " чанк (52 байта)
    dsf.append("fmt ", 4);
    appendU64LE(dsf, 52);
    appendU32LE(dsf, 1);          // formatVersion
    appendU32LE(dsf, 0);          // formatId (DSD raw)
    appendU32LE(dsf, 2);          // channelType (stereo)
    appendU32LE(dsf, channels);
    appendU32LE(dsf, sampleRate);
    appendU32LE(dsf, 1);          // bitsPerSample = 1 (LSB-first)
    appendU64LE(dsf, sampleCount);
    appendU32LE(dsf, blockSize);
    appendU32LE(dsf, 0);          // reserved

    // "data" чанк
    dsf.append("data", 4);
    appendU64LE(dsf, 12ULL + dataBytes);

    // 1st-order Sigma-Delta модуляция (LSB-first в блоках по 4096 байт)
    double acc = 0.0;
    quint64 globalBit = 0;
    for (quint64 b = 0; b < numBlocks; ++b) {
        QByteArray blockL(blockSize, '\0');
        QByteArray blockR(blockSize, '\0');
        for (quint32 i = 0; i < blockSize; ++i) {
            uint8_t byteVal = 0;
            for (int bit = 0; bit < 8; ++bit) {
                const double target = 0.45 * std::sin(2.0 * M_PI * sineFreqHz * static_cast<double>(globalBit) / sampleRate);
                const int q = (acc + target >= 0.0) ? 1 : -1;
                acc = acc + target - q;
                if (q > 0) {
                    byteVal |= static_cast<uint8_t>(1u << bit);
                }
                ++globalBit;
            }
            blockL[i] = static_cast<char>(byteVal);
            blockR[i] = static_cast<char>(byteVal);
        }
        dsf.append(blockL);
        dsf.append(blockR);
    }

    dsf.append(id3Tag);
    return dsf;
}

// Генерация тестового DFF (Philips DSDIFF) файла
QByteArray buildTestDff(int durationMs)
{
    constexpr quint32 sampleRate = 2822400;
    constexpr quint16 channels = 2;
    const quint64 dsdBytesPerCh = (static_cast<quint64>(sampleRate) * durationMs) / 8000ULL;
    const quint64 dataSize = dsdBytesPerCh * channels;

    QByteArray fsChunk;
    fsChunk.append("FS  ", 4);
    appendU64BE(fsChunk, 4);
    appendU32BE(fsChunk, sampleRate);

    QByteArray chnlChunk;
    chnlChunk.append("CHNL", 4);
    appendU64BE(chnlChunk, 2);
    appendU16BE(chnlChunk, channels);

    QByteArray cmprChunk;
    cmprChunk.append("CMPR", 4);
    appendU64BE(cmprChunk, 4);
    cmprChunk.append("DSD ", 4);

    QByteArray propPayload;
    propPayload.append("SND ", 4);
    propPayload.append(fsChunk);
    propPayload.append(chnlChunk);
    propPayload.append(cmprChunk);

    QByteArray propChunk;
    propChunk.append("PROP", 4);
    appendU64BE(propChunk, static_cast<quint64>(propPayload.size()));
    propChunk.append(propPayload);

    QByteArray dsdChunk;
    dsdChunk.append("DSD ", 4);
    appendU64BE(dsdChunk, dataSize);
    dsdChunk.append(QByteArray(static_cast<int>(dataSize), static_cast<char>(0x69)));

    const quint64 formPayloadSize = 4ULL + static_cast<quint64>(propChunk.size()) + static_cast<quint64>(dsdChunk.size());
    QByteArray dff;
    dff.append("FRM8", 4);
    appendU64BE(dff, formPayloadSize);
    dff.append("DSD ", 4);
    dff.append(propChunk);
    dff.append(dsdChunk);
    return dff;
}

} // namespace

class TestDsd : public QObject
{
    Q_OBJECT

private slots:
    void testDsfMetadataAndDecimation()
    {
        QTemporaryFile tmp(QDir::tempPath() + QStringLiteral("/pulse_test_XXXXXX.dsf"));
        QVERIFY(tmp.open());
        tmp.write(buildTestDsf(1000.0, 200));
        tmp.close();

        const DsdMetadata meta = DsdDecoder::readMetadata(tmp.fileName());
        QVERIFY(meta.valid);
        QCOMPARE(meta.formatLabel, QStringLiteral("DSD64"));
        QCOMPARE(meta.dsdSampleRate, 2822400);
        QCOMPARE(meta.channels, 2);
        QCOMPARE(meta.durationMs, 200LL);
        QCOMPARE(meta.title, QStringLiteral("DSD Sine"));
        QCOMPARE(meta.artist, QStringLiteral("Pulse Synth"));
        QCOMPARE(meta.album, QStringLiteral("DSD Test Album"));

        DsdDecoder dec;
        QVERIFY(dec.open(tmp.fileName(), 88200));
        QCOMPARE(dec.outputPcmFormat().sampleRate(), 88200);
        QCOMPARE(dec.outputPcmFormat().channelCount(), 2);

        std::vector<float> pcm(4096 * 2, 0.0f);
        int totalFrames = 0;
        double sumSq = 0.0;
        while (true) {
            const int got = dec.readPcmFrames(pcm.data(), 4096);
            if (got <= 0) break;
            for (int i = 0; i < got * 2; ++i) {
                QVERIFY(pcm[i] <= 1.0f && pcm[i] >= -1.0f);
                sumSq += pcm[i] * pcm[i];
            }
            totalFrames += got;
        }
        QVERIFY(totalFrames > 15000);
        const double rms = std::sqrt(sumSq / (totalFrames * 2));
        QVERIFY2(rms > 0.20, qPrintable(QStringLiteral("Ожидался живой PCM-сигнал, RMS=%1").arg(rms)));

        QVERIFY(dec.seekMs(100));
        QVERIFY(std::abs(dec.positionMs() - 100) <= 5);
        QVERIFY(dec.readPcmFrames(pcm.data(), 1024) > 0);
    }

    void testDffContainerParsingAndReading()
    {
        QTemporaryFile tmp(QDir::tempPath() + QStringLiteral("/pulse_test_XXXXXX.dff"));
        QVERIFY(tmp.open());
        tmp.write(buildTestDff(120));
        tmp.close();

        const DsdMetadata meta = DsdDecoder::readMetadata(tmp.fileName());
        QVERIFY(meta.valid);
        QCOMPARE(meta.formatLabel, QStringLiteral("DSD64"));
        QCOMPARE(meta.channels, 2);
        QCOMPARE(meta.durationMs, 120LL);

        DsdDecoder dec;
        QVERIFY(dec.open(tmp.fileName(), 88200));
        std::vector<float> pcm(2048 * 2, 0.0f);
        const int got = dec.readPcmFrames(pcm.data(), 2048);
        QVERIFY(got > 1000);
        // Паттерн тишины 0x69 должен давать почти нулевую амплитуду без DC-скачка
        double maxAbs = 0.0;
        for (int i = 256; i < got * 2; ++i) {
            maxAbs = std::max(maxAbs, static_cast<double>(std::abs(pcm[i])));
        }
        QVERIFY2(maxAbs < 0.05, qPrintable(QStringLiteral("Шум на паттерне тишины DFF: %1").arg(maxAbs)));
    }

    void testDopMarkerPacking()
    {
        QTemporaryFile tmp(QDir::tempPath() + QStringLiteral("/pulse_dop_XXXXXX.dff"));
        QVERIFY(tmp.open());
        tmp.write(buildTestDff(50));
        tmp.close();

        DsdDecoder dec;
        QVERIFY(dec.open(tmp.fileName(), 88200));
        QCOMPARE(dec.dopSampleRate(), 176400);

        std::vector<int32_t> dopWords(16 * 2, 0);
        const int got = dec.readDopFrames(dopWords.data(), 16);
        QCOMPARE(got, 16);

        for (int f = 0; f < got; ++f) {
            const uint8_t expectedMarker = (f % 2 == 0) ? 0x05u : 0xFAu;
            for (int c = 0; c < 2; ++c) {
                const uint32_t w = static_cast<uint32_t>(dopWords[f * 2 + c]);
                QCOMPARE(static_cast<uint8_t>((w >> 24) & 0xFFu), expectedMarker);
                QCOMPARE(static_cast<uint16_t>((w >> 8) & 0xFFFFu), static_cast<uint16_t>(0x6969u));
            }
        }
    }
};

QTEST_MAIN(TestDsd)
#include "test_dsd.moc"
