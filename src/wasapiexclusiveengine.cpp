#include "wasapiexclusiveengine.h"

#include <QByteArray>
#include <QDebug>
#include <QMutexLocker>

#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <avrt.h>
#include <propsys.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <condition_variable>
#include <cstring>
#include <mutex>

namespace {

const GUID kSubTypePcm =
    { 0x00000001, 0x0000, 0x0010, { 0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71 } };
const GUID kSubTypeFloat =
    { 0x00000003, 0x0000, 0x0010, { 0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71 } };

// PKEY_Device_FriendlyName = {a45c254e-df1c-4efd-8020-67d146a850e0}, pid=14
const PROPERTYKEY kPkeyDeviceFriendlyName = {
    { 0xa45c254e, 0xdf1c, 0x4efd, { 0x80, 0x20, 0x67, 0xd1, 0x46, 0xa8, 0x50, 0xe0 } },
    14
};

#ifndef KSAUDIO_SPEAKER_STEREO
#define KSAUDIO_SPEAKER_STEREO (SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT)
#endif
#ifndef KSAUDIO_SPEAKER_MONO
#define KSAUDIO_SPEAKER_MONO SPEAKER_FRONT_CENTER
#endif

struct CandidateFormat {
    WasapiExclusiveEngine::HardwareSampleType type;
    WORD containerBits;
    WORD validBits;
    GUID subFormat;
    const char *label;
};

static WAVEFORMATEXTENSIBLE buildWaveFormat(int sampleRate, int channels, const CandidateFormat &cand)
{
    WAVEFORMATEXTENSIBLE wfe{};
    wfe.Format.wFormatTag = WAVE_FORMAT_EXTENSIBLE;
    wfe.Format.nChannels = static_cast<WORD>(channels);
    wfe.Format.nSamplesPerSec = static_cast<DWORD>(sampleRate);
    wfe.Format.wBitsPerSample = cand.containerBits;
    wfe.Format.nBlockAlign = static_cast<WORD>(channels * (cand.containerBits / 8));
    wfe.Format.nAvgBytesPerSec = wfe.Format.nSamplesPerSec * wfe.Format.nBlockAlign;
    wfe.Format.cbSize = sizeof(WAVEFORMATEXTENSIBLE) - sizeof(WAVEFORMATEX);
    wfe.Samples.wValidBitsPerSample = cand.validBits;
    wfe.dwChannelMask = (channels == 1) ? KSAUDIO_SPEAKER_MONO : KSAUDIO_SPEAKER_STEREO;
    wfe.SubFormat = cand.subFormat;
    return wfe;
}

static IMMDevice *resolveTargetDevice(IMMDeviceEnumerator *enumerator, const QAudioDevice &qtDevice)
{
    if (!enumerator) {
        return nullptr;
    }

    IMMDevice *device = nullptr;

    // 1. Прямая попытка по строковому идентификатору конечной точки Windows WASAPI
    if (!qtDevice.isNull() && !qtDevice.id().isEmpty()) {
        const QString idStr = QString::fromUtf8(qtDevice.id());
        const std::wstring wId = idStr.toStdWString();
        if (!wId.empty() && SUCCEEDED(enumerator->GetDevice(wId.c_str(), &device)) && device) {
            return device;
        }
    }

    // 2. Поиск среди активных устройств рендера по отображаемому имени (description)
    const QString targetDesc = qtDevice.description().trimmed();
    if (!targetDesc.isEmpty()) {
        IMMDeviceCollection *collection = nullptr;
        if (SUCCEEDED(enumerator->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, &collection)) && collection) {
            UINT count = 0;
            collection->GetCount(&count);
            for (UINT i = 0; i < count; ++i) {
                IMMDevice *cand = nullptr;
                if (FAILED(collection->Item(i, &cand)) || !cand) continue;

                IPropertyStore *props = nullptr;
                if (SUCCEEDED(cand->OpenPropertyStore(STGM_READ, &props)) && props) {
                    PROPVARIANT pv;
                    PropVariantInit(&pv);
                    if (SUCCEEDED(props->GetValue(kPkeyDeviceFriendlyName, &pv)) && pv.vt == VT_LPWSTR && pv.pwszVal) {
                        const QString name = QString::fromWCharArray(pv.pwszVal).trimmed();
                        if (name.compare(targetDesc, Qt::CaseInsensitive) == 0) {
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

    // 3. Системное устройство воспроизведения по умолчанию
    enumerator->GetDefaultAudioEndpoint(eRender, eMultimedia, &device);
    return device;
}

} // namespace

WasapiExclusiveEngine::~WasapiExclusiveEngine()
{
    close();
}

namespace {

inline double nextUnitUniform(uint64_t &state)
{
    if (state == 0) {
        state = 0x9E3779B97F4A7C15ULL;
    }
    state ^= state >> 12;
    state ^= state << 25;
    state ^= state >> 27;
    const uint64_t val = state * 0x2545F4914F6CDD1DULL;
    // Преобразуем старшие 53 бита в [0.0, 1.0)
    return static_cast<double>(val >> 11) * (1.0 / 9007199254740992.0);
}

inline double nextTpdfLsb(uint64_t &state)
{
    return nextUnitUniform(state) - nextUnitUniform(state);
}

} // namespace

void WasapiExclusiveEngine::packFloatToHardware(const float *src,
                                                uint8_t *dst,
                                                int sampleCount,
                                                HardwareSampleType type,
                                                float linearGain,
                                                bool ditherEnabled,
                                                uint64_t *rngState)
{
    const bool unityGain = (linearGain >= 0.9999f && linearGain <= 1.0001f);
    const bool applyDither = ditherEnabled && (rngState != nullptr);

    auto scaledSample = [&](int idx) -> double {
        const double s = static_cast<double>(src[idx]) * (unityGain ? 1.0 : static_cast<double>(linearGain));
        return std::clamp(s, -1.0, 1.0);
    };

    switch (type) {
    case HardwareSampleType::Int32_24Valid: {
        // Windows WASAPI 24-in-32 MSB-justified: младший байт равен 0, 24 бита в старших разрядах
        qint32 *out = reinterpret_cast<qint32 *>(dst);
        for (int i = 0; i < sampleCount; ++i) {
            const double d = applyDither ? nextTpdfLsb(*rngState) : 0.0;
            const qint32 v24 = static_cast<qint32>(std::llround(scaledSample(i) * 8388607.0 + d));
            out[i] = static_cast<qint32>(static_cast<quint32>(std::clamp<qint32>(v24, -8388608, 8388607)) << 8);
        }
        break;
    }
    case HardwareSampleType::Int32_32Valid: {
        qint32 *out = reinterpret_cast<qint32 *>(dst);
        for (int i = 0; i < sampleCount; ++i) {
            const double val = std::clamp(scaledSample(i) * 2147483647.0, -2147483648.0, 2147483647.0);
            out[i] = static_cast<qint32>(std::llround(val));
        }
        break;
    }
    case HardwareSampleType::Int24_Packed: {
        for (int i = 0; i < sampleCount; ++i) {
            const double d = applyDither ? nextTpdfLsb(*rngState) : 0.0;
            const qint32 v24 = static_cast<qint32>(std::clamp<qint64>(std::llround(scaledSample(i) * 8388607.0 + d),
                                                                    -8388608LL, 8388607LL));
            dst[i * 3 + 0] = static_cast<uint8_t>(v24 & 0xFF);
            dst[i * 3 + 1] = static_cast<uint8_t>((v24 >> 8) & 0xFF);
            dst[i * 3 + 2] = static_cast<uint8_t>((v24 >> 16) & 0xFF);
        }
        break;
    }
    case HardwareSampleType::Float32: {
        float *out = reinterpret_cast<float *>(dst);
        if (unityGain) {
            for (int i = 0; i < sampleCount; ++i) {
                out[i] = std::clamp(src[i], -1.0f, 1.0f);
            }
        } else {
            for (int i = 0; i < sampleCount; ++i) {
                out[i] = std::clamp(src[i] * linearGain, -1.0f, 1.0f);
            }
        }
        break;
    }
    case HardwareSampleType::Int16:
    default: {
        qint16 *out = reinterpret_cast<qint16 *>(dst);
        for (int i = 0; i < sampleCount; ++i) {
            const double d = applyDither ? nextTpdfLsb(*rngState) : 0.0;
            const double val = std::clamp(scaledSample(i) * 32767.0 + d, -32768.0, 32767.0);
            out[i] = static_cast<qint16>(std::llround(val));
        }
        break;
    }
    }
}

void WasapiExclusiveEngine::packFloatTo16BitShibata(const float *src,
                                                    qint16 *dst,
                                                    int frameCount,
                                                    int channels,
                                                    float linearGain,
                                                    bool ditherEnabled,
                                                    uint64_t *rngState,
                                                    std::array<double, 8> *errHistoryPerChannel)
{
    // Коэффициенты психоакустического фильтра Shibata (5-й порядок для 44.1 / 48 кГц):
    // смещает шум квантования из области 1–6 кГц (максимум чувствительности слуха) к 15–24 кГц
    static constexpr double kShibataCoeffs[5] = { 2.033, -2.165, 1.959, -1.590, 0.6149 };
    const bool unityGain = (linearGain >= 0.9999f && linearGain <= 1.0001f);
    const bool applyDither = ditherEnabled && (rngState != nullptr);

    for (int f = 0; f < frameCount; ++f) {
        const int base = f * channels;
        for (int c = 0; c < channels; ++c) {
            const int idx = base + c;
            const double s = std::clamp(
                static_cast<double>(src[idx]) * (unityGain ? 1.0 : static_cast<double>(linearGain)),
                -1.0, 1.0);
            const double xLsb = s * 32767.0;

            if (!ditherEnabled || !errHistoryPerChannel) {
                const double d = applyDither ? nextTpdfLsb(*rngState) : 0.0;
                dst[idx] = static_cast<qint16>(std::clamp(std::llround(xLsb + d), -32768LL, 32767LL));
                continue;
            }

            auto &err = errHistoryPerChannel[c];
            double fb = 0.0;
            for (int k = 0; k < 5; ++k) {
                fb += kShibataCoeffs[k] * err[k];
            }

            // Обратная связь ошибки: x_shaped = x - sum(c_k * e[n-k])
            const double xShaped = xLsb - fb;
            const double d = applyDither ? nextTpdfLsb(*rngState) : 0.0;
            const long long qInt = std::clamp(std::llround(xShaped + d), -32768LL, 32767LL);
            dst[idx] = static_cast<qint16>(qInt);

            // Ограничиваем ошибку квантования в [-2.0, 2.0] LSB для защиты от перегруза при клиппинге
            const double qErr = std::clamp(static_cast<double>(qInt) - xShaped, -2.0, 2.0);
            for (int k = 4; k > 0; --k) {
                err[k] = err[k - 1];
            }
            err[0] = qErr;
        }
    }
}

void WasapiExclusiveEngine::setDitherEnabled(bool enabled)
{
    m_ditherEnabled.store(enabled, std::memory_order_release);
}

int WasapiExclusiveEngine::findBestSupportedSampleRate(const QAudioDevice &qtDevice, int desiredRate, int channels)
{
    if (desiredRate <= 0 || channels <= 0) {
        return desiredRate;
    }

    const HRESULT hrCo = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    IMMDeviceEnumerator *enumerator = nullptr;
    IMMDevice *device = nullptr;
    if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                   __uuidof(IMMDeviceEnumerator), reinterpret_cast<void **>(&enumerator))) && enumerator) {
        device = resolveTargetDevice(enumerator, qtDevice);
        enumerator->Release();
    }

    int bestRate = desiredRate;
    if (device) {
        IAudioClient *client = nullptr;
        if (SUCCEEDED(device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, reinterpret_cast<void **>(&client))) && client) {
            const CandidateFormat testFmts[] = {
                { HardwareSampleType::Int32_24Valid, 32, 24, kSubTypePcm,   "24-bit (in 32)" },
                { HardwareSampleType::Int32_32Valid, 32, 32, kSubTypePcm,   "32-bit PCM" },
                { HardwareSampleType::Int24_Packed,  24, 24, kSubTypePcm,   "24-bit Packed" },
                { HardwareSampleType::Float32,       32, 32, kSubTypeFloat, "32-bit Float" },
                { HardwareSampleType::Int16,         16, 16, kSubTypePcm,   "16-bit PCM" }
            };
            auto rateOk = [&](int r) -> bool {
                for (const auto &cf : testFmts) {
                    WAVEFORMATEXTENSIBLE wfe = buildWaveFormat(r, channels, cf);
                    if (client->IsFormatSupported(AUDCLNT_SHAREMODE_EXCLUSIVE,
                                                  reinterpret_cast<WAVEFORMATEX *>(&wfe), nullptr) == S_OK) {
                        return true;
                    }
                }
                return false;
            };

            if (!rateOk(desiredRate)) {
                // Ищем ближайшую поддерживаемую частоту с предпочтением кратности и не ниже исходной
                const int allRates[] = { 44100, 48000, 88200, 96000, 176400, 192000, 384000 };
                int chosen = 0;
                int bestScore = 100000000;
                for (int cand : allRates) {
                    if (!rateOk(cand)) continue;
                    int score = std::abs(cand - desiredRate);
                    if (cand < desiredRate) score += 200000; // Предпочитаем не занижать частоту
                    if (cand % desiredRate == 0 || desiredRate % cand == 0) score -= 5000; // Бонус кратности
                    if (score < bestScore) {
                        bestScore = score;
                        chosen = cand;
                    }
                }
                if (chosen > 0) {
                    bestRate = chosen;
                }
            }
            client->Release();
        }
        device->Release();
    }

    if (SUCCEEDED(hrCo)) {
        CoUninitialize();
    }
    return bestRate;
}

bool WasapiExclusiveEngine::open(const QAudioDevice &qtDevice,
                                 int sampleRate,
                                 int channels,
                                 int bufferSizeMs,
                                 QString *errorOut,
                                 bool raw24BitPassThrough,
                                 PreferredFormat preferredFormat,
                                 bool ditherEnabled)
{
    close();

    if (sampleRate <= 0 || channels <= 0 || channels > 8) {
        if (errorOut) *errorOut = QStringLiteral("Некорректные параметры аудиопотока");
        return false;
    }

    m_sampleRate = sampleRate;
    m_channels = channels;
    m_rawPassThrough.store(raw24BitPassThrough, std::memory_order_release);
    m_ditherEnabled.store(ditherEnabled, std::memory_order_release);
    m_stopRequested.store(false, std::memory_order_release);
    m_isPaused.store(false, std::memory_order_release);

    // Кольцевой буфер с запасом ~500 мс поверх периода WASAPI
    m_ringCapacityFrames = std::max(sampleRate, (sampleRate * std::clamp(bufferSizeMs, 25, 500) * 6) / 1000);
    if (raw24BitPassThrough) {
        m_ring.clear();
        m_rawRing.assign(static_cast<size_t>(m_ringCapacityFrames) * channels, 0);
    } else {
        m_rawRing.clear();
        m_ring.assign(static_cast<size_t>(m_ringCapacityFrames) * channels, 0.0f);
    }
    m_ringReadPos = 0;
    m_ringWritePos = 0;
    m_ringBufferedFrames = 0;

    std::mutex initMutex;
    std::condition_variable initCv;
    bool initDone = false;
    bool initOk = false;
    QString initError;

    // Передаём копию QAudioDevice в поток рендеринга (MMDevice создаётся внутри потока с COM MTA)
    QAudioDevice devCopy = qtDevice;
    const int clampedBufferMs = std::clamp(bufferSizeMs, 25, 400);

    m_renderThread = std::thread([this, devCopy, clampedBufferMs, preferredFormat, &initMutex, &initCv, &initDone, &initOk, &initError]() {
        HRESULT hrCo = CoInitializeEx(nullptr, COINIT_MULTITHREADED);

        IMMDeviceEnumerator *enumerator = nullptr;
        IMMDevice *device = nullptr;
        HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                      __uuidof(IMMDeviceEnumerator), reinterpret_cast<void **>(&enumerator));
        if (SUCCEEDED(hr) && enumerator) {
            device = resolveTargetDevice(enumerator, devCopy);
            enumerator->Release();
        }

        if (!device) {
            {
                std::lock_guard<std::mutex> lk(initMutex);
                initOk = false;
                initError = QStringLiteral("Не удалось найти аудиоустройство для WASAPI Exclusive");
                initDone = true;
            }
            initCv.notify_one();
            if (SUCCEEDED(hrCo)) CoUninitialize();
            return;
        }

        IAudioClient *audioClient = nullptr;
        hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, reinterpret_cast<void **>(&audioClient));
        if (FAILED(hr) || !audioClient) {
            device->Release();
            {
                std::lock_guard<std::mutex> lk(initMutex);
                initOk = false;
                initError = QStringLiteral("Не удалось инициализировать IAudioClient (hr=0x%1)").arg(static_cast<quint32>(hr), 8, 16, QLatin1Char('0'));
                initDone = true;
            }
            initCv.notify_one();
            if (SUCCEEDED(hrCo)) CoUninitialize();
            return;
        }

        // Подбираем оптимальный формат оборудования с учётом предпочтения пользователя
        const CandidateFormat c24in32 { HardwareSampleType::Int32_24Valid, 32, 24, kSubTypePcm,   "24-bit (in 32)" };
        const CandidateFormat c32pcm  { HardwareSampleType::Int32_32Valid, 32, 32, kSubTypePcm,   "32-bit PCM" };
        const CandidateFormat c24pack { HardwareSampleType::Int24_Packed,  24, 24, kSubTypePcm,   "24-bit Packed" };
        const CandidateFormat cFloat  { HardwareSampleType::Float32,       32, 32, kSubTypeFloat, "32-bit Float" };
        const CandidateFormat c16pcm  { HardwareSampleType::Int16,         16, 16, kSubTypePcm,   "16-bit PCM" };

        std::vector<CandidateFormat> candidates;
        switch (preferredFormat) {
        case PreferredFormat::Bit16:
            candidates = { c16pcm, c24in32, c24pack, c32pcm, cFloat };
            break;
        case PreferredFormat::Bit24:
            candidates = { c24in32, c24pack, c32pcm, cFloat, c16pcm };
            break;
        case PreferredFormat::Bit32:
            candidates = { c32pcm, c24in32, cFloat, c24pack, c16pcm };
            break;
        case PreferredFormat::Float32:
            candidates = { cFloat, c32pcm, c24in32, c24pack, c16pcm };
            break;
        case PreferredFormat::Auto:
        default:
            candidates = { c24in32, c32pcm, c24pack, cFloat, c16pcm };
            break;
        }

        WAVEFORMATEXTENSIBLE chosenWfe{};
        HardwareSampleType chosenType = HardwareSampleType::Unknown;
        const char *chosenLabel = "";

        const bool rawDopMode = m_rawPassThrough.load(std::memory_order_acquire);
        for (const auto &cand : candidates) {
            if (rawDopMode && (cand.type == HardwareSampleType::Float32 || cand.type == HardwareSampleType::Int16)) {
                continue;
            }
            WAVEFORMATEXTENSIBLE wfe = buildWaveFormat(m_sampleRate, m_channels, cand);
            if (audioClient->IsFormatSupported(AUDCLNT_SHAREMODE_EXCLUSIVE,
                                               reinterpret_cast<WAVEFORMATEX *>(&wfe), nullptr) == S_OK) {
                chosenWfe = wfe;
                chosenType = cand.type;
                chosenLabel = cand.label;
                break;
            }
        }

        if (chosenType == HardwareSampleType::Unknown) {
            audioClient->Release();
            device->Release();
            {
                std::lock_guard<std::mutex> lk(initMutex);
                initOk = false;
                initError = QStringLiteral("ЦАП/драйвер не поддерживает %1 кГц в WASAPI Exclusive")
                                .arg(QString::number(m_sampleRate / 1000.0, 'f', 1));
                initDone = true;
            }
            initCv.notify_one();
            if (SUCCEEDED(hrCo)) CoUninitialize();
            return;
        }

        // Период устройства в единицах 100 нс
        REFERENCE_TIME defaultPeriod = 0;
        REFERENCE_TIME minPeriod = 0;
        audioClient->GetDevicePeriod(&defaultPeriod, &minPeriod);
        REFERENCE_TIME hnsPeriod = std::max<REFERENCE_TIME>(
            minPeriod > 0 ? minPeriod : 100000LL,
            static_cast<REFERENCE_TIME>(clampedBufferMs) * 10000LL);
        if (hnsPeriod > 2000000LL) { // Ограничиваем период разумными 200 мс на сторону двойного буфера
            hnsPeriod = 2000000LL;
        }

        hr = audioClient->Initialize(
            AUDCLNT_SHAREMODE_EXCLUSIVE,
            AUDCLNT_STREAMFLAGS_EVENTCALLBACK,
            hnsPeriod,
            hnsPeriod,
            reinterpret_cast<WAVEFORMATEX *>(&chosenWfe),
            nullptr);

        // Стандартный повтор при AUDCLNT_E_BUFFER_SIZE_NOT_ALIGNED (требование драйверов Realtek/USB)
        if (hr == AUDCLNT_E_BUFFER_SIZE_NOT_ALIGNED) {
            UINT32 alignedFrames = 0;
            if (SUCCEEDED(audioClient->GetBufferSize(&alignedFrames)) && alignedFrames > 0) {
                audioClient->Release();
                audioClient = nullptr;
                hnsPeriod = static_cast<REFERENCE_TIME>((10000000.0 * alignedFrames / m_sampleRate) + 0.5);
                hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, reinterpret_cast<void **>(&audioClient));
                if (SUCCEEDED(hr) && audioClient) {
                    hr = audioClient->Initialize(
                        AUDCLNT_SHAREMODE_EXCLUSIVE,
                        AUDCLNT_STREAMFLAGS_EVENTCALLBACK,
                        hnsPeriod,
                        hnsPeriod,
                        reinterpret_cast<WAVEFORMATEX *>(&chosenWfe),
                        nullptr);
                }
            }
        }

