#pragma once

#include <QObject>
#include <QQuickWindow>
#include <QtQml/qqmlregistration.h>

class AudioPlayer;

/**
 * @brief Интеграция с Windows 10/11 System Media Transport Controls (SMTC):
 * - Отображает текущий трек, исполнителя, альбом и статус воспроизведения
 *   в системной шторке громкости (Win+G / Win+A) и на экране блокировки.
 * - Обрабатывает аппаратные медиа-кнопки клавиатуры и Bluetooth-наушников
 *   (Play/Pause, Next, Previous, Stop) даже при свёрнутом окне.
 */
class WindowsSmtcManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(AudioPlayer* player READ player WRITE setPlayer NOTIFY playerChanged)
    Q_PROPERTY(QQuickWindow* window READ window WRITE setWindow NOTIFY windowChanged)

public:
    explicit WindowsSmtcManager(QObject *parent = nullptr);
    ~WindowsSmtcManager() override;

    AudioPlayer* player() const { return m_player; }
    void setPlayer(AudioPlayer *player);

    QQuickWindow* window() const { return m_window; }
    void setWindow(QQuickWindow *window);

signals:
    void playerChanged();
    void windowChanged();

private slots:
    void syncMetadata();
    void syncPlaybackState();

private:
    void initSmtc();
    void releaseSmtc();

    AudioPlayer *m_player{nullptr};
    QQuickWindow *m_window{nullptr};

    void *m_smtc{nullptr};
    void *m_updater{nullptr};
    void *m_musicProps{nullptr};
    void *m_buttonHandler{nullptr};
    quint64 m_buttonToken{0};
    bool m_initialized{false};
};
