#pragma once

#include <QObject>
#include <QTimer>
#include <QQuickWindow>
#include <QtQml/qqmlregistration.h>

class AudioPlayer;

/**
 * @brief Менеджер интеграции с Windows System Media Transport Controls (SMTC).
 *
 * IslandApp (Dynamic Island для Windows), медиакнопки на клавиатуре/мыши и
 * системный оверлей Windows Media определяют плеер через SMTC API.
 * Этот класс регистрирует Pulse в SMTC, отправляет метаданные трека,
 * статус воспроизведения, обложку и обрабатывает команды (Play / Pause / Next / Previous / Stop).
 */
class SmtcManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(AudioPlayer* player READ player WRITE setPlayer NOTIFY playerChanged)
    Q_PROPERTY(QQuickWindow* window READ window WRITE setWindow NOTIFY windowChanged)
    Q_PROPERTY(bool available READ isAvailable NOTIFY availableChanged)

public:
    explicit SmtcManager(QObject *parent = nullptr);
    ~SmtcManager() override;

    AudioPlayer* player() const { return m_player; }
    void setPlayer(AudioPlayer *player);

    QQuickWindow* window() const { return m_window; }
    void setWindow(QQuickWindow *window);

    void setWindowHandle(quintptr hwnd);

    bool isAvailable() const { return m_available; }

signals:
    void playerChanged();
    void windowChanged();
    void availableChanged();

public slots:
    void handleSmtcButton(int btn);

private slots:
    void onTrackChanged();
    void onPlaybackStateChanged();
    void onPositionChanged(qint64 position);
    void onDurationChanged(qint64 duration);

private:
    void initSmtc();
    void updateMetadata();
    void updatePlaybackStatus();
    void updateTimeline();

    AudioPlayer   *m_player   = nullptr;
    QQuickWindow  *m_window   = nullptr;
    quintptr       m_hwnd     = 0;
    bool           m_available = false;

    QString        m_lastCoverUrl;
    QTimer        *m_timelineThrottle = nullptr;
    QTimer        *m_metadataThrottle = nullptr;
    bool           m_timelineDirty    = false;

#ifdef Q_OS_WIN
    struct WinImpl;
    WinImpl *m_win = nullptr;
    friend struct WinImpl;
#endif
};