        if (FAILED(hr) || !audioClient) {
            if (audioClient) audioClient->Release();
            device->Release();
            {
                std::lock_guard<std::mutex> lk(initMutex);
                initOk = false;
                initError = (hr == AUDCLNT_E_DEVICE_IN_USE)
                    ? QStringLiteral("Устройство занято другим приложением (AUDCLNT_E_DEVICE_IN_USE)")
                    : QStringLiteral("Ошибка запуска WASAPI Exclusive (hr=0x%1)").arg(static_cast<quint32>(hr), 8, 16, QLatin1Char('0'));
                initDone = true;
            }
            initCv.notify_one();
            if (SUCCEEDED(hrCo)) CoUninitialize();
            return;
        }

        HANDLE audioEvent = CreateEventW(nullptr, FALSE, FALSE, nullptr);
        if (!audioEvent || FAILED(audioClient->SetEventHandle(audioEvent))) {
            if (audioEvent) CloseHandle(audioEvent);
            audioClient->Release();
            device->Release();
            {
                std::lock_guard<std::mutex> lk(initMutex);
                initOk = false;
                initError = QStringLiteral("Не удалось подключить Event-Driven буфер WASAPI");
                initDone = true;
            }
            initCv.notify_one();
            if (SUCCEEDED(hrCo)) CoUninitialize();
            return;
        }

