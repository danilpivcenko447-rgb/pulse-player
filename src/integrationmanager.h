#pragma once

#include <QObject>
#include <QString>
#include <QLocalSocket>
#include <QNetworkAccessManager>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

class AudioPlayer;

/**
 * @brief Менеджер внешних интеграций:
 * 1. Discord Rich Presence (локальный IPC через Windows Named Pipe \\.\pipe\discord-ipc-0 без внешних библиотек)
 * 2. Скробблинг Last.fm / Libre.fm (AudioScrobbler 2.0 API с генерацией MD5 подписи)
 * 3. Скробблинг ListenBrainz (REST API v1 с аутентификацией по токену)
 * 
 * Все ключи и токены безопасно хранятся в пользовательских QSettings и не коммитятся в репозиторий.
 */
class IntegrationManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(AudioPlayer* player READ player WRITE setPlayer NOTIFY playerChanged)

    // Discord Rich Presence
    Q_PROPERTY(bool discordEnabled READ discordEnabled WRITE setDiscordEnabled NOTIFY discordEnabledChanged)
    Q_PROPERTY(bool discordConnected READ isDiscordConnected NOTIFY discordConnectedChanged)
    Q_PROPERTY(QString discordStatus READ discordStatus NOTIFY discordStatusChanged)
    Q_PROPERTY(QString discordClientId READ discordClientId WRITE setDiscordClientId NOTIFY discordClientIdChanged)
    Q_PROPERTY(bool discordShowFormat READ discordShowFormat WRITE setDiscordShowFormat NOTIFY discordShowFormatChanged)

    // Last.fm
    Q_PROPERTY(bool lastfmEnabled READ lastfmEnabled WRITE setLastfmEnabled NOTIFY lastfmEnabledChanged)
    Q_PROPERTY(QString lastfmApiKey READ lastfmApiKey WRITE setLastfmApiKey NOTIFY lastfmApiKeyChanged)
    Q_PROPERTY(QString lastfmSecret READ lastfmSecret WRITE setLastfmSecret NOTIFY lastfmSecretChanged)
    Q_PROPERTY(QString lastfmSessionKey READ lastfmSessionKey WRITE setLastfmSessionKey NOTIFY lastfmSessionKeyChanged)
    Q_PROPERTY(QString lastfmStatus READ lastfmStatus NOTIFY lastfmStatusChanged)

    // ListenBrainz
    Q_PROPERTY(bool listenbrainzEnabled READ listenbrainzEnabled WRITE setListenbrainzEnabled NOTIFY listenbrainzEnabledChanged)
    Q_PROPERTY(QString listenbrainzToken READ listenbrainzToken WRITE setListenbrainzToken NOTIFY listenbrainzTokenChanged)
    Q_PROPERTY(QString listenbrainzStatus READ listenbrainzStatus NOTIFY listenbrainzStatusChanged)

public:
    explicit IntegrationManager(QObject *parent = nullptr);
    ~IntegrationManager() override;

    AudioPlayer* player() const { return m_player; }
    void setPlayer(AudioPlayer *player);

    // Discord геттеры/сеттеры
    bool discordEnabled() const { return m_discordEnabled; }
    void setDiscordEnabled(bool enabled);
    bool isDiscordConnected() const { return m_discordConnected; }
    QString discordStatus() const { return m_discordStatus; }
    QString discordClientId() const { return m_discordClientId; }
    void setDiscordClientId(const QString &id);
    bool discordShowFormat() const { return m_discordShowFormat; }
    void setDiscordShowFormat(bool show);

    // Last.fm геттеры/сеттеры
    bool lastfmEnabled() const { return m_lastfmEnabled; }
    void setLastfmEnabled(bool enabled);
    QString lastfmApiKey() const { return m_lastfmApiKey; }
    void setLastfmApiKey(const QString &key);
    QString lastfmSecret() const { return m_lastfmSecret; }
    void setLastfmSecret(const QString &secret);
    QString lastfmSessionKey() const { return m_lastfmSessionKey; }
    void setLastfmSessionKey(const QString &sk);
    QString lastfmStatus() const { return m_lastfmStatus; }

    // ListenBrainz геттеры/сеттеры
    bool listenbrainzEnabled() const { return m_listenbrainzEnabled; }
    void setListenbrainzEnabled(bool enabled);
    QString listenbrainzToken() const { return m_listenbrainzToken; }
    void setListenbrainzToken(const QString &token);
    QString listenbrainzStatus() const { return m_listenbrainzStatus; }

    // Действия пользователя
    Q_INVOKABLE void reconnectDiscord();
    Q_INVOKABLE void testLastfmConnection();
    Q_INVOKABLE void testListenbrainzConnection();

signals:
    void playerChanged();
    void discordEnabledChanged();
    void discordConnectedChanged();
    void discordStatusChanged();
    void discordClientIdChanged();
    void discordShowFormatChanged();
    void lastfmEnabledChanged();
    void lastfmApiKeyChanged();
    void lastfmSecretChanged();
    void lastfmSessionKeyChanged();
    void lastfmStatusChanged();
    void listenbrainzEnabledChanged();
    void listenbrainzTokenChanged();
    void listenbrainzStatusChanged();

private slots:
    void onTrackChanged();
    void onPlaybackStateChanged();
    void onPositionChanged(qint64 position);
    void onDiscordSocketReadyRead();
    void onDiscordSocketConnected();
    void onDiscordSocketDisconnected();
    void tryConnectDiscord();

private:
    void loadSettings();
    void saveSettings();

    // Методы Discord IPC
    void updateDiscordPresence();
    void clearDiscordPresence();
    void sendDiscordPacket(int opcode, const QByteArray &jsonData);

    // Внутренние методы Last.fm
    void sendLastfmNowPlaying();
    void sendLastfmScrobble();
    QString generateLastfmSignature(const QMap<QString, QString> &params, const QString &secret);

    // Внутренние методы ListenBrainz
    void sendListenbrainzNowPlaying();
    void sendListenbrainzScrobble();

    AudioPlayer *m_player{nullptr};
    QNetworkAccessManager *m_networkManager{nullptr};

    // Discord IPC
    QLocalSocket *m_discordSocket{nullptr};
    QTimer *m_discordReconnectTimer{nullptr};
    bool m_discordEnabled{true};
    bool m_discordConnected{false};
    bool m_discordHandshakeDone{false};
    bool m_discordShowFormat{true};
    QString m_discordStatus{QStringLiteral("Отключено")};
    QString m_discordClientId{QStringLiteral("1543679166967193620")}; // ID совместимости Discord RPC
    int m_discordNonce{0};

    // Last.fm
    bool m_lastfmEnabled{false};
    QString m_lastfmApiKey;
    QString m_lastfmSecret;
    QString m_lastfmSessionKey;
    QString m_lastfmStatus{QStringLiteral("Не настроено")};

    // ListenBrainz
    bool m_listenbrainzEnabled{false};
    QString m_listenbrainzToken;
    QString m_listenbrainzStatus{QStringLiteral("Не настроено")};

    // Состояние текущего трека для скробблинга
    QString m_lastScrobbledFilePath;
    qint64 m_currentTrackStartSec{0};
    qint64 m_currentTrackDurationMs{0};
    bool m_scrobbleSentForCurrentTrack{false};
    bool m_nowPlayingSentForCurrentTrack{false};
};
