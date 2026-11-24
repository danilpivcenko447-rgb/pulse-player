#pragma once

#include <QObject>
#include <QAbstractNativeEventFilter>
#include <QQuickWindow>
#include <QSettings>
#include <QtQml/qqmlregistration.h>

class AudioPlayer;
struct ITaskbarList3;

/**
 * @brief Менеджер интеграции с панелью задач Windows 10/11 (Taskbar Thumbnails)
 * через интерфейс Windows API ITaskbarList3:
 * 1. Интерактивные мини-кнопки управления («Предыдущий трек», «Пауза/Воспроизведение»,
 *    «Следующий трек») прямо во всплывающей миниатюре превью окна Pulse.
 * 2. Отображение прогресса текущего трека на самой кнопке приложения в панели задач
 *    (зелёный индикатор при воспроизведении, жёлтый при паузе).
 * 3. Поддержка перезапуска проводника Windows Explorer (автоматическое восстановление кнопок).
 */
class TaskbarManager : public QObject, public QAbstractNativeEventFilter
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(AudioPlayer* player READ player WRITE setPlayer NOTIFY playerChanged)
    Q_PROPERTY(QQuickWindow* window READ window WRITE setWindow NOTIFY windowChanged)
    Q_PROPERTY(bool enabled READ isEnabled WRITE setEnabled NOTIFY enabledChanged)

public:
    explicit TaskbarManager(QObject *parent = nullptr);
    ~TaskbarManager() override;

    AudioPlayer* player() const { return m_player; }
    void setPlayer(AudioPlayer *player);

    QQuickWindow* window() const { return m_window; }
    void setWindow(QQuickWindow *window);

    bool isEnabled() const { return m_enabled; }
    void setEnabled(bool enabled);

signals:
    void playerChanged();
    void windowChanged();
    void enabledChanged();

protected:
    bool nativeEventFilter(const QByteArray &eventType, void *message, qintptr *result) override;

private slots:
    void updateButtons();
    void updateProgress();

private:
    void initTaskbar();
    void createIcons();
    void destroyIcons();
    void handleThumbButtonClick(int buttonId);

    AudioPlayer *m_player = nullptr;
    QQuickWindow *m_window = nullptr;
    bool m_enabled = true;

    ITaskbarList3 *m_taskbarList = nullptr;
    void *m_hwnd = nullptr; // HWND
    uint m_taskbarCreatedMsg = 0;
    bool m_buttonsAdded = false;

    void *m_hIconPrev = nullptr;  // HICON
    void *m_hIconPlay = nullptr;  // HICON
    void *m_hIconPause = nullptr; // HICON
    void *m_hIconNext = nullptr;  // HICON

    int m_lastProgressState = -1;  // Кэш состояния индикатора (TBPFLAG) во избежание спама в explorer.exe
    qint64 m_lastProgressSec = -1; // Кэш секунды трека для посекундного троттлинга SetProgressValue
};
