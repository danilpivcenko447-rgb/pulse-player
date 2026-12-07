#ifndef SPOTIFYMANAGER_H
#define SPOTIFYMANAGER_H

#include <QObject>
#include <QString>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QTcpServer>
#include <QProcess>
#include <QPointer>
#include <QDateTime>
#include <QVariantList>
#include <QVariantMap>
#include <QSet>
#include <QtQml/qqmlregistration.h>

class MatchWorker;
class AudioPlayer;

/**
 * @brief Менеджер интеграции со Spotify (Web API и OAuth 2.0 PKCE)
 * 
 * Позволяет безопасно авторизоваться в Spotify через браузер без передачи паролей,
 * получать информацию о профиле (имя, аватар, тип подписки) и синхронизировать плейлисты.
 */
class SpotifyManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    friend class MatchWorker;

public:
    static SpotifyManager *instance();

    Q_PROPERTY(bool isConnected READ isConnected NOTIFY connectedChanged)
    Q_PROPERTY(bool isAuthenticating READ isAuthenticating NOTIFY authenticatingChanged)
    Q_PROPERTY(QString userName READ userName NOTIFY userChanged)
    Q_PROPERTY(QString userEmail READ userEmail NOTIFY userChanged)
    Q_PROPERTY(QString userAvatar READ userAvatar NOTIFY userChanged)
    Q_PROPERTY(bool isPremium READ isPremium NOTIFY userChanged)
    Q_PROPERTY(QVariantMap userProfile READ userProfile NOTIFY userChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusMessageChanged)
    Q_PROPERTY(QString clientId READ clientId WRITE setClientId NOTIFY clientIdChanged)
    Q_PROPERTY(QString redirectUri READ redirectUri CONSTANT)
    Q_PROPERTY(QVariantList playlists READ playlists NOTIFY playlistsChanged)
    Q_PROPERTY(bool isLoadingPlaylists READ isLoadingPlaylists NOTIFY loadingPlaylistsChanged)
    Q_PROPERTY(bool isImporting READ isImporting NOTIFY isImportingChanged)
    Q_PROPERTY(QString importStatus READ importStatus NOTIFY importStatusChanged)
    Q_PROPERTY(bool isLoadingUrl READ isLoadingUrl NOTIFY loadingUrlChanged)
    Q_PROPERTY(QVariantMap urlPlaylistInfo READ urlPlaylistInfo NOTIFY urlPlaylistInfoChanged)
    Q_PROPERTY(bool isDownloading READ isDownloading NOTIFY isDownloadingChanged)
    Q_PROPERTY(qreal downloadProgress READ downloadProgress NOTIFY downloadProgressChanged)
    Q_PROPERTY(QString downloadStatus READ downloadStatus NOTIFY downloadStatusChanged)
    Q_PROPERTY(int missingTracksCount READ missingTracksCount NOTIFY missingTracksChanged)
    Q_PROPERTY(int matchedTracksCount READ matchedTracksCount NOTIFY matchedTracksChanged)
    Q_PROPERTY(int currentDownloadIndex READ currentDownloadIndex NOTIFY downloadProgressChanged)
    Q_PROPERTY(int totalDownloadCount READ totalDownloadCount NOTIFY downloadProgressChanged)
    Q_PROPERTY(int lastImportedPlaylistId READ lastImportedPlaylistId NOTIFY lastImportedPlaylistIdChanged)
    Q_PROPERTY(int matchRevision READ matchRevision NOTIFY matchRevisionChanged)
    Q_PROPERTY(bool isSearching READ isSearching NOTIFY searchChanged)
    Q_PROPERTY(QString searchQuery READ searchQuery NOTIFY searchChanged)
    Q_PROPERTY(QVariantList searchTracks READ searchTracks NOTIFY searchChanged)
    Q_PROPERTY(QVariantList searchAlbums READ searchAlbums NOTIFY searchChanged)
    Q_PROPERTY(QVariantList searchPlaylists READ searchPlaylists NOTIFY searchChanged)
    Q_PROPERTY(bool isLoadingRecommendations READ isLoadingRecommendations NOTIFY recommendationsChanged)
    Q_PROPERTY(QVariantList recommendedAlbums READ recommendedAlbums NOTIFY recommendationsChanged)
    Q_PROPERTY(QVariantList recommendedPlaylists READ recommendedPlaylists NOTIFY recommendationsChanged)
    Q_PROPERTY(bool isResolvingStream READ isResolvingStream NOTIFY resolvingStreamChanged)
    Q_PROPERTY(QString resolvingTrackTitle READ resolvingTrackTitle NOTIFY resolvingStreamChanged)
    Q_PROPERTY(QVariantList likedTracks READ likedTracks NOTIFY likedTracksChanged)
    Q_PROPERTY(bool proxyEnabled READ proxyEnabled NOTIFY proxyChanged)
    Q_PROPERTY(QString proxyType READ proxyType NOTIFY proxyChanged)
    Q_PROPERTY(QString proxyHost READ proxyHost NOTIFY proxyChanged)
    Q_PROPERTY(int proxyPort READ proxyPort NOTIFY proxyChanged)
    Q_PROPERTY(QString proxyUsername READ proxyUsername NOTIFY proxyChanged)
    Q_PROPERTY(QString proxyPassword READ proxyPassword NOTIFY proxyChanged)
    Q_PROPERTY(bool proxyGlobal READ proxyGlobal NOTIFY proxyChanged)
    Q_PROPERTY(bool isTestingProxy READ isTestingProxy NOTIFY proxyTestChanged)
    Q_PROPERTY(QString proxyTestStatus READ proxyTestStatus NOTIFY proxyTestChanged)
    Q_PROPERTY(bool proxyTestOk READ proxyTestOk NOTIFY proxyTestChanged)

