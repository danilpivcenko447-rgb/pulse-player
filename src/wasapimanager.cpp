#include "wasapimanager.h"
#include "audioplayer.h"

#include <QDebug>
#include <QFileInfo>

#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>

static const GUID SUBTYPE_PCM =
    { 0x00000001, 0x0000, 0x0010, { 0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71 } };

#ifndef KSAUDIO_SPEAKER_STEREO
#define KSAUDIO_SPEAKER_STEREO (SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT)
#endif

WasapiManager::WasapiManager(QObject *parent)
    : QObject(parent)
{
    QSettings settings;
    m_exclusiveEnabled = settings.value(QStringLiteral("audio/wasapiExclusive"), false).toBool();
    m_bufferSizeMs = settings.value(QStringLiteral("audio/wasapiBufferSizeMs"), 100).toInt();

    detectHardwareCapabilities();
    onTrackOrPlaybackChanged();
}

WasapiManager::~WasapiManager()
{
}

void WasapiManager::setPlayer(AudioPlayer *player)
{
    if (m_player == player) return;

    if (m_player) {
        disconnect(m_player, nullptr, this, nullptr);
    }

    m_player = player;

    if (m_player) {
        connect(m_player, &AudioPlayer::isPlayingChanged, this, &WasapiManager::onTrackOrPlaybackChanged);
        connect(m_player, &AudioPlayer::hasTrackChanged, this, &WasapiManager::onTrackOrPlaybackChanged);
        connect(m_player, &AudioPlayer::currentFilePathChanged, this, &WasapiManager::onTrackOrPlaybackChanged);
        connect(m_player, &AudioPlayer::activeOutputModeTextChanged, this, &WasapiManager::onTrackOrPlaybackChanged);
        connect(m_player, &AudioPlayer::wasapiExclusiveChanged, this, [this]() {
            if (m_player && m_exclusiveEnabled != m_player->wasapiExclusive()) {
                m_exclusiveEnabled = m_player->wasapiExclusive();
                emit exclusiveEnabledChanged();
            }
            onTrackOrPlaybackChanged();
        });
        m_player->setWasapiBufferMs(m_bufferSizeMs);
        m_player->setWasapiExclusive(m_exclusiveEnabled);
    }

    emit playerChanged();
    detectHardwareCapabilities();
    onTrackOrPlaybackChanged();
}

void WasapiManager::setExclusiveEnabled(bool enabled)
{
    if (m_exclusiveEnabled == enabled) return;
    m_exclusiveEnabled = enabled;

    QSettings settings;
    settings.setValue(QStringLiteral("audio/wasapiExclusive"), m_exclusiveEnabled);

    if (m_player) {
        m_player->setWasapiExclusive(m_exclusiveEnabled);
    }

    emit exclusiveEnabledChanged();
    onTrackOrPlaybackChanged();
}

void WasapiManager::setBufferSizeMs(int ms)
{
    ms = qBound(25, ms, 500);
    if (m_bufferSizeMs == ms) return;
    m_bufferSizeMs = ms;

    QSettings settings;
    settings.setValue(QStringLiteral("audio/wasapiBufferSizeMs"), m_bufferSizeMs);

    if (m_player) {
        m_player->setWasapiBufferMs(m_bufferSizeMs);
    }

    emit bufferSizeMsChanged();
    onTrackOrPlaybackChanged();
}

void WasapiManager::refreshDeviceInfo()
{
    detectHardwareCapabilities();
    onTrackOrPlaybackChanged();
}

bool WasapiManager::testExclusiveFormat(int sampleRate, int bitsPerSample)
{
    HRESULT hrInit = CoInitialize(NULL);

    IMMDeviceEnumerator *pEnumerator = nullptr;
    HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), NULL, CLSCTX_ALL,
                                  __uuidof(IMMDeviceEnumerator), reinterpret_cast<void**>(&pEnumerator));
    bool supported = false;

    if (SUCCEEDED(hr) && pEnumerator) {
        IMMDevice *pDevice = nullptr;
        hr = pEnumerator->GetDefaultAudioEndpoint(eRender, eMultimedia, &pDevice);
        if (SUCCEEDED(hr) && pDevice) {
            IAudioClient *pClient = nullptr;
            hr = pDevice->Activate(__uuidof(IAudioClient), CLSCTX_ALL, NULL, reinterpret_cast<void**>(&pClient));
            if (SUCCEEDED(hr) && pClient) {
                WAVEFORMATEXTENSIBLE wfe = {};
                wfe.Format.wFormatTag = WAVE_FORMAT_EXTENSIBLE;
                wfe.Format.nChannels = 2;
                wfe.Format.nSamplesPerSec = sampleRate;

                // Для 24-бит в WASAPI используется 32-битный контейнер (24 valid in 32 container)
                if (bitsPerSample == 24) {
                    wfe.Format.wBitsPerSample = 32;
                    wfe.Format.nBlockAlign = 8;
                    wfe.Format.nAvgBytesPerSec = sampleRate * 8;
                    wfe.Samples.wValidBitsPerSample = 24;
                } else {
                    wfe.Format.wBitsPerSample = 16;
                    wfe.Format.nBlockAlign = 4;
                    wfe.Format.nAvgBytesPerSec = sampleRate * 4;
                    wfe.Samples.wValidBitsPerSample = 16;
                }

                wfe.Format.cbSize = sizeof(WAVEFORMATEXTENSIBLE) - sizeof(WAVEFORMATEX);
                wfe.dwChannelMask = KSAUDIO_SPEAKER_STEREO;
                wfe.SubFormat = SUBTYPE_PCM;

                HRESULT hrSup = pClient->IsFormatSupported(AUDCLNT_SHAREMODE_EXCLUSIVE, reinterpret_cast<WAVEFORMATEX*>(&wfe), NULL);
                supported = (hrSup == S_OK);

                pClient->Release();
            }
            pDevice->Release();
        }
        pEnumerator->Release();
    }

    if (SUCCEEDED(hrInit)) {
        CoUninitialize();
    }

    return supported;
}

