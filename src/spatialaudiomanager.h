#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QtQml/qqmlregistration.h>

class QAudioEngine;
class QAudioRoom;
class QAudioListener;

/**
 * @brief Менеджер пространственного звучания (Spatial Audio).
 * 
 * Управляет физическим 3D-аудиодвижком (QAudioEngine) и параметрами комнаты (QAudioRoom):
 * - ModeOff (0): Стандартное стерео, эффекты отключены.
 * - ModeStereoWidener (1): Расширенная стереосцена (Stereo Widener) с ранними отражениями.
 * - ModeBinauralCrossfeed (2): 3D-звучание в наушниках (Binaural HRTF Crossfeed) для снижения утомляемости.
 * - ModeConcertHall (3): Виртуальный концертный зал с моделированием стен, отражений и реверберации.
 */
class SpatialAudioManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool enabled READ isEnabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(int mode READ mode WRITE setMode NOTIFY modeChanged)
    Q_PROPERTY(QString modeName READ modeName NOTIFY modeChanged)
    Q_PROPERTY(QString modeDescription READ modeDescription NOTIFY modeChanged)
    Q_PROPERTY(double intensity READ intensity WRITE setIntensity NOTIFY intensityChanged)
    Q_PROPERTY(QStringList modes READ modes CONSTANT)
    Q_PROPERTY(bool isHeadphoneMode READ isHeadphoneMode NOTIFY modeChanged)

public:
    enum SpatialMode {
        ModeOff = 0,
        ModeStereoWidener = 1,
        ModeBinauralCrossfeed = 2,
        ModeConcertHall = 3
    };
    Q_ENUM(SpatialMode)

    explicit SpatialAudioManager(QObject *parent = nullptr);
    ~SpatialAudioManager() override;

    bool isEnabled() const { return m_enabled; }
    Q_INVOKABLE void setEnabled(bool enabled);

    int mode() const { return m_mode; }
    Q_INVOKABLE void setMode(int mode);

    QString modeName() const;
    QString modeDescription() const;
    QStringList modes() const;

    double intensity() const { return m_intensity; }
    Q_INVOKABLE void setIntensity(double val);

    bool isHeadphoneMode() const { return m_mode == ModeBinauralCrossfeed; }

    Q_INVOKABLE void toggleEnabled();
    Q_INVOKABLE void cycleMode();
    Q_INVOKABLE void resetDefaults();

    // Прямой доступ к аудиодвижку для интеграции с выводом звука
    QAudioEngine *audioEngine() const { return m_audioEngine; }

signals:
    void enabledChanged();
    void modeChanged();
    void intensityChanged();

private:
    void loadSettings();
    void saveSettings();
    void updateAudioEngine();

    bool m_enabled{false};
    int m_mode{ModeStereoWidener};
    double m_intensity{0.75};

    QAudioEngine *m_audioEngine{nullptr};
    QAudioRoom *m_audioRoom{nullptr};
    QAudioListener *m_listener{nullptr};
};