        IAudioRenderClient *renderClient = nullptr;
        hr = audioClient->GetService(__uuidof(IAudioRenderClient), reinterpret_cast<void **>(&renderClient));
        UINT32 bufferFrameCount = 0;
        if (FAILED(hr) || !renderClient || FAILED(audioClient->GetBufferSize(&bufferFrameCount)) || bufferFrameCount == 0) {
            if (renderClient) renderClient->Release();
            CloseHandle(audioEvent);
            audioClient->Release();
            device->Release();
            {
                std::lock_guard<std::mutex> lk(initMutex);
                initOk = false;
                initError = QStringLiteral("Не удалось получить IAudioRenderClient");
                initDone = true;
            }
            initCv.notify_one();
            if (SUCCEEDED(hrCo)) CoUninitialize();
            return;
        }

        // Повышаем приоритет потока рендеринга до Pro Audio (MMCSS)
        DWORD taskIndex = 0;
        HANDLE mmcssHandle = AvSetMmThreadCharacteristicsW(L"Pro Audio", &taskIndex);

        // Предварительно заполняем первый буфер тишиной перед Start() согласно спецификации WASAPI
        BYTE *initialData = nullptr;
        if (SUCCEEDED(renderClient->GetBuffer(bufferFrameCount, &initialData)) && initialData) {
            std::memset(initialData, 0, static_cast<size_t>(bufferFrameCount) * chosenWfe.Format.nBlockAlign);
            renderClient->ReleaseBuffer(bufferFrameCount, AUDCLNT_BUFFERFLAGS_SILENT);
        }

