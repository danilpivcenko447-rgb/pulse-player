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
    Q_PROPERTY(QStringList supportedSampleRates READ supportedSampleRates NOTIFY supportedSampleRatesChanged)

public:
    explicit WasapiManager(QObject *parent = nullptr);
    ~WasapiManager() override;

    bool isExclusiveEnabled() const { return m_exclusiveEnabled; }
    void setExclusiveEnabled(bool enabled);

    int bufferSizeMs() const { return m_bufferSizeMs; }
    void setBufferSizeMs(int ms);

    bool isBitPerfectActive() const { return m_bitPerfectActive; }
    QString statusText() const { return m_statusText; }
    QString currentDeviceHardwareInfo() const { return m_currentDeviceHardwareInfo; }
    QStringList supportedSampleRates() const { return m_supportedSampleRates; }

    Q_INVOKABLE void refreshDeviceInfo();
    Q_INVOKABLE bool testExclusiveFormat(int sampleRate, int bitsPerSample);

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

public slots:
    void onTrackOrPlaybackChanged();

private:
    void detectHardwareCapabilities();

    bool m_exclusiveEnabled = false;
    int m_bufferSizeMs = 100;
    bool m_bitPerfectActive = false;
    QString m_statusText;
    QString m_currentDeviceHardwareInfo;
    QStringList m_supportedSampleRates;

    AudioPlayer *m_player = nullptr;
};