public:
    explicit SpotifyManager(QObject *parent = nullptr);
    ~SpotifyManager() override;

    bool isConnected() const { return m_isConnected; }
    bool isAuthenticating() const { return m_isAuthenticating; }
    QString userName() const { return m_userName; }
    QString userEmail() const { return m_userEmail; }
    QString userAvatar() const { return m_userAvatar; }
    bool isPremium() const { return m_isPremium; }
    QVariantMap userProfile() const;
    int matchRevision() const { return m_matchRevision; }
    QString statusMessage() const { return m_statusMessage; }
    QString clientId() const { return m_clientId; }
    void setClientId(const QString &id);
    QString redirectUri() const { return QStringLiteral("http://127.0.0.1:8888/callback"); }

    // Копирование и получение текста из буфера обмена системы
    Q_INVOKABLE void copyToClipboard(const QString &text);
    Q_INVOKABLE QString getClipboardText() const;

    QVariantList playlists() const { return m_playlists; }
    bool isLoadingPlaylists() const { return m_isLoadingPlaylists; }
    bool isImporting() const { return m_isImporting; }
    QString importStatus() const { return m_importStatus; }
    bool isLoadingUrl() const { return m_isLoadingUrl; }
    QVariantMap urlPlaylistInfo() const { return m_urlPlaylistInfo; }
    bool isDownloading() const { return m_isDownloading; }
    qreal downloadProgress() const { return m_downloadProgress; }
    QString downloadStatus() const { return m_downloadStatus; }
    int missingTracksCount() const { return m_missingTracksCount; }
    int matchedTracksCount() const { return m_matchedTracksCount; }
    int currentDownloadIndex() const { return m_currentDownloadIndex; }
    int totalDownloadCount() const { return m_totalDownloadCount; }
    int lastImportedPlaylistId() const { return m_lastImportedPlaylistId; }

    bool isSearching() const { return m_isSearching; }
    QString searchQuery() const { return m_searchQuery; }
    QVariantList searchTracks() const { return m_searchTracks; }
    QVariantList searchAlbums() const { return m_searchAlbums; }
    QVariantList searchPlaylists() const { return m_searchPlaylists; }

    bool isLoadingRecommendations() const { return m_isLoadingRecommendations; }
    QVariantList recommendedAlbums() const { return m_recommendedAlbums; }
    QVariantList recommendedPlaylists() const { return m_recommendedPlaylists; }

    bool isResolvingStream() const { return m_isResolvingStream; }
    QString resolvingTrackTitle() const { return m_resolvingTrackTitle; }
    QVariantList likedTracks() const { return m_likedTracks; }

    // Онлайн-прослушивание трека без скачивания (с подтягиванием текста через LRCLIB)
    Q_INVOKABLE void streamOnlineTrack(const QString &artist,
                                       const QString &title,
                                       const QString &coverUrl,
                                       const QString &album,
                                       int durationMs,
                                       AudioPlayer *player);

    // Поиск по Spotify (треки, альбомы, плейлисты)
    Q_INVOKABLE void searchSpotify(const QString &query);

    // Получение рекомендаций и свежих релизов
    Q_INVOKABLE void fetchRecommendations();

    // Открытие альбома по Spotify ID
    Q_INVOKABLE void openAlbumById(const QString &albumId, const QString &name = QString(), const QString &coverUrl = QString());

    // Открытие альбома из дискографии артиста (через поиск Spotify API с резервной загрузкой из Deezer)
    Q_INVOKABLE void openAlbumBySearch(const QString &albumTitle, const QString &artistName, const QString &coverUrl = QString(), qint64 deezerAlbumId = 0);

    // Удаление локального трека с диска и из медиатеки
    Q_INVOKABLE bool deleteLocalTrack(const QString &artist, const QString &title);

    // Загрузка предпросмотра плейлиста или альбома по публичной ссылке Spotify
    Q_INVOKABLE void fetchPlaylistFromUrl(const QString &urlOrId);

    // Импорт плейлиста по ссылке в локальную базу данных Pulse
    Q_INVOKABLE void importPlaylistByUrl(const QString &urlOrId, const QString &customName = QString());

    // Скачивание недостающих треков плейлиста в фоне
    Q_INVOKABLE void startDownloadMissingTracks(int targetPlaylistId = -1);

    // Скачивание отдельного трека в один клик
    Q_INVOKABLE void downloadSingleTrack(const QString &artist, const QString &title, const QString &coverUrl = QString(), const QString &album = QString());

    // Поиск локального трека по названию и артисту
    Q_INVOKABLE bool isTrackLocal(const QString &artist, const QString &title) const;
    Q_INVOKABLE int findLocalTrackId(const QString &artist, const QString &title) const;
    Q_INVOKABLE QString findLocalTrackPath(const QString &artist, const QString &title) const;

    // Отмена текущей загрузки
    Q_INVOKABLE void cancelDownload();

    // Проверка совпадений для текущего загруженного плейлиста
    Q_INVOKABLE void checkPlaylistMatches();

    // Очистка данных предпросмотра ссылки
    Q_INVOKABLE void clearUrlPreview();

    // Запуск процесса авторизации через браузер (OAuth2 + PKCE)
    Q_INVOKABLE void startLogin();

    // Отмена текущей попытки авторизации
    Q_INVOKABLE void cancelLogin();

    // Выход из аккаунта Spotify и очистка сохранённых токенов
    Q_INVOKABLE void logout();

    // Проверка сохранённой сессии при запуске плеера
    Q_INVOKABLE void checkSavedSession();

    // Получение списка плейлистов пользователя
    Q_INVOKABLE void fetchPlaylists();

    // Получение треков конкретного плейлиста Spotify
    Q_INVOKABLE void fetchPlaylistTracks(const QString &playlistId);

    // Импорт плейлиста из Spotify в локальную библиотеку Pulse
    Q_INVOKABLE void importPlaylist(const QString &playlistId, const QString &customName = QString());

    // Воспроизведение треков текущего Spotify плейлиста без переключения на старую очередь
    Q_INVOKABLE void playPlaylistTrack(int spotifyTrackIndex, AudioPlayer *player);
    Q_INVOKABLE void playAllPlaylistTracks(AudioPlayer *player, bool shuffle = false);
    Q_INVOKABLE void playSearchResultTrack(int searchTrackIndex, AudioPlayer *player);

    // Фоновое предзагрузка (кэширование прямого потока) следующего трека
    Q_INVOKABLE void prefetchTrackStream(const QString &artist, const QString &title);

    // Отмена текущего процесса получения аудиопотока
    void cancelOngoingStreamResolve();

    // Быстрый доступ к любимым трекам (Liked Songs) и плейлистам аккаунта без ввода ссылок
    Q_INVOKABLE void fetchLikedSongs();
    Q_INVOKABLE void openUserPlaylistById(const QString &playlistId, const QString &name = QString(), const QString &coverUrl = QString());
    Q_INVOKABLE bool isSpotifyTrackLiked(const QString &trackId, const QString &artist, const QString &title) const;
    Q_INVOKABLE void toggleSpotifyTrackLiked(const QString &trackId, const QString &artist, const QString &title, const QString &album = QString(), const QString &coverUrl = QString(), int durationMs = 0);
    Q_INVOKABLE void playAllLikedTracks(AudioPlayer *player, bool shuffle = false);
    Q_INVOKABLE void playLikedTrack(int index, AudioPlayer *player);

    // Открытие плейлиста или трека в приложении/на сайте Spotify
    Q_INVOKABLE void openSpotifyUrl(const QString &urlOrUri);

    // Получение текущего access token (с авто-обновлением при истечении)
    QString accessToken() const { return m_accessToken; }

    // Настройки встроенного SOCKS5/HTTP прокси для обхода регионального блока Spotify API
    bool proxyEnabled() const { return m_proxyEnabled; }
    QString proxyType() const { return m_proxyType; }
    QString proxyHost() const { return m_proxyHost; }
    int proxyPort() const { return m_proxyPort; }
    QString proxyUsername() const { return m_proxyUsername; }
    QString proxyPassword() const { return m_proxyPassword; }
    bool proxyGlobal() const { return m_proxyGlobal; }
    bool isTestingProxy() const { return m_isTestingProxy; }
    QString proxyTestStatus() const { return m_proxyTestStatus; }
    bool proxyTestOk() const { return m_proxyTestOk; }

    Q_INVOKABLE void configureProxy(bool enabled, const QString &type, const QString &host, int port,
                                      const QString &username = QString(), const QString &password = QString(),
                                      bool globalScope = false);
    Q_INVOKABLE void resetProxy();
    Q_INVOKABLE void testProxyConnection();

