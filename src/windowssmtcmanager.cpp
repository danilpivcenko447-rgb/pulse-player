#include "windowssmtcmanager.h"
#include "audioplayer.h"

#include <QDebug>
#include <QMetaObject>
#include <QTimer>

#ifdef Q_OS_WIN
#include <windows.h>
#include <roapi.h>
#include <winstring.h>
#include <inspectable.h>
#include <systemmediatransportcontrolsinterop.h>
#include <atomic>

// Интерфейсы WinRT ABI вынесены из анонимного namespace, чтобы компилятор GCC (-O3)
// не выполнял девиртуализацию внешних COM-объектов как недостижимый код.
struct DECLSPEC_NOVTABLE IWinRtMusicDisplayProperties : public IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE get_Title(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Title(HSTRING value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_AlbumArtist(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_AlbumArtist(HSTRING value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Artist(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Artist(HSTRING value) = 0;
};

struct DECLSPEC_NOVTABLE IWinRtDisplayUpdater : public IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE get_Type(int *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Type(int value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_AppMediaId(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_AppMediaId(HSTRING value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Thumbnail(void **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Thumbnail(void *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_MusicProperties(IWinRtMusicDisplayProperties **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_VideoProperties(void **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_ImageProperties(void **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE CopyFromFileAsync(int type, void *source, void **operation) = 0;
    virtual HRESULT STDMETHODCALLTYPE ClearAll() = 0;
    virtual HRESULT STDMETHODCALLTYPE Update() = 0;
};

struct DECLSPEC_NOVTABLE IWinRtButtonPressedEventArgs : public IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE get_Button(int *value) = 0;
};

struct DECLSPEC_NOVTABLE IWinRtButtonPressedHandler : public IUnknown
{
    virtual HRESULT STDMETHODCALLTYPE Invoke(IInspectable *sender, IWinRtButtonPressedEventArgs *args) = 0;
};

struct WinRtEventRegistrationToken {
    int64_t value;
};

struct DECLSPEC_NOVTABLE IWinRtSmtc : public IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE get_PlaybackStatus(int *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_PlaybackStatus(int value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_DisplayUpdater(IWinRtDisplayUpdater **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_SoundLevel(int *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsPlayEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsPlayEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsPauseEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsPauseEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsStopEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsStopEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsRecordEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsRecordEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsFastForwardEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsFastForwardEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsRewindEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsRewindEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsNextEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsNextEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsPreviousEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsPreviousEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsChannelUpEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsChannelUpEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsChannelDownEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsChannelDownEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE add_ButtonPressed(IWinRtButtonPressedHandler *handler, WinRtEventRegistrationToken *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_ButtonPressed(WinRtEventRegistrationToken token) = 0;
};

namespace {

// Стандартные WinRT GUID для Windows.Media.SystemMediaTransportControls (Windows 10/11 ABI)
static const IID kIID_ISystemMediaTransportControls = {
    0x99FA3FF4, 0x1742, 0x42A6, { 0x90, 0x2E, 0x08, 0x7D, 0x41, 0xF9, 0x65, 0xEC }
};
static const IID kIID_ISystemMediaTransportControlsDisplayUpdater = {
    0x8ABBC53E, 0xFA55, 0x4ECF, { 0xAD, 0x8E, 0xC9, 0x84, 0xE5, 0xDD, 0x15, 0x50 }
};
static const IID kIID_IMusicDisplayProperties = {
    0x6BBF0C59, 0xD0A0, 0x4D26, { 0x92, 0xA0, 0xF9, 0x78, 0xE1, 0xD1, 0x8E, 0x7B }
};
static const IID kIID_ISystemMediaTransportControlsButtonPressedEventArgs = {
    0xB7F47116, 0xA56F, 0x4DC8, { 0x9E, 0x11, 0x92, 0x03, 0x1F, 0x4A, 0x87, 0xC2 }
};
// TypedEventHandler<SystemMediaTransportControls, SystemMediaTransportControlsButtonPressedEventArgs>
static const IID kIID_SmtcButtonPressedHandler = {
    0x0505048E, 0x1908, 0x53D3, { 0x9A, 0x41, 0xE4, 0xAC, 0xFE, 0x0B, 0x7E, 0xB3 }
};

class SmtcButtonHandlerImpl final : public IWinRtButtonPressedHandler
{
public:
    explicit SmtcButtonHandlerImpl(AudioPlayer *player) : m_player(player) {}
    void invalidate() { m_player = nullptr; }

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **ppvObject) override
    {
        if (!ppvObject) return E_POINTER;
        if (riid == IID_IUnknown || riid == kIID_SmtcButtonPressedHandler) {
            *ppvObject = static_cast<IWinRtButtonPressedHandler *>(this);
            AddRef();
            return S_OK;
        }
        *ppvObject = nullptr;
        return E_NOINTERFACE;
    }

    ULONG STDMETHODCALLTYPE AddRef() override { return ++m_refCount; }
    ULONG STDMETHODCALLTYPE Release() override
    {
        const ULONG res = --m_refCount;
        if (res == 0) delete this;
        return res;
    }

    HRESULT STDMETHODCALLTYPE Invoke(IInspectable *, IWinRtButtonPressedEventArgs *args) override
    {
        if (!args || !m_player) return S_OK;
        int btn = -1;
        if (SUCCEEDED(args->get_Button(&btn))) {
            AudioPlayer *target = m_player;
            // SystemMediaTransportControlsButton: Play=0, Pause=1, Stop=2, Next=6, Previous=7
            QMetaObject::invokeMethod(target, [target, btn]() {
                if (!target) return;
                switch (btn) {
                case 0: // Play
                    if (!target->isPlaying()) target->togglePlayPause();
                    break;
                case 1: // Pause
                    if (target->isPlaying()) target->togglePlayPause();
                    break;
                case 2: // Stop
                    target->stop();
                    break;
                case 6: // Next
                    target->playNext();
                    break;
                case 7: // Previous
                    target->playPrevious();
                    break;
                default:
                    break;
                }
            }, Qt::QueuedConnection);
        }
        return S_OK;
    }

private:
    std::atomic<ULONG> m_refCount{1};
    AudioPlayer *m_player{nullptr};
};

HSTRING makeHString(const QString &str)
{
    HSTRING h = nullptr;
    const std::wstring w = str.toStdWString();
    WindowsCreateString(w.c_str(), static_cast<UINT32>(w.size()), &h);
    return h;
}

} // namespace
#endif

WindowsSmtcManager::WindowsSmtcManager(QObject *parent)
    : QObject(parent)
{
}

WindowsSmtcManager::~WindowsSmtcManager()
{
    releaseSmtc();
}

void WindowsSmtcManager::setPlayer(AudioPlayer *player)
{
    if (m_player == player) return;
    if (m_player) {
        disconnect(m_player, nullptr, this, nullptr);
    }
    m_player = player;
    if (m_player) {
        connect(m_player, &AudioPlayer::trackTitleChanged, this, &WindowsSmtcManager::syncMetadata);
        connect(m_player, &AudioPlayer::artistChanged, this, &WindowsSmtcManager::syncMetadata);
        connect(m_player, &AudioPlayer::albumChanged, this, &WindowsSmtcManager::syncMetadata);
        connect(m_player, &AudioPlayer::hasTrackChanged, this, &WindowsSmtcManager::syncMetadata);
        connect(m_player, &AudioPlayer::isPlayingChanged, this, &WindowsSmtcManager::syncPlaybackState);
    }
    emit playerChanged();
    if (m_window && m_player) {
        initSmtc();
    }
}

void WindowsSmtcManager::setWindow(QQuickWindow *window)
{
    if (m_window == window) return;
    m_window = window;
    emit windowChanged();
    if (m_window) {
        QTimer::singleShot(150, this, &WindowsSmtcManager::initSmtc);
    }
}

void WindowsSmtcManager::initSmtc()
{
#ifdef Q_OS_WIN
    if (m_initialized || !m_window || !m_player) return;

    const HWND hwnd = reinterpret_cast<HWND>(m_window->winId());
    if (!hwnd) return;

    RoInitialize(RO_INIT_SINGLETHREADED);

    HSTRING className = makeHString(QStringLiteral("Windows.Media.SystemMediaTransportControls"));
    ISystemMediaTransportControlsInterop *interop = nullptr;
    HRESULT hr = RoGetActivationFactory(className, IID_ISystemMediaTransportControlsInterop, reinterpret_cast<void **>(&interop));
    WindowsDeleteString(className);

    if (FAILED(hr) || !interop) {
        qWarning() << "WindowsSmtcManager: RoGetActivationFactory failed:" << Qt::hex << hr;
        return;
    }

    IWinRtSmtc *smtc = nullptr;
    hr = interop->GetForWindow(hwnd, kIID_ISystemMediaTransportControls, reinterpret_cast<void **>(&smtc));
    interop->Release();

    if (FAILED(hr) || !smtc) {
        qWarning() << "WindowsSmtcManager: GetForWindow failed:" << Qt::hex << hr;
        return;
    }

    m_smtc = smtc;
    smtc->put_IsEnabled(TRUE);
    smtc->put_IsPlayEnabled(TRUE);
    smtc->put_IsPauseEnabled(TRUE);
    smtc->put_IsStopEnabled(TRUE);
    smtc->put_IsNextEnabled(TRUE);
    smtc->put_IsPreviousEnabled(TRUE);

    IWinRtDisplayUpdater *updater = nullptr;
    if (SUCCEEDED(smtc->get_DisplayUpdater(&updater)) && updater) {
        m_updater = updater;
        updater->put_Type(1); // MediaPlaybackType::Music
        IWinRtMusicDisplayProperties *musicProps = nullptr;
        if (SUCCEEDED(updater->get_MusicProperties(&musicProps)) && musicProps) {
            m_musicProps = musicProps;
        }
    }

    auto *handler = new SmtcButtonHandlerImpl(m_player);
    WinRtEventRegistrationToken token{0};
    if (SUCCEEDED(smtc->add_ButtonPressed(handler, &token))) {
        m_buttonHandler = handler;
        m_buttonToken = static_cast<quint64>(token.value);
    } else {
        handler->Release();
    }

    m_initialized = true;
    syncMetadata();
    syncPlaybackState();
#endif
}

void WindowsSmtcManager::releaseSmtc()
{
#ifdef Q_OS_WIN
    if (m_buttonHandler) {
        auto *handler = static_cast<SmtcButtonHandlerImpl *>(m_buttonHandler);
        handler->invalidate();
        if (m_smtc && m_buttonToken != 0) {
            static_cast<IWinRtSmtc *>(m_smtc)->remove_ButtonPressed(WinRtEventRegistrationToken{ static_cast<int64_t>(m_buttonToken) });
        }
        handler->Release();
        m_buttonHandler = nullptr;
        m_buttonToken = 0;
    }
    if (m_musicProps) {
        static_cast<IWinRtMusicDisplayProperties *>(m_musicProps)->Release();
        m_musicProps = nullptr;
    }
    if (m_updater) {
        static_cast<IWinRtDisplayUpdater *>(m_updater)->Release();
        m_updater = nullptr;
    }
    if (m_smtc) {
        static_cast<IWinRtSmtc *>(m_smtc)->Release();
        m_smtc = nullptr;
    }
    m_initialized = false;
#endif
}

void WindowsSmtcManager::syncMetadata()
{
#ifdef Q_OS_WIN
    if (!m_initialized || !m_updater || !m_musicProps || !m_player) return;

    auto *updater = static_cast<IWinRtDisplayUpdater *>(m_updater);
    auto *music = static_cast<IWinRtMusicDisplayProperties *>(m_musicProps);

    if (!m_player->hasTrack()) {
        updater->ClearAll();
        updater->Update();
        return;
    }

    updater->put_Type(1); // Music
    HSTRING hTitle = makeHString(m_player->trackTitle());
    HSTRING hArtist = makeHString(m_player->artist());
    HSTRING hAlbum = makeHString(m_player->album());

    music->put_Title(hTitle);
    music->put_Artist(hArtist);
    music->put_AlbumArtist(hAlbum);

    WindowsDeleteString(hTitle);
    WindowsDeleteString(hArtist);
    WindowsDeleteString(hAlbum);

    updater->Update();
#endif
}

void WindowsSmtcManager::syncPlaybackState()
{
#ifdef Q_OS_WIN
    if (!m_initialized || !m_smtc || !m_player) return;
    auto *smtc = static_cast<IWinRtSmtc *>(m_smtc);
    // MediaPlaybackStatus: Closed=0, Changing=1, Stopped=2, Playing=3, Paused=4
    int status = 2;
    if (m_player->hasTrack()) {
        status = m_player->isPlaying() ? 3 : 4;
    }
    smtc->put_PlaybackStatus(status);
#endif
}
