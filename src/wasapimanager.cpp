#include "wasapimanager.h"
#include "audioplayer.h"

#include <QDebug>
#include <QFileInfo>

#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <propsys.h>

static const GUID SUBTYPE_PCM =
    { 0x00000001, 0x0000, 0x0010, { 0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71 } };
static const GUID kSubTypeFloat =
    { 0x00000003, 0x0000, 0x0010, { 0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71 } };

// PKEY_Device_FriendlyName для сопоставления выбранного устройства вывода Qt с конечной точкой WASAPI
static const PROPERTYKEY kPkeyDeviceFriendlyName = {
    { 0xa45c254e, 0xdf1c, 0x4efd, { 0x80, 0x20, 0x67, 0xd1, 0x46, 0xa8, 0x50, 0xe0 } },
    14
};

#ifndef KSAUDIO_SPEAKER_STEREO
#define KSAUDIO_SPEAKER_STEREO (SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT)
#endif

namespace {

QString formatSampleRateKhz(int sampleRateHz)
{
    if (sampleRateHz <= 0) {
        return QString();
    }
    if (sampleRateHz % 1000 == 0) {
        return QString::number(sampleRateHz / 1000);
    }
    return QString::number(sampleRateHz / 1000.0, 'f', 1);
}

// Находит конечную точку WASAPI для устройства, выбранного в AudioPlayer (или системного по умолчанию)
IMMDevice *resolveSelectedEndpoint(IMMDeviceEnumerator *enumerator, AudioPlayer *player)
{
    if (!enumerator) {
        return nullptr;
    }

    IMMDevice *device = nullptr;

    if (player) {
        const QString hexId = player->currentAudioDeviceId();
        if (!hexId.isEmpty()) {
            const QByteArray rawId = QByteArray::fromHex(hexId.toLatin1());
            const std::wstring wId = QString::fromUtf8(rawId).toStdWString();
            if (!wId.empty() && SUCCEEDED(enumerator->GetDevice(wId.c_str(), &device)) && device) {
                return device;
            }
        }

        const QString targetName = player->currentAudioDeviceName().trimmed();
        if (!targetName.isEmpty()) {
            IMMDeviceCollection *collection = nullptr;
            if (SUCCEEDED(enumerator->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, &collection)) && collection) {
                UINT count = 0;
                collection->GetCount(&count);
                for (UINT i = 0; i < count; ++i) {
                    IMMDevice *cand = nullptr;
                    if (FAILED(collection->Item(i, &cand)) || !cand) {
                        continue;
                    }
                    IPropertyStore *props = nullptr;
                    if (SUCCEEDED(cand->OpenPropertyStore(STGM_READ, &props)) && props) {
                        PROPVARIANT pv;
                        PropVariantInit(&pv);
                        if (SUCCEEDED(props->GetValue(kPkeyDeviceFriendlyName, &pv)) && pv.vt == VT_LPWSTR && pv.pwszVal) {
                            const QString friendly = QString::fromWCharArray(pv.pwszVal).trimmed();
                            if (friendly.compare(targetName, Qt::CaseInsensitive) == 0) {
                                PropVariantClear(&pv);
                                props->Release();
                                collection->Release();
                                return cand;
                            }
                        }
                        PropVariantClear(&pv);
                        props->Release();
                    }
                    cand->Release();
                }
                collection->Release();
            }
        }
    }

    enumerator->GetDefaultAudioEndpoint(eRender, eMultimedia, &device);
    return device;
}

} // namespace