void WasapiManager::detectHardwareCapabilities()
{
    HRESULT hrInit = CoInitialize(NULL);

    IMMDeviceEnumerator *pEnumerator = nullptr;
    HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), NULL, CLSCTX_ALL,
                                  __uuidof(IMMDeviceEnumerator), reinterpret_cast<void**>(&pEnumerator));

    QStringList ratesFound;
    QString devInfo = tr("Аудиоустройство Windows");

    if (SUCCEEDED(hr) && pEnumerator) {
        IMMDevice *pDevice = nullptr;
        hr = pEnumerator->GetDefaultAudioEndpoint(eRender, eMultimedia, &pDevice);
        if (SUCCEEDED(hr) && pDevice) {
            IAudioClient *pClient = nullptr;
            hr = pDevice->Activate(__uuidof(IAudioClient), CLSCTX_ALL, NULL, reinterpret_cast<void**>(&pClient));
            if (SUCCEEDED(hr) && pClient) {
                WAVEFORMATEX *pMixFormat = nullptr;
                pClient->GetMixFormat(&pMixFormat);
                if (pMixFormat) {
                    const double khz = pMixFormat->nSamplesPerSec / 1000.0;
                    devInfo = QStringLiteral("Аппаратный миксер: %1 кГц · %2-бит · %3")
                                  .arg(QString::number(khz, 'f', 1))
                                  .arg(pMixFormat->wBitsPerSample)
                                  .arg(pMixFormat->nChannels == 2 ? tr("Стерео") : tr("%1 канала").arg(pMixFormat->nChannels));
                    CoTaskMemFree(pMixFormat);
                }

                // Проверяем аппаратную поддержку дискретизации студийного качества
                const int testRates[] = { 44100, 48000, 88200, 96000, 176400, 192000, 384000 };
                for (int r : testRates) {
                    WAVEFORMATEXTENSIBLE wfe = {};
                    wfe.Format.wFormatTag = WAVE_FORMAT_EXTENSIBLE;
                    wfe.Format.nChannels = 2;
                    wfe.Format.nSamplesPerSec = r;
                    wfe.Format.wBitsPerSample = 16;
                    wfe.Format.nBlockAlign = 4;
                    wfe.Format.nAvgBytesPerSec = r * 4;
                    wfe.Format.cbSize = sizeof(WAVEFORMATEXTENSIBLE) - sizeof(WAVEFORMATEX);
                    wfe.Samples.wValidBitsPerSample = 16;
                    wfe.dwChannelMask = KSAUDIO_SPEAKER_STEREO;
                    wfe.SubFormat = SUBTYPE_PCM;

                    HRESULT hrSup16 = pClient->IsFormatSupported(AUDCLNT_SHAREMODE_EXCLUSIVE, reinterpret_cast<WAVEFORMATEX*>(&wfe), NULL);

                    wfe.Format.wBitsPerSample = 32;
                    wfe.Format.nBlockAlign = 8;
                    wfe.Format.nAvgBytesPerSec = r * 8;
                    wfe.Samples.wValidBitsPerSample = 24;
                    HRESULT hrSup24 = pClient->IsFormatSupported(AUDCLNT_SHAREMODE_EXCLUSIVE, reinterpret_cast<WAVEFORMATEX*>(&wfe), NULL);

                    if (hrSup16 == S_OK || hrSup24 == S_OK) {
                        ratesFound.append(QStringLiteral("%1 кГц").arg(QString::number(r / 1000.0, 'f', 1)));
                    }
                }

                pClient->Release();
            }
            pDevice->Release();
        }
        pEnumerator->Release();
    }

    if (SUCCEEDED(hrInit)) {
        CoUninitialize();
    }

    if (m_currentDeviceHardwareInfo != devInfo) {
        m_currentDeviceHardwareInfo = devInfo;
        emit currentDeviceHardwareInfoChanged();
    }

    if (m_supportedSampleRates != ratesFound) {
        m_supportedSampleRates = ratesFound;
        emit supportedSampleRatesChanged();
    }
}

void WasapiManager::onTrackOrPlaybackChanged()
{
    const bool isPlaying = m_player && m_player->isPlaying();
    const bool hasTrack = m_player && m_player->hasTrack();
    const QString liveMode = m_player ? m_player->activeOutputModeText() : QString();

    bool wasBitPerfect = m_bitPerfectActive;
    m_bitPerfectActive = m_exclusiveEnabled && hasTrack;

    if (wasBitPerfect != m_bitPerfectActive) {
        emit bitPerfectActiveChanged();
    }

    QString status;
    if (m_exclusiveEnabled) {
        if (isPlaying && !liveMode.isEmpty()) {
            status = liveMode;
        } else if (isPlaying) {
            status = tr("WASAPI Exclusive: Прямой поток в ЦАП (Бит-в-бит активен)");
        } else if (hasTrack) {
            status = tr("WASAPI Exclusive: Бит-в-бит готов к выводу (буфер %1 мс)").arg(m_bufferSizeMs);
        } else {
            status = tr("WASAPI Exclusive включен (ожидание трека)");
        }
    } else {
        status = tr("WASAPI Shared (стандартный системный микшер Windows)");
    }

    if (m_statusText != status) {
        m_statusText = status;
        emit statusTextChanged();
    }
}