        hr = audioClient->Start();
        if (FAILED(hr)) {
            if (mmcssHandle) AvRevertMmThreadCharacteristics(mmcssHandle);
            renderClient->Release();
            CloseHandle(audioEvent);
            audioClient->Release();
            device->Release();
            {
                std::lock_guard<std::mutex> lk(initMutex);
                initOk = false;
                initError = QStringLiteral("Не удалось запустить поток WASAPI Exclusive");
                initDone = true;
            }
            initCv.notify_one();
            if (SUCCEEDED(hrCo)) CoUninitialize();
            return;
        }

        m_hwType = chosenType;
        m_negotiatedFormatText = QStringLiteral("%1 кГц · %2")
                                     .arg(QString::number(m_sampleRate / 1000.0, 'f', 1),
                                          QString::fromLatin1(chosenLabel));
        m_isOpen.store(true, std::memory_order_release);

        {
            std::lock_guard<std::mutex> lk(initMutex);
            initOk = true;
            initDone = true;
        }
        initCv.notify_one();

        std::vector<float> tempPeriodFloat(static_cast<size_t>(bufferFrameCount) * m_channels, 0.0f);
        std::vector<int32_t> tempPeriodRaw(rawDopMode ? static_cast<size_t>(bufferFrameCount) * m_channels : 0, 0);
        bool hardwareStoppedForPause = false;
        uint64_t ditherRng = 0x9E3779B97F4A7C15ULL;
        std::vector<std::array<double, 8>> shibataErr(static_cast<size_t>(m_channels));
        // Плавная защита от щелчков ЦАП/реле при старте и выходе из паузы:
        // ~45 мс тишины после Start() + покадровое сглаживание громкости (~18 мс)
        int silentPreRollFrames = rawDopMode ? 0 : std::max(0, (m_sampleRate * 45) / 1000);
        float smoothedVol = 0.0f;
        const float volStepPerFrame = 1.0f / static_cast<float>(std::max(1, (m_sampleRate * 18) / 1000));

