#pragma once

#include <QObject>
#include <QString>
#include <QHash>
#include <QPair>
#include <QMutex>
#include <QAudioDecoder>
#include <QAudioBuffer>

/**
 * @brief Класс SilenceDetector анализирует аудиофайл на предмет начальной и конечной тишины.
 * Позволяет функции Skip Silence (пропуск тишины) мгновенно переходить к началу звучания музыки
 * и бесшовно переключаться на следующий трек в конце без выслушивания долгой тишины.
 * Результаты кэшируются по пути файла.
 */
class SilenceDetector : public QObject
{
    Q_OBJECT

public:
    explicit SilenceDetector(QObject *parent = nullptr);
    ~SilenceDetector() override;

    // Проверка наличия закэшированных данных тишины
    bool hasCached(const QString &filePath, qint64 &startTrimMs, qint64 &endTrimMs) const;

    // Запуск анализа файла
    void analyzeFile(const QString &filePath, qint64 knownDurationMs = 0);

signals:
    // Сигнал готовности результатов анализа
    void silenceDetected(const QString &filePath, qint64 startTrimMs, qint64 endTrimMs);

private slots:
    void onBufferReady();
    void onFinished();
    void onError(QAudioDecoder::Error error);

private:
    void processBuffer(const QAudioBuffer &buffer);
    void finishAnalysis();

    mutable QMutex m_mutex;
    QHash<QString, QPair<qint64, qint64>> m_cache;

    QAudioDecoder *m_decoder{nullptr};
    QString m_currentPath;
    qint64 m_knownDurationMs{0};
    qint64 m_firstSoundUs{-1};
    qint64 m_lastSoundUs{-1};
    qint64 m_totalDecodedUs{0};
    bool m_firstSoundFound{false};
};
