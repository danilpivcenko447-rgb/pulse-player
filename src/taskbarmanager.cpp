#include "taskbarmanager.h"
#include "audioplayer.h"

#include <QGuiApplication>
#include <QPainter>
#include <QImage>
#include <QTimer>
#include <QDebug>

#include <windows.h>
#include <shobjidl.h>

#ifndef MSGFLT_ALLOW
#define MSGFLT_ALLOW 1
#endif

constexpr int THUMB_BTN_PREV = 1001;
constexpr int THUMB_BTN_PLAY_PAUSE = 1002;
constexpr int THUMB_BTN_NEXT = 1003;

static HICON createHIcon(int type, int size)
{
    if (size <= 0) size = 20;

    QImage img(size, size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);

    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.setPen(Qt::NoPen);
    p.setBrush(QColor(245, 245, 250)); // чистый белый цвет пиктограммы

    const qreal s = size;
    const qreal pad = s * 0.22;
    const qreal innerH = s - pad * 2.0;
    const qreal center = s / 2.0;

    if (type == 1) { // Prev (полоса + треугольник влево)
        const qreal barW = qMax(2.0, s * 0.12);
        p.drawRoundedRect(QRectF(pad, pad, barW, innerH), 1.0, 1.0);
        QPolygonF tri;
        tri << QPointF(pad + barW + s * 0.08, center)
            << QPointF(s - pad, pad)
            << QPointF(s - pad, s - pad);
        p.drawPolygon(tri);
    } else if (type == 2) { // Play (треугольник вправо)
        QPolygonF tri;
        tri << QPointF(pad + s * 0.08, pad)
            << QPointF(pad + s * 0.08, s - pad)
            << QPointF(s - pad + s * 0.04, center);
        p.drawPolygon(tri);
    } else if (type == 3) { // Pause (две вертикальные черты)
        const qreal barW = qMax(2.0, s * 0.15);
        const qreal gap = s * 0.14;
        const qreal x1 = center - gap / 2.0 - barW;
        const qreal x2 = center + gap / 2.0;
        p.drawRoundedRect(QRectF(x1, pad, barW, innerH), 1.0, 1.0);
        p.drawRoundedRect(QRectF(x2, pad, barW, innerH), 1.0, 1.0);
    } else if (type == 4) { // Next (треугольник вправо + полоса)
        const qreal barW = qMax(2.0, s * 0.12);
        QPolygonF tri;
        tri << QPointF(pad, pad)
            << QPointF(pad, s - pad)
            << QPointF(s - pad - barW - s * 0.08, center);
        p.drawPolygon(tri);
        p.drawRoundedRect(QRectF(s - pad - barW, pad, barW, innerH), 1.0, 1.0);
    }
    p.end();

    // Создаем 32-битный DIB растр с альфа-каналом для Windows HICON
    BITMAPV5HEADER bi = {};
    bi.bV5Size = sizeof(BITMAPV5HEADER);
    bi.bV5Width = img.width();
    bi.bV5Height = -img.height(); // top-down
    bi.bV5Planes = 1;
    bi.bV5BitCount = 32;
    bi.bV5Compression = BI_BITFIELDS;
    bi.bV5RedMask   = 0x00FF0000;
    bi.bV5GreenMask = 0x0000FF00;
    bi.bV5BlueMask  = 0x000000FF;
    bi.bV5AlphaMask = 0xFF000000;

    HDC hdc = GetDC(NULL);
    void *bits = nullptr;
    HBITMAP hBitmap = CreateDIBSection(hdc, (BITMAPINFO*)&bi, DIB_RGB_COLORS, &bits, NULL, 0);

    // Маска должна быть 1-bpp с нулевыми байтами (для 32-битного ARGB DIB с альфа-каналом)
    const int maskPitch = ((img.width() + 15) / 16) * 2;
    QByteArray maskData(maskPitch * img.height(), 0);
    HBITMAP hMonoBitmap = CreateBitmap(img.width(), img.height(), 1, 1, maskData.constData());
    ReleaseDC(NULL, hdc);

    if (!hBitmap || !bits) {
        if (hBitmap) DeleteObject(hBitmap);
        if (hMonoBitmap) DeleteObject(hMonoBitmap);
        return NULL;
    }

    // Сохраняем Format_ARGB32_Premultiplied — именно это ожидает Windows GDI/DWM
    memcpy(bits, img.constBits(), img.sizeInBytes());

    ICONINFO ii = {};
    ii.fIcon = TRUE;
    ii.hbmColor = hBitmap;
    ii.hbmMask = hMonoBitmap;

    HICON hIcon = CreateIconIndirect(&ii);
    DeleteObject(hBitmap);
    DeleteObject(hMonoBitmap);
    return hIcon;
}