        while (!m_stopRequested.load(std::memory_order_acquire)) {
            const DWORD waitRes = WaitForSingleObject(audioEvent, 40);
            if (m_stopRequested.load(std::memory_order_acquire)) {
                break;
            }

            const bool paused = m_isPaused.load(std::memory_order_acquire);
            if (paused) {
                if (!hardwareStoppedForPause) {
                    audioClient->Stop();
                    hardwareStoppedForPause = true;
                }
                continue;
            } else if (hardwareStoppedForPause) {
                audioClient->Start();
                hardwareStoppedForPause = false;
                if (!rawDopMode) {
                    silentPreRollFrames = std::max(0, (m_sampleRate * 25) / 1000);
                    smoothedVol = 0.0f;
                }
            }

            if (waitRes != WAIT_OBJECT_0) {
                continue;
            }

            BYTE *pData = nullptr;
            hr = renderClient->GetBuffer(bufferFrameCount, &pData);
            if (FAILED(hr) || !pData) {
                if (hr == AUDCLNT_E_DEVICE_INVALIDATED) {
                    qWarning() << "WasapiExclusiveEngine: аудиоустройство было отключено";
                    break;
                }
                continue;
            }

            if (silentPreRollFrames > 0) {
                silentPreRollFrames = std::max(0, silentPreRollFrames - static_cast<int>(bufferFrameCount));
                renderClient->ReleaseBuffer(bufferFrameCount, AUDCLNT_BUFFERFLAGS_SILENT);
                continue;
            }

            int framesGot = 0;
            {
                QMutexLocker locker(&m_ringMutex);
                framesGot = std::min<int>(static_cast<int>(bufferFrameCount), m_ringBufferedFrames);
                if (framesGot > 0) {
                    const int firstFrames = std::min(framesGot, m_ringCapacityFrames - m_ringReadPos);
                    if (rawDopMode) {
                        std::memcpy(tempPeriodRaw.data(),
                                    m_rawRing.data() + static_cast<size_t>(m_ringReadPos) * m_channels,
                                    static_cast<size_t>(firstFrames) * m_channels * sizeof(int32_t));
                        if (framesGot > firstFrames) {
                            const int remain = framesGot - firstFrames;
                            std::memcpy(tempPeriodRaw.data() + static_cast<size_t>(firstFrames) * m_channels,
                                        m_rawRing.data(),
                                        static_cast<size_t>(remain) * m_channels * sizeof(int32_t));
                        }
                    } else {
                        std::memcpy(tempPeriodFloat.data(),
                                    m_ring.data() + static_cast<size_t>(m_ringReadPos) * m_channels,
                                    static_cast<size_t>(firstFrames) * m_channels * sizeof(float));
                        if (framesGot > firstFrames) {
                            const int remain = framesGot - firstFrames;
                            std::memcpy(tempPeriodFloat.data() + static_cast<size_t>(firstFrames) * m_channels,
                                        m_ring.data(),
                                        static_cast<size_t>(remain) * m_channels * sizeof(float));
                        }
                    }
                    m_ringReadPos = (m_ringReadPos + framesGot) % m_ringCapacityFrames;
                    m_ringBufferedFrames -= framesGot;
                }
            }

            if (framesGot == 0) {
                renderClient->ReleaseBuffer(bufferFrameCount, AUDCLNT_BUFFERFLAGS_SILENT);
            } else if (rawDopMode) {
                if (framesGot < static_cast<int>(bufferFrameCount)) {
                    // Заполняем остаток периода DSD-тишиной с корректным DoP-маркером (0x05696900 / 0xFA696900)
                    for (int f = framesGot; f < static_cast<int>(bufferFrameCount); ++f) {
                        const int32_t padWord = ((f & 1) ? 0xFA696900u : 0x05696900u);
                        for (int c = 0; c < m_channels; ++c) {
                            tempPeriodRaw[static_cast<size_t>(f) * m_channels + c] = padWord;
                        }
                    }
                }
                const int totalSamples = static_cast<int>(bufferFrameCount) * m_channels;
                if (chosenType == HardwareSampleType::Int24_Packed) {
                    uint8_t *dst = reinterpret_cast<uint8_t *>(pData);
                    for (int i = 0; i < totalSamples; ++i) {
                        const uint32_t w = static_cast<uint32_t>(tempPeriodRaw[i]);
                        dst[i * 3 + 0] = static_cast<uint8_t>((w >> 8) & 0xFF);
                        dst[i * 3 + 1] = static_cast<uint8_t>((w >> 16) & 0xFF);
                        dst[i * 3 + 2] = static_cast<uint8_t>((w >> 24) & 0xFF);
                    }
                } else {
                    std::memcpy(pData, tempPeriodRaw.data(), static_cast<size_t>(totalSamples) * sizeof(int32_t));
                }
                renderClient->ReleaseBuffer(bufferFrameCount, 0);
            } else {
                if (framesGot < static_cast<int>(bufferFrameCount)) {
                    std::memset(tempPeriodFloat.data() + static_cast<size_t>(framesGot) * m_channels,
                                0,
                                static_cast<size_t>(bufferFrameCount - framesGot) * m_channels * sizeof(float));
                }
                const float targetVol = m_volume.load(std::memory_order_acquire);
                const bool ditherOn = m_ditherEnabled.load(std::memory_order_acquire);
                auto packPeriod = [&](float gainForPack) {
                    if (chosenType == HardwareSampleType::Int16 && ditherOn) {
                        packFloatTo16BitShibata(tempPeriodFloat.data(),
                                                reinterpret_cast<qint16 *>(pData),
                                                static_cast<int>(bufferFrameCount),
                                                m_channels,
                                                gainForPack,
                                                true,
                                                &ditherRng,
                                                shibataErr.data());
                    } else {
                        packFloatToHardware(tempPeriodFloat.data(),
                                            reinterpret_cast<uint8_t *>(pData),
                                            static_cast<int>(bufferFrameCount) * m_channels,
                                            chosenType,
                                            gainForPack,
                                            ditherOn,
                                            &ditherRng);
                    }
                };
                // Покадровое сглаживание громкости (если не 100% установившийся bit-perfect)
                if (smoothedVol != targetVol) {
                    for (int f = 0; f < static_cast<int>(bufferFrameCount); ++f) {
                        const float diff = targetVol - smoothedVol;
                        if (std::abs(diff) <= volStepPerFrame) {
                            smoothedVol = targetVol;
                        } else {
                            smoothedVol += (diff > 0.0f) ? volStepPerFrame : -volStepPerFrame;
                        }
                        if (smoothedVol != 1.0f) {
                            float *framePtr = tempPeriodFloat.data() + static_cast<size_t>(f) * m_channels;
                            for (int c = 0; c < m_channels; ++c) {
                                framePtr[c] *= smoothedVol;
                            }
                        }
                    }
                    packPeriod(1.0f);
                } else {
                    packPeriod(targetVol);
                }
                renderClient->ReleaseBuffer(bufferFrameCount, 0);
            }
        }