signals:
    void connectedChanged();
    void authenticatingChanged();
    void userChanged();
    void statusMessageChanged();
    void clientIdChanged();
    void playlistsChanged();
    void loadingPlaylistsChanged();
    void isImportingChanged();
    void importStatusChanged();
    void loadingUrlChanged();
    void urlPlaylistInfoChanged();
    void loginSuccess();
    void loginFailed(const QString &error);
    void playlistsLoaded(const QVariantList &playlists);
    void playlistTracksLoaded(const QString &playlistId, const QVariantList &tracks);
    void playlistImportFinished(int localPlaylistId, int matchedCount, int totalCount, const QString &playlistName);
    void playlistImportFailed(const QString &error);
    void playlistUrlLoaded(const QVariantMap &info);
    void playlistUrlError(const QString &error);
    void isDownloadingChanged();
    void downloadProgressChanged();
    void downloadStatusChanged();
    void missingTracksChanged();
    void matchedTracksChanged();
    void lastImportedPlaylistIdChanged();
    void matchRevisionChanged();
    void downloadFinished(int totalDownloaded, const QString &playlistName);
    void searchChanged();
    void recommendationsChanged();
    void resolvingStreamChanged();
    void likedTracksChanged();
    void proxyChanged();
    void proxyTestChanged();