TaskbarManager::TaskbarManager(QObject *parent)
    : QObject(parent)
{
    QSettings settings;
    m_enabled = settings.value(QStringLiteral("taskbar/thumbnailsEnabled"), true).toBool();

    m_taskbarCreatedMsg = RegisterWindowMessageW(L"TaskbarButtonCreated");
    qApp->installNativeEventFilter(this);
}

TaskbarManager::~TaskbarManager()
{
    qApp->removeNativeEventFilter(this);
    destroyIcons();

    if (m_taskbarList) {
        m_taskbarList->Release();
        m_taskbarList = nullptr;
    }
}

void TaskbarManager::setPlayer(AudioPlayer *player)
{
    if (m_player == player) return;

    if (m_player) {
        disconnect(m_player, nullptr, this, nullptr);
    }

    m_player = player;

    if (m_player) {
        connect(m_player, &AudioPlayer::isPlayingChanged, this, &TaskbarManager::updateButtons);
        connect(m_player, &AudioPlayer::hasTrackChanged, this, &TaskbarManager::updateButtons);
        connect(m_player, &AudioPlayer::queueCountChanged, this, &TaskbarManager::updateButtons);

        connect(m_player, &AudioPlayer::positionChanged, this, &TaskbarManager::updateProgress);
        connect(m_player, &AudioPlayer::durationChanged, this, &TaskbarManager::updateProgress);
        connect(m_player, &AudioPlayer::isPlayingChanged, this, &TaskbarManager::updateProgress);
    }

    m_lastProgressState = -1;
    m_lastProgressSec = -1;
    emit playerChanged();
    updateButtons();
    updateProgress();
}

void TaskbarManager::setWindow(QQuickWindow *window)
{
    if (m_window == window) return;

    if (m_window) {
        disconnect(m_window, nullptr, this, nullptr);
    }

    m_window = window;

    if (m_window) {
        connect(m_window, &QQuickWindow::visibleChanged, this, [this]() {
            if (m_window && m_window->isVisible()) {
                initTaskbar();
            }
        });

        if (m_window->isVisible()) {
            initTaskbar();
        }
    }

    emit windowChanged();
}

void TaskbarManager::setEnabled(bool enabled)
{
    if (m_enabled == enabled) return;
    m_enabled = enabled;

    QSettings settings;
    settings.setValue(QStringLiteral("taskbar/thumbnailsEnabled"), m_enabled);

    m_lastProgressState = -1;
    m_lastProgressSec = -1;
    emit enabledChanged();
    updateButtons();
    updateProgress();
}

void TaskbarManager::createIcons()
{
    destroyIcons();

    int iconSize = GetSystemMetrics(SM_CXSMICON);
    if (iconSize <= 0) iconSize = 20;

    m_hIconPrev  = createHIcon(1, iconSize);
    m_hIconPlay  = createHIcon(2, iconSize);
    m_hIconPause = createHIcon(3, iconSize);
    m_hIconNext  = createHIcon(4, iconSize);
}

void TaskbarManager::destroyIcons()
{
    if (m_hIconPrev)  { DestroyIcon((HICON)m_hIconPrev);  m_hIconPrev = nullptr; }
    if (m_hIconPlay)  { DestroyIcon((HICON)m_hIconPlay);  m_hIconPlay = nullptr; }
    if (m_hIconPause) { DestroyIcon((HICON)m_hIconPause); m_hIconPause = nullptr; }
    if (m_hIconNext)  { DestroyIcon((HICON)m_hIconNext);  m_hIconNext = nullptr; }
}