WasapiManager::WasapiManager(QObject *parent)
    : QObject(parent)
{
    QSettings settings;
    // Режим WASAPI Exclusive отключён: принудительно используем WASAPI Shared, чтобы системные звуки всегда работали
    m_exclusiveEnabled = false;
    settings.setValue(QStringLiteral("audio/wasapiExclusive"), false);
    m_bufferSizeMs = qBound(25, settings.value(QStringLiteral("audio/wasapiBufferSizeMs"), 100).toInt(), 500);
    m_targetSampleRate = settings.value(QStringLiteral("audio/outputSampleRate"), 0).toInt();
    m_targetSampleFormat = qBound(0, settings.value(QStringLiteral("audio/outputSampleFormat"), 0).toInt(), 4);
    m_ditherEnabled = settings.value(QStringLiteral("audio/ditherEnabled"), true).toBool();
    m_deviceProfilesEnabled = settings.value(QStringLiteral("audio/wasapiDeviceProfilesEnabled"), true).toBool();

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
        connect(m_player, &AudioPlayer::audioCodecChanged, this, &WasapiManager::onTrackOrPlaybackChanged);
        connect(m_player, &AudioPlayer::activeOutputModeTextChanged, this, &WasapiManager::onTrackOrPlaybackChanged);
        connect(m_player, &AudioPlayer::audioDeviceChanged, this, &WasapiManager::onAudioDeviceChanged);
        connect(m_player, &AudioPlayer::wasapiExclusiveChanged, this, [this]() {
            if (m_player && m_exclusiveEnabled != m_player->wasapiExclusive()) {
                m_exclusiveEnabled = m_player->wasapiExclusive();
                emit exclusiveEnabledChanged();
            }
            onTrackOrPlaybackChanged();
        });
        onAudioDeviceChanged();
        m_player->setWasapiBufferMs(m_bufferSizeMs);
        m_player->setOutputSampleRate(m_targetSampleRate);
        m_player->setOutputSampleFormat(m_targetSampleFormat);
        m_player->setDitherEnabled(m_ditherEnabled);
        m_player->setWasapiExclusive(m_exclusiveEnabled);
    }

    emit playerChanged();
    detectHardwareCapabilities();
    onTrackOrPlaybackChanged();
}

