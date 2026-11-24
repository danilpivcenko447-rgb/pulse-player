#pragma once

#include <QObject>
#include <QString>
#include <QProcess>
#include <QPointer>
#include <QtQml/qqmlregistration.h>

/**
 * @brief Генератор текста песни из аудио через faster-whisper.
 * Запускает Python-скрипт faster_whisper_words.py через QProcess,
 * парсит JSON со словами и генерирует Enhanced LRC (.lrc) рядом с треком.
 * После генерации LyricsManager автоматически подхватывает файл.
 */
class WhisperGenerator : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool isGenerating READ isGenerating NOTIFY isGeneratingChanged)
    Q_PROPERTY(qreal progress READ progress NOTIFY progressChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY statusTextChanged)
    Q_PROPERTY(QString scriptPath READ scriptPath WRITE setScriptPath NOTIFY scriptPathChanged)
    Q_PROPERTY(QString currentAudioPath READ currentAudioPath NOTIFY currentAudioPathChanged)

public:
    explicit WhisperGenerator(QObject *parent = nullptr);
    ~WhisperGenerator() override;

    bool isGenerating() const;
    qreal progress() const;
    QString statusText() const;
    QString scriptPath() const;
    void setScriptPath(const QString &path);
    QString currentAudioPath() const;

    /**
     * @brief Запускает генерацию текста для текущего трека.
     * @param audioFilePath Путь к аудиофайлу
     * @param language Код языка (пустая строка = автоопределение)
     * @param prompt Подсказка контекста (Исполнитель - Название песни) для повышения точности распознавания
     */
    Q_INVOKABLE void generateLyrics(const QString &audioFilePath, const QString &language = QString(), const QString &prompt = QString());

    /**
     * @brief Отменяет текущую генерацию.
     */
    Q_INVOKABLE void cancel();

    /**
     * @brief Очищает статус завершённой генерации (скрывает плашку и сбрасывает текст).
     */
    Q_INVOKABLE void clearStatus();

signals:
    void isGeneratingChanged();
    void progressChanged();
    void statusTextChanged();
    void scriptPathChanged();
    void currentAudioPathChanged();
    void generationFinished(const QString &lrcPath, bool success);

private slots:
    void onProcessFinished(int exitCode, QProcess::ExitStatus exitStatus);
    void onProcessErrorOccurred(QProcess::ProcessError error);
    void onReadyReadStandardOutput();

private:
    // Конвертирует JSON со словами в Enhanced LRC
    static QString wordsJsonToEnhancedLrc(const QString &jsonContent);
    // Форматирует секунды в формат LRC [mm:ss.xx]
    static QString formatLrcTime(double seconds);
    // Группирует слова в строки
    struct WordEntry {
        QString word;
        double start = 0.0;
        double end = 0.0;
        int segment = -1;
    };
    static QList<WordEntry> parseWordsJson(const QString &jsonContent);

    QProcess *m_process = nullptr;
    QString m_scriptPath;
    QString m_currentAudioPath;
    QString m_currentLrcPath;
    bool m_isGenerating = false;
    qreal m_progress = 0.0;
    QString m_statusText;
    QString m_lastErrorDetails;
};
