#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QUrl>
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
    Q_PROPERTY(bool limiterEnabled READ isLimiterEnabled WRITE setLimiterEnabled NOTIFY advancedDspChanged)
    Q_PROPERTY(bool crossfeedEnabled READ isCrossfeedEnabled WRITE setCrossfeedEnabled NOTIFY advancedDspChanged)
    Q_PROPERTY(double crossfeedLevel READ crossfeedLevel WRITE setCrossfeedLevel NOTIFY advancedDspChanged)
    Q_PROPERTY(bool loudnessEnabled READ isLoudnessEnabled WRITE setLoudnessEnabled NOTIFY advancedDspChanged)
    Q_PROPERTY(bool nightModeEnabled READ isNightModeEnabled WRITE setNightModeEnabled NOTIFY advancedDspChanged)
    Q_PROPERTY(bool warmthEnabled READ isWarmthEnabled WRITE setWarmthEnabled NOTIFY advancedDspChanged)
    Q_PROPERTY(double warmthLevel READ warmthLevel WRITE setWarmthLevel NOTIFY advancedDspChanged)
    Q_PROPERTY(bool subHarmonicEnabled READ isSubHarmonicEnabled WRITE setSubHarmonicEnabled NOTIFY advancedDspChanged)
    Q_PROPERTY(double subHarmonicLevel READ subHarmonicLevel WRITE setSubHarmonicLevel NOTIFY advancedDspChanged)
    Q_PROPERTY(bool hasAutoEq READ hasAutoEq NOTIFY advancedDspChanged)
    Q_PROPERTY(QString autoEqName READ autoEqName NOTIFY advancedDspChanged)
    Q_PROPERTY(int autoEqBandCount READ autoEqBandCount NOTIFY advancedDspChanged)
    Q_PROPERTY(double autoEqPreamp READ autoEqPreamp WRITE setAutoEqPreamp NOTIFY advancedDspChanged)
    Q_PROPERTY(QString autoEqRaw READ autoEqRaw NOTIFY advancedDspChanged)
    Q_PROPERTY(int eqViewMode READ eqViewMode WRITE setEqViewMode NOTIFY eqViewModeChanged)
    Q_PROPERTY(QVariantList peqBands READ peqBandsList NOTIFY advancedDspChanged)
    Q_PROPERTY(int peqBandCount READ autoEqBandCount NOTIFY peqStructureChanged)
    Q_PROPERTY(bool deviceProfilesEnabled READ isDeviceProfilesEnabled WRITE setDeviceProfilesEnabled NOTIFY deviceProfilesChanged)
    Q_PROPERTY(QString activeDeviceName READ activeDeviceName NOTIFY deviceProfilesChanged)
    // Метаданные 10 полос (freq, label) постоянны — делегаты Repeater в QML не пересоздаются при drag
    Q_PROPERTY(QVariantList bands READ bands CONSTANT)
    // Живые значения усиления 10 полос (дБ) для привязки слайдеров без пересоздания UI
    Q_PROPERTY(QVariantList bandGains READ gainsList NOTIFY bandGainsChanged)
    Q_PROPERTY(QStringList presets READ presets NOTIFY presetsChanged)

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

    bool isLimiterEnabled() const { return m_limiterEnabled; }
    void setLimiterEnabled(bool enabled);

    bool isCrossfeedEnabled() const { return m_crossfeedEnabled; }
    void setCrossfeedEnabled(bool enabled);

    double crossfeedLevel() const { return m_crossfeedLevel; }
    void setCrossfeedLevel(double level);

    bool isLoudnessEnabled() const { return m_loudnessEnabled; }
    void setLoudnessEnabled(bool enabled);

    bool isNightModeEnabled() const { return m_nightModeEnabled; }
    void setNightModeEnabled(bool enabled);

    bool isWarmthEnabled() const { return m_warmthEnabled; }
    void setWarmthEnabled(bool enabled);
    double warmthLevel() const { return m_warmthLevel; }
    void setWarmthLevel(double level);

    bool isSubHarmonicEnabled() const { return m_subHarmonicEnabled; }
    void setSubHarmonicEnabled(bool enabled);
    double subHarmonicLevel() const { return m_subHarmonicLevel; }
    void setSubHarmonicLevel(double level);

    bool hasAutoEq() const { return !m_autoEqName.isEmpty() && m_autoEqBandCount > 0; }
    QString autoEqName() const { return m_autoEqName; }
    int autoEqBandCount() const { return m_autoEqBandCount; }
    double autoEqPreamp() const { return m_autoEqPreamp; }
    QString autoEqRaw() const { return m_autoEqRaw; }

    Q_INVOKABLE bool importAutoEqFile(const QUrl &fileUrl);
    Q_INVOKABLE void clearAutoEq();
    Q_INVOKABLE int eqViewMode() const { return m_eqViewMode; }
    Q_INVOKABLE void setEqViewMode(int mode);
    Q_INVOKABLE QVariantList peqBandsList() const;
    Q_INVOKABLE void setAutoEqPreamp(double db);
    Q_INVOKABLE void addPeqBand(int type = 0, double freq = 1000.0, double gainDb = 0.0, double q = 1.4);
    Q_INVOKABLE void updatePeqBand(int index, int type, double freq, double gainDb, double q);
    Q_INVOKABLE void removePeqBand(int index);
    Q_INVOKABLE void loadDefaultPeqTemplate();
    Q_INVOKABLE void autoAdjustPreamp();

    bool isDeviceProfilesEnabled() const { return m_deviceProfilesEnabled; }
    void setDeviceProfilesEnabled(bool enabled);
    QString activeDeviceName() const { return m_activeDeviceName; }
    Q_PROPERTY(bool hasSavedDeviceProfile READ hasSavedDeviceProfile NOTIFY deviceProfilesChanged)
    bool hasSavedDeviceProfile() const;
    Q_INVOKABLE void onAudioDeviceChanged(const QString &deviceId, const QString &deviceName);
    Q_INVOKABLE void resetCurrentDeviceProfile();
    Q_INVOKABLE QString deviceEqSummary(const QString &deviceId) const;

    QVariantList bands() const;
    Q_INVOKABLE void setBandGain(int index, double gainDb);

    QStringList presets() const;
    Q_INVOKABLE bool saveCustomPreset(const QString &name);
    Q_INVOKABLE bool deleteCustomPreset(const QString &name);
    Q_INVOKABLE bool isCustomPreset(const QString &name) const;

    Q_INVOKABLE void resetToFlat();

    // Список коэффициентов усиления 10 полос в виде списка чисел
    Q_INVOKABLE QVariantList gainsList() const;

    // Линейный коэффициент предусиления (используется вне DSP-пайплайна)
    Q_INVOKABLE double effectivePreampFactor() const;

