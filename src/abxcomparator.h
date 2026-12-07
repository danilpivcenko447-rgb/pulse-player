#pragma once

#include <QObject>
#include <QString>
#include <QUrl>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

/**
 * @brief Слепой аудиофильский ABX-компаратор (в духе foobar2000 foo_abx).
 * Поддерживает:
 *  - Сравнение тракта A (Чистый сигнал / Bypass DSP) vs B (Текущий EQ и DSP)
 *  - Сравнение двух локальных файлов A vs B (например, FLAC Hi-Res vs MP3 320 kbps)
 * Скрытый эталон X выбирается случайно; по окончании серии вычисляется точный биномиальный p-value.
 */
class AbxComparator : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool active READ isActive NOTIFY stateChanged)
    Q_PROPERTY(bool finished READ isFinished NOTIFY stateChanged)
    Q_PROPERTY(int compareMode READ compareMode WRITE setCompareMode NOTIFY stateChanged)
    Q_PROPERTY(QString filePathA READ filePathA WRITE setFilePathA NOTIFY filesChanged)
    Q_PROPERTY(QString filePathB READ filePathB WRITE setFilePathB NOTIFY filesChanged)
    Q_PROPERTY(QString fileNameA READ fileNameA NOTIFY filesChanged)
    Q_PROPERTY(QString fileNameB READ fileNameB NOTIFY filesChanged)
    Q_PROPERTY(QString activeSlot READ activeSlot NOTIFY activeSlotChanged) // "A", "B" или "X"
    Q_PROPERTY(int totalTrials READ totalTrials WRITE setTotalTrials NOTIFY stateChanged)
    Q_PROPERTY(int currentTrial READ currentTrial NOTIFY stateChanged)
    Q_PROPERTY(int correctCount READ correctCount NOTIFY stateChanged)
    Q_PROPERTY(double pValue READ pValue NOTIFY stateChanged)
    Q_PROPERTY(QString verdictText READ verdictText NOTIFY stateChanged)
    Q_PROPERTY(QVariantList trialHistory READ trialHistory NOTIFY stateChanged)

public:
    enum CompareMode {
        ModeDspBypassVsActive = 0, // A = Чистый тракт (Bypass EQ), B = С текущим EQ/DSP
        ModeTwoFiles = 1           // A = Файл A, B = Файл B
    };
    Q_ENUM(CompareMode)

    explicit AbxComparator(QObject *parent = nullptr);
    ~AbxComparator() override;

    bool isActive() const { return m_active; }
    bool isFinished() const { return m_finished; }
    int compareMode() const { return m_compareMode; }
    void setCompareMode(int mode);

    QString filePathA() const { return m_filePathA; }
    void setFilePathA(const QString &path);
    QString filePathB() const { return m_filePathB; }
    void setFilePathB(const QString &path);
    QString fileNameA() const;
    QString fileNameB() const;

    QString activeSlot() const { return m_activeSlot; }
    int totalTrials() const { return m_totalTrials; }
    void setTotalTrials(int trials);
    int currentTrial() const { return m_currentTrial; }
    int correctCount() const { return m_correctCount; }
    double pValue() const { return m_pValue; }
    QString verdictText() const;
    QVariantList trialHistory() const { return m_trialHistory; }

    Q_INVOKABLE void setFileUrlA(const QUrl &url);
    Q_INVOKABLE void setFileUrlB(const QUrl &url);
    Q_INVOKABLE void setEqualizerManager(QObject *eqManager);

    // Запуск и управление серией слепых попыток
    Q_INVOKABLE bool startSession();
    Q_INVOKABLE void stopSession();
    Q_INVOKABLE void selectSlot(const QString &slot); // "A", "B", "X"
    Q_INVOKABLE void submitGuess(const QString &guessSlot); // "A" или "B"

signals:
    void stateChanged();
    void filesChanged();
    void activeSlotChanged();

private:
    void rollNextHiddenX();
    void applyAudioForSlot(const QString &slot);
    static double computeBinomialPValue(int successes, int trials);
    void setDspBypassed(bool bypass);

    bool m_active{false};
    bool m_finished{false};
    int m_compareMode{ModeDspBypassVsActive};
    QString m_filePathA;
    QString m_filePathB;
    QString m_activeSlot{QStringLiteral("B")};
    bool m_hiddenXIsB{true};

    int m_totalTrials{10};
    int m_currentTrial{0};
    int m_correctCount{0};
    double m_pValue{1.0};
    QVariantList m_trialHistory;

    QObject *m_eqManager{nullptr};
    bool m_savedEqEnabled{true};
    bool m_savedEqCaptured{false};
};