void TaskbarManager::initTaskbar()
{
    if (!m_window) return;

    HWND hwnd = reinterpret_cast<HWND>(m_window->winId());
    if (!hwnd) return;
    m_hwnd = hwnd;

    // Разрешаем системные сообщения панели задач через фильтр UIPI Windows
    typedef BOOL (WINAPI *ChangeWindowMessageFilterEx_t)(HWND, UINT, DWORD, PCHANGEFILTERSTRUCT);
    static auto pChangeFilter = reinterpret_cast<ChangeWindowMessageFilterEx_t>(reinterpret_cast<void*>(GetProcAddress(GetModuleHandleW(L"user32.dll"), "ChangeWindowMessageFilterEx")));
    if (pChangeFilter) {
        pChangeFilter(hwnd, WM_COMMAND, MSGFLT_ALLOW, NULL);
        if (m_taskbarCreatedMsg) {
            pChangeFilter(hwnd, m_taskbarCreatedMsg, MSGFLT_ALLOW, NULL);
        }
    }

    if (!m_taskbarList) {
        HRESULT hr = CoCreateInstance(CLSID_TaskbarList, NULL, CLSCTX_INPROC_SERVER,
                                      IID_ITaskbarList3, reinterpret_cast<void**>(&m_taskbarList));
        if (SUCCEEDED(hr) && m_taskbarList) {
            m_taskbarList->HrInit();
        }
    }

    createIcons();
    m_buttonsAdded = false;
    m_lastProgressState = -1;
    m_lastProgressSec = -1;
    updateButtons();
    updateProgress();

    // Запускаем отложенную повторную попытку добавления кнопок на случай,
    // если проводник Windows еще не успел зарегистрировать кнопку окна в панели задач
    QTimer::singleShot(500, this, [this]() {
        if (!m_buttonsAdded) {
            updateButtons();
        }
    });
    QTimer::singleShot(1500, this, [this]() {
        if (!m_buttonsAdded) {
            updateButtons();
        }
    });
}

void TaskbarManager::updateButtons()
{
    if (!m_taskbarList || !m_hwnd) return;

    HWND hwnd = reinterpret_cast<HWND>(m_hwnd);

    if (!m_enabled) {
        // Если кнопки отключены в настройках — скрываем кнопки в миниатюре
        if (m_buttonsAdded) {
            THUMBBUTTON buttons[3] = {};
            for (int i = 0; i < 3; ++i) {
                buttons[i].dwMask = THB_FLAGS;
                buttons[i].iId = THUMB_BTN_PREV + i;
                buttons[i].dwFlags = THBF_HIDDEN;
            }
            m_taskbarList->ThumbBarUpdateButtons(hwnd, 3, buttons);
        }
        return;
    }

    if (!m_hIconPrev || !m_hIconPlay || !m_hIconPause || !m_hIconNext) {
        createIcons();
    }

    const bool hasTrack = m_player && m_player->hasTrack();
    const bool isPlaying = m_player && m_player->isPlaying();
    const bool canPlay = hasTrack || (m_player && m_player->queueCount() > 0);

    THUMBBUTTON buttons[3] = {};

    // 1. Кнопка «Назад»
    buttons[0].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[0].iId = THUMB_BTN_PREV;
    buttons[0].hIcon = reinterpret_cast<HICON>(m_hIconPrev);
    wcscpy_s(buttons[0].szTip, L"Предыдущий трек");
    buttons[0].dwFlags = hasTrack ? THBF_ENABLED : THBF_DISABLED;

    // 2. Кнопка «Воспроизведение / Пауза»
    buttons[1].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[1].iId = THUMB_BTN_PLAY_PAUSE;
    buttons[1].hIcon = isPlaying ? reinterpret_cast<HICON>(m_hIconPause) : reinterpret_cast<HICON>(m_hIconPlay);
    wcscpy_s(buttons[1].szTip, isPlaying ? L"Пауза" : L"Воспроизвести");
    buttons[1].dwFlags = canPlay ? THBF_ENABLED : THBF_DISABLED;

    // 3. Кнопка «Вперёд»
    buttons[2].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[2].iId = THUMB_BTN_NEXT;
    buttons[2].hIcon = reinterpret_cast<HICON>(m_hIconNext);
    wcscpy_s(buttons[2].szTip, L"Следующий трек");
    buttons[2].dwFlags = hasTrack ? THBF_ENABLED : THBF_DISABLED;

    if (!m_buttonsAdded) {
        HRESULT hr = m_taskbarList->ThumbBarAddButtons(hwnd, 3, buttons);
        if (SUCCEEDED(hr)) {
            m_buttonsAdded = true;
        }
    } else {
        m_taskbarList->ThumbBarUpdateButtons(hwnd, 3, buttons);
    }
}

