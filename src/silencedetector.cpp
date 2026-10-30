#include "silencedetector.h"
#include <QUrl>
#include <cmath>
#include <QDebug>

SilenceDetector::SilenceDetector(QObject *parent)
    : QObject(parent)
{
    m_decoder = new QAudioDecoder(this);
    connect(m_decoder, &QAudioDecoder::bufferReady, this, &SilenceDetector::onBufferReady);
    connect(m_decoder, &QAudioDecoder::finished, this, &SilenceDetector::onFinished);
    connect(m_decoder, QOverload<QAudioDecoder::Error>::of(&QAudioDecoder::error), this, &SilenceDetector::onError);
}

SilenceDetector::~SilenceDetector()
{
    if (m_decoder && m_decoder->isDecoding()) {
        m_decoder->stop();
    }
}

bool SilenceDetector::hasCached(const QString &filePath, qint64 &startTrimMs, qint64 &endTrimMs) const
{
    QMutexLocker locker(&m_mutex);
    auto it = m_cache.find(filePath);
    if (it != m_cache.end()) {
        startTrimMs = it.value().first;
        endTrimMs = it.value().second;
        return true;
    }
    return false;
}

void SilenceDetector::analyzeFile(const QString &filePath, qint64 knownDurationMs)
{
    if (filePath.isEmpty()) return;

    {
        QMutexLocker locker(&m_mutex);
        if (m_cache.contains(filePath)) {
            const auto p = m_cache.value(filePath);
            locker.unlock();
            emit silenceDetected(filePath, p.first, p.second);
            return;
        }
    }

    if (m_decoder->isDecoding()) {
        m_decoder->stop();
    }

    m_currentPath = filePath;
    m_knownDurationMs = knownDurationMs;
    m_firstSoundUs = -1;
    m_lastSoundUs = -1;
    m_totalDecodedUs = 0;
    m_firstSoundFound = false;

    m_decoder->setSource(QUrl::fromLocalFile(filePath));
    m_decoder->start();
}

void SilenceDetector::onBufferReady()
{
    while (m_decoder && m_decoder->bufferAvailable()) {
        const QAudioBuffer buffer = m_decoder->read();
        processBuffer(buffer);
    }
}

void SilenceDetector::processBuffer(const QAudioBuffer &buffer)
{
    if (!buffer.isValid() || buffer.sampleCount() == 0) return;

    const auto format = buffer.format();
    const qint64 bufStartUs = buffer.startTime();
    const qint64 bufDurationUs = buffer.duration();

    bool hasAudibleSound = false;

    // Расчет среднеквадратичного уровня амплитуды (RMS)
    if (format.sampleFormat() == QAudioFormat::Int16) {
        const qint16 *data = buffer.constData<qint16>();
        const int count = buffer.sampleCount();
        qint64 sumSq = 0;
        int checked = 0;
        for (int i = 0; i < count; i += 4) {
            const qint32 s = data[i];
            sumSq += s * s;
            checked++;
        }
        if (checked > 0) {
            const double rms = std::sqrt(static_cast<double>(sumSq) / checked);
            // Порог слышимости: 140 из 32767 (~ -47 дБ)
            if (rms > 140.0) {
                hasAudibleSound = true;
            }
        }
    } else if (format.sampleFormat() == QAudioFormat::Float) {
        const float *data = buffer.constData<float>();
        const int count = buffer.sampleCount();
        double sumSq = 0.0;
        int checked = 0;
        for (int i = 0; i < count; i += 4) {
            const double s = data[i];
            sumSq += s * s;
            checked++;
        }
        if (checked > 0) {
            const double rms = std::sqrt(sumSq / checked);
            // Порог слышимости: 0.0042 (~ -47 дБ)
            if (rms > 0.0042) {
                hasAudibleSound = true;
            }
        }
    } else {
        // Другие форматы считаем звучащими
        hasAudibleSound = true;
    }

    if (hasAudibleSound) {
        if (!m_firstSoundFound) {
            m_firstSoundFound = true;
            m_firstSoundUs = bufStartUs;
        }
        m_lastSoundUs = bufStartUs + bufDurationUs;
    }

    m_totalDecodedUs = bufStartUs + bufDurationUs;
}

void SilenceDetector::onFinished()
{
    finishAnalysis();
}

void SilenceDetector::onError(QAudioDecoder::Error error)
{
    Q_UNUSED(error);
    // При ошибке декодирования не ломаем воспроизведение, сохраняем нулевые сдвиги
    finishAnalysis();
}

void SilenceDetector::finishAnalysis()
{
    qint64 startTrimMs = 0;
    qint64 endTrimMs = 0;

    if (m_firstSoundFound && m_firstSoundUs > 0) {
        startTrimMs = m_firstSoundUs / 1000;
        // Естественные паузы короче 250 мс не обрезаем
        if (startTrimMs < 250) {
            startTrimMs = 0;
        }
    }

    if (m_lastSoundUs > 0) {
        endTrimMs = m_lastSoundUs / 1000;
        qint64 totalMs = (m_knownDurationMs > 0) ? m_knownDurationMs : (m_totalDecodedUs / 1000);
        // Если тишина в хвосте менее 800 мс, не обрезаем
        if (totalMs > 0 && (totalMs - endTrimMs < 800)) {
            endTrimMs = totalMs;
        }
    }

    {
        QMutexLocker locker(&m_mutex);
        m_cache.insert(m_currentPath, qMakePair(startTrimMs, endTrimMs));
    }

    emit silenceDetected(m_currentPath, startTrimMs, endTrimMs);
}