private slots:
    void onNewHttpConnection();
    void onTokenReplyFinished(QNetworkReply *reply);
    void onProfileReplyFinished(QNetworkReply *reply);
    void onRefreshTokenFinished(QNetworkReply *reply);
    void onPlaylistsReplyFinished(QNetworkReply *reply);
    void onImportTracksReplyFinished(QNetworkReply *reply, const QString &playlistId, const QString &customName);
    void onDownloadProcessFinished(int exitCode, QProcess::ExitStatus exitStatus);
    void onDownloadProcessError(QProcess::ProcessError error);
    void onMatchWorkerFinished(int matched, const QList<QVariantMap> &missing,
                               const QHash<QString, int> &matchedIds,
                               const QHash<QString, QString> &matchedPaths);
    void onLikedSongsReplyFinished(QNetworkReply *reply, int offset = 0);
    void onSearchReplyFinished(QNetworkReply *reply, const QString &query);
    void onRecommendationsAlbumsReplyFinished(QNetworkReply *reply);
    void onRecommendationsPlaylistsReplyFinished(QNetworkReply *reply);

private:
    void setStatus(const QString &msg);
    void setAuthenticating(bool auth);
    void setConnected(bool conn);
    void setLoadingPlaylists(bool loading);
    void setIsImporting(bool importing, const QString &statusText = QString());
    void setLoadingUrl(bool loading);
    void fetchPlaylistEmbed(const QString &type, const QString &id,
                            const QString &fallbackName = QString(),
                            const QString &fallbackCover = QString());
    void fetchDeezerPlaylistFallback(const QString &playlistName,
                                     const QString &coverUrl,
                                     const QString &spotifyId);
    void resolveDirectCatalogStream(const QString &artist,
                                    const QString &title,
                                    const QString &coverUrl,
                                    const QString &album,
                                    int durationMs,
                                    AudioPlayer *player,
                                    const QString &key);

    // Генерация случайного PKCE verifier и SHA256 challenge
    void generatePkceCodes();

    // Обмен кода авторизации на Access и Refresh токены
    void exchangeCodeForTokens(const QString &code);

    // Обновление токена доступа через refresh_token
    void refreshAccessToken();

    // Запрос профиля текущего пользователя Spotify (/v1/me)
    void fetchUserProfile();

    // Загрузка страниц любимых треков и пакетная проверка лайков
    void fetchLikedSongsPage(int offset);
    void checkTracksLikedBatch(const QStringList &trackIds, const QList<QPair<QString, QString>> &artistTitles);

    // Сохранение и загрузка настроек
    void saveTokens();
    void loadTokens();
    void clearTokens();
    void loadProxySettings();
    void applyProxySettings();
    void applyProxyEnv(QProcess *proc) const;

    // Парсинг типа и идентификатора из ссылки Spotify
    bool parseSpotifyUrl(const QString &urlOrId, QString &outType, QString &outId) const;

    // Импорт распарсенных треков в базу данных плейлистов Pulse
    void importParsedTracks(const QString &playlistName, const QVariantList &tracks);

    // Запуск скачивания следующего трека из очереди
    void processNextDownload();
    void setDownloadProgress(qreal progress);
    void setDownloadStatus(const QString &status);

    QNetworkAccessManager m_nam;
    QTcpServer m_redirectServer;

    QProcess *m_downloadProcess{nullptr};
    bool m_isDownloading{false};
    qreal m_downloadProgress{0.0};
    QString m_downloadStatus;
    int m_missingTracksCount{0};
    int m_matchedTracksCount{0};
    int m_currentDownloadIndex{0};
    int m_totalDownloadCount{0};
    int m_downloadedSuccessCount{0};
    QString m_lastDownloadError;
    QVariantMap m_activeDownloadTrack;
    int m_lastImportedPlaylistId{0};
    int m_targetPlaylistId{0};
    QString m_targetPlaylistName;
    int m_matchRevision{0};
    QByteArray m_downloadStdout;

    // Генерация уникального ключа трека для быстрого кэша
    static QString makeTrackKey(const QString &artist, const QString &title);
    void fetchDeezerAlbumFallback(qint64 deezerAlbumId, const QString &albumTitle, const QString &artistName, const QString &coverUrl);

    // Кэш сопоставления Spotify треков с локальными треками (чтобы UI не сканировал базу при каждом рендере)
    mutable QHash<QString, int> m_matchedLocalTrackIds;
    mutable QHash<QString, QString> m_matchedLocalTrackPaths;

    QList<QVariantMap> m_downloadQueue;
    QList<QVariantMap> m_currentMissingTracks;

    bool m_isConnected = false;
    bool m_isAuthenticating = false;
    bool m_isPremium = false;
    bool m_isLoadingPlaylists = false;
    bool m_isImporting = false;
    bool m_isLoadingUrl = false;
    bool m_isSearching = false;
    bool m_isLoadingRecommendations = false;
    bool m_isResolvingStream = false;
    QString m_resolvingTrackTitle;
    QString m_activeResolvingKey;
    QPointer<QProcess> m_activeStreamProcess;
    QPointer<QProcess> m_activePrefetchProcess;
    QString m_pendingSearchQuery;
    bool m_pendingRecommendations = false;
    QHash<QString, QString> m_resolvedStreamUrls;

    QString m_userName;
    QString m_userEmail;
    QString m_userAvatar;
    QString m_statusMessage;
    QString m_importStatus;
    QString m_searchQuery;
    QVariantList m_playlists;
    QVariantMap m_urlPlaylistInfo;
    QVariantList m_searchTracks;
    QVariantList m_searchAlbums;
    QVariantList m_searchPlaylists;
    QVariantList m_recommendedAlbums;
    QVariantList m_recommendedPlaylists;
    QVariantList m_likedTracks;
    QSet<QString> m_likedTrackIds;
    QSet<QString> m_likedTrackKeys;

    // Spotify Client ID (по умолчанию открытый ключ для десктопного плеера)
    QString m_clientId;
    QString m_codeVerifier;
    QString m_codeChallenge;

    QString m_accessToken;
    QString m_refreshToken;
    QDateTime m_tokenExpiry;

    // Параметры пользовательского SOCKS5/HTTP прокси
    bool m_proxyEnabled = false;
    QString m_proxyType = QStringLiteral("socks5");
    QString m_proxyHost;
    int m_proxyPort = 10808;
    QString m_proxyUsername;
    QString m_proxyPassword;
    bool m_proxyGlobal = false;
    bool m_isTestingProxy = false;
    QString m_proxyTestStatus;
    bool m_proxyTestOk = false;

    const quint16 REDIRECT_PORT = 8888;
};

#endif // SPOTIFYMANAGER_H