void TaskbarManager::updateProgress()
{
    if (!m_taskbarList || !m_hwnd) return;

    HWND hwnd = reinterpret_cast<HWND>(m_hwnd);

    if (!m_enabled || !m_player || !m_player->hasTrack() || m_player->duration() <= 0) {
        if (m_lastProgressState != TBPF_NOPROGRESS) {
            m_taskbarList->SetProgressState(hwnd, TBPF_NOPROGRESS);
            m_lastProgressState = TBPF_NOPROGRESS;
            m_lastProgressSec = -1;
        }
        return;
    }

    const bool isPlaying = m_player->isPlaying();
    const qint64 pos = m_player->position();
    const qint64 dur = m_player->duration();
    const int targetState = isPlaying ? TBPF_NORMAL : (pos > 0 ? TBPF_PAUSED : TBPF_NOPROGRESS);

    // 1. Обновляем состояние (TBPFLAG) только при РЕАЛЬНОМ изменении статуса (Normal / Paused / NoProgress).
    // Это исключает непрерывный спам сотен COM-сообщений в explorer.exe при каждом тике таймера (30 FPS).
    if (m_lastProgressState != targetState) {
        m_taskbarList->SetProgressState(hwnd, static_cast<TBPFLAG>(targetState));
        m_lastProgressState = targetState;
    }

    if (targetState == TBPF_NOPROGRESS) {
        m_lastProgressSec = -1;
        return;
    }

    // 2. Троттлинг значения: на кнопке панели задач достаточно посекундного обновления.
    // Вызываем SetProgressValue только при смене секунды (1 раз в секунду вместо 30-40 раз/сек).
    // Это устраняет лаги в explorer.exe и блокировку клавиши Win при запущенных полноэкранных играх.
    const qint64 currentSec = pos / 1000;
    if (currentSec != m_lastProgressSec) {
        m_lastProgressSec = currentSec;
        m_taskbarList->SetProgressValue(hwnd, static_cast<ULONGLONG>(pos), static_cast<ULONGLONG>(dur));
    }
}

void TaskbarManager::handleThumbButtonClick(int buttonId)
{
    if (!m_player) return;

    switch (buttonId) {
    case THUMB_BTN_PREV:
        m_player->playPrevious();
        break;
    case THUMB_BTN_PLAY_PAUSE:
        m_player->togglePlayPause();
        break;
    case THUMB_BTN_NEXT:
        m_player->playNext();
        break;
    default:
        break;
    }
}

bool TaskbarManager::nativeEventFilter(const QByteArray &eventType, void *message, qintptr *result)
{
    if (eventType == "windows_generic_MSG" || eventType == "windows_dispatcher_MSG") {
        MSG *msg = static_cast<MSG*>(message);

        if (m_hwnd && msg->hwnd == reinterpret_cast<HWND>(m_hwnd)) {
            if (msg->message == WM_COMMAND) {
                if (HIWORD(msg->wParam) == THBN_CLICKED) {
                    const int btnId = LOWORD(msg->wParam);
                    handleThumbButtonClick(btnId);
                    if (result) *result = 0;
                    return true;
                }
            } else if (msg->message == m_taskbarCreatedMsg) {
                // Проводник Windows перезапустился — кнопки нужно добавить повторно
                m_buttonsAdded = false;
                m_lastProgressState = -1;
                m_lastProgressSec = -1;
                updateButtons();
                updateProgress();
            }
        }
    }

    return false;
}
