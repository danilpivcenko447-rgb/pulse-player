#pragma once

#include <QObject>
#include <QUrl>
#include <QString>
#include <QByteArray>
#include <QElapsedTimer>
#include <QTimer>
#include <QVariantAnimation>
#include <functional>
#include <QtQml/qqmlregistration.h>
#include "playbackqueue.h"
#include "audioequalizerdsp.h"
#include "audioresampler.h"
#include "wasapiexclusiveengine.h"
#include "dsddecoder.h"
#include <memory>
#include <atomic>
#include <array>
#include <deque>
#include <QMutex>
#include <QBuffer>
#include <QAudioFormat>
#include <QAudioDevice>

class QMediaPlayer;
class QAudioOutput;
class QMediaDevices;
class QAudioDevice;
class QThread;
class SilenceDetector;
class QAudioBufferOutput;
class QAudioSink;
class QAudioBuffer;

/**
 * @brief Класс управления воспроизведением аудио через QtMultimedia
 * и чтения тегов/обложек через TagLib.
 * Зарегистрирован в QML через макрос QML_ELEMENT.
 */
class AudioPlayer : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // Свойства воспроизведения
    Q_PROPERTY(bool isPlaying READ isPlaying NOTIFY isPlayingChanged)
    Q_PROPERTY(qint64 position READ position WRITE setPosition NOTIFY positionChanged)
    Q_PROPERTY(qint64 duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(float volume READ volume WRITE setVolume NOTIFY volumeChanged)
    Q_PROPERTY(qreal playbackRate READ playbackRate WRITE setPlaybackRate NOTIFY playbackRateChanged)
    Q_PROPERTY(bool skipSilence READ skipSilence WRITE setSkipSilence NOTIFY skipSilenceChanged)
    Q_PROPERTY(int crossfadeMs READ crossfadeMs WRITE setCrossfadeMs NOTIFY crossfadeMsChanged)
    Q_PROPERTY(bool skipCrossfadeSameAlbum READ skipCrossfadeSameAlbum WRITE setSkipCrossfadeSameAlbum NOTIFY skipCrossfadeSameAlbumChanged)
    Q_PROPERTY(int pauseFadeMs READ pauseFadeMs WRITE setPauseFadeMs NOTIFY pauseFadeMsChanged)
    Q_PROPERTY(int switchFadeMs READ switchFadeMs WRITE setSwitchFadeMs NOTIFY switchFadeMsChanged)
    Q_PROPERTY(QString positionText READ positionText NOTIFY positionChanged)
    Q_PROPERTY(QString durationText READ durationText NOTIFY durationChanged)
    Q_PROPERTY(bool hasTrack READ hasTrack NOTIFY hasTrackChanged)
    Q_PROPERTY(bool shuffle READ isShuffle WRITE setShuffle NOTIFY shuffleChanged)
    Q_PROPERTY(int repeatMode READ repeatMode WRITE setRepeatMode NOTIFY repeatModeChanged)
    Q_PROPERTY(QString currentFilePath READ currentFilePath NOTIFY currentFilePathChanged)
    Q_PROPERTY(bool isOnline READ isOnline NOTIFY currentFilePathChanged)
    Q_PROPERTY(bool isSpotifyTrack READ isSpotifyTrack NOTIFY isSpotifyTrackChanged)
    Q_PROPERTY(int queueIndex READ queueIndex NOTIFY queueIndexChanged)
    Q_PROPERTY(int queueCount READ queueCount NOTIFY queueCountChanged)
    Q_PROPERTY(QVariantList queueTracks READ queueTracks NOTIFY queueTracksChanged)
    Q_PROPERTY(QAbstractListModel* queueModel READ queueModel CONSTANT)

    // Свойства метаданных трека и обложки
    Q_PROPERTY(QString trackTitle READ trackTitle NOTIFY trackTitleChanged)
    Q_PROPERTY(QString artist READ artist NOTIFY artistChanged)
    Q_PROPERTY(QString album READ album NOTIFY albumChanged)
    Q_PROPERTY(QString coverArtUrl READ coverArtUrl NOTIFY coverArtUrlChanged)
    Q_PROPERTY(bool hasCover READ hasCover NOTIFY hasCoverChanged)
    Q_PROPERTY(QString vinylLabelUrl READ vinylLabelUrl NOTIFY vinylLabelUrlChanged)
    Q_PROPERTY(bool hasVinylLabel READ hasVinylLabel NOTIFY vinylLabelUrlChanged)
    Q_PROPERTY(bool autoDownloadVinylArt READ autoDownloadVinylArt WRITE setAutoDownloadVinylArt NOTIFY autoDownloadVinylArtChanged)
    Q_PROPERTY(int currentTrackRating READ currentTrackRating NOTIFY currentTrackRatingChanged)
    Q_PROPERTY(int currentTrackId READ currentTrackId NOTIFY currentTrackIdChanged)
    Q_PROPERTY(QString currentFormatInfo READ currentFormatInfo NOTIFY currentFormatInfoChanged)
    Q_PROPERTY(QString audioCodec READ audioCodec NOTIFY audioCodecChanged)
    Q_PROPERTY(bool isLossless READ isLossless NOTIFY audioCodecChanged)
    Q_PROPERTY(bool isHiRes READ isHiRes NOTIFY audioCodecChanged)
    Q_PROPERTY(int sampleRate READ sampleRate NOTIFY audioCodecChanged)
    Q_PROPERTY(int bitrate READ bitrate NOTIFY audioCodecChanged)
    Q_PROPERTY(int channels READ channels NOTIFY audioCodecChanged)
    Q_PROPERTY(bool hasReplayGain READ hasReplayGain NOTIFY replayGainChanged)
    Q_PROPERTY(double replayGainDb READ replayGainDb NOTIFY replayGainChanged)
    Q_PROPERTY(bool replayGainEnabled READ replayGainEnabled WRITE setReplayGainEnabled NOTIFY replayGainEnabledChanged)
    Q_PROPERTY(int replayGainMode READ replayGainMode WRITE setReplayGainMode NOTIFY replayGainModeChanged)
    Q_PROPERTY(double replayGainFallbackPreampDb READ replayGainFallbackPreampDb WRITE setReplayGainFallbackPreampDb NOTIFY replayGainFallbackPreampChanged)
    Q_PROPERTY(bool memoryPlayEnabled READ memoryPlayEnabled WRITE setMemoryPlayEnabled NOTIFY memoryPlayEnabledChanged)
    Q_PROPERTY(bool isMemoryLoaded READ isMemoryLoaded NOTIFY memoryPlayStatusChanged)
    Q_PROPERTY(double memoryBufferMb READ memoryBufferMb NOTIFY memoryPlayStatusChanged)

    // Таймер сна (Sleep Timer)
    Q_PROPERTY(bool isSleepTimerActive READ isSleepTimerActive NOTIFY sleepTimerChanged)
    Q_PROPERTY(int sleepTimerSecondsLeft READ sleepTimerSecondsLeft NOTIFY sleepTimerChanged)
    Q_PROPERTY(QString sleepTimerFormatted READ sleepTimerFormatted NOTIFY sleepTimerChanged)
    Q_PROPERTY(bool sleepTimerStopAfterTrack READ sleepTimerStopAfterTrack WRITE setSleepTimerStopAfterTrack NOTIFY sleepTimerChanged)

    // Поведение при закрытии окна
    Q_PROPERTY(bool closeToTray READ closeToTray WRITE setCloseToTray NOTIFY closeToTrayChanged)

    // Устройства вывода звука (Audio Output Devices) и WASAPI Exclusive
    Q_PROPERTY(QVariantList audioDevices READ audioDevices NOTIFY audioDevicesChanged)
    Q_PROPERTY(QString currentAudioDeviceName READ currentAudioDeviceName NOTIFY audioDeviceChanged)
    Q_PROPERTY(QString currentAudioDeviceId READ currentAudioDeviceId NOTIFY audioDeviceChanged)
    Q_PROPERTY(QString currentAudioDeviceIcon READ currentAudioDeviceIcon NOTIFY audioDeviceChanged)
    Q_PROPERTY(bool wasapiExclusive READ wasapiExclusive WRITE setWasapiExclusive NOTIFY wasapiExclusiveChanged)
    Q_PROPERTY(int wasapiBufferMs READ wasapiBufferMs WRITE setWasapiBufferMs NOTIFY wasapiBufferMsChanged)
    Q_PROPERTY(int outputSampleRate READ outputSampleRate WRITE setOutputSampleRate NOTIFY outputSampleRateChanged)
    Q_PROPERTY(int outputSampleFormat READ outputSampleFormat WRITE setOutputSampleFormat NOTIFY outputSampleFormatChanged)
    Q_PROPERTY(bool ditherEnabled READ ditherEnabled WRITE setDitherEnabled NOTIFY ditherEnabledChanged)
    Q_PROPERTY(int actualResampledRate READ actualResampledRate NOTIFY activeOutputModeTextChanged)
    Q_PROPERTY(QString activeOutputModeText READ activeOutputModeText NOTIFY activeOutputModeTextChanged)

    // Реакция на бит и аудио-визуализатор в реальном времени (IAudioMeterInformation)
    Q_PROPERTY(qreal audioLevel READ audioLevel NOTIFY audioLevelChanged)
    Q_PROPERTY(qreal beatLevel READ beatLevel NOTIFY beatLevelChanged)
    Q_PROPERTY(qreal audioLevelLeft READ audioLevelLeft NOTIFY audioLevelChanged)
    Q_PROPERTY(qreal audioLevelRight READ audioLevelRight NOTIFY audioLevelChanged)
    Q_PROPERTY(qreal audioPeakHoldLeft READ audioPeakHoldLeft NOTIFY audioLevelChanged)
    Q_PROPERTY(qreal audioPeakHoldRight READ audioPeakHoldRight NOTIFY audioLevelChanged)
    Q_PROPERTY(double truePeakDb READ truePeakDb NOTIFY audioLevelChanged)
    Q_PROPERTY(double truePeakHoldDb READ truePeakHoldDb NOTIFY audioLevelChanged)
    Q_PROPERTY(bool visualizerActive READ isVisualizerActive WRITE setVisualizerActive NOTIFY visualizerActiveChanged)
    Q_PROPERTY(bool windowMinimized READ isWindowMinimized WRITE setWindowMinimized NOTIFY windowMinimizedChanged)
    Q_PROPERTY(bool spectrumActive READ isSpectrumActive WRITE setSpectrumActive NOTIFY spectrumActiveChanged)
    Q_PROPERTY(QVariantList spectrumBands READ spectrumBands NOTIFY spectrumBandsChanged)
    Q_PROPERTY(double limiterReductionDb READ limiterReductionDb NOTIFY limiterReductionChanged)
    Q_PROPERTY(bool limiterEngaged READ isLimiterEngaged NOTIFY limiterReductionChanged)

public:
    explicit AudioPlayer(QObject *parent = nullptr);
    ~AudioPlayer() override;

    // Доступ к активному экземпляру плеера для безопасной разблокировки файла при записи тегов
    static AudioPlayer *activeInstance();
    bool runWithFileUnlocked(const QString &localFilePath, const std::function<bool()> &writer);

    bool isPlaying() const;
    qint64 position() const;
    qint64 duration() const;
    float volume() const;
    qreal playbackRate() const { return m_playbackRate; }
    void setPlaybackRate(qreal rate);
    Q_INVOKABLE void cyclePlaybackRate();
    bool skipSilence() const { return m_skipSilence; }
    void setSkipSilence(bool enabled);
    int crossfadeMs() const;
    void setCrossfadeMs(int ms);
    bool skipCrossfadeSameAlbum() const { return m_skipCrossfadeSameAlbum; }
    void setSkipCrossfadeSameAlbum(bool enabled);
    int pauseFadeMs() const { return m_pauseFadeMs; }
    void setPauseFadeMs(int ms);
    int switchFadeMs() const { return m_switchFadeMs; }
    void setSwitchFadeMs(int ms);
    QString positionText() const;
    QString durationText() const;
    bool hasTrack() const;
    bool isShuffle() const;
    void setShuffle(bool enabled);
    int repeatMode() const;
    void setRepeatMode(int mode);
    Q_INVOKABLE void cycleRepeatMode();
    PlaybackQueue* playbackQueue();
    QString currentFilePath() const;
    bool isOnline() const;
    bool isSpotifyTrack() const { return m_isSpotifyTrack; }
    void setIsSpotifyTrack(bool spotify);
    int queueIndex() const;
    int queueCount() const;
    QVariantList queueTracks() const;
    QAbstractListModel *queueModel() const;

    qreal audioLevel() const { return m_audioLevel; }
    qreal beatLevel() const { return m_beatLevel; }
    qreal audioLevelLeft() const { return m_audioLevelLeft; }
    qreal audioLevelRight() const { return m_audioLevelRight; }
    qreal audioPeakHoldLeft() const { return m_audioPeakHoldLeft; }
    qreal audioPeakHoldRight() const { return m_audioPeakHoldRight; }
    double truePeakDb() const { return m_truePeakDb; }
    double truePeakHoldDb() const { return m_truePeakHoldDb; }
    bool isVisualizerActive() const { return m_visualizerActive; }
    void setVisualizerActive(bool active);
    bool isWindowMinimized() const { return m_windowMinimized; }
    void setWindowMinimized(bool minimized);

    QString trackTitle() const;
    QString artist() const;
    QString album() const;
    QString coverArtUrl() const;
    bool hasCover() const;
    QString vinylLabelUrl() const { return m_vinylLabelUrl; }
    bool hasVinylLabel() const { return m_hasVinylLabel; }
    bool autoDownloadVinylArt() const;
    void setAutoDownloadVinylArt(bool enabled);
    Q_INVOKABLE void resetVinylArt();
    Q_INVOKABLE bool setCustomVinylArt(const QString &sourceImagePath);
    Q_INVOKABLE void searchVinylArt();
    Q_INVOKABLE void clearVinylCache();
    int currentTrackRating() const;
    int currentTrackId() const;
    QString currentFormatInfo() const;
    QString audioCodec() const { return m_audioCodec; }
    bool isLossless() const { return m_isLossless; }
    bool isHiRes() const { return m_isHiRes; }
    int sampleRate() const { return m_sampleRate; }
    int bitrate() const { return m_bitrate; }
    int channels() const { return m_channels; }
    bool hasReplayGain() const { return m_hasReplayGain; }
    double replayGainDb() const { return m_replayGainDb; }
    bool replayGainEnabled() const { return m_replayGainEnabled; }
    Q_INVOKABLE void setReplayGainEnabled(bool enabled);
    int replayGainMode() const { return m_replayGainMode; }
    Q_INVOKABLE void setReplayGainMode(int mode);
    double replayGainFallbackPreampDb() const { return m_replayGainFallbackPreampDb; }
    Q_INVOKABLE void setReplayGainFallbackPreampDb(double db);
    bool memoryPlayEnabled() const { return m_memoryPlayEnabled; }
    Q_INVOKABLE void setMemoryPlayEnabled(bool enabled);
    bool isMemoryLoaded() const { return m_isMemoryLoaded; }
    double memoryBufferMb() const { return m_memoryBufferMb; }

    // Таймер сна
    bool isSleepTimerActive() const { return m_sleepTimerRemainingSec > 0 || m_sleepTimerStopAfterTrack; }
    int sleepTimerSecondsLeft() const { return m_sleepTimerRemainingSec; }
    QString sleepTimerFormatted() const;
    bool sleepTimerStopAfterTrack() const { return m_sleepTimerStopAfterTrack; }
    Q_INVOKABLE void setSleepTimerStopAfterTrack(bool enabled);
    Q_INVOKABLE void startSleepTimer(int minutes);
    Q_INVOKABLE void cancelSleepTimer();

    // Поведение окна
    bool closeToTray() const { return m_closeToTray; }
    Q_INVOKABLE void setCloseToTray(bool enabled);

    // Управление кэшем обложек
    Q_INVOKABLE qint64 getCoverCacheSizeBytes() const;
    Q_INVOKABLE QString getCoverCacheSizeFormatted() const;
    Q_INVOKABLE bool clearCoverCache();

    Q_INVOKABLE void toggleLike();
    Q_INVOKABLE void toggleDislike();
    Q_INVOKABLE void setRating(int rating);
    Q_INVOKABLE void setTrackRating(int trackId, int rating);
    Q_INVOKABLE void setTrackRating(const QString &filePath, int rating);
    Q_INVOKABLE QString formatTime(qint64 milliseconds) const;
    Q_INVOKABLE void saveSession();
    Q_INVOKABLE void restoreSession();
    Q_INVOKABLE void quitApplication();
    Q_INVOKABLE bool deleteTrack(int trackId, bool deleteFileFromDisk = false);
    Q_INVOKABLE int handleDroppedUrls(const QList<QUrl> &urls, bool appendOnly = false);
    Q_INVOKABLE void playNextInQueue(const QVariantMap &track);
    Q_INVOKABLE void addToQueue(const QVariantMap &track);
    Q_INVOKABLE void showInExplorer(const QString &localFilePath);
    Q_INVOKABLE QUrl makeExportPngUrl(const QString &baseName) const;
    Q_INVOKABLE QString urlToLocalFile(const QUrl &url) const;
    Q_INVOKABLE QVariantMap getTrackProperties(const QString &localFilePath);
    Q_INVOKABLE bool updateTrackTags(const QString &localFilePath,
                                     const QString &newTitle,
                                     const QString &newArtist,
                                     const QString &newAlbum,
                                     int newYear,
                                     const QString &newGenre,
                                     int newTrackNumber);

public slots:
    // Открытие аудиофайла по URL
    void openFile(const QUrl &fileUrl);

    // Воспроизведение трека из библиотеки по локальному пути
    void playTrack(const QString &localFilePath);

    // Воспроизведение онлайн-потока (без сохранения на диск) с метаданными и текстом
    Q_INVOKABLE void playStream(const QUrl &streamUrl,
                                const QString &artist,
                                const QString &title,
                                const QString &album = QString(),
                                const QString &coverUrl = QString(),
                                int durationMs = 0);

    // Мгновенная подготовка UI и плеера к онлайн-треку (без задержки на резолв потока)
    void prepareForOnlineTrack(const QString &artist,
                               const QString &title,
                               const QString &album = QString(),
                               const QString &coverUrl = QString(),
                               int durationMs = 0);

    // Управление очередью воспроизведения
    void setQueue(const QVariantList &tracks, int startIndex = 0);
    void playQueueIndex(int index);
    void removeQueueIndex(int index);
    Q_INVOKABLE void moveQueueTrack(int from, int to);
    Q_INVOKABLE void moveQueueTrackNext(int index);
    Q_INVOKABLE void clearQueue();
    void playNext();
    void playPrevious();

    // Управление воспроизведением
    void play();
    void pause();
    Q_INVOKABLE void stop();
    void togglePlayPause();
    void toggleShuffle();
    Q_INVOKABLE void reshuffleQueue();

    // Управление позицией и громкостью
    void setPosition(qint64 position);
    void setVolume(float volume);
    Q_INVOKABLE void setPreampFactor(float factor);
    Q_INVOKABLE void updateEqualizer(bool enabled,
                                     double preampDb,
                                     const QVariantList &gains,
                                     double bassDb = 0.0,
                                     double trebleDb = 0.0,
                                     double balance = 0.0,
                                     bool mono = false);
    Q_INVOKABLE void updateAdvancedDsp(bool limiterEnabled,
                                       bool crossfeedEnabled,
                                       double crossfeedLevel,
                                       const QString &autoEqRaw,
                                       double autoEqPreampDb,
                                       bool loudnessEnabled = false,
                                       bool nightModeEnabled = false,
                                       double tubeWarmthLevel = 0.0,
                                       double subHarmonicLevel = 0.0);

    // Управление аудиоустройствами вывода
    QVariantList audioDevices() const;
    QString currentAudioDeviceName() const;
    QString currentAudioDeviceId() const;
    QString currentAudioDeviceIcon() const;
    Q_INVOKABLE void selectAudioDevice(const QString &deviceId);
    Q_INVOKABLE void selectDefaultAudioDevice();
    Q_INVOKABLE void refreshAudioDevices();

    bool wasapiExclusive() const;
    void setWasapiExclusive(bool enabled);
    int wasapiBufferMs() const;
    void setWasapiBufferMs(int ms);
    int outputSampleRate() const;
    void setOutputSampleRate(int sampleRate);
    int outputSampleFormat() const;
    void setOutputSampleFormat(int sampleFormat);
    bool ditherEnabled() const;
    void setDitherEnabled(bool enabled);
    int actualResampledRate() const;
    QString activeOutputModeText() const;

    bool isSpectrumActive() const { return m_spectrumActive.load(std::memory_order_acquire); }
    void setSpectrumActive(bool active);
    QVariantList spectrumBands() const;
    double limiterReductionDb() const { return m_limiterReductionDb; }
    bool isLimiterEngaged() const { return m_limiterReductionDb > 0.08; }

signals:
    void isPlayingChanged();
    void positionChanged(qint64 position);
    void durationChanged(qint64 duration);
    void volumeChanged(float volume);
    void playbackRateChanged();
    void skipSilenceChanged();
    void crossfadeMsChanged();
    void skipCrossfadeSameAlbumChanged();
    void pauseFadeMsChanged();
    void switchFadeMsChanged();
    void hasTrackChanged();
    void shuffleChanged();
    void repeatModeChanged();
    void currentFilePathChanged();
    void isSpotifyTrackChanged();
    void queueIndexChanged();
    void queueCountChanged();
    void queueTracksChanged();
    void trackFinished();

    void trackTitleChanged();
    void artistChanged();
    void albumChanged();
    void coverArtUrlChanged();
    void hasCoverChanged();
    void currentTrackRatingChanged();
    void currentTrackIdChanged();
    void currentFormatInfoChanged();
    void audioCodecChanged();
    void sleepTimerChanged();
    void closeToTrayChanged();
    void audioDevicesChanged();
    void audioDeviceChanged();
    void wasapiExclusiveChanged();
    void wasapiBufferMsChanged();
    void outputSampleRateChanged();
    void outputSampleFormatChanged();
    void ditherEnabledChanged();
    void activeOutputModeTextChanged();
    void audioLevelChanged();
    void beatLevelChanged();
    void visualizerActiveChanged();
    void windowMinimizedChanged();
    void spectrumActiveChanged();
    void spectrumBandsChanged();
    void limiterReductionChanged();
    void coverCacheCleared();
    void vinylLabelUrlChanged();
    void autoDownloadVinylArtChanged();
    void globalScanChanged();
    void replayGainChanged();
    void replayGainEnabledChanged();
    void replayGainModeChanged();
    void replayGainFallbackPreampChanged();
    void memoryPlayEnabledChanged();
    void memoryPlayStatusChanged();
    void trackPlaybackError(const QString &filePath, const QString &errorString);

private:
    // Чтение тегов и обложки через TagLib
    void readMetadata(const QString &localFilePath);

    // Применение отложенной сохраненной позиции сессии
    void applyPendingRestorePosition();

    // Расчет эффективной громкости с учетом ReplayGain и предусиления
    void updateEffectiveVolume();
    float effectiveVolume() const;
    void handlePlaybackFailure(const QString &filePath, const QString &errorString = QString());

    // Сброс и сохранение сессии прослушивания
    void flushCurrentPlaySession(bool isManualSkip);

    // Вспомогательный метод установки обложки из сырых байтов
    void setCoverArt(const QByteArray &data, QString mimeType);

    // Загрузка трека (с возможностью восстановить позицию без автовоспроизведения)
    void loadTrack(const QString &localFilePath, qint64 startPosition = 0, bool autoPlay = false);

    // Плавное изменение громкости (fade in / fade out / crossfade)
    void fadeVolume(float targetVolume, int durationMs, std::function<void()> onFinished = nullptr);

    QMediaPlayer *m_player{nullptr};
    QAudioOutput *m_audioOutput{nullptr};
    QMediaPlayer *m_standbyPlayer{nullptr};
    QAudioOutput *m_standbyAudioOutput{nullptr};
    QList<QMetaObject::Connection> m_playerConnections;

    // Цифровой эквалайзер DSP (Biquad IIR + выделенный аудиопоток вывода)
    AudioEqualizerDsp m_eqDsp;
    QAudioBufferOutput *m_audioBufferOutput{nullptr};
    QThread *m_eqWorkerThread{nullptr};
    QObject *m_eqWorkerObj{nullptr};
    std::unique_ptr<QAudioSink> m_eqAudioSink;
    QIODevice *m_eqSinkDevice{nullptr};
    QAudioFormat m_eqAudioSinkFormat;
    QByteArray m_eqSinkDeviceId;
    QByteArray m_eqPendingPcmData;
    bool m_workerNeedsFadeIn{true};
    int m_workerFadeInDoneFrames{0};
    int m_workerFadeInTotalFrames{0};
    std::vector<float> m_workerFadeScratch;
    QByteArray m_workerFadeBytes;
    QTimer *m_eqFlushTimer{nullptr};
    QAudioDevice m_eqConfiguredDevice;
    QMutex m_eqDeviceMutex;
    std::atomic<bool> m_eqFallbackBypass{false};
    std::atomic<bool> m_eqFirstBufferReceived{false};
    std::atomic<qint64> m_eqLastBufferTimeMs{0};
    QElapsedTimer m_eqLastSinkWriteTimer;
    QTimer *m_playbackWatchdogTimer{nullptr};
    qint64 m_watchdogLastPos{-1};
    int m_watchdogStallCount{0};
    int m_watchdogRecoveryCount{0};
    void checkPlaybackWatchdog();
    std::atomic<bool> m_eqCrossfadingFlag{false};
    std::atomic<bool> m_eqPlayingFlag{false};
    std::atomic<float> m_currentDspFadeVolume{0.7f};
    std::atomic<quint64> m_dspGeneration{0};
    quint64 m_workerDspGeneration{0};
    std::atomic<quint64> m_dspFlushGeneration{0};
    quint64 m_workerFlushGeneration{0};
    bool isDspOutputActive() const;
    bool shouldTapAudioOutput() const;
    void handleAudioBufferReceived(const QAudioBuffer &buffer);
    void flushPendingEqAudio();
    void flushWorkerBuffersOnly();
    void flushEqualizerBuffersOnly(bool synchronous = false);
    void resetWorkerAudioSink();
    void resetEqualizerBuffers();

    // WASAPI Exclusive (Bit-Perfect) и встроенный DSD-движок (.dsf / .dff)
    std::unique_ptr<WasapiExclusiveEngine> m_wasapiEngine;
    AudioResampler m_audioResampler;
    std::vector<float> m_resampleOutputScratch;
    DsdDecoder m_dsdDecoder;
    QTimer *m_dsdPumpTimer{nullptr};
    std::atomic<bool> m_wasapiExclusive{false};
    std::atomic<int> m_wasapiBufferMs{100};
    std::atomic<int> m_outputSampleRate{0};   // 0: Следовать треку, -1: Авто, >0: Фикс. Гц
    std::atomic<int> m_outputSampleFormat{0}; // 0: Авто, 1: 16 бит, 2: 24 бит, 3: 32 бит PCM, 4: Float32
    std::atomic<bool> m_ditherEnabled{true};
    std::atomic<int> m_actualResampledRate{0};
    bool m_isDsdTrack{false};
    bool m_dsdPlaying{false};
    bool m_dsdDopAttempted{false};
    bool m_dsdDopActive{false};
    QString m_activeOutputModeText;
    QAudioDevice m_wasapiEngineDevice;
    QAudioFormat m_wasapiEngineFormat;
    int m_wasapiEnginePrefFormat{0};
    QByteArray m_autoRateCachedDevId;
    int m_autoRateCachedIn{0};
    int m_autoRateCachedOut{0};
    QByteArray m_dsdPcmScratch;
    void setActiveOutputModeText(const QString &text);
    void pumpDsdAudio();
    void writeFloatBufferToWasapiOrSink(const QByteArray &pcmBytes, const QAudioFormat &fmt, const QAudioDevice &dev);

    // Двойной плеер для Gapless и Crossfade (Equal-Power Curve)
    QTimer *m_crossfadeTimer{nullptr};
    bool m_isCrossfading{false};
    bool m_standbyPreloaded{false};
    bool m_crossfadeHandoffDone{false};
    bool m_isTransitionHandoff{false};
    qint64 m_crossfadeElapsed{0};
    qint64 m_crossfadeDurationMs{0};
    QElapsedTimer m_crossfadeClock;
    QString m_standbyFilePath;
    QString m_standbyAlbum;
    int m_standbyQueueIndex{-1};
    float m_standbyReplayGainFactor{1.0f};
    bool m_skipCrossfadeSameAlbum{true};
    int m_pauseFadeMs{220};
    int m_switchFadeMs{160};
    int effectiveAutoCrossfadeMs() const;

    void setupActivePlayerConnections();
    void preloadNextTrack();
    void startCrossfade(qint64 durationMs);
    void performCrossfadeHandoff();
    void finishCrossfade();
    void performGaplessTransition();
    void cancelCrossfade();
    // Страховочный таймер DSP: если буферы QAudioBufferOutput не поступили за 600 мс, переключаемся на нативный QAudioOutput
    void armDspFallbackWatchdog();

    QString m_trackTitle;
    QString m_artist;
    QString m_album;
    QString m_coverArtUrl;
    QString m_currentFilePath;
    QString m_currentFormatInfo;
    QString m_audioCodec;
    bool m_isLossless{false};
    bool m_isHiRes{false};
    int m_sampleRate{0};
    int m_bitrate{0};
    int m_channels{0};
    qint64 m_tagDurationMs{0};
    bool m_hasCover{false};
    QString m_vinylLabelUrl;
    bool m_hasVinylLabel{false};
    bool m_hasTrack{false};

    // Трекинг прослушиваний и оценок
    int m_currentTrackId{0};
    int m_currentTrackRating{0};
    qint64 m_sessionStartedAtSec{0};
    qint64 m_realListenedMs{0};
    qint64 m_currentTrackDurationMs{0};
    QString m_playbackSource{QStringLiteral("library")};
    QElapsedTimer m_activePlayTimer;
    bool m_hasActivePlaySession{false};
    bool m_isRestoringSession{false};
    qint64 m_pendingRestorePosition{0};
    bool m_pendingAutoPlay{false};
    bool m_pendingAutoPlayStart{false};
    bool m_pendingFadeInOnReady{false};
    quint64 m_trackLoadSeq{0};
    bool m_wasPlayingBeforeQuit{false};
    bool m_isFadingToPause{false};
    bool m_isSwitchingTrack{false};
    // Сохраняем паузу при ручном переключении трека вперёд/назад в остановленном состоянии
    bool m_preservePausedOnTrackChange{false};
    bool m_isReleasingFileForWrite{false};
    quint64 m_manualSwitchGeneration{0};
    int m_consecutivePlaybackFailures{0};

    // Автоматический пропуск тишины (Skip Silence)
    void onSilenceDetected(const QString &filePath, qint64 startTrimMs, qint64 endTrimMs);
    void checkAndApplyStartSilenceTrim();

    SilenceDetector *m_silenceDetector{nullptr};
    qreal m_playbackRate{1.0};
    bool m_skipSilence{false};
    qint64 m_currentStartTrimMs{0};
    qint64 m_currentEndTrimMs{0};

    PlaybackQueue m_playbackQueue;

    // Плавный интерполяционный таймер воспроизведения для караоке и слайдеров
    QTimer *m_smoothPosTimer{nullptr};
    QElapsedTimer m_posElapsedTimer;
    qint64 m_lastReportedPos{0};

    float m_userVolume{0.7f};
    float m_preampFactor{1.0f};
    int m_crossfadeMs{0};
    QVariantAnimation m_fadeAnim;

    // Автоматическая нормализация громкости ReplayGain / EBU R128
    void recomputeReplayGainState();
    bool m_hasReplayGain{false};
    bool m_hasTrackRg{false};
    bool m_hasAlbumRg{false};
    double m_trackRgDb{0.0};
    double m_trackRgPeak{0.0};
    double m_albumRgDb{0.0};
    double m_albumRgPeak{0.0};
    double m_replayGainDb{0.0};
    float m_replayGainFactor{1.0f};
    bool m_replayGainEnabled{true};
    int m_replayGainMode{0}; // 0: По треку (Track), 1: По альбому (Album)
    double m_replayGainFallbackPreampDb{0.0};

    // Воспроизведение из оперативной памяти (Memory Play)
    bool m_memoryPlayEnabled{false};
    bool m_isMemoryLoaded{false};
    double m_memoryBufferMb{0.0};
    QByteArray m_memoryAudioBytes;
    QBuffer *m_memoryAudioBuffer{nullptr};

    // Таймер сна
    QTimer *m_sleepTimer{nullptr};
    int m_sleepTimerRemainingSec{0};
    bool m_sleepTimerStopAfterTrack{false};

    // Настройки окна
    bool m_closeToTray{true};
    bool m_isSpotifyTrack{false};

    // Устройства вывода звука
    void updateAudioDevicesList();
    QString detectDeviceIcon(const QString &description) const;
    QMediaDevices *m_mediaDevices{nullptr};
    QVariantList m_audioDevicesList;

    // Аудио-визуализация и детектор бита в реальном времени
    void updateAudioMeter();
    void releaseAudioMeter();
    void updateTimersState();
    void syncAudioBufferTap(bool wasTapping);
    void sampleBufferBeat(const QByteArray &pcmBytes, const QAudioFormat &fmt);
    void computeSpectrumFromPcm(const QByteArray &pcmBytes, const QAudioFormat &fmt);
    bool m_visualizerActive{false};
    bool m_windowMinimized{false};
    bool m_cleanShutdownFlag{false};
    std::atomic<bool> m_spectrumActive{false};
    std::atomic<bool> m_fftNeedsClear{false};
    static constexpr int kSpectrumBandCount = 32;
    static constexpr int kFftSize = 2048;
    std::array<float, kFftSize> m_fftRing{};
    int m_fftRingPos{0};
    QMutex m_fftQueueMutex;
    std::deque<std::array<float, kSpectrumBandCount>> m_fftQueue;
    std::array<float, kSpectrumBandCount> m_fftLastFrame{};
    std::array<double, kSpectrumBandCount> m_spectrumSmoothed{};
    QVariantList m_spectrumBandsVariant;
    double m_limiterReductionDb{0.0};

    // Кэшированные параметры расширенного DSP для реактивного пересчёта тонкомпенсации при изменении громкости
    bool m_cachedLimiterEnabled{true};
    bool m_cachedCrossfeedEnabled{false};
    double m_cachedCrossfeedLevel{0.35};
    QString m_cachedAutoEqRaw;
    double m_cachedAutoEqPreampDb{0.0};
    bool m_cachedLoudnessEnabled{false};
    bool m_cachedNightModeEnabled{false};
    double m_cachedTubeWarmthLevel{0.0};
    double m_cachedSubHarmonicLevel{0.0};
    std::vector<AudioEqualizerDsp::PeqBandSpec> m_cachedPeqSpecs;

    QTimer *m_meterTimer{nullptr};
    QList<void*> m_audioMeters;
    qreal m_audioLevel{0.0};
    qreal m_beatLevel{0.0};
    qreal m_audioLevelLeft{0.0};
    qreal m_audioLevelRight{0.0};
    qreal m_audioPeakHoldLeft{0.0};
    qreal m_audioPeakHoldRight{0.0};
    int m_peakHoldFramesLeft{0};
    int m_peakHoldFramesRight{0};
    double m_truePeakDb{-60.0};
    double m_truePeakHoldDb{-60.0};
    int m_truePeakHoldFrames{0};
    float m_energyAvg{0.05f};
    float m_energyVar{0.02f};
    float m_peakMax{0.20f};
    int m_beatCooldown{0};
    std::atomic<float> m_dspPeak{0.0f};
    std::atomic<float> m_dspPeakLeft{0.0f};
    std::atomic<float> m_dspPeakRight{0.0f};
    std::atomic<float> m_dspTruePeak{0.0f};
    std::atomic<float> m_dspBassPeak{0.0f};
    float m_dspBassLp{0.0f};

    // Отложенное асинхронное сохранение сессии (защита от лагов при быстром переключении треков)
    QTimer *m_saveSessionTimer{nullptr};
};
