#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

/**
 * @brief Менеджер 10-полосного эквалайзера с пресетами, темброблоком (Bass/Treble) и балансом каналов.
 * Сохраняет настройки в QSettings (с отложенной записью, чтобы не блокировать UI при движении ползунков)
 * и уведомляет AudioPlayer об изменениях DSP.
 */
class EqualizerManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool enabled READ isEnabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(QString currentPreset READ currentPreset WRITE setPreset NOTIFY presetChanged)
    Q_PROPERTY(double preamp READ preamp WRITE setPreamp NOTIFY preampChanged)
    Q_PROPERTY(double bass READ bass WRITE setBass NOTIFY bassChanged)
    Q_PROPERTY(double treble READ treble WRITE setTreble NOTIFY trebleChanged)
    Q_PROPERTY(double balance READ balance WRITE setBalance NOTIFY balanceChanged)
    Q_PROPERTY(bool mono READ isMono WRITE setMono NOTIFY monoChanged)
    // Метаданные 10 полос (freq, label) постоянны — делегаты Repeater в QML не пересоздаются при drag
    Q_PROPERTY(QVariantList bands READ bands CONSTANT)
    // Живые значения усиления 10 полос (дБ) для привязки слайдеров без пересоздания UI
    Q_PROPERTY(QVariantList bandGains READ gainsList NOTIFY bandGainsChanged)
    Q_PROPERTY(QStringList presets READ presets CONSTANT)

public:
    explicit EqualizerManager(QObject *parent = nullptr);
    ~EqualizerManager() override;

    bool isEnabled() const;
    void setEnabled(bool enabled);

    QString currentPreset() const;
    Q_INVOKABLE void setPreset(const QString &presetName);

    double preamp() const;
    void setPreamp(double db);

    double bass() const;
    void setBass(double db);

    double treble() const;
    void setTreble(double db);

    double balance() const;
    void setBalance(double balance);

    bool isMono() const;
    void setMono(bool mono);

    QVariantList bands() const;
    Q_INVOKABLE void setBandGain(int index, double gainDb);

    QStringList presets() const;

    Q_INVOKABLE void resetToFlat();

    // Список коэффициентов усиления 10 полос в виде списка чисел
    Q_INVOKABLE QVariantList gainsList() const;

    // Линейный коэффициент предусиления (используется вне DSP-пайплайна)
    Q_INVOKABLE double effectivePreampFactor() const;

signals:
    void enabledChanged();
    void presetChanged();
    void preampChanged();
    void bassChanged();
    void trebleChanged();
    void balanceChanged();
    void monoChanged();
    void bandGainsChanged();
    void preampFactorChanged(double factor);
    void eqChanged(bool enabled,
                   double preampDb,
                   const QVariantList &gains,
                   double bassDb,
                   double trebleDb,
                   double balance,
                   bool mono);

private:
    void loadSettings();
    void saveSettings();
    void scheduleSaveSettings();
    void emitEqChanged();
    static QList<double> presetGainsForName(const QString &presetName);

    bool m_enabled{false};
    bool m_mono{false};
    QString m_currentPreset{QStringLiteral("Обычный (Flat)")};
    double m_preamp{0.0};  // дБ (-6.0 .. +6.0)
    double m_bass{0.0};    // дБ (-12.0 .. +12.0)
    double m_treble{0.0};  // дБ (-12.0 .. +12.0)
    double m_balance{0.0}; // -1.0 (левый) .. +1.0 (правый)

    struct BandInfo {
        QString freq;
        QString label;
        double gain{0.0}; // дБ (-12.0 .. +12.0)
    };
    QList<BandInfo> m_bandList;
    QTimer m_saveTimer;
};
