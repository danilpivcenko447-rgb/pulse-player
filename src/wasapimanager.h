#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QSettings>
#include <QtQml/qqmlregistration.h>

class AudioPlayer;

/**
 * @brief Менеджер эксклюзивного режима Windows WASAPI Exclusive Mode (Бит-в-бит для аудиофилов):
 * 1. Прямой вывод аудиопотока в звуковую карту или внешний ЦАП через Windows Core Audio API (IAudioClient).
 * 2. Обход системного микшера Windows (audiodg.exe), исключающий передискретизацию (resampling)
 *    и потерю студийного качества Hi-Res FLAC / ALAC / WAV.
 * 3. Аппаратная диагностика поддерживаемых частот дискретизации (44.1, 48, 88.2, 96, 176.4, 192 кГц)
 *    и разрядности (16-бит, 24-бит, 32-бит).
 * 4. Настройка размера аппаратного буфера (50, 100, 200 мс) для предотвращения щелчков при экстремальных битрейтах.
 */
class WasapiManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(AudioPlayer* player READ player WRITE setPlayer NOTIFY playerChanged)
    Q_PROPERTY(bool exclusiveEnabled READ isExclusiveEnabled WRITE setExclusiveEnabled NOTIFY exclusiveEnabledChanged)
    Q_PROPERTY(int bufferSizeMs READ bufferSizeMs WRITE setBufferSizeMs NOTIFY bufferSizeMsChanged)
    Q_PROPERTY(bool bitPerfectActive READ isBitPerfectActive NOTIFY bitPerfectActiveChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY statusTextChanged)
    Q_PROPERTY(QString currentDeviceHardwareInfo READ currentDeviceHardwareInfo NOTIFY currentDeviceHardwareInfoChanged)
    Q_PROPERTY(QString sharedMixerFormatText READ sharedMixerFormatText NOTIFY currentDeviceHardwareInfoChanged)
    Q_PROPERTY(QString activeDriverText READ activeDriverText NOTIFY statusTextChanged)
    Q_PROPERTY(QString activeOutputFormatText READ activeOutputFormatText NOTIFY statusTextChanged)
    Q_PROPERTY(bool exclusiveFallback READ isExclusiveFallback NOTIFY statusTextChanged)
    Q_PROPERTY(QStringList supportedSampleRates READ supportedSampleRates NOTIFY supportedSampleRatesChanged)
    Q_PROPERTY(int targetSampleRate READ targetSampleRate WRITE setTargetSampleRate NOTIFY targetSampleRateChanged)
    Q_PROPERTY(int targetSampleFormat READ targetSampleFormat WRITE setTargetSampleFormat NOTIFY targetSampleFormatChanged)
    Q_PROPERTY(bool ditherEnabled READ isDitherEnabled WRITE setDitherEnabled NOTIFY ditherEnabledChanged)
    Q_PROPERTY(QString targetSampleRateText READ targetSampleRateText NOTIFY targetSampleRateChanged)
    Q_PROPERTY(QString targetSampleFormatText READ targetSampleFormatText NOTIFY targetSampleFormatChanged)
    Q_PROPERTY(QString resamplerStatusText READ resamplerStatusText NOTIFY statusTextChanged)
    Q_PROPERTY(bool deviceProfilesEnabled READ isDeviceProfilesEnabled WRITE setDeviceProfilesEnabled NOTIFY deviceProfilesEnabledChanged)
    Q_PROPERTY(int deviceProfileVersion READ deviceProfileVersion NOTIFY deviceProfilesChanged)

public:
    explicit WasapiManager(QObject *parent = nullptr);
    ~WasapiManager() override;

    bool isExclusiveEnabled() const { return m_exclusiveEnabled; }
    Q_INVOKABLE void setExclusiveEnabled(bool enabled);

    int bufferSizeMs() const { return m_bufferSizeMs; }
    Q_INVOKABLE void setBufferSizeMs(int ms);

    int targetSampleRate() const { return m_targetSampleRate; }
    Q_INVOKABLE void setTargetSampleRate(int sampleRate);
    int targetSampleFormat() const { return m_targetSampleFormat; }
    Q_INVOKABLE void setTargetSampleFormat(int sampleFormat);
    bool isDitherEnabled() const { return m_ditherEnabled; }
    Q_INVOKABLE void setDitherEnabled(bool enabled);
    QString targetSampleRateText() const;
    QString targetSampleFormatText() const;
    QString resamplerStatusText() const { return m_resamplerStatusText; }

    bool isBitPerfectActive() const { return m_bitPerfectActive; }
    QString statusText() const { return m_statusText; }
    QString currentDeviceHardwareInfo() const { return m_currentDeviceHardwareInfo; }
    QString sharedMixerFormatText() const { return m_sharedMixerFormatText; }
    QString activeDriverText() const { return m_activeDriverText; }
    QString activeOutputFormatText() const { return m_activeOutputFormatText; }
    bool isExclusiveFallback() const { return m_exclusiveFallback; }
    QStringList supportedSampleRates() const { return m_supportedSampleRates; }
    bool isDeviceProfilesEnabled() const { return m_deviceProfilesEnabled; }
    Q_INVOKABLE void setDeviceProfilesEnabled(bool enabled);
    int deviceProfileVersion() const { return m_deviceProfileVersion; }

    Q_INVOKABLE void refreshDeviceInfo();
    Q_INVOKABLE bool testExclusiveFormat(int sampleRate, int bitsPerSample);
    Q_INVOKABLE QString deviceDriverLabel(const QString &deviceId) const;

    AudioPlayer* player() const { return m_player; }
    void setPlayer(AudioPlayer *player);

signals:
    void playerChanged();
    void exclusiveEnabledChanged();
    void bufferSizeMsChanged();
    void bitPerfectActiveChanged();
    void statusTextChanged();
    void currentDeviceHardwareInfoChanged();
    void supportedSampleRatesChanged();
    void targetSampleRateChanged();
    void targetSampleFormatChanged();
    void ditherEnabledChanged();
    void deviceProfilesEnabledChanged();
    void deviceProfilesChanged();

public slots:
    void onTrackOrPlaybackChanged();

private:
    void detectHardwareCapabilities();
    void onAudioDeviceChanged();
    void saveDeviceProfile(const QString &deviceId);
    bool loadDeviceProfile(const QString &deviceId);

    bool m_exclusiveEnabled = false;
    int m_bufferSizeMs = 100;
    int m_targetSampleRate = 0;   // 0: Следовать треку, -1: Авто, >0: Фикс. Гц
    int m_targetSampleFormat = 0; // 0: Авто, 1: 16 бит, 2: 24 бит, 3: 32 бит, 4: Float32
    bool m_ditherEnabled = true;
    bool m_bitPerfectActive = false;
    bool m_exclusiveFallback = false;
    bool m_deviceProfilesEnabled = true;
    int m_deviceProfileVersion = 0;
    QString m_activeDeviceId;
    QString m_activeDeviceName;
    QString m_statusText;
    QString m_currentDeviceHardwareInfo;
    QString m_sharedMixerFormatText;
    QString m_activeDriverText;
    QString m_activeOutputFormatText;
    QString m_resamplerStatusText;
    QStringList m_supportedSampleRates;

    AudioPlayer *m_player = nullptr;
};