void WasapiManager::setExclusiveEnabled(bool enabled)
{
    Q_UNUSED(enabled);
    // Режим WASAPI Exclusive отключён, чтобы плеер не заглушал системные звуки других программ
    if (!m_exclusiveEnabled) return;
    m_exclusiveEnabled = false;

    QSettings settings;
    settings.setValue(QStringLiteral("audio/wasapiExclusive"), false);
    if (m_deviceProfilesEnabled && !m_activeDeviceId.isEmpty()) {
        saveDeviceProfile(m_activeDeviceId);
    }

    if (m_player) {
        m_player->setWasapiExclusive(false);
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
    if (m_deviceProfilesEnabled && !m_activeDeviceId.isEmpty()) {
        saveDeviceProfile(m_activeDeviceId);
    }

    if (m_player) {
        m_player->setWasapiBufferMs(m_bufferSizeMs);
    }

    emit bufferSizeMsChanged();
    onTrackOrPlaybackChanged();
}

void WasapiManager::setTargetSampleRate(int sampleRate)
{
    const int normalized = (sampleRate == -1 || sampleRate == 0)
        ? sampleRate
        : qBound(44100, sampleRate, 384000);
    if (m_targetSampleRate == normalized) return;
    m_targetSampleRate = normalized;

    QSettings settings;
    settings.setValue(QStringLiteral("audio/outputSampleRate"), m_targetSampleRate);
    if (m_deviceProfilesEnabled && !m_activeDeviceId.isEmpty()) {
        saveDeviceProfile(m_activeDeviceId);
    }

    if (m_player) {
        m_player->setOutputSampleRate(m_targetSampleRate);
    }

    emit targetSampleRateChanged();
    onTrackOrPlaybackChanged();
}

void WasapiManager::setTargetSampleFormat(int sampleFormat)
{
    const int clamped = qBound(0, sampleFormat, 4);
    if (m_targetSampleFormat == clamped) return;
    m_targetSampleFormat = clamped;

    QSettings settings;
    settings.setValue(QStringLiteral("audio/outputSampleFormat"), m_targetSampleFormat);
    if (m_deviceProfilesEnabled && !m_activeDeviceId.isEmpty()) {
        saveDeviceProfile(m_activeDeviceId);
    }

    if (m_player) {
        m_player->setOutputSampleFormat(m_targetSampleFormat);
    }

    emit targetSampleFormatChanged();
    onTrackOrPlaybackChanged();
}

void WasapiManager::setDitherEnabled(bool enabled)
{
    if (m_ditherEnabled == enabled) return;
    m_ditherEnabled = enabled;

    QSettings settings;
    settings.setValue(QStringLiteral("audio/ditherEnabled"), m_ditherEnabled);
    if (m_deviceProfilesEnabled && !m_activeDeviceId.isEmpty()) {
        saveDeviceProfile(m_activeDeviceId);
    }

    if (m_player) {
        m_player->setDitherEnabled(m_ditherEnabled);
    }

    emit ditherEnabledChanged();
    onTrackOrPlaybackChanged();
}

QString WasapiManager::targetSampleRateText() const
{
    if (m_targetSampleRate == 0) return tr("Следовать треку");
    if (m_targetSampleRate < 0) return tr("Авто");
    return QStringLiteral("%1 кГц").arg(formatSampleRateKhz(m_targetSampleRate));
}

QString WasapiManager::targetSampleFormatText() const
{
    switch (m_targetSampleFormat) {
    case 1: return tr("16 бит");
    case 2: return tr("24 бит");
    case 3: return tr("32 бит PCM");
    case 4: return QStringLiteral("Float32");
    case 0:
    default: return tr("Авто");
    }
}

void WasapiManager::setDeviceProfilesEnabled(bool enabled)
{
    if (m_deviceProfilesEnabled == enabled) return;
    m_deviceProfilesEnabled = enabled;

    QSettings settings;
    settings.setValue(QStringLiteral("audio/wasapiDeviceProfilesEnabled"), m_deviceProfilesEnabled);

    if (m_deviceProfilesEnabled && !m_activeDeviceId.isEmpty()) {
        saveDeviceProfile(m_activeDeviceId);
    }

    emit deviceProfilesEnabledChanged();
    ++m_deviceProfileVersion;
    emit deviceProfilesChanged();
}

void WasapiManager::saveDeviceProfile(const QString &deviceId)
{
    if (deviceId.isEmpty()) return;
    QSettings settings;
    settings.beginGroup(QStringLiteral("WasapiDeviceProfiles/") + deviceId);
    settings.setValue(QStringLiteral("deviceName"), m_activeDeviceName);
    settings.setValue(QStringLiteral("exclusiveEnabled"), m_exclusiveEnabled);
    settings.setValue(QStringLiteral("bufferSizeMs"), m_bufferSizeMs);
    settings.setValue(QStringLiteral("targetSampleRate"), m_targetSampleRate);
    settings.setValue(QStringLiteral("targetSampleFormat"), m_targetSampleFormat);
    settings.setValue(QStringLiteral("ditherEnabled"), m_ditherEnabled);
    settings.endGroup();
    ++m_deviceProfileVersion;
    emit deviceProfilesChanged();
}

bool WasapiManager::loadDeviceProfile(const QString &deviceId)
{
    if (deviceId.isEmpty()) return false;
    QSettings settings;
    settings.beginGroup(QStringLiteral("WasapiDeviceProfiles/") + deviceId);
    if (!settings.contains(QStringLiteral("exclusiveEnabled"))) {
        settings.endGroup();
        return false;
    }

    const bool nextExclusive = false;
    const int nextBuffer = qBound(25, settings.value(QStringLiteral("bufferSizeMs"), 100).toInt(), 500);
    const int nextRate = settings.value(QStringLiteral("targetSampleRate"), 0).toInt();
    const int nextFormat = qBound(0, settings.value(QStringLiteral("targetSampleFormat"), 0).toInt(), 4);
    const bool nextDither = settings.value(QStringLiteral("ditherEnabled"), true).toBool();
    settings.endGroup();

    const bool excChanged = (m_exclusiveEnabled != nextExclusive);
    const bool bufChanged = (m_bufferSizeMs != nextBuffer);
    const bool rateChanged = (m_targetSampleRate != nextRate);
    const bool fmtChanged = (m_targetSampleFormat != nextFormat);
    const bool ditherChanged = (m_ditherEnabled != nextDither);

    m_exclusiveEnabled = nextExclusive;
    m_bufferSizeMs = nextBuffer;
    m_targetSampleRate = nextRate;
    m_targetSampleFormat = nextFormat;
    m_ditherEnabled = nextDither;

    if (bufChanged) {
        if (m_player) m_player->setWasapiBufferMs(m_bufferSizeMs);
        emit bufferSizeMsChanged();
    }
    if (rateChanged) {
        if (m_player) m_player->setOutputSampleRate(m_targetSampleRate);
        emit targetSampleRateChanged();
    }
    if (fmtChanged) {
        if (m_player) m_player->setOutputSampleFormat(m_targetSampleFormat);
        emit targetSampleFormatChanged();
    }
    if (ditherChanged) {
        if (m_player) m_player->setDitherEnabled(m_ditherEnabled);
        emit ditherEnabledChanged();
    }
    if (excChanged) {
        if (m_player) m_player->setWasapiExclusive(m_exclusiveEnabled);
        emit exclusiveEnabledChanged();
    }
    return true;
}

void WasapiManager::onAudioDeviceChanged()
{
    if (!m_player) {
        refreshDeviceInfo();
        return;
    }

    const QString devId = m_player->currentAudioDeviceId().isEmpty()
        ? QStringLiteral("default")
        : m_player->currentAudioDeviceId();
    const QString devName = m_player->currentAudioDeviceName();

    const bool deviceChanged = (m_activeDeviceId != devId || m_activeDeviceName != devName);
    if (deviceChanged) {
        const bool hadPreviousDevice = !m_activeDeviceId.isEmpty();
        if (m_deviceProfilesEnabled && hadPreviousDevice) {
            saveDeviceProfile(m_activeDeviceId);
        }

        m_activeDeviceId = devId;
        m_activeDeviceName = devName;

        if (m_deviceProfilesEnabled) {
            if (!loadDeviceProfile(m_activeDeviceId)) {
                // При переключении на новое незнакомое устройство по умолчанию используем Shared и чистые параметры вывода
                if (hadPreviousDevice) {
                    const bool excChanged = (m_exclusiveEnabled != false);
                    const bool bufChanged = (m_bufferSizeMs != 100);
                    const bool rateChanged = (m_targetSampleRate != 0);
                    const bool fmtChanged = (m_targetSampleFormat != 0);
                    const bool ditherChanged = (m_ditherEnabled != true);

                    m_exclusiveEnabled = false;
                    m_bufferSizeMs = 100;
                    m_targetSampleRate = 0;
                    m_targetSampleFormat = 0;
                    m_ditherEnabled = true;

                    if (bufChanged) {
                        m_player->setWasapiBufferMs(m_bufferSizeMs);
                        emit bufferSizeMsChanged();
                    }
                    if (rateChanged) {
                        m_player->setOutputSampleRate(m_targetSampleRate);
                        emit targetSampleRateChanged();
                    }
                    if (fmtChanged) {
                        m_player->setOutputSampleFormat(m_targetSampleFormat);
                        emit targetSampleFormatChanged();
                    }
                    if (ditherChanged) {
                        m_player->setDitherEnabled(m_ditherEnabled);
                        emit ditherEnabledChanged();
                    }
                    if (excChanged) {
                        m_player->setWasapiExclusive(m_exclusiveEnabled);
                        emit exclusiveEnabledChanged();
                    }
                }
                saveDeviceProfile(m_activeDeviceId);
            }
        }
    }

    detectHardwareCapabilities();
    onTrackOrPlaybackChanged();
}

QString WasapiManager::deviceDriverLabel(const QString &deviceId) const
{
    if (!m_deviceProfilesEnabled || deviceId.isEmpty()) {
        return QString();
    }
    if (deviceId == m_activeDeviceId) {
        return m_exclusiveEnabled ? QStringLiteral("Exclusive") : QStringLiteral("Shared");
    }
    QSettings settings;
    settings.beginGroup(QStringLiteral("WasapiDeviceProfiles/") + deviceId);
    if (!settings.contains(QStringLiteral("exclusiveEnabled"))) {
        settings.endGroup();
        return QString();
    }
    const bool exc = settings.value(QStringLiteral("exclusiveEnabled"), false).toBool();
    settings.endGroup();
    return exc ? QStringLiteral("Exclusive") : QStringLiteral("Shared");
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
        IMMDevice *pDevice = resolveSelectedEndpoint(pEnumerator, m_player);
        if (pDevice) {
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
    QString mixerText = tr("Не определено");

    if (SUCCEEDED(hr) && pEnumerator) {
        IMMDevice *pDevice = resolveSelectedEndpoint(pEnumerator, m_player);
        if (pDevice) {
            IAudioClient *pClient = nullptr;
            hr = pDevice->Activate(__uuidof(IAudioClient), CLSCTX_ALL, NULL, reinterpret_cast<void**>(&pClient));
            if (SUCCEEDED(hr) && pClient) {
                WAVEFORMATEX *pMixFormat = nullptr;
                pClient->GetMixFormat(&pMixFormat);
                if (pMixFormat) {
                    const QString khzText = formatSampleRateKhz(static_cast<int>(pMixFormat->nSamplesPerSec));
                    bool isFloat = (pMixFormat->wFormatTag == WAVE_FORMAT_IEEE_FLOAT);
                    if (pMixFormat->wFormatTag == WAVE_FORMAT_EXTENSIBLE && pMixFormat->cbSize >= 22) {
                        const auto *wfe = reinterpret_cast<const WAVEFORMATEXTENSIBLE *>(pMixFormat);
                        isFloat = IsEqualGUID(wfe->SubFormat, kSubTypeFloat);
                    }
                    const QString bitLabel = isFloat
                        ? QStringLiteral("Float%1").arg(pMixFormat->wBitsPerSample)
                        : QStringLiteral("%1-бит").arg(pMixFormat->wBitsPerSample);
                    const QString chLabel = pMixFormat->nChannels == 2
                        ? tr("Стерео")
                        : (pMixFormat->nChannels == 1 ? tr("Моно") : tr("%1 канала").arg(pMixFormat->nChannels));

                    mixerText = QStringLiteral("%1 кГц · %2 · %3").arg(khzText, bitLabel, chLabel);
                    devInfo = tr("Аппаратный миксер: %1").arg(mixerText);
                    CoTaskMemFree(pMixFormat);
                }

                // Проверяем аппаратную поддержку дискретизации студийного качества (16-бит и 24-в-32 PCM)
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
                        ratesFound.append(QStringLiteral("%1 кГц").arg(formatSampleRateKhz(r)));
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

    const bool hardwareChanged = (m_currentDeviceHardwareInfo != devInfo) || (m_sharedMixerFormatText != mixerText);
    if (hardwareChanged) {
        m_currentDeviceHardwareInfo = devInfo;
        m_sharedMixerFormatText = mixerText;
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
    const int srcRate = m_player ? m_player->sampleRate() : 0;
    const int resampledRate = m_player ? m_player->actualResampledRate() : 0;
    const QString liveMode = m_player ? m_player->activeOutputModeText() : QString();

    const bool isFallback = m_exclusiveEnabled
        && liveMode.contains(QStringLiteral("недоступен"), Qt::CaseInsensitive);

    const bool wasBitPerfect = m_bitPerfectActive;
    m_bitPerfectActive = m_exclusiveEnabled && hasTrack && !isFallback && resampledRate <= 0;

    if (wasBitPerfect != m_bitPerfectActive) {
        emit bitPerfectActiveChanged();
    }

    QString resamplerText;
    if (resampledRate > 0 && srcRate > 0 && resampledRate != srcRate) {
        resamplerText = tr("Ресемплинг: %1 → %2 кГц (Sinc)")
            .arg(formatSampleRateKhz(srcRate), formatSampleRateKhz(resampledRate));
    } else if (m_targetSampleRate > 0) {
        resamplerText = tr("Целевая частота: %1 кГц").arg(formatSampleRateKhz(m_targetSampleRate));
    } else if (m_targetSampleRate < 0) {
        resamplerText = tr("Автоподбор частоты под ЦАП");
    } else {
        resamplerText = tr("Без ресемплинга (следовать треку)");
    }
    if (m_exclusiveEnabled && !isFallback && m_ditherEnabled
        && (m_targetSampleFormat == 0 || m_targetSampleFormat == 1 || m_targetSampleFormat == 2)) {
        resamplerText += QStringLiteral(" · TPDF Dither");
    }

    QString status;
    QString driverText;
    QString outFormatText;

    if (m_exclusiveEnabled) {
        if (isFallback) {
            driverText = tr("WASAPI Shared (откат)");
            outFormatText = !m_sharedMixerFormatText.isEmpty()
                ? tr("%1 · Exclusive занят или не поддерживается").arg(m_sharedMixerFormatText)
                : tr("Переход на системный микшер Windows");
            status = liveMode;
        } else {
            driverText = tr("WASAPI Exclusive");
            const QString prefix = QStringLiteral("WASAPI Exclusive • ");
            if (liveMode.startsWith(prefix)) {
                outFormatText = tr("%1 · буфер %2 мс").arg(liveMode.mid(prefix.size())).arg(m_bufferSizeMs);
                status = liveMode;
            } else if (isPlaying) {
                outFormatText = tr("Прямой поток в ЦАП · буфер %1 мс").arg(m_bufferSizeMs);
                status = tr("WASAPI Exclusive: Прямой поток в ЦАП (Бит-в-бит активен)");
            } else if (hasTrack) {
                outFormatText = tr("Готов (%1 / %2) · буфер %3 мс")
                    .arg(targetSampleRateText(), targetSampleFormatText())
                    .arg(m_bufferSizeMs);
                status = tr("WASAPI Exclusive: готов к выводу (буфер %1 мс)").arg(m_bufferSizeMs);
            } else {
                outFormatText = tr("Ожидает воспроизведения (буфер %1 мс)").arg(m_bufferSizeMs);
                status = tr("WASAPI Exclusive включен (ожидание трека)");
            }
        }
    } else {
        driverText = tr("WASAPI Shared");
        if (resampledRate > 0 && !m_sharedMixerFormatText.isEmpty()) {
            outFormatText = tr("Поток %1 кГц → системный микшер (%2)")
                .arg(formatSampleRateKhz(resampledRate), m_sharedMixerFormatText);
        } else {
            outFormatText = !m_sharedMixerFormatText.isEmpty()
                ? tr("Системный микшер: %1").arg(m_sharedMixerFormatText)
                : tr("Стандартный системный микшер Windows");
        }
        status = tr("WASAPI Shared (стандартный системный микшер Windows)");
    }

    const bool changed = (m_statusText != status)
        || (m_activeDriverText != driverText)
        || (m_activeOutputFormatText != outFormatText)
        || (m_resamplerStatusText != resamplerText)
        || (m_exclusiveFallback != isFallback);

    if (changed) {
        m_statusText = status;
        m_activeDriverText = driverText;
        m_activeOutputFormatText = outFormatText;
        m_resamplerStatusText = resamplerText;
        m_exclusiveFallback = isFallback;
        emit statusTextChanged();
    }
}
