#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

/**
 * @brief Менеджер эквалайзера с набором пресетов и регулировкой полос частот.
 * Сохраняет настройки в QSettings и управляет предусилением (preamp).
 */
class EqualizerManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool enabled READ isEnabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(QString currentPreset READ currentPreset WRITE setPreset NOTIFY presetChanged)
    Q_PROPERTY(double preamp READ preamp WRITE setPreamp NOTIFY preampChanged)
    Q_PROPERTY(QVariantList bands READ bands NOTIFY bandsChanged)
    Q_PROPERTY(QStringList presets READ presets CONSTANT)

public:
    explicit EqualizerManager(QObject *parent = nullptr);
    ~EqualizerManager() override = default;

    bool isEnabled() const;
    void setEnabled(bool enabled);

    QString currentPreset() const;
    Q_INVOKABLE void setPreset(const QString &presetName);

    double preamp() const;
    void setPreamp(double db);

    QVariantList bands() const;
    Q_INVOKABLE void setBandGain(int index, double gainDb);

    QStringList presets() const;

    Q_INVOKABLE void resetToFlat();

    // Список коэффициентов усиления 5 полос в виде списка чисел
    Q_INVOKABLE QVariantList gainsList() const;

    // Линейный коэффициент предусиления для регулировки громкости в AudioPlayer
    Q_INVOKABLE double effectivePreampFactor() const;

signals:
    void enabledChanged();
    void presetChanged();
    void preampChanged();
    void bandsChanged();
    void preampFactorChanged(double factor);
    void eqChanged(bool enabled, double preampDb, const QVariantList &gains);

private:
    void loadSettings();
    void saveSettings();

    bool m_enabled{false};
    QString m_currentPreset{QStringLiteral("Обычный (Flat)")};
    double m_preamp{0.0}; // дБ (-6.0 .. +6.0)

    struct BandInfo {
        QString freq;
        QString label;
        double gain{0.0}; // дБ (-12.0 .. +12.0)
    };
    QList<BandInfo> m_bandList;
};