signals:
    void enabledChanged();
    void presetChanged();
    void presetsChanged();
    void preampChanged();
    void bassChanged();
    void trebleChanged();
    void balanceChanged();
    void monoChanged();
    void bandGainsChanged();
    void preampFactorChanged(double factor);
    void advancedDspChanged();
    void peqStructureChanged();
    void eqViewModeChanged();
    void deviceProfilesChanged();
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
    bool m_limiterEnabled{true};
    bool m_crossfeedEnabled{false};
    double m_crossfeedLevel{0.35};
    bool m_loudnessEnabled{false};
    bool m_nightModeEnabled{false};
    bool m_warmthEnabled{false};
    double m_warmthLevel{0.35};
    bool m_subHarmonicEnabled{false};
    double m_subHarmonicLevel{0.35};
    QString m_autoEqName;
    QString m_autoEqRaw;
    int m_autoEqBandCount{0};
    double m_autoEqPreamp{0.0};
    int m_eqViewMode{0}; // 0: 10-полосный графический, 1: Параметрический (PEQ)
    bool m_deviceProfilesEnabled{true};
    QString m_activeDeviceId;
    QString m_activeDeviceName;
    bool m_switchingDevice{false};

    void saveDeviceProfile(const QString &deviceId);
    bool loadDeviceProfile(const QString &deviceId);

    struct BandInfo {
        QString freq;
        QString label;
        double gain{0.0}; // дБ (-12.0 .. +12.0)
    };
    QList<BandInfo> m_bandList;
    QMap<QString, QList<double>> m_customPresets;
    QTimer m_saveTimer;
};
