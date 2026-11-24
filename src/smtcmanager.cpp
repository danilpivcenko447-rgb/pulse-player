#include "smtcmanager.h"
#include "audioplayer.h"
#include "databasemanager.h"

#include <QDebug>
#include <QFileInfo>
#include <QDir>
#include <QUrl>
#include <QTimer>
#include <QQuickWindow>
#include <atomic>

// ============================================================
// Windows-специфичный блок — интеграция с Windows SMTC (WinRT)
// ============================================================
#ifdef Q_OS_WIN

#define INITGUID
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <unknwn.h>
#include <inspectable.h>
#include <hstring.h>
#include <winstring.h>
#include <roapi.h>
#include <shlwapi.h>
#include <wrl/client.h>
#include <systemmediatransportcontrolsinterop.h>

using Microsoft::WRL::ComPtr;

namespace PulseWinRT {

// IRandomAccessStream: 905a0fe1-bc53-11df-8c49-001e4fc686da
DEFINE_GUID(IID_IRandomAccessStream,
    0x905a0fe1, 0xbc53, 0x11df, 0x8c, 0x49, 0x00, 0x1e, 0x4f, 0xc6, 0x86, 0xda);

// ISystemMediaTransportControls: 99fa3ff4-1742-42a6-902e-087d41f965ec
DEFINE_GUID(IID_ISystemMediaTransportControls,
    0x99fa3ff4, 0x1742, 0x42a6, 0x90, 0x2e, 0x08, 0x7d, 0x41, 0xf9, 0x65, 0xec);

// ISystemMediaTransportControlsDisplayUpdater: 8abbc53e-fa55-4ecf-ad8e-c984e5dd1550
DEFINE_GUID(IID_ISystemMediaTransportControlsDisplayUpdater,
    0x8abbc53e, 0xfa55, 0x4ecf, 0xad, 0x8e, 0xc9, 0x84, 0xe5, 0xdd, 0x15, 0x50);

// IMusicDisplayProperties: 6bbf0c59-d0a0-4d26-92a0-f978e1d18e7b
DEFINE_GUID(IID_IMusicDisplayProperties,
    0x6bbf0c59, 0xd0a0, 0x4d26, 0x92, 0xa0, 0xf9, 0x78, 0xe1, 0xd1, 0x8e, 0x7b);

// IMusicDisplayProperties2: 00368462-97d3-44b9-b00f-008afcefaf18
DEFINE_GUID(IID_IMusicDisplayProperties2,
    0x00368462, 0x97d3, 0x44b9, 0xb0, 0x0f, 0x00, 0x8a, 0xfc, 0xef, 0xaf, 0x18);

// ISystemMediaTransportControlsButtonPressedEventArgs: b7f47116-a56f-4dc8-9e11-92031f4a87c2
DEFINE_GUID(IID_ISystemMediaTransportControlsButtonPressedEventArgs,
    0xb7f47116, 0xa56f, 0x4dc8, 0x9e, 0x11, 0x92, 0x03, 0x1f, 0x4a, 0x87, 0xc2);

// ITypedEventHandler<SystemMediaTransportControls*, SystemMediaTransportControlsButtonPressedEventArgs*>: 0557e996-7b23-5bae-aa81-ea0d671143a4
DEFINE_GUID(IID_ITypedEventHandler_SmtcButton,
    0x0557e996, 0x7b23, 0x5bae, 0xaa, 0x81, 0xea, 0x0d, 0x67, 0x11, 0x43, 0xa4);

// ISystemMediaTransportControls2: ea98d2f6-7f3c-4af2-a586-72889808efb1
DEFINE_GUID(IID_ISystemMediaTransportControls2,
    0xea98d2f6, 0x7f3c, 0x4af2, 0xa5, 0x86, 0x72, 0x88, 0x98, 0x08, 0xef, 0xb1);

// ISystemMediaTransportControlsTimelineProperties: 5125316a-c3a2-475b-8507-93534dc88f15
DEFINE_GUID(IID_ISystemMediaTransportControlsTimelineProperties,
    0x5125316a, 0xc3a2, 0x475b, 0x85, 0x07, 0x93, 0x53, 0x4d, 0xc8, 0x8f, 0x15);

// IPlaybackPositionChangeRequestedEventArgs: b4493f88-eb28-4961-9c14-335e44f3e125
DEFINE_GUID(IID_IPlaybackPositionChangeRequestedEventArgs,
    0xb4493f88, 0xeb28, 0x4961, 0x9c, 0x14, 0x33, 0x5e, 0x44, 0xf3, 0xe1, 0x25);

// ITypedEventHandler<SystemMediaTransportControls*, PlaybackPositionChangeRequestedEventArgs*>: 44e34f15-bdc0-50a7-ace4-39e91fb753f1
DEFINE_GUID(IID_ITypedEventHandler_PlaybackPosition,
    0x44e34f15, 0xbdc0, 0x50a7, 0xac, 0xe4, 0x39, 0xe9, 0x1f, 0xb7, 0x53, 0xf1);

// IUriRuntimeClass: 9e365e57-48b2-4160-956f-c7385120bbfc
DEFINE_GUID(IID_IUriRuntimeClass,
    0x9e365e57, 0x48b2, 0x4160, 0x95, 0x6f, 0xc7, 0x38, 0x51, 0x20, 0xbb, 0xfc);

// IUriRuntimeClassFactory: 44a9796f-723e-4fdf-a218-033e75b0c084
DEFINE_GUID(IID_IUriRuntimeClassFactory,
    0x44a9796f, 0x723e, 0x4fdf, 0xa2, 0x18, 0x03, 0x3e, 0x75, 0xb0, 0xc0, 0x84);

// IRandomAccessStreamReference: 33ee3134-1dd6-4e3a-8067-d1c162e8642b
DEFINE_GUID(IID_IRandomAccessStreamReference,
    0x33ee3134, 0x1dd6, 0x4e3a, 0x80, 0x67, 0xd1, 0xc1, 0x62, 0xe8, 0x64, 0x2b);

// IRandomAccessStreamReferenceStatics: 857309dc-3fbf-4e7d-986f-ef3b1a07a964
DEFINE_GUID(IID_IRandomAccessStreamReferenceStatics,
    0x857309dc, 0x3fbf, 0x4e7d, 0x98, 0x6f, 0xef, 0x3b, 0x1a, 0x07, 0xa9, 0x64);

// IAgileObject: 94ea2b94-e9cc-49e0-c0ff-ee64ca8f5b90
DEFINE_GUID(IID_IAgileObject_Local,
    0x94ea2b94, 0xe9cc, 0x49e0, 0xc0, 0xff, 0xee, 0x64, 0xca, 0x8f, 0x5b, 0x90);

struct TimeSpan {
    INT64 Duration; // 100-наносекундные тики (1 мс = 10000)
};

enum SmtcPlaybackStatus : INT32 {
    SMTC_Closed   = 0,
    SMTC_Changing = 1,
    SMTC_Stopped  = 2,
    SMTC_Playing  = 3,
    SMTC_Paused   = 4,
};

enum SmtcPlaybackType : INT32 {
    SMTC_Unknown = 0,
    SMTC_Music   = 1,
    SMTC_Video   = 2,
    SMTC_Image   = 3,
};

enum SmtcButton : INT32 {
    SmtcBtn_Play        = 0,
    SmtcBtn_Pause       = 1,
    SmtcBtn_Stop        = 2,
    SmtcBtn_Record      = 3,
    SmtcBtn_FastForward = 4,
    SmtcBtn_Rewind      = 5,
    SmtcBtn_Next        = 6,
    SmtcBtn_Previous    = 7,
    SmtcBtn_ChannelUp   = 8,
    SmtcBtn_ChannelDown = 9,
};

MIDL_INTERFACE("9e365e57-48b2-4160-956f-c7385120bbfc")
IUriRuntimeClass : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_AbsoluteUri(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_DisplayUri(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Domain(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Extension(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Fragment(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Host(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Password(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Path(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Query(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_QueryParsed(void **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_RawUri(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_SchemeName(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_UserName(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Port(INT32 *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Suspicious(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE Equals(IUriRuntimeClass *pUri, boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE CombineUri(HSTRING relativeUri, IUriRuntimeClass **instance) = 0;
};

MIDL_INTERFACE("44a9796f-723e-4fdf-a218-033e75b0c084")
IUriRuntimeClassFactory : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE CreateUri(HSTRING uri, IUriRuntimeClass **instance) = 0;
    virtual HRESULT STDMETHODCALLTYPE CreateWithRelativeUri(HSTRING baseUri, HSTRING relativeUri, IUriRuntimeClass **instance) = 0;
};

MIDL_INTERFACE("33ee3134-1dd6-4e3a-8067-d1c162e8642b")
IRandomAccessStreamReference : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE OpenReadAsync(void **operation) = 0;
};

MIDL_INTERFACE("857309dc-3fbf-4e7d-986f-ef3b1a07a964")
IRandomAccessStreamReferenceStatics : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE CreateFromFile(void *file, IRandomAccessStreamReference **streamReference) = 0;
    virtual HRESULT STDMETHODCALLTYPE CreateFromUri(IUriRuntimeClass *uri, IRandomAccessStreamReference **streamReference) = 0;
    virtual HRESULT STDMETHODCALLTYPE CreateFromStream(void *stream, IRandomAccessStreamReference **streamReference) = 0;
};

MIDL_INTERFACE("6bbf0c59-d0a0-4d26-92a0-f978e1d18e7b")
IMusicDisplayProperties : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_Title(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Title(HSTRING value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_AlbumArtist(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_AlbumArtist(HSTRING value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Artist(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Artist(HSTRING value) = 0;
};

MIDL_INTERFACE("00368462-97d3-44b9-b00f-008afcefaf18")
IMusicDisplayProperties2 : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_AlbumTitle(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_AlbumTitle(HSTRING value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_TrackNumber(UINT32 *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_TrackNumber(UINT32 value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Genres(void **value) = 0;
};

MIDL_INTERFACE("8abbc53e-fa55-4ecf-ad8e-c984e5dd1550")
ISystemMediaTransportControlsDisplayUpdater : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_Type(INT32 *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Type(INT32 value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_AppMediaId(HSTRING *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_AppMediaId(HSTRING value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Thumbnail(IRandomAccessStreamReference **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Thumbnail(IRandomAccessStreamReference *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_MusicProperties(IMusicDisplayProperties **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_VideoProperties(void **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_ImageProperties(void **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE CopyFromFileAsync(INT32 type, void *source, void **operation) = 0;
    virtual HRESULT STDMETHODCALLTYPE ClearAll(void) = 0;
    virtual HRESULT STDMETHODCALLTYPE Update(void) = 0;
};

MIDL_INTERFACE("b7f47116-a56f-4dc8-9e11-92031f4a87c2")
ISystemMediaTransportControlsButtonPressedEventArgs : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_Button(INT32 *value) = 0;
};

MIDL_INTERFACE("5125316a-c3a2-475b-8507-93534dc88f15")
ISystemMediaTransportControlsTimelineProperties : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_StartTime(TimeSpan *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_StartTime(TimeSpan value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_EndTime(TimeSpan *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_EndTime(TimeSpan value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_MinSeekTime(TimeSpan *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_MinSeekTime(TimeSpan value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_MaxSeekTime(TimeSpan *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_MaxSeekTime(TimeSpan value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Position(TimeSpan *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Position(TimeSpan value) = 0;
};

MIDL_INTERFACE("b4493f88-eb28-4961-9c14-335e44f3e125")
IPlaybackPositionChangeRequestedEventArgs : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_RequestedPlaybackPosition(TimeSpan *value) = 0;
};

MIDL_INTERFACE("ea98d2f6-7f3c-4af2-a586-72889808efb1")
ISystemMediaTransportControls2 : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_AutoRepeatMode(INT32 *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_AutoRepeatMode(INT32 value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_ShuffleEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_ShuffleEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_PlaybackRate(DOUBLE *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_PlaybackRate(DOUBLE value) = 0;
    virtual HRESULT STDMETHODCALLTYPE UpdateTimelineProperties(ISystemMediaTransportControlsTimelineProperties *timelineProperties) = 0;
    virtual HRESULT STDMETHODCALLTYPE add_PlaybackPositionChangeRequested(IUnknown *handler, INT64 *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_PlaybackPositionChangeRequested(INT64 token) = 0;
    virtual HRESULT STDMETHODCALLTYPE add_PlaybackRateChangeRequested(IUnknown *handler, INT64 *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_PlaybackRateChangeRequested(INT64 token) = 0;
    virtual HRESULT STDMETHODCALLTYPE add_ShuffleEnabledChangeRequested(IUnknown *handler, INT64 *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_ShuffleEnabledChangeRequested(INT64 token) = 0;
    virtual HRESULT STDMETHODCALLTYPE add_AutoRepeatModeChangeRequested(IUnknown *handler, INT64 *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_AutoRepeatModeChangeRequested(INT64 token) = 0;
};

MIDL_INTERFACE("99fa3ff4-1742-42a6-902e-087d41f965ec")
ISystemMediaTransportControls : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_PlaybackStatus(INT32 *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_PlaybackStatus(INT32 value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_DisplayUpdater(ISystemMediaTransportControlsDisplayUpdater **value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_SoundLevel(INT32 *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsPlayEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsPlayEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsStopEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsStopEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsPauseEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsPauseEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsRecordEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsRecordEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsFastForwardEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsFastForwardEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsRewindEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsRewindEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsPreviousEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsPreviousEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsNextEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsNextEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsChannelUpEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsChannelUpEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsChannelDownEnabled(boolean *value) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsChannelDownEnabled(boolean value) = 0;
    virtual HRESULT STDMETHODCALLTYPE add_ButtonPressed(IUnknown *handler, INT64 *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_ButtonPressed(INT64 token) = 0;
    virtual HRESULT STDMETHODCALLTYPE add_PropertyChanged(IUnknown *handler, INT64 *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_PropertyChanged(INT64 token) = 0;
};

MIDL_INTERFACE("0557e996-7b23-5bae-aa81-ea0d671143a4")
ITypedEventHandler_SmtcButton : public IUnknown {
    virtual HRESULT STDMETHODCALLTYPE Invoke(
        ISystemMediaTransportControls *sender,
        ISystemMediaTransportControlsButtonPressedEventArgs *args) = 0;
};

MIDL_INTERFACE("44e34f15-bdc0-50a7-ace4-39e91fb753f1")
ITypedEventHandler_PlaybackPosition : public IUnknown {
    virtual HRESULT STDMETHODCALLTYPE Invoke(
        ISystemMediaTransportControls *sender,
        IPlaybackPositionChangeRequestedEventArgs *args) = 0;
};

static HSTRING createHString(const QString &str) {
    HSTRING hs = nullptr;
    const std::wstring ws = str.toStdWString();
    WindowsCreateString(ws.c_str(), static_cast<UINT32>(ws.size()), &hs);
    return hs;
}

} // namespace PulseWinRT

// Обработчик события ButtonPressed от SMTC (чистый COM, слот 3 в vtable = Invoke)
struct SmtcButtonHandler : public PulseWinRT::ITypedEventHandler_SmtcButton
{
    std::atomic<ULONG> ref{1};
    SmtcManager *mgr = nullptr;

    explicit SmtcButtonHandler(SmtcManager *m) : mgr(m) {}
    ~SmtcButtonHandler() = default; // НЕ virtual!

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **ppv) override
    {
        if (!ppv) return E_POINTER;
        if (riid == IID_IUnknown || riid == PulseWinRT::IID_IAgileObject_Local || riid == PulseWinRT::IID_ITypedEventHandler_SmtcButton) {
            *ppv = static_cast<PulseWinRT::ITypedEventHandler_SmtcButton*>(this);
            AddRef();
            return S_OK;
        }
        *ppv = nullptr;
        return E_NOINTERFACE;
    }

    ULONG STDMETHODCALLTYPE AddRef() override { return ++ref; }
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wdelete-non-virtual-dtor"
#endif
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG r = --ref;
        if (!r) delete this;
        return r;
    }
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

    HRESULT STDMETHODCALLTYPE Invoke(
        PulseWinRT::ISystemMediaTransportControls *sender,
        PulseWinRT::ISystemMediaTransportControlsButtonPressedEventArgs *args) override
    {
        Q_UNUSED(sender);
        if (!args || !mgr) return S_OK;

        INT32 btn = -1;
        if (SUCCEEDED(args->get_Button(&btn))) {
            qInfo("SmtcManager: получено нажатие кнопки SMTC: %d", btn);
            SmtcManager *m = mgr;
            QMetaObject::invokeMethod(m, [m, btn]() {
                m->handleSmtcButton(btn);
            }, Qt::QueuedConnection);
        }
        return S_OK;
    }
};

// Обработчик изменения позиции ползунка из IslandApp/SMTC
struct SmtcPositionHandler : public PulseWinRT::ITypedEventHandler_PlaybackPosition
{
    std::atomic<ULONG> ref{1};
    SmtcManager *mgr = nullptr;

    explicit SmtcPositionHandler(SmtcManager *m) : mgr(m) {}
    ~SmtcPositionHandler() = default; // НЕ virtual!

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **ppv) override
    {
        if (!ppv) return E_POINTER;
        if (riid == IID_IUnknown || riid == PulseWinRT::IID_IAgileObject_Local || riid == PulseWinRT::IID_ITypedEventHandler_PlaybackPosition) {
            *ppv = static_cast<PulseWinRT::ITypedEventHandler_PlaybackPosition*>(this);
            AddRef();
            return S_OK;
        }
        *ppv = nullptr;
        return E_NOINTERFACE;
    }

    ULONG STDMETHODCALLTYPE AddRef() override { return ++ref; }
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wdelete-non-virtual-dtor"
#endif
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG r = --ref;
        if (!r) delete this;
        return r;
    }
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

    HRESULT STDMETHODCALLTYPE Invoke(
        PulseWinRT::ISystemMediaTransportControls *sender,
        PulseWinRT::IPlaybackPositionChangeRequestedEventArgs *args) override
    {
        Q_UNUSED(sender);
        if (!args || !mgr) return S_OK;

        PulseWinRT::TimeSpan pos{0};
        if (SUCCEEDED(args->get_RequestedPlaybackPosition(&pos))) {
            const qint64 posMs = pos.Duration / 10000;
            qInfo("SmtcManager: получена перемотка из SMTC/Island: %lld мс", static_cast<long long>(posMs));
            SmtcManager *m = mgr;
            QMetaObject::invokeMethod(m, [m, posMs]() {
                if (m->player()) {
                    m->player()->setPosition(posMs);
                }
            }, Qt::QueuedConnection);
        }
        return S_OK;
    }
};

struct SmtcManager::WinImpl {
    ComPtr<PulseWinRT::ISystemMediaTransportControls>               smtc;
    ComPtr<PulseWinRT::ISystemMediaTransportControls2>              smtc2;
    ComPtr<PulseWinRT::ISystemMediaTransportControlsDisplayUpdater> updater;
    SmtcButtonHandler                                              *handler = nullptr;
    SmtcPositionHandler                                            *posHandler = nullptr;
    INT64                                                           buttonToken = 0;
    INT64                                                           posToken = 0;
    bool                                                            inited  = false;

    bool init(HWND hwnd, SmtcManager *mgr)
    {
        // 1. Инициализируем многопоточный апартамент WinRT
        RoInitialize(RO_INIT_MULTITHREADED);

        // 2. Получаем ISystemMediaTransportControlsInterop фабрику
        HSTRING runtimeClass = nullptr;
        const wchar_t *cn = L"Windows.Media.SystemMediaTransportControls";
        WindowsCreateString(cn, static_cast<UINT32>(wcslen(cn)), &runtimeClass);

        ISystemMediaTransportControlsInterop *interop = nullptr;
        HRESULT hr = RoGetActivationFactory(
            runtimeClass,
            IID_ISystemMediaTransportControlsInterop,
            reinterpret_cast<void**>(&interop)
        );
        WindowsDeleteString(runtimeClass);

        if (FAILED(hr) || !interop) {
            qWarning("SmtcManager: не удалось получить SMTC фабрику (hr=0x%08X). IslandApp не увидит Pulse.", static_cast<unsigned>(hr));
            return false;
        }

        // 3. GetForWindow(hwnd) → получаем интерфейс SMTC для окна нашего приложения
        hr = interop->GetForWindow(hwnd, PulseWinRT::IID_ISystemMediaTransportControls,
                                   reinterpret_cast<void**>(smtc.GetAddressOf()));
        interop->Release();

        if (FAILED(hr) || !smtc) {
            qWarning("SmtcManager: GetForWindow вернул 0x%08X.", static_cast<unsigned>(hr));
            return false;
        }

        // 3.1. Запрашиваем интерфейс SMTC2 для таймлайна и перемотки
        hr = smtc->QueryInterface(PulseWinRT::IID_ISystemMediaTransportControls2,
                                  reinterpret_cast<void**>(smtc2.GetAddressOf()));
        if (SUCCEEDED(hr) && smtc2) {
            qInfo("SmtcManager: ISystemMediaTransportControls2 успешно получен.");
            posHandler = new SmtcPositionHandler(mgr);
            hr = smtc2->add_PlaybackPositionChangeRequested(reinterpret_cast<IUnknown*>(posHandler), &posToken);
            if (SUCCEEDED(hr)) {
                qInfo("SmtcManager: подписка на PlaybackPositionChangeRequested успешна (token=%lld)", posToken);
            }
        }

        // 4. Включаем SMTC и регистрируем кнопки управления
        smtc->put_IsEnabled(TRUE);
        smtc->put_IsPlayEnabled(TRUE);
        smtc->put_IsPauseEnabled(TRUE);
        smtc->put_IsStopEnabled(TRUE);
        smtc->put_IsNextEnabled(TRUE);
        smtc->put_IsPreviousEnabled(TRUE);
        smtc->put_PlaybackStatus(PulseWinRT::SMTC_Stopped);

        // 5. Получаем DisplayUpdater и задаём тип «Музыка»
        hr = smtc->get_DisplayUpdater(updater.GetAddressOf());
        if (SUCCEEDED(hr) && updater) {
            updater->put_Type(PulseWinRT::SMTC_Music);
            ComPtr<PulseWinRT::IMusicDisplayProperties> musicProps;
            if (SUCCEEDED(updater->get_MusicProperties(musicProps.GetAddressOf())) && musicProps) {
                HSTRING hTitle = PulseWinRT::createHString(QStringLiteral("Pulse Music Player"));
                musicProps->put_Title(hTitle);
                WindowsDeleteString(hTitle);
            }
            updater->Update();
        }

        // 6. Подписываемся на события кнопок SMTC
        handler = new SmtcButtonHandler(mgr);
        hr = smtc->add_ButtonPressed(reinterpret_cast<IUnknown*>(handler), &buttonToken);
        qInfo("SmtcManager: add_ButtonPressed результат hr=0x%08X (token=%lld)", static_cast<unsigned>(hr), buttonToken);

        inited = true;
        qInfo("SmtcManager: SMTC успешно активирован (HWND=%p). IslandApp видит Pulse!", (void*)hwnd);
        return true;
    }

    void shutdown()
    {
        if (!inited) return;
        if (smtc) {
            smtc->put_PlaybackStatus(PulseWinRT::SMTC_Closed);
            smtc->put_IsEnabled(FALSE);
            if (buttonToken) {
                smtc->remove_ButtonPressed(buttonToken);
                buttonToken = 0;
            }
            smtc.Reset();
        }
        if (smtc2) {
            if (posToken) {
                smtc2->remove_PlaybackPositionChangeRequested(posToken);
                posToken = 0;
            }
            smtc2.Reset();
        }
        if (updater) {
            updater.Reset();
        }
        if (handler) {
            handler->Release();
            handler = nullptr;
        }
        if (posHandler) {
            posHandler->Release();
            posHandler = nullptr;
        }
        inited = false;
    }

    void setPlaybackStatus(PulseWinRT::SmtcPlaybackStatus s)
    {
        if (!inited || !smtc) return;
        smtc->put_PlaybackStatus(s);
    }

    void updateTimeline(qint64 positionMs, qint64 durationMs)
    {
        if (!inited || !smtc2 || durationMs <= 0) return;

        HSTRING propClass = nullptr;
        const wchar_t *pcn = L"Windows.Media.SystemMediaTransportControlsTimelineProperties";
        WindowsCreateString(pcn, static_cast<UINT32>(wcslen(pcn)), &propClass);

        IInspectable *propInsp = nullptr;
        HRESULT hr = RoActivateInstance(propClass, &propInsp);
        WindowsDeleteString(propClass);

        if (SUCCEEDED(hr) && propInsp) {
            ComPtr<PulseWinRT::ISystemMediaTransportControlsTimelineProperties> tlProps;
            hr = propInsp->QueryInterface(PulseWinRT::IID_ISystemMediaTransportControlsTimelineProperties,
                                          reinterpret_cast<void**>(tlProps.GetAddressOf()));
            propInsp->Release();

            if (SUCCEEDED(hr) && tlProps) {
                PulseWinRT::TimeSpan start{0};
                PulseWinRT::TimeSpan end{durationMs * 10000LL};
                PulseWinRT::TimeSpan pos{qBound<qint64>(0, positionMs, durationMs) * 10000LL};

                tlProps->put_StartTime(start);
                tlProps->put_EndTime(end);
                tlProps->put_MinSeekTime(start);
                tlProps->put_MaxSeekTime(end);
                tlProps->put_Position(pos);

                smtc2->UpdateTimelineProperties(tlProps.Get());
            }
        }
    }

    void setMetadata(const QString &title, const QString &artist, const QString &album, const QString &coverUrl)
    {
        if (!inited || !updater) return;

        updater->put_Type(PulseWinRT::SMTC_Music);

        ComPtr<PulseWinRT::IMusicDisplayProperties> musicProps;
        if (SUCCEEDED(updater->get_MusicProperties(musicProps.GetAddressOf())) && musicProps) {
            HSTRING hTitle = PulseWinRT::createHString(title);
            HSTRING hArtist = PulseWinRT::createHString(artist);
            musicProps->put_Title(hTitle);
            musicProps->put_Artist(hArtist);
            WindowsDeleteString(hTitle);
            WindowsDeleteString(hArtist);

            // Задаём альбом через интерфейс IMusicDisplayProperties2
            ComPtr<PulseWinRT::IMusicDisplayProperties2> musicProps2;
            if (SUCCEEDED(musicProps->QueryInterface(PulseWinRT::IID_IMusicDisplayProperties2,
                                                     reinterpret_cast<void**>(musicProps2.GetAddressOf())))) {
                HSTRING hAlbum = PulseWinRT::createHString(album);
                musicProps2->put_AlbumTitle(hAlbum);
                WindowsDeleteString(hAlbum);
            }
        }

        // Загрузка обложки трека в DisplayUpdater для IslandApp и системного оверлея
        setThumbnail(coverUrl);

        updater->Update();
    }

    QString lastThumbnailUrl;

    void setThumbnail(const QString &coverUrl)
    {
        if (!updater) return;

        if (!coverUrl.isEmpty() && coverUrl == lastThumbnailUrl) {
            return; // Обложка уже установлена, избегаем повторного дискового чтения и COM-стримов
        }
        lastThumbnailUrl = coverUrl;

        QByteArray imgBytes;
        QString localPath;

        if (coverUrl.startsWith(QLatin1String("data:"))) {
            const int commaIdx = coverUrl.indexOf(QLatin1Char(','));
            if (commaIdx != -1) {
                const QByteArray base64Data = coverUrl.mid(commaIdx + 1).toLatin1();
                imgBytes = QByteArray::fromBase64(base64Data);
            }
        } else if (!coverUrl.isEmpty()) {
            QString cleanPath = coverUrl;
            if (cleanPath.startsWith(QLatin1String("image://covers/"))) {
                cleanPath = cleanPath.mid(15);
            } else if (cleanPath.startsWith(QLatin1String("file:///"))) {
                cleanPath = QUrl(cleanPath).toLocalFile();
            }
            cleanPath = QUrl::fromPercentEncoding(cleanPath.toUtf8());
            if (cleanPath.startsWith(QLatin1Char('/')) && cleanPath.length() > 2 && cleanPath.at(2) == QLatin1Char(':')) {
                cleanPath.remove(0, 1);
            }

            if (QFileInfo::exists(cleanPath) && QFileInfo(cleanPath).size() > 0) {
                localPath = cleanPath;
            } else {
                const QString fromCache = QDir(DatabaseManager::instance().coverCacheDirectory()).filePath(cleanPath);
                if (QFileInfo::exists(fromCache) && QFileInfo(fromCache).size() > 0) {
                    localPath = fromCache;
                } else if (!cleanPath.endsWith(QStringLiteral(".jpg"), Qt::CaseInsensitive)) {
                    const QString withExt = fromCache + QStringLiteral(".jpg");
                    if (QFileInfo::exists(withExt) && QFileInfo(withExt).size() > 0) {
                        localPath = withExt;
                    }
                }
            }

            if (!localPath.isEmpty() && QFileInfo::exists(localPath)) {
                QFile f(localPath);
                if (f.open(QIODevice::ReadOnly)) {
                    imgBytes = f.readAll();
                    f.close();
                }
            }
        }

        // Также сохраняем IslandPlayerCover.png / IslandPlayerCover.jpg в TEMP как резервную копию для сторонних программ
        if (!localPath.isEmpty() && QFileInfo::exists(localPath)) {
            const QString islandCoverPng = QDir::temp().filePath(QStringLiteral("IslandPlayerCover.png"));
            QFile::remove(islandCoverPng);
            QFile::copy(localPath, islandCoverPng);
            const QString islandCoverJpg = QDir::temp().filePath(QStringLiteral("IslandPlayerCover.jpg"));
            QFile::remove(islandCoverJpg);
            QFile::copy(localPath, islandCoverJpg);
        } else if (!imgBytes.isEmpty()) {
            const QString islandCoverPng = QDir::temp().filePath(QStringLiteral("IslandPlayerCover.png"));
            QFile f(islandCoverPng);
            if (f.open(QIODevice::WriteOnly)) {
                f.write(imgBytes);
                f.close();
            }
        }

        if (imgBytes.isEmpty()) {
            updater->put_Thumbnail(nullptr);
            return;
        }

        // Создаем in-memory COM IStream из байт обложки
        IStream *pMemStream = SHCreateMemStream(reinterpret_cast<const BYTE*>(imgBytes.constData()),
                                                static_cast<UINT>(imgBytes.size()));
        if (!pMemStream) {
            updater->put_Thumbnail(nullptr);
            return;
        }

        // Оборачиваем IStream в WinRT IRandomAccessStream через функцию shcore.dll
        typedef HRESULT (__stdcall *PulseCreateRandomAccessStreamOverStream_t)(IStream*, DWORD, REFIID, void**);
        HMODULE hShcore = GetModuleHandleW(L"shcore.dll");
        if (!hShcore) {
            hShcore = LoadLibraryW(L"shcore.dll");
        }
        auto pCreateOverStream = hShcore ? reinterpret_cast<PulseCreateRandomAccessStreamOverStream_t>(
            reinterpret_cast<void*>(GetProcAddress(hShcore, "CreateRandomAccessStreamOverStream"))) : nullptr;

        void *raStream = nullptr;
        HRESULT hr = E_FAIL;
        if (pCreateOverStream) {
            hr = pCreateOverStream(pMemStream, 0, PulseWinRT::IID_IRandomAccessStream, &raStream);
        }
        pMemStream->Release();

        if (FAILED(hr) || !raStream) {
            qWarning("SmtcManager: CreateRandomAccessStreamOverStream failed (hr=0x%08X)", static_cast<unsigned>(hr));
            updater->put_Thumbnail(nullptr);
            return;
        }

        // Создаем IRandomAccessStreamReference через фабрику Windows.Storage.Streams.RandomAccessStreamReference
        HSTRING hRefClass = nullptr;
        const wchar_t *refClassName = L"Windows.Storage.Streams.RandomAccessStreamReference";
        WindowsCreateString(refClassName, static_cast<UINT32>(wcslen(refClassName)), &hRefClass);

        ComPtr<PulseWinRT::IRandomAccessStreamReferenceStatics> refStatics;
        hr = RoGetActivationFactory(hRefClass, PulseWinRT::IID_IRandomAccessStreamReferenceStatics,
                                    reinterpret_cast<void**>(refStatics.GetAddressOf()));
        WindowsDeleteString(hRefClass);

        if (SUCCEEDED(hr) && refStatics) {
            ComPtr<PulseWinRT::IRandomAccessStreamReference> streamRef;
            hr = refStatics->CreateFromStream(raStream, streamRef.GetAddressOf());
            reinterpret_cast<IUnknown*>(raStream)->Release();

            if (SUCCEEDED(hr) && streamRef) {
                qInfo("SmtcManager: обложка трека успешно передана в SMTC через Stream! (size=%lld bytes)", static_cast<long long>(imgBytes.size()));
                updater->put_Thumbnail(streamRef.Get());
                return;
            } else {
                qWarning("SmtcManager: CreateFromStream failed (hr=0x%08X)", static_cast<unsigned>(hr));
            }
        } else {
            reinterpret_cast<IUnknown*>(raStream)->Release();
            qWarning("SmtcManager: RoGetActivationFactory(RandomAccessStreamReferenceStatics) failed (hr=0x%08X)", static_cast<unsigned>(hr));
        }

        updater->put_Thumbnail(nullptr);
    }
};

#endif // Q_OS_WIN

// ================================================================
// SmtcManager — платформо-независимая часть
// ================================================================

SmtcManager::SmtcManager(QObject *parent)
    : QObject(parent)
{
#ifdef Q_OS_WIN
    m_win = new WinImpl();

    m_timelineThrottle = new QTimer(this);
    m_timelineThrottle->setInterval(1000);
    connect(m_timelineThrottle, &QTimer::timeout, this, [this]() {
        if (m_timelineDirty && m_available) {
            updateTimeline();
            m_timelineDirty = false;
        }
    });
    m_timelineThrottle->start();

    // Дебаунс обновления метаданных SMTC (коалесцирует 5 сигналов смены трека в один)
    m_metadataThrottle = new QTimer(this);
    m_metadataThrottle->setSingleShot(true);
    m_metadataThrottle->setInterval(40);
    connect(m_metadataThrottle, &QTimer::timeout, this, &SmtcManager::updateMetadata);
#endif
}

SmtcManager::~SmtcManager()
{
#ifdef Q_OS_WIN
    if (m_win) {
        m_win->shutdown();
        delete m_win;
        m_win = nullptr;
    }
#endif
}

void SmtcManager::setWindow(QQuickWindow *window)
{
    if (m_window == window) return;
    m_window = window;
    emit windowChanged();

    if (m_window) {
        setWindowHandle(static_cast<quintptr>(
            reinterpret_cast<qintptr>(reinterpret_cast<HWND>(m_window->winId()))
        ));
    }
}

void SmtcManager::setWindowHandle(quintptr hwnd)
{
    m_hwnd = hwnd;
#ifdef Q_OS_WIN
    if (hwnd && m_win && !m_win->inited) {
        initSmtc();
    }
#endif
}

void SmtcManager::setPlayer(AudioPlayer *player)
{
    if (m_player == player) return;
    if (m_player) disconnect(m_player, nullptr, this, nullptr);

    m_player = player;
    emit playerChanged();

    if (m_player) {
        auto scheduleMeta = [this]() {
            if (m_metadataThrottle) {
                m_metadataThrottle->start();
            } else {
                updateMetadata();
            }
        };

        connect(m_player, &AudioPlayer::currentFilePathChanged,
                this, &SmtcManager::onTrackChanged);
        connect(m_player, &AudioPlayer::coverArtUrlChanged,
                this, scheduleMeta);
        connect(m_player, &AudioPlayer::trackTitleChanged,
                this, scheduleMeta);
        connect(m_player, &AudioPlayer::artistChanged,
                this, scheduleMeta);
        connect(m_player, &AudioPlayer::albumChanged,
                this, scheduleMeta);
        connect(m_player, &AudioPlayer::isPlayingChanged,
                this, &SmtcManager::onPlaybackStateChanged);
        connect(m_player, &AudioPlayer::positionChanged,
                this, &SmtcManager::onPositionChanged);
        connect(m_player, &AudioPlayer::durationChanged,
                this, &SmtcManager::onDurationChanged);

        if (m_hwnd && !m_available) {
            initSmtc();
        } else if (m_available && m_player->hasTrack()) {
            updateMetadata();
            updatePlaybackStatus();
            updateTimeline();
        }
    }
}

void SmtcManager::initSmtc()
{
#ifdef Q_OS_WIN
    if (!m_hwnd || !m_win || m_win->inited) return;
    m_available = m_win->init(reinterpret_cast<HWND>(m_hwnd), this);
    emit availableChanged();

    if (m_available && m_player && m_player->hasTrack()) {
        updateMetadata();
        updatePlaybackStatus();
        updateTimeline();
    }
#endif
}

void SmtcManager::onTrackChanged()
{
    if (m_metadataThrottle) {
        m_metadataThrottle->start();
    } else {
        updateMetadata();
    }
    updatePlaybackStatus();
    updateTimeline();
}

void SmtcManager::onPlaybackStateChanged()
{
    updatePlaybackStatus();
    updateTimeline();
}

void SmtcManager::onPositionChanged(qint64)
{
    m_timelineDirty = true;
}

void SmtcManager::onDurationChanged(qint64)
{
    updateTimeline();
}

void SmtcManager::updateMetadata()
{
#ifdef Q_OS_WIN
    if (!m_available || !m_player) return;
    m_win->setMetadata(
        m_player->trackTitle().isEmpty() ? QStringLiteral("Без названия") : m_player->trackTitle(),
        m_player->artist(),
        m_player->album(),
        m_player->coverArtUrl()
    );
    updateTimeline();
#endif
}

void SmtcManager::updatePlaybackStatus()
{
#ifdef Q_OS_WIN
    if (!m_available || !m_player) return;
    PulseWinRT::SmtcPlaybackStatus s;
    if (!m_player->hasTrack())      s = PulseWinRT::SMTC_Stopped;
    else if (m_player->isPlaying()) s = PulseWinRT::SMTC_Playing;
    else                            s = PulseWinRT::SMTC_Paused;
    m_win->setPlaybackStatus(s);
#endif
}

void SmtcManager::updateTimeline()
{
#ifdef Q_OS_WIN
    if (!m_available || !m_player || !m_win) return;
    m_win->updateTimeline(m_player->position(), m_player->duration());
#endif
}

void SmtcManager::handleSmtcButton(int btn)
{
    if (!m_player) return;
    qInfo("SmtcManager: handleSmtcButton %d (isPlaying=%d)", btn, m_player->isPlaying());
    switch (btn) {
        case PulseWinRT::SmtcBtn_Play:
            if (!m_player->isPlaying()) {
                m_player->play();
            } else {
                m_player->togglePlayPause();
            }
            break;
        case PulseWinRT::SmtcBtn_Pause:
            if (m_player->isPlaying()) {
                m_player->pause();
            } else {
                m_player->togglePlayPause();
            }
            break;
        case PulseWinRT::SmtcBtn_Stop:
            m_player->stop();
            break;
        case PulseWinRT::SmtcBtn_Next:
            m_player->playNext();
            break;
        case PulseWinRT::SmtcBtn_Previous:
            m_player->playPrevious();
            break;
        default:
            break;
    }
}