        m_isOpen.store(false, std::memory_order_release);
        audioClient->Stop();
        if (mmcssHandle) AvRevertMmThreadCharacteristics(mmcssHandle);
        renderClient->Release();
        CloseHandle(audioEvent);
        audioClient->Release();
        device->Release();
        if (SUCCEEDED(hrCo)) CoUninitialize();
    });

    {
        std::unique_lock<std::mutex> lk(initMutex);
        initCv.wait(lk, [&initDone]() { return initDone; });
    }

    if (!initOk) {
        if (errorOut) *errorOut = initError;
        close();
        return false;
    }

    return true;
}

void WasapiExclusiveEngine::close()
{
    m_stopRequested.store(true, std::memory_order_release);
    if (m_renderThread.joinable()) {
        m_renderThread.join();
    }
    m_isOpen.store(false, std::memory_order_release);
    m_hwType = HardwareSampleType::Unknown;
    m_negotiatedFormatText.clear();
    clearBuffers();
}

void WasapiExclusiveEngine::setPaused(bool paused)
{
    m_isPaused.store(paused, std::memory_order_release);
}

void WasapiExclusiveEngine::clearBuffers()
{
    QMutexLocker locker(&m_ringMutex);
    m_ringReadPos = 0;
    m_ringWritePos = 0;
    m_ringBufferedFrames = 0;
}

int WasapiExclusiveEngine::freeFrames() const
{
    QMutexLocker locker(&m_ringMutex);
    return m_ringCapacityFrames - m_ringBufferedFrames;
}

int WasapiExclusiveEngine::bufferedFrames() const
{
    QMutexLocker locker(&m_ringMutex);
    return m_ringBufferedFrames;
}

int WasapiExclusiveEngine::writeFloatFrames(const float *interleavedSamples, int frameCount)
{
    if (!m_isOpen.load(std::memory_order_acquire) || !interleavedSamples || frameCount <= 0) {
        return 0;
    }

    QMutexLocker locker(&m_ringMutex);
    const int avail = m_ringCapacityFrames - m_ringBufferedFrames;
    const int toWrite = std::min(frameCount, avail);
    if (toWrite <= 0) {
        return 0;
    }

    const int firstFrames = std::min(toWrite, m_ringCapacityFrames - m_ringWritePos);
    std::memcpy(m_ring.data() + static_cast<size_t>(m_ringWritePos) * m_channels,
                interleavedSamples,
                static_cast<size_t>(firstFrames) * m_channels * sizeof(float));
    if (toWrite > firstFrames) {
        const int remain = toWrite - firstFrames;
        std::memcpy(m_ring.data(),
                    interleavedSamples + static_cast<size_t>(firstFrames) * m_channels,
                    static_cast<size_t>(remain) * m_channels * sizeof(float));
    }

    m_ringWritePos = (m_ringWritePos + toWrite) % m_ringCapacityFrames;
    m_ringBufferedFrames += toWrite;
    return toWrite;
}

int WasapiExclusiveEngine::writeRaw24In32Frames(const int32_t *interleaved24In32Samples, int frameCount)
{
    if (!m_isOpen.load(std::memory_order_acquire)
        || !m_rawPassThrough.load(std::memory_order_acquire)
        || !interleaved24In32Samples || frameCount <= 0) {
        return 0;
    }

    QMutexLocker locker(&m_ringMutex);
    const int avail = m_ringCapacityFrames - m_ringBufferedFrames;
    const int toWrite = std::min(frameCount, avail);
    if (toWrite <= 0) {
        return 0;
    }

    const int firstFrames = std::min(toWrite, m_ringCapacityFrames - m_ringWritePos);
    std::memcpy(m_rawRing.data() + static_cast<size_t>(m_ringWritePos) * m_channels,
                interleaved24In32Samples,
                static_cast<size_t>(firstFrames) * m_channels * sizeof(int32_t));
    if (toWrite > firstFrames) {
        const int remain = toWrite - firstFrames;
        std::memcpy(m_rawRing.data(),
                    interleaved24In32Samples + static_cast<size_t>(firstFrames) * m_channels,
                    static_cast<size_t>(remain) * m_channels * sizeof(int32_t));
    }

    m_ringWritePos = (m_ringWritePos + toWrite) % m_ringCapacityFrames;
    m_ringBufferedFrames += toWrite;
    return toWrite;
}

void WasapiExclusiveEngine::setVolume(float linearGain)
{
    m_volume.store(std::clamp(linearGain, 0.0f, 1.0f), std::memory_order_release);
}

QString WasapiExclusiveEngine::negotiatedFormatText() const
{
    return m_negotiatedFormatText;
}
