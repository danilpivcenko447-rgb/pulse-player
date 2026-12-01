#include "audioplayer.h"
#include "databasemanager.h"
#include "lyricsmanager.h"
#include "silencedetector.h"
#include "vinylartmanager.h"
#include "spotifymanager.h"

#include <QMediaPlayer>
#include <QAudioOutput>
#include <QAudioSink>
#include <QAudioBufferOutput>
#include <QAudioBuffer>
#include <QMediaDevices>
#include <QAudioDevice>
#include <QFileInfo>
#include <QFile>
#include <QSaveFile>
#include <QDir>
#include <QRegularExpression>
#include <QRandomGenerator>
#include <QSettings>
#include <QStandardPaths>
#include <QThreadPool>
#include <QDateTime>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <QCoreApplication>
#include <QTimer>
#include <QThread>
#include <QMetaObject>
#include <QProcess>

// Заголовочные файлы TagLib для извлечения тегов и метаданных
#include <tag.h>
#include <fileref.h>
#include <mpegfile.h>
#include <id3v2tag.h>
#include <attachedpictureframe.h>
#include <flacfile.h>
#include <flacpicture.h>
#include <vorbisfile.h>
#include <opusfile.h>
#include <xiphcomment.h>
#include <wavfile.h>
#include <aifffile.h>
#include <mp4file.h>
#include <mp4tag.h>
#include <mp4coverart.h>
#include <apefile.h>
#include <apetag.h>
#include <wavpackfile.h>
#include <mpcfile.h>
#include <asffile.h>
#include <asfpicture.h>
#include <tpropertymap.h>
#include <cmath>

#ifdef Q_OS_WIN
#include <windows.h>
#include <mmdeviceapi.h>

// В MinGW endpointvolume.h содержит только forward-объявление IAudioMeterInformation,
// поэтому объявляем стандартный COM-интерфейс и его IID напрямую
static const IID kIID_IAudioMeterInformation = {
    0xC02216F6, 0x8C67, 0x4B5B, { 0x9D, 0x00, 0xD0, 0x08, 0xE7, 0x3E, 0x00, 0x64 }
};

struct PulseAudioMeterInformation : public IUnknown
{
    virtual HRESULT STDMETHODCALLTYPE GetPeakValue(float *pfPeak) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetMeteringChannelCount(UINT *pnChannelCount) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetChannelsPeakValues(UINT32 u32ChannelCount, float *afPeakValues) = 0;
    virtual HRESULT STDMETHODCALLTYPE QueryHardwareSupport(DWORD *pdwHardwareSupportMask) = 0;
};
#endif

namespace {
AudioPlayer *s_activeAudioPlayer = nullptr;
}

AudioPlayer *AudioPlayer::activeInstance()
{
    return s_activeAudioPlayer;
}

AudioPlayer::AudioPlayer(QObject *parent)
    : QObject(parent)
    , m_player(new QMediaPlayer(this))
    , m_audioOutput(new QAudioOutput(this))
    , m_standbyPlayer(new QMediaPlayer(this))
    , m_standbyAudioOutput(new QAudioOutput(this))
{
    s_activeAudioPlayer = this;
    LyricsManager::setFileUnlockHandler([](const QString &path, const std::function<bool()> &writer) {
        AudioPlayer *active = AudioPlayer::activeInstance();
        return active ? active->runWithFileUnlocked(path, writer) : (writer ? writer() : false);
    });
    // Привязываем аудиовыход к обоим плеерам (активному и фоновому для бесшовного перехода)
    m_player->setAudioOutput(m_audioOutput);
    m_standbyPlayer->setAudioOutput(m_standbyAudioOutput);
    m_standbyAudioOutput->setVolume(0.0f);

    // Захват декодированного PCM-потока и обработка DSP в отдельном аудиопотоке,
    // чтобы анимации интерфейса и ползунки не вызывали джиттер/щелчки QAudioSink
    m_eqWorkerThread = new QThread(this);
    m_eqWorkerObj = new QObject();
    m_eqWorkerObj->moveToThread(m_eqWorkerThread);
    connect(m_eqWorkerThread, &QThread::finished, m_eqWorkerObj, &QObject::deleteLater);

    m_eqFlushTimer = new QTimer();
    m_eqFlushTimer->setInterval(10);
    m_eqFlushTimer->moveToThread(m_eqWorkerThread);
    connect(m_eqFlushTimer, &QTimer::timeout, m_eqWorkerObj, [this]() {
        flushPendingEqAudio();
    }, Qt::DirectConnection);
    connect(m_eqWorkerThread, &QThread::finished, m_eqFlushTimer, &QTimer::deleteLater);

    m_eqWorkerThread->start(QThread::HighPriority);

    // Инициализация движка прямого вывода WASAPI Exclusive и таймера подкачки DSD
    m_wasapiEngine = std::make_unique<WasapiExclusiveEngine>();
    m_dsdPumpTimer = new QTimer(this);
    m_dsdPumpTimer->setInterval(15);
    connect(m_dsdPumpTimer, &QTimer::timeout, this, &AudioPlayer::pumpDsdAudio);

    // Сторожевой таймер зависаний аудиопотока / буферов DSP (автовосстановление без перемотки вручную)
    m_playbackWatchdogTimer = new QTimer(this);
    m_playbackWatchdogTimer->setInterval(1000);
    connect(m_playbackWatchdogTimer, &QTimer::timeout, this, &AudioPlayer::checkPlaybackWatchdog);

    m_audioBufferOutput = new QAudioBufferOutput(this);
    // Подключаем захват буферов при активном EQ или WASAPI Exclusive
    m_player->setAudioBufferOutput(nullptr);
    connect(m_audioBufferOutput, &QAudioBufferOutput::audioBufferReceived,
            m_eqWorkerObj, [this](const QAudioBuffer &buffer) {
                handleAudioBufferReceived(buffer);
            }, Qt::QueuedConnection);

    // Восстанавливаем сохранённый уровень громкости и настройки WASAPI Exclusive из QSettings
    QSettings settings;
    const float savedVolume = settings.value(QStringLiteral("audio/volume"), 0.7f).toFloat();
    m_userVolume = qBound(0.0f, savedVolume, 1.0f);
    m_currentDspFadeVolume.store(m_userVolume, std::memory_order_relaxed);
    m_wasapiBufferMs.store(qBound(25, settings.value(QStringLiteral("audio/wasapiBufferMs"), 100).toInt(), 500),
                           std::memory_order_relaxed);
    m_wasapiExclusive.store(settings.value(QStringLiteral("audio/wasapiExclusive"), false).toBool(),
                            std::memory_order_relaxed);
    if (m_wasapiExclusive.load(std::memory_order_relaxed)) {
        m_player->setAudioBufferOutput(m_audioBufferOutput);
    }

    // Инициализация мониторинга устройств вывода звука
    m_mediaDevices = new QMediaDevices(this);
    connect(m_mediaDevices, &QMediaDevices::audioOutputsChanged, this, &AudioPlayer::updateAudioDevicesList);

    // Восстановление выбранного аудиоустройства из QSettings
    {
        QMutexLocker devLock(&m_eqDeviceMutex);
        m_eqConfiguredDevice = m_audioOutput->device();
    }
    const QString savedDeviceId = settings.value(QStringLiteral("audio/outputDeviceId"), QString()).toString();
    if (!savedDeviceId.isEmpty()) {
        const auto outputs = QMediaDevices::audioOutputs();
        for (const auto &dev : outputs) {
            if (QString::fromLatin1(dev.id().toHex()) == savedDeviceId) {
                m_audioOutput->setDevice(dev);
                m_standbyAudioOutput->setDevice(dev);
                {
                    QMutexLocker devLock(&m_eqDeviceMutex);
                    m_eqConfiguredDevice = dev;
                }
                break;
            }
        }
    }
    updateAudioDevicesList();
    m_crossfadeMs = settings.value(QStringLiteral("audio/crossfadeMs"), 0).toInt();
    m_replayGainEnabled = settings.value(QStringLiteral("audio/replayGainEnabled"), true).toBool();
    m_closeToTray = settings.value(QStringLiteral("window/closeToTray"), true).toBool();
    m_playbackRate = qBound(0.5, settings.value(QStringLiteral("audio/playbackRate"), 1.0).toDouble(), 2.0);
    m_skipSilence = settings.value(QStringLiteral("audio/skipSilence"), false).toBool();
    m_player->setPlaybackRate(m_playbackRate);
    m_standbyPlayer->setPlaybackRate(m_playbackRate);

    // Высокоточный таймер (~60 Гц) для плавного кроссфейда равной мощности (Equal-Power)
    m_crossfadeTimer = new QTimer(this);
    m_crossfadeTimer->setInterval(16);
    connect(m_crossfadeTimer, &QTimer::timeout, this, [this]() {
        if (!m_isCrossfading || m_crossfadeDurationMs <= 0) {
            m_crossfadeTimer->stop();
            return;
        }

        const qint64 elapsed = m_crossfadeClock.isValid()
            ? m_crossfadeClock.elapsed()
            : (m_crossfadeElapsed += m_crossfadeTimer->interval());
        m_crossfadeElapsed = elapsed;
        const double progress = qBound(0.0, static_cast<double>(elapsed) / static_cast<double>(m_crossfadeDurationMs), 1.0);

        // Кривая равной мощности (Equal-power crossfade curve: cos / sin)
        const double angle = progress * (3.14159265358979323846 / 2.0);
        const double outGain = std::cos(angle);
        const double inGain = std::sin(angle);

        const float activeTarget = effectiveVolume();
        const float standbyGain = m_replayGainEnabled ? m_standbyReplayGainFactor : 1.0f;
        const float standbyTarget = qBound(0.0f, m_userVolume * m_preampFactor * standbyGain, 1.0f);

        if (m_audioOutput) {
            m_audioOutput->setVolume(static_cast<float>(activeTarget * outGain));
        }
        if (m_standbyAudioOutput) {
            m_standbyAudioOutput->setVolume(static_cast<float>(standbyTarget * inGain));
        }

        // Handoff на середине перехода (50% времени):
        // Очередь, метаданные, обложка и уведомления переключаются на incoming трек
        if (progress >= 0.5 && !m_crossfadeHandoffDone) {
            m_crossfadeHandoffDone = true;
            performCrossfadeHandoff();
        }

        // Завершение перехода: роли плееров меняются, исходящий плеер останавливается
        if (progress >= 1.0) {
            m_crossfadeTimer->stop();
            finishCrossfade();
        }
    });

    // Модуль обнаружения начальной и конечной тишины в треках
    m_silenceDetector = new SilenceDetector(this);
    connect(m_silenceDetector, &SilenceDetector::silenceDetected, this, &AudioPlayer::onSilenceDetected);

    updateEffectiveVolume();

    // Плавный таймер обновления прогресса для караоке и индикаторов (~30 кадров/с)
    m_smoothPosTimer = new QTimer(this);
    m_smoothPosTimer->setInterval(33);
    connect(m_smoothPosTimer, &QTimer::timeout, this, [this]() {
        if (m_player && m_player->playbackState() == QMediaPlayer::PlayingState && duration() > 0) {
            if (m_posElapsedTimer.isValid()) {
                const qint64 elapsed = m_posElapsedTimer.elapsed();
                if (elapsed > 0 && elapsed < 400) {
                    const qint64 estimated = qBound<qint64>(0, m_lastReportedPos + elapsed, duration());
                    emit positionChanged(estimated);
                }
            }
        }
    });

    // Настраиваем сигналы активного плеера
    setupActivePlayerConnections();

    // Связка с очередью воспроизведения PlaybackQueue
    auto refreshStandbyAfterQueueEdit = [this]() {
        if (!m_isCrossfading && m_standbyPreloaded && m_standbyQueueIndex != m_playbackQueue.nextIndex()) {
            m_standbyPreloaded = false;
            m_standbyFilePath.clear();
            m_standbyQueueIndex = -1;
            if (m_standbyPlayer) {
                m_standbyPlayer->stop();
                m_standbyPlayer->setSource(QUrl());
            }
            if (isPlaying()) {
                preloadNextTrack();
            }
        }
    };
    connect(&m_playbackQueue, &PlaybackQueue::queueChanged, this, [this, refreshStandbyAfterQueueEdit]() {
        emit queueCountChanged();
        emit queueTracksChanged();
        refreshStandbyAfterQueueEdit();
    });
    connect(&m_playbackQueue, &PlaybackQueue::currentIndexChanged, this, [this](int) {
        emit queueIndexChanged();
    });
    connect(&m_playbackQueue, &PlaybackQueue::shuffleChanged, this, [this, refreshStandbyAfterQueueEdit](bool) {
        emit shuffleChanged();
        emit queueTracksChanged();
        emit queueIndexChanged();
        refreshStandbyAfterQueueEdit();
    });
    connect(&m_playbackQueue, &PlaybackQueue::repeatModeChanged, this, [this, refreshStandbyAfterQueueEdit](PlaybackQueue::RepeatMode) {
        emit repeatModeChanged();
        refreshStandbyAfterQueueEdit();
    });
    connect(&m_playbackQueue, &PlaybackQueue::currentTrackChanged, this, [this](const QVariantMap &item) {
        if (m_isTransitionHandoff) {
            // Переход уже выполнен через Dual-Player (Gapless / Crossfade).
            // Трек уже звучит, не перезапускаем его с нуля.
            return;
        }
        const QString filePath = item.value(QStringLiteral("filePath")).toString();
        const bool isOnline = item.value(QStringLiteral("isOnline")).toBool()
            || filePath.startsWith(QLatin1String("online:"), Qt::CaseInsensitive)
            || filePath.startsWith(QLatin1String("http://"), Qt::CaseInsensitive)
            || filePath.startsWith(QLatin1String("https://"), Qt::CaseInsensitive);

        const bool isSpotify = item.value(QStringLiteral("isSpotify")).toBool() || isOnline;
        setIsSpotifyTrack(isSpotify);

        if (isOnline) {
            const QString artist = item.value(QStringLiteral("artist")).toString();
            const QString title = item.value(QStringLiteral("title")).toString();
            const QString album = item.value(QStringLiteral("album")).toString();
            const QString cover = item.value(QStringLiteral("coverUri")).toString();
            const int dur = item.value(QStringLiteral("durationMs")).toInt();

            // Немедленно обновляем метаданные и глушим звук предыдущего трека
            prepareForOnlineTrack(artist, title, album, cover, dur);

            SpotifyManager *sm = SpotifyManager::instance();
            if (sm) {
                sm->streamOnlineTrack(artist, title, cover, album, dur, this);
            }
            return;
        }

        if (!filePath.isEmpty()) {
            if (m_isRestoringSession) {
                loadTrack(filePath, m_pendingRestorePosition, m_pendingAutoPlay);
            } else {
                openFile(QUrl::fromLocalFile(filePath));
            }
        }
    });

    // Автосохранение сессии с задержкой 1.2 с (переживает «Завершение задачи» / краш)
    m_saveSessionTimer = new QTimer(this);
    m_saveSessionTimer->setSingleShot(true);
    m_saveSessionTimer->setInterval(1200);
    connect(m_saveSessionTimer, &QTimer::timeout, this, &AudioPlayer::saveSession);

    auto scheduleSaveSession = [this]() {
        if (!m_isRestoringSession && m_saveSessionTimer) {
            m_saveSessionTimer->start();
        }
    };

    // Периодическое обновление позиции каждые 15 с во время игры
    auto *periodicSaveTimer = new QTimer(this);
    periodicSaveTimer->setInterval(15000);
    connect(periodicSaveTimer, &QTimer::timeout, this, [this]() {
        if (!m_isRestoringSession && isPlaying()) {
            saveSession();
        }
    });
    periodicSaveTimer->start();

    connect(this, &AudioPlayer::currentFilePathChanged, this, scheduleSaveSession);
    connect(this, &AudioPlayer::isPlayingChanged, this, scheduleSaveSession);

    // Сохранение сессии при нормальном завершении приложения
    if (qApp) {
        connect(qApp, &QCoreApplication::aboutToQuit, this, [this]() {
            saveSession();
        });
    }

    // Восстановление предыдущей сессии воспроизведения после инициализации UI
    QTimer::singleShot(50, this, &AudioPlayer::restoreSession);

    // Синхронизация рейтинга трека из базы данных
    connect(&DatabaseManager::instance(), &DatabaseManager::trackRatingChanged, this, [this](int trackId, int rating) {
        if (trackId == m_currentTrackId) {
            m_currentTrackRating = rating;
            emit currentTrackRatingChanged();
        }
    });

    // Таймер лёгкого анализатора бита (~30 Гц, работает только при воспроизведении и открытом окне)
    m_meterTimer = new QTimer(this);
    m_meterTimer->setInterval(33);
    connect(m_meterTimer, &QTimer::timeout, this, &AudioPlayer::updateAudioMeter);
    connect(this, &AudioPlayer::isPlayingChanged, this, &AudioPlayer::updateTimersState);
}

AudioPlayer::~AudioPlayer()
{
    saveSession();
    releaseAudioMeter();
    m_eqPlayingFlag.store(false, std::memory_order_release);
    if (m_player) {
        m_player->setAudioBufferOutput(nullptr);
    }
    if (m_eqWorkerThread && m_eqWorkerThread->isRunning()) {
        if (m_eqWorkerObj) {
            QMetaObject::invokeMethod(m_eqWorkerObj, [this]() {
                resetWorkerAudioSink();
            }, Qt::BlockingQueuedConnection);
        }
        m_eqWorkerThread->quit();
        m_eqWorkerThread->wait();
    }
    stop();
    flushCurrentPlaySession(true);
    if (s_activeAudioPlayer == this) {
        LyricsManager::setFileUnlockHandler({});
        s_activeAudioPlayer = nullptr;
    }
}

bool AudioPlayer::runWithFileUnlocked(const QString &localFilePath, const std::function<bool()> &writer)
{
    if (!writer) {
        return false;
    }
    const QString normTarget = QDir::cleanPath(QDir::fromNativeSeparators(localFilePath));
    const QString normStandby = QDir::cleanPath(QDir::fromNativeSeparators(m_standbyFilePath));

    // Освобождаем резервный плеер, если он предзагрузил этот же файл
    if (!normStandby.isEmpty() && normStandby.compare(normTarget, Qt::CaseInsensitive) == 0 && m_standbyPlayer) {
        m_standbyPlayer->stop();
        m_standbyPlayer->setSource(QUrl());
        m_standbyPreloaded = false;
        m_standbyFilePath.clear();
    }

    const QString normCurrent = QDir::cleanPath(QDir::fromNativeSeparators(m_currentFilePath));
    const bool releaseActive = m_hasTrack && !m_isSpotifyTrack && !normCurrent.isEmpty()
                            && normCurrent.compare(normTarget, Qt::CaseInsensitive) == 0 && m_player;

    bool wasPlaying = false;
    qint64 savedPos = 0;
    if (releaseActive) {
        wasPlaying = isPlaying();
        savedPos = position();
        // На Windows QtMultimedia/FFmpeg удерживает дескриптор файла открытым — временно снимаем source перед записью тегов
        resetEqualizerBuffers();
        m_player->stop();
        m_player->setSource(QUrl());
    }

    const bool ok = writer();

    if (releaseActive) {
        m_player->setSource(QUrl::fromLocalFile(localFilePath));
        m_player->setPlaybackRate(m_playbackRate);
        m_pendingRestorePosition = savedPos;
        m_pendingAutoPlay = wasPlaying;
        m_player->pause();
        applyPendingRestorePosition();
    }

    return ok;
}

bool AudioPlayer::isPlaying() const
{
    if (m_isDsdTrack) {
        return m_dsdPlaying;
    }
    return (m_player && m_player->playbackState() == QMediaPlayer::PlayingState && !m_isFadingToPause)
        || m_pendingAutoPlayStart;
}

qint64 AudioPlayer::position() const
{
    if (m_isDsdTrack) {
        return m_dsdDecoder.positionMs();
    }
    if (!m_player) {
        return 0;
    }
    if (m_pendingRestorePosition > 0) {
        return m_pendingRestorePosition;
    }
    if (m_player->playbackState() == QMediaPlayer::PlayingState && m_posElapsedTimer.isValid()) {
        const qint64 elapsed = m_posElapsedTimer.elapsed();
        if (elapsed > 0 && elapsed < 400) {
            return qBound<qint64>(0, m_lastReportedPos + elapsed, duration());
        }
    }
    return m_player->position();
}

qint64 AudioPlayer::duration() const
{
    if (m_isDsdTrack) {
        return m_dsdDecoder.durationMs();
    }
    if (m_player && m_player->duration() > 0) {
        return m_player->duration();
    }
    return m_tagDurationMs;
}

float AudioPlayer::volume() const
{
    return m_userVolume;
}

QString AudioPlayer::positionText() const
{
    return formatTime(position());
}

QString AudioPlayer::durationText() const
{
    return formatTime(duration());
}

bool AudioPlayer::hasTrack() const
{
    return m_hasTrack;
}

bool AudioPlayer::isShuffle() const
{
    return m_playbackQueue.isShuffle();
}

void AudioPlayer::setShuffle(bool enabled)
{
    m_playbackQueue.setShuffle(enabled);
}

void AudioPlayer::toggleShuffle()
{
    m_playbackQueue.setShuffle(!m_playbackQueue.isShuffle());
}

void AudioPlayer::reshuffleQueue()
{
    m_playbackQueue.reshuffle();
}

int AudioPlayer::repeatMode() const
{
    return static_cast<int>(m_playbackQueue.repeatMode());
}

void AudioPlayer::setRepeatMode(int mode)
{
    m_playbackQueue.setRepeatMode(static_cast<PlaybackQueue::RepeatMode>(mode));
}

void AudioPlayer::cycleRepeatMode()
{
    m_playbackQueue.cycleRepeatMode();
}

PlaybackQueue* AudioPlayer::playbackQueue()
{
    return &m_playbackQueue;
}

QString AudioPlayer::currentFilePath() const
{
    return m_currentFilePath;
}

bool AudioPlayer::isOnline() const
{
    return m_currentFilePath.startsWith(QLatin1String("online:"), Qt::CaseInsensitive) ||
           m_currentFilePath.startsWith(QLatin1String("http://"), Qt::CaseInsensitive) ||
           m_currentFilePath.startsWith(QLatin1String("https://"), Qt::CaseInsensitive);
}

void AudioPlayer::setIsSpotifyTrack(bool spotify)
{
    if (m_isSpotifyTrack != spotify) {
        m_isSpotifyTrack = spotify;
        emit isSpotifyTrackChanged();
    }
}

int AudioPlayer::queueIndex() const
{
    return m_playbackQueue.displayIndex();
}

int AudioPlayer::queueCount() const
{
    return m_playbackQueue.count();
}

QVariantList AudioPlayer::queueTracks() const
{
    return m_playbackQueue.displayTracks();
}

void AudioPlayer::clearQueue()
{
    m_playbackQueue.clear();
}

void AudioPlayer::setQueue(const QVariantList &tracks, int startIndex)
{
    m_isFadingToPause = false;
    m_playbackQueue.setTracks(tracks, startIndex);
}

void AudioPlayer::playQueueIndex(int index)
{
    cancelCrossfade();
    m_pendingAutoPlayStart = false;
    m_pendingFadeInOnReady = false;
    m_isFadingToPause = false;
    if (m_player && m_player->playbackState() == QMediaPlayer::PlayingState) {
        const int fadeTime = m_crossfadeMs > 0 ? qBound(100, m_crossfadeMs / 4, 200) : 110;
        fadeVolume(0.0f, fadeTime, [this, index]() {
            m_playbackQueue.playDisplayIndex(index);
        });
    } else {
        m_playbackQueue.playDisplayIndex(index);
    }
}

void AudioPlayer::removeQueueIndex(int index)
{
    m_playbackQueue.removeDisplayIndex(index);
}

void AudioPlayer::playNext()
{
    if (m_playbackQueue.isEmpty()) {
        cancelCrossfade();
        return;
    }
    // Если следующий трек уже предзагружен в standbyPlayer — делаем мгновенный мягкий перекрёстный переход без паузы
    if (!m_isCrossfading && !m_isDsdTrack && m_standbyPreloaded
        && m_standbyQueueIndex == m_playbackQueue.nextIndex()
        && m_player && m_player->playbackState() == QMediaPlayer::PlayingState
        && m_standbyPlayer
        && (m_standbyPlayer->mediaStatus() == QMediaPlayer::LoadedMedia
            || m_standbyPlayer->mediaStatus() == QMediaPlayer::BufferedMedia)) {
        m_isFadingToPause = false;
        const qint64 quickXfade = (m_crossfadeMs > 0) ? static_cast<qint64>(qBound(350, m_crossfadeMs, 900)) : 320;
        startCrossfade(quickXfade);
        return;
    }
    cancelCrossfade();
    m_isFadingToPause = false;
    if (m_player && m_player->playbackState() == QMediaPlayer::PlayingState) {
        const int fadeTime = m_crossfadeMs > 0 ? qBound(100, m_crossfadeMs / 4, 200) : 110;
        fadeVolume(0.0f, fadeTime, [this]() {
            m_playbackQueue.playNext(false);
        });
    } else {
        m_playbackQueue.playNext(false);
    }
}

void AudioPlayer::playPrevious()
{
    cancelCrossfade();
    if (m_playbackQueue.isEmpty()) {
        return;
    }

    if (position() > 3000) {
        setPosition(0);
        return;
    }

    m_isFadingToPause = false;
    if (m_player && m_player->playbackState() == QMediaPlayer::PlayingState) {
        const int fadeTime = m_crossfadeMs > 0 ? qBound(100, m_crossfadeMs / 4, 200) : 110;
        fadeVolume(0.0f, fadeTime, [this]() {
            m_playbackQueue.playPrevious();
        });
    } else {
        m_playbackQueue.playPrevious();
    }
}

QString AudioPlayer::trackTitle() const
{
    return m_trackTitle;
}

QString AudioPlayer::currentFormatInfo() const
{
    return m_currentFormatInfo;
}

void AudioPlayer::moveQueueTrack(int from, int to)
{
    m_playbackQueue.moveTrack(from, to);
}

QString AudioPlayer::artist() const
{
    return m_artist;
}

QString AudioPlayer::album() const
{
    return m_album;
}

QString AudioPlayer::coverArtUrl() const
{
    return m_coverArtUrl;
}

bool AudioPlayer::hasCover() const
{
    return m_hasCover;
}

void AudioPlayer::openFile(const QUrl &fileUrl)
{
    if (fileUrl.isEmpty()) {
        return;
    }

    const QString localPath = fileUrl.isLocalFile() ? fileUrl.toLocalFile() : fileUrl.toString();
    setIsSpotifyTrack(false);
    loadTrack(localPath, 0, true);
}

void AudioPlayer::applyPendingRestorePosition()
{
    if (m_pendingRestorePosition <= 0 || !m_player) {
        return;
    }

    const auto status = m_player->mediaStatus();
    // В Qt 6 перемотка работает ТОЛЬКО тогда, когда медиапоток уже загружен декодером (LoadedMedia или BufferedMedia)
    if (status != QMediaPlayer::LoadedMedia && status != QMediaPlayer::BufferedMedia) {
        return;
    }

    if (!m_player->isSeekable()) {
        return;
    }

    const qint64 targetPos = m_pendingRestorePosition;
    m_pendingRestorePosition = 0;
    m_lastReportedPos = targetPos;
    m_player->setPosition(targetPos);
    emit positionChanged(targetPos);
    qInfo() << "[Session] Successfully restored track position to" << targetPos << "ms";

    if (m_pendingAutoPlay) {
        m_pendingAutoPlay = false;
        // Задержка 80 мс для фиксации декодера на целевой секунде перед запуском звука
        QTimer::singleShot(80, this, [this]() {
            play();
        });
    }
}

void AudioPlayer::loadTrack(const QString &localFilePath, qint64 startPosition, bool autoPlay)
{
    if (localFilePath.isEmpty()) {
        return;
    }
    if (!m_isTransitionHandoff) {
        cancelCrossfade();
    }

    const bool isRemote = localFilePath.startsWith(QLatin1String("http://"), Qt::CaseInsensitive)
                       || localFilePath.startsWith(QLatin1String("https://"), Qt::CaseInsensitive);

    // Проверяем существование аудиофайла перед загрузкой (для локальных файлов)
    if (!isRemote && !QFile::exists(localFilePath)) {
        qWarning() << "AudioPlayer::loadTrack: file not found:" << localFilePath;
        handlePlaybackFailure(localFilePath, tr("Файл не найден"));
        return;
    }

    // 1. Сначала читаем метаданные через TagLib (только для локальных файлов)
    if (!isRemote) {
        readMetadata(localFilePath);
    }

    // 2. Устанавливаем путь и флаг наличия трека ДО эмита сигналов (чтобы обработчики видели hasTrack == true)
    m_currentFilePath = localFilePath;
    const bool wasHasTrack = m_hasTrack;
    m_hasTrack = true;
    if (!wasHasTrack) {
        emit hasTrackChanged();
    }
    emit currentFilePathChanged();

    m_pendingRestorePosition = startPosition;
    m_pendingAutoPlay = autoPlay;
    if (startPosition > 0) {
        m_lastReportedPos = startPosition;
    }

    // Проверяем или запускаем анализ тишины для трека
    m_currentStartTrimMs = 0;
    m_currentEndTrimMs = 0;
    if (m_silenceDetector) {
        if (!m_silenceDetector->hasCached(localFilePath, m_currentStartTrimMs, m_currentEndTrimMs)) {
            m_silenceDetector->analyzeFile(localFilePath, m_currentTrackDurationMs);
        } else if (m_skipSilence && startPosition == 0 && m_currentStartTrimMs > 300) {
            startPosition = m_currentStartTrimMs;
            m_pendingRestorePosition = startPosition;
            m_lastReportedPos = startPosition;
        }
    }

    // Закрываем предыдущий нативный DSD-поток перед загрузкой нового трека
    if (m_dsdPumpTimer) {
        m_dsdPumpTimer->stop();
    }
    m_dsdPlaying = false;
    m_isDsdTrack = false;
    m_dsdDopAttempted = false;
    m_dsdDopActive = false;
    m_dsdDecoder.close();

    // 3. Останавливаем текущий декодер и синхронно очищаем старые буферы ДО загрузки нового трека,
    // чтобы хвост предыдущего трека не попал в поток нового
    m_watchdogLastPos = -1;
    m_watchdogStallCount = 0;
    m_watchdogRecoveryCount = 0;
    m_pendingFadeInOnReady = false;
    const bool needDspTap = m_eqDsp.isEnabled() || m_wasapiExclusive.load(std::memory_order_acquire);
    if (m_player) {
        m_player->setAudioBufferOutput(nullptr);
        if (m_player->playbackState() != QMediaPlayer::StoppedState) {
            m_player->stop();
        }
    }
    flushEqualizerBuffersOnly(needDspTap);
    m_eqFallbackBypass.store(false, std::memory_order_release);

    const bool isDsdFile = !isRemote && (localFilePath.endsWith(QLatin1String(".dsf"), Qt::CaseInsensitive)
                                      || localFilePath.endsWith(QLatin1String(".dff"), Qt::CaseInsensitive));
    if (isDsdFile) {
        if (m_player) {
            m_player->setSource(QUrl());
        }
        if (!m_dsdDecoder.open(localFilePath, 88200)) {
            handlePlaybackFailure(localFilePath, tr("Не удалось открыть DSD-файл"));
            return;
        }
        m_isDsdTrack = true;
        if (startPosition > 0) {
            m_dsdDecoder.seekMs(startPosition);
            m_lastReportedPos = startPosition;
        }
        emit durationChanged(m_dsdDecoder.durationMs());
        emit positionChanged(m_dsdDecoder.positionMs());
        if (autoPlay) {
            play();
        }
        return;
    }

    if (m_player) {
        m_player->setAudioBufferOutput(needDspTap ? m_audioBufferOutput : nullptr);
    }

    ++m_trackLoadSeq;
    const quint64 loadSeq = m_trackLoadSeq;

    if (autoPlay) {
        // Стартуем с нулевой громкости без pause() — кнопка остаётся в Play, а fade-in пойдёт по живому звуку
        m_fadeAnim.stop();
        m_currentDspFadeVolume.store(0.0f, std::memory_order_release);
        if (m_audioOutput) {
            m_audioOutput->setVolume(0.0f);
        }
        if (startPosition > 0) {
            m_pendingAutoPlayStart = true;
        } else {
            m_pendingAutoPlayStart = false;
            m_pendingFadeInOnReady = true;
        }
        emit isPlayingChanged();
    } else {
        m_pendingAutoPlayStart = false;
    }

    m_player->setSource(isRemote ? QUrl(localFilePath) : QUrl::fromLocalFile(localFilePath));
    m_player->setPlaybackRate(m_playbackRate);

    if (startPosition > 0) {
        // При восстановлении позиции/пропуске тишины переводим декодер в паузу для точной перемотки
        m_player->pause();
        applyPendingRestorePosition();
        if (autoPlay) {
            QTimer::singleShot(1500, this, [this, loadSeq]() {
                if (m_trackLoadSeq != loadSeq) return;
                if (m_pendingRestorePosition > 0) {
                    applyPendingRestorePosition();
                }
                if (m_pendingAutoPlay) {
                    m_pendingAutoPlay = false;
                    m_pendingAutoPlayStart = false;
                    play();
                }
            });
        }
    } else if (autoPlay) {
        if (isRemote) {
            m_pendingFadeInOnReady = false;
            m_pendingAutoPlayStart = true;
            play();
        } else {
            // Запускаем воспроизведение сразу на нулевой громкости, чтобы декодер не тормозил через pause()
            m_eqPlayingFlag.store(true, std::memory_order_release);
            m_isFadingToPause = false;
            m_player->play();
            emit isPlayingChanged();
            const int fadeInMs = m_crossfadeMs > 0 ? qBound(120, m_crossfadeMs / 4, 260) : 130;
            const auto st = m_player->mediaStatus();
            if (st == QMediaPlayer::LoadedMedia || st == QMediaPlayer::BufferedMedia) {
                m_pendingFadeInOnReady = false;
                fadeVolume(effectiveVolume(), fadeInMs);
            } else {
                QTimer::singleShot(200, this, [this, loadSeq, fadeInMs]() {
                    if (m_trackLoadSeq == loadSeq && m_pendingFadeInOnReady) {
                        m_pendingFadeInOnReady = false;
                        fadeVolume(effectiveVolume(), fadeInMs);
                    }
                });
            }
            // Предзагружаем следующий трек в фоне через 400 мс для бесшовного ручного переключения
            QTimer::singleShot(400, this, [this, loadSeq]() {
                if (m_trackLoadSeq == loadSeq && !m_standbyPreloaded && !m_isCrossfading && isPlaying()) {
                    preloadNextTrack();
                }
            });
        }
    } else {
        m_player->pause();
    }
}

void AudioPlayer::saveSession()
{
    if (m_currentFilePath.isEmpty() && m_playbackQueue.isEmpty()) {
        return;
    }

    qint64 curPos = position();
    // Если плеер уже остановлен перед закрытием, сохраняем последнюю известную секунду
    if (curPos <= 0 && m_lastReportedPos > 0) {
        curPos = m_lastReportedPos;
    }
    if (curPos <= 0 && m_pendingRestorePosition > 0) {
        curPos = m_pendingRestorePosition;
    }

    const bool wasPlaying = isPlaying() || m_wasPlayingBeforeQuit;

    // Сохраняем полную сессию в JSON-файл в каталоге данных приложения
    const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(appData);
    const QString sessionFilePath = appData + QStringLiteral("/session.json");

    QJsonObject rootObj;
    rootObj[QStringLiteral("lastFilePath")] = m_currentFilePath;
    rootObj[QStringLiteral("lastPosition")] = curPos;
    rootObj[QStringLiteral("wasPlaying")] = wasPlaying;
    rootObj[QStringLiteral("shuffle")] = m_playbackQueue.isShuffle();
    rootObj[QStringLiteral("repeatMode")] = static_cast<int>(m_playbackQueue.repeatMode());
    rootObj[QStringLiteral("queueIndex")] = m_playbackQueue.currentIndex();
    rootObj[QStringLiteral("shufflePos")] = m_playbackQueue.shufflePosition();

    QJsonArray shuffledArr;
    for (int idx : m_playbackQueue.shuffledIndices()) {
        shuffledArr.append(idx);
    }
    rootObj[QStringLiteral("shuffledIndices")] = shuffledArr;

    const QVariantList tracks = m_playbackQueue.tracks();
    QJsonArray tracksArr;
    for (const QVariant &item : tracks) {
        tracksArr.append(QJsonObject::fromVariantMap(item.toMap()));
    }
    rootObj[QStringLiteral("tracks")] = tracksArr;

    QSaveFile file(sessionFilePath);
    if (file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        file.write(QJsonDocument(rootObj).toJson(QJsonDocument::Compact));
        file.commit();
    }

    // Дублируем базовые настройки в QSettings
    QSettings settings;
    settings.setValue(QStringLiteral("session/lastFilePath"), m_currentFilePath);
    settings.setValue(QStringLiteral("session/lastPosition"), curPos);
    settings.setValue(QStringLiteral("session/wasPlaying"), wasPlaying);
    settings.setValue(QStringLiteral("session/shuffle"), m_playbackQueue.isShuffle());
    settings.setValue(QStringLiteral("session/repeatMode"), static_cast<int>(m_playbackQueue.repeatMode()));
    settings.setValue(QStringLiteral("session/queueIndex"), m_playbackQueue.currentIndex());
    settings.sync();
}

void AudioPlayer::restoreSession()
{
    const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    const QString sessionFilePath = appData + QStringLiteral("/session.json");

    QJsonObject rootObj;
    QFile file(sessionFilePath);
    if (file.exists() && file.open(QIODevice::ReadOnly)) {
        const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
        if (doc.isObject()) {
            rootObj = doc.object();
        }
        file.close();
    }

    QSettings settings;
    const QString lastFile = !rootObj.value(QStringLiteral("lastFilePath")).toString().isEmpty()
        ? rootObj.value(QStringLiteral("lastFilePath")).toString()
        : settings.value(QStringLiteral("session/lastFilePath")).toString();
    const qint64 lastPos = rootObj.contains(QStringLiteral("lastPosition"))
        ? rootObj.value(QStringLiteral("lastPosition")).toVariant().toLongLong()
        : settings.value(QStringLiteral("session/lastPosition"), 0).toLongLong();
    const bool wasPlaying = rootObj.contains(QStringLiteral("wasPlaying"))
        ? rootObj.value(QStringLiteral("wasPlaying")).toBool()
        : settings.value(QStringLiteral("session/wasPlaying"), true).toBool();
    const bool autoResume = wasPlaying || (lastPos > 0);
    const bool shuffle = rootObj.contains(QStringLiteral("shuffle"))
        ? rootObj.value(QStringLiteral("shuffle")).toBool()
        : settings.value(QStringLiteral("session/shuffle"), false).toBool();
    const int repeat = rootObj.contains(QStringLiteral("repeatMode"))
        ? rootObj.value(QStringLiteral("repeatMode")).toInt()
        : settings.value(QStringLiteral("session/repeatMode"), 0).toInt();
    const int queueIndex = rootObj.contains(QStringLiteral("queueIndex"))
        ? rootObj.value(QStringLiteral("queueIndex")).toInt()
        : settings.value(QStringLiteral("session/queueIndex"), 0).toInt();
    const int shufflePos = rootObj.value(QStringLiteral("shufflePos")).toInt(0);

    QList<int> shuffledIndices;
    const QJsonArray shuffledArr = rootObj.value(QStringLiteral("shuffledIndices")).toArray();
    for (const QJsonValue &v : shuffledArr) {
        shuffledIndices.append(v.toInt());
    }

    QVariantList restoredQueue;
    const QJsonArray tracksArr = rootObj.value(QStringLiteral("tracks")).toArray();
    if (!tracksArr.isEmpty()) {
        restoredQueue = tracksArr.toVariantList();
    } else {
        const QByteArray queueJson = settings.value(QStringLiteral("session/queueJson")).toByteArray();
        if (!queueJson.isEmpty()) {
            const QJsonDocument doc = QJsonDocument::fromJson(queueJson);
            if (doc.isArray()) {
                restoredQueue = doc.array().toVariantList();
            }
        }
    }

    m_playbackQueue.setRepeatMode(static_cast<PlaybackQueue::RepeatMode>(repeat));

    if (!restoredQueue.isEmpty()) {
        m_isRestoringSession = true;
        m_pendingRestorePosition = lastPos;
        m_pendingAutoPlay = autoResume;

        // Если сохранен путь к файлу, проверяем соответствие индекса очереди
        int targetIndex = queueIndex;
        if (!lastFile.isEmpty()) {
            for (int i = 0; i < restoredQueue.size(); ++i) {
                const QString fp = restoredQueue.at(i).toMap().value(QStringLiteral("filePath")).toString();
                if (fp == lastFile) {
                    targetIndex = i;
                    break;
                }
            }
        }

        // Восстанавливаем сохранённый порядок, включая shuffle и точную позицию
        m_playbackQueue.restoreTracks(restoredQueue, targetIndex, shuffle, shuffledIndices, shufflePos);
        m_isRestoringSession = false;
    } else if (!lastFile.isEmpty() && QFile::exists(lastFile)) {
        m_playbackQueue.setShuffle(shuffle);
        loadTrack(lastFile, lastPos, autoResume);
    } else {
        m_playbackQueue.setShuffle(shuffle);
    }
}

void AudioPlayer::playTrack(const QString &localFilePath)
{
    if (localFilePath.isEmpty()) {
        return;
    }

    // 1. Проверяем, есть ли трек в текущей отображаемой очереди
    int queueIdx = -1;
    const auto dispTracks = m_playbackQueue.displayTracks();
    for (int i = 0; i < dispTracks.size(); ++i) {
        if (dispTracks.at(i).toMap().value(QStringLiteral("filePath")).toString() == localFilePath) {
            queueIdx = i;
            break;
        }
    }

    if (queueIdx >= 0) {
        // Переключаемся на найденный трек в очереди
        playQueueIndex(queueIdx);
        return;
    }

    // 2. Если трека нет в очереди — добавляем его в очередь, чтобы не рассинхронизировать отображение
    const TrackRecord rec = DatabaseManager::instance().getTrackByPath(localFilePath);
    QVariantMap item;
    item[QStringLiteral("filePath")] = localFilePath;
    item[QStringLiteral("title")] = !rec.title.isEmpty() ? rec.title : QFileInfo(localFilePath).completeBaseName();
    item[QStringLiteral("artist")] = rec.artist;
    item[QStringLiteral("album")] = rec.album;
    item[QStringLiteral("duration")] = rec.durationMs;
    item[QStringLiteral("coverUri")] = DatabaseManager::toCoverUri(rec.coverCachePath);

    if (m_playbackQueue.isEmpty()) {
        m_playbackQueue.setTracks({item}, 0);
    } else {
        const int insertPos = m_playbackQueue.displayIndex() + 1;
        m_playbackQueue.insertTrack(m_playbackQueue.currentIndex() + 1, item);
        playQueueIndex(insertPos);
        return;
    }

    // Плавное затухание текущего трека при ручном клике на другой трек в списке
    if (m_player && m_player->playbackState() == QMediaPlayer::PlayingState) {
        const int fadeTime = m_crossfadeMs > 0 ? qMin(m_crossfadeMs, 300) : 120;
        fadeVolume(0.0f, fadeTime, [this, localFilePath]() {
            openFile(QUrl::fromLocalFile(localFilePath));
        });
    } else {
        openFile(QUrl::fromLocalFile(localFilePath));
    }
}

void AudioPlayer::playStream(const QUrl &streamUrl,
                             const QString &artist,
                             const QString &title,
                             const QString &album,
                             const QString &coverUrl,
                             int durationMs)
{
    if (streamUrl.isEmpty()) {
        return;
    }

    // Завершаем текущую сессию прослушивания и отменяем кроссфейд
    flushCurrentPlaySession(true);
    cancelCrossfade();
    setIsSpotifyTrack(true);

    m_currentFilePath = streamUrl.toString();
    m_currentTrackId = 0;
    m_currentTrackRating = 0;
    m_trackTitle = !title.isEmpty() ? title : tr("Онлайн трек");
    m_artist = artist;
    m_album = !album.isEmpty() ? album : tr("Spotify");
    m_coverArtUrl = coverUrl;
    m_hasCover = !coverUrl.isEmpty();
    m_tagDurationMs = durationMs;
    m_currentTrackDurationMs = durationMs;
    m_hasTrack = true;
    m_lastReportedPos = 0;

    emit hasTrackChanged();
    emit currentFilePathChanged();
    emit currentTrackIdChanged();
    emit currentTrackRatingChanged();
    emit trackTitleChanged();
    emit artistChanged();
    emit albumChanged();
    emit coverArtUrlChanged();
    emit hasCoverChanged();
    emit durationChanged(durationMs);
    emit positionChanged(0);

    // Добавляем трек в очередь воспроизведения
    QVariantMap item;
    item[QStringLiteral("filePath")] = m_currentFilePath;
    item[QStringLiteral("title")] = m_trackTitle;
    item[QStringLiteral("artist")] = m_artist;
    item[QStringLiteral("album")] = m_album;
    item[QStringLiteral("duration")] = durationMs;
    item[QStringLiteral("durationMs")] = durationMs;
    item[QStringLiteral("coverUri")] = coverUrl;

    if (m_playbackQueue.isEmpty()) {
        item[QStringLiteral("isOnline")] = true;
        m_playbackQueue.setTracks({item}, 0);
    } else {
        const QVariantMap currentQueueItem = m_playbackQueue.currentItem();
        const QString qTitle = currentQueueItem.value(QStringLiteral("title")).toString();
        const QString qArtist = currentQueueItem.value(QStringLiteral("artist")).toString();
        // Если текущий трек очереди не совпадает с этим стримом — переключаем одиночный стрим
        if (qTitle != m_trackTitle || (!m_artist.isEmpty() && !qArtist.isEmpty() && qArtist != m_artist)) {
            item[QStringLiteral("isOnline")] = true;
            m_playbackQueue.setTracks({item}, 0);
        }
    }

    m_player->setSource(streamUrl);
    m_player->setPlaybackRate(m_playbackRate);
    m_player->play();

    // Запускаем фоновую предзагрузку следующего трека очереди для бесшовного переключения
    preloadNextTrack();
}

void AudioPlayer::prepareForOnlineTrack(const QString &artist,
                                        const QString &title,
                                        const QString &album,
                                        const QString &coverUrl,
                                        int durationMs)
{
    // Немедленно останавливаем старый звук, чтобы не было наложения звука во время переключения
    if (m_player) {
        m_player->pause();
    }
    cancelCrossfade();
    setIsSpotifyTrack(true);

    m_currentFilePath = QStringLiteral("online:") + artist + QStringLiteral(" - ") + title;
    m_currentTrackId = 0;
    m_currentTrackRating = 0;
    m_trackTitle = !title.isEmpty() ? title : tr("Онлайн трек");
    m_artist = artist;
    m_album = !album.isEmpty() ? album : tr("Spotify");
    m_coverArtUrl = coverUrl;
    m_hasCover = !coverUrl.isEmpty();
    m_tagDurationMs = durationMs;
    m_currentTrackDurationMs = durationMs;
    m_hasTrack = true;
    m_lastReportedPos = 0;
    if (m_player) {
        m_player->setPosition(0);
    }

    emit hasTrackChanged();
    emit currentFilePathChanged();
    emit currentTrackIdChanged();
    emit currentTrackRatingChanged();
    emit trackTitleChanged();
    emit artistChanged();
    emit albumChanged();
    emit coverArtUrlChanged();
    emit hasCoverChanged();
    emit durationChanged(durationMs);
    emit positionChanged(0);
}

void AudioPlayer::readMetadata(const QString &localFilePath)
{
    // Фиксируем и сбрасываем предыдущую сессию прослушивания при переходе на новый трек
    flushCurrentPlaySession(true);

    const QFileInfo fileInfo(localFilePath);

    // Сверяем трек с базой данных для получения id и rating
    const TrackRecord dbTrack = DatabaseManager::instance().getTrackByPath(localFilePath);
    m_currentTrackId = dbTrack.id;
    m_currentTrackRating = dbTrack.rating;
    emit currentTrackIdChanged();
    emit currentTrackRatingChanged();

    m_sessionStartedAtSec = QDateTime::currentSecsSinceEpoch();
    m_realListenedMs = 0;
    m_hasActivePlaySession = (m_currentTrackId > 0);
    if (isPlaying()) {
        m_activePlayTimer.restart();
    }

    // Имя файла без расширения по умолчанию (если тегов нет или название пустое)
    m_trackTitle = fileInfo.completeBaseName();
    m_artist.clear();
    m_album.clear();
    m_coverArtUrl.clear();
    m_hasCover = false;
    m_audioCodec = fileInfo.suffix().toUpper();
    m_sampleRate = 0;
    m_bitrate = 0;
    m_channels = 0;
    m_isLossless = false;
    m_isHiRes = false;

    // Нативный разбор метаданных DSD (.dsf / .dff) без TagLib
    const QString extLowerMeta = fileInfo.suffix().toLower();
    if (extLowerMeta == QStringLiteral("dsf") || extLowerMeta == QStringLiteral("dff")) {
        const DsdMetadata dsdMeta = DsdDecoder::readMetadata(localFilePath);
        if (dsdMeta.valid) {
            if (!dsdMeta.title.isEmpty()) m_trackTitle = dsdMeta.title;
            if (!dsdMeta.artist.isEmpty()) m_artist = dsdMeta.artist;
            if (!dsdMeta.album.isEmpty()) m_album = dsdMeta.album;
            if (!dsdMeta.coverData.isEmpty()) setCoverArt(dsdMeta.coverData, dsdMeta.coverMime);
            m_tagDurationMs = dsdMeta.durationMs;
            m_currentTrackDurationMs = dsdMeta.durationMs;
            m_audioCodec = dsdMeta.formatLabel.isEmpty() ? extLowerMeta.toUpper() : dsdMeta.formatLabel;
            m_sampleRate = dsdMeta.dsdSampleRate;
            m_bitrate = (dsdMeta.dsdSampleRate * dsdMeta.channels) / 1000;
            m_channels = dsdMeta.channels;
            m_isLossless = true;
            m_isHiRes = true;
            const double mhz = dsdMeta.dsdSampleRate / 1000000.0;
            m_currentFormatInfo = QStringLiteral("%1 MHz • 1-bit • %2")
                .arg(QString::number(mhz, 'f', 2), m_audioCodec);
        }
        emit currentFormatInfoChanged();
        emit audioCodecChanged();
        emit trackTitleChanged();
        emit artistChanged();
        emit albumChanged();
        emit coverArtUrlChanged();
        emit hasCoverChanged();
        emit replayGainChanged();
        emit durationChanged(m_tagDurationMs);
        emit positionChanged(0);
        updateEffectiveVolume();
        return;
    }

    // В Windows пути открываем через wchar_t для корректной поддержки любых символов и кириллицы
    const std::wstring widePath = QDir::toNativeSeparators(localFilePath).toStdWString();
    TagLib::FileName fileName(widePath.c_str());

    // 1. Чтение общих тегов через FileRef (название, исполнитель, альбом, длительность).
    // Ограничиваем область видимости, чтобы закрыть файл перед чтением обложки.
    m_tagDurationMs = 0;
    {
        TagLib::FileRef fileRef(fileName);
        if (!fileRef.isNull()) {
            if (fileRef.audioProperties()) {
                TagLib::AudioProperties *props = fileRef.audioProperties();
                m_tagDurationMs = props->lengthInMilliseconds();
                m_currentTrackDurationMs = m_tagDurationMs;

                const double khz = props->sampleRate() / 1000.0;
                const int kbps = props->bitrate();
                const QString extUpper = fileInfo.suffix().toUpper();

                m_audioCodec = extUpper;
                m_sampleRate = props->sampleRate();
                m_bitrate = kbps;
                m_channels = props->channels();

                // Определение Lossless и Hi-Res форматов
                m_isLossless = (extUpper == QStringLiteral("FLAC") ||
                                extUpper == QStringLiteral("WAV")  ||
                                extUpper == QStringLiteral("ALAC") ||
                                extUpper == QStringLiteral("APE")  ||
                                extUpper == QStringLiteral("AIFF") ||
                                extUpper == QStringLiteral("AIF")  ||
                                extUpper == QStringLiteral("WV")   ||
                                extUpper == QStringLiteral("TTA"));
                m_isHiRes = m_isLossless && (m_sampleRate >= 48000 || m_bitrate > 1411);

                if (khz > 0 && kbps > 0) {
                    m_currentFormatInfo = QStringLiteral("%1 kHz • %2 kbps • %3")
                        .arg(khz, 0, 'f', 1)
                        .arg(kbps)
                        .arg(extUpper);
                } else if (khz > 0) {
                    m_currentFormatInfo = QStringLiteral("%1 kHz • %2")
                        .arg(khz, 0, 'f', 1)
                        .arg(extUpper);
                } else {
                    m_currentFormatInfo = extUpper;
                }
                emit currentFormatInfoChanged();
                emit audioCodecChanged();
            } else {
                m_currentFormatInfo = fileInfo.suffix().toUpper();
                emit currentFormatInfoChanged();
                emit audioCodecChanged();
            }
            if (fileRef.tag()) {
                TagLib::Tag *tag = fileRef.tag();

                const QString tagTitle = QString::fromStdWString(tag->title().toWString()).trimmed();
                if (!tagTitle.isEmpty()) {
                    m_trackTitle = tagTitle;
                }

                QString rawArtist = QString::fromStdWString(tag->artist().toWString()).trimmed();
                static const QRegularExpression splitRegex(QStringLiteral(R"(\s*(?:feat\.?|ft\.?|featuring)\s+|\s*[/;&]\s*|\s+&\s+)"), QRegularExpression::CaseInsensitiveOption);
                const QStringList parts = rawArtist.split(splitRegex, Qt::SkipEmptyParts);
                // Если у трека несколько исполнителей и в базе есть albumArtist (например, A$AP Rocky для фита),
                // приоритет отдаём основному автору альбома, чтобы не терять его за списком гостей.
                if (parts.size() > 1 && !dbTrack.albumArtist.trimmed().isEmpty()) {
                    m_artist = dbTrack.albumArtist.trimmed();
                } else if (!parts.isEmpty()) {
                    m_artist = parts.first().trimmed();
                } else {
                    m_artist = rawArtist;
                }

                m_album = QString::fromStdWString(tag->album().toWString()).trimmed();
            }

            // Если исполнитель или название не прочитаны из тегов, подтягиваем из базы или разбираем имя файла "Артист - Трек"
            if (m_artist.isEmpty() && !dbTrack.artist.isEmpty()) {
                m_artist = dbTrack.artist;
            }
            if ((m_trackTitle.isEmpty() || m_trackTitle == fileInfo.completeBaseName()) && !dbTrack.title.isEmpty()) {
                m_trackTitle = dbTrack.title;
            }
            if (m_album.isEmpty() && !dbTrack.album.isEmpty()) {
                m_album = dbTrack.album;
            }

            if (m_artist.isEmpty()) {
                const QString base = fileInfo.completeBaseName();
                const int dashIdx = base.indexOf(QStringLiteral(" - "));
                if (dashIdx > 0) {
                    m_artist = base.left(dashIdx).trimmed().replace(QLatin1Char('\xa0'), QLatin1Char(' '));
                    m_trackTitle = base.mid(dashIdx + 3).trimmed().replace(QLatin1Char('\xa0'), QLatin1Char(' '));
                }
            }

            // Извлечение метаданных нормализации громкости ReplayGain / EBU R128
            m_hasReplayGain = false;
            m_replayGainDb = 0.0;
            m_replayGainFactor = 1.0f;

            if (fileRef.file()) {
                const TagLib::PropertyMap propMap = fileRef.file()->properties();

                auto getPropStr = [&](const char *key) -> QString {
                    if (propMap.contains(key) && !propMap[key].isEmpty()) {
                        return QString::fromStdWString(propMap[key].front().toWString()).trimmed();
                    }
                    return QString();
                };

                QString gainStr = getPropStr("REPLAYGAIN_TRACK_GAIN");
                if (gainStr.isEmpty()) {
                    gainStr = getPropStr("R128_TRACK_GAIN");
                }
                if (gainStr.isEmpty()) {
                    gainStr = getPropStr("REPLAYGAIN_ALBUM_GAIN");
                }
                if (gainStr.isEmpty()) {
                    gainStr = getPropStr("R128_ALBUM_GAIN");
                }

                const QString peakStr = getPropStr("REPLAYGAIN_TRACK_PEAK").isEmpty()
                    ? getPropStr("REPLAYGAIN_ALBUM_PEAK")
                    : getPropStr("REPLAYGAIN_TRACK_PEAK");

                if (!gainStr.isEmpty()) {
                    QString clean = gainStr;
                    clean.remove(QStringLiteral("dB"), Qt::CaseInsensitive);
                    clean = clean.trimmed();
                    bool ok = false;
                    double dbVal = clean.toDouble(&ok);
                    if (ok) {
                        // Преобразование формата Q7.8 для R128 целых чисел (например -256)
                        if (std::abs(dbVal) > 40.0 && !clean.contains(QLatin1Char('.'))) {
                            dbVal = dbVal / 256.0;
                        }

                        m_hasReplayGain = true;
                        m_replayGainDb = dbVal;

                        // Коэффициент усиления ReplayGain: 10^(dB / 20)
                        double factor = std::pow(10.0, dbVal / 20.0);

                        // Защита от клиппинга (Anti-clipping protection)
                        bool peakOk = false;
                        const double peakVal = peakStr.trimmed().toDouble(&peakOk);
                        if (peakOk && peakVal > 0.0) {
                            if (factor * peakVal > 1.0) {
                                factor = 1.0 / peakVal;
                            }
                        }

                        m_replayGainFactor = static_cast<float>(qBound(0.1, factor, 3.16));
                    }
                }
            }
        }
    }

    // 2. Быстрое получение обложки: если миниатюра уже в кэше БД — не парсим файл повторно и не кодируем Base64
    const QString ext = fileInfo.suffix().toLower();
    QByteArray rawCoverBytes;
    QString rawCoverMime;
    QString coverCachePath;

    if (!dbTrack.coverCachePath.isEmpty() && QFileInfo::exists(dbTrack.coverCachePath)) {
        coverCachePath = dbTrack.coverCachePath;
        m_coverArtUrl = DatabaseManager::toCoverUri(dbTrack.coverCachePath);
        m_hasCover = true;
    }

    auto extractId3v2Art = [&](TagLib::ID3v2::Tag *tag) {
        if (!tag) return;
        const auto &frameMap = tag->frameListMap();
        if (frameMap.contains("APIC") && !frameMap["APIC"].isEmpty()) {
            auto *picFrame = dynamic_cast<TagLib::ID3v2::AttachedPictureFrame*>(frameMap["APIC"].front());
            if (picFrame && !picFrame->picture().isEmpty()) {
                rawCoverBytes = QByteArray(picFrame->picture().data(), picFrame->picture().size());
                rawCoverMime = QString::fromStdWString(picFrame->mimeType().toWString());
            }
        }
    };

    auto extractXiphArt = [&](TagLib::Ogg::XiphComment *tag) {
        if (!tag) return;
        const auto &fieldMap = tag->fieldListMap();
        if (fieldMap.contains("METADATA_BLOCK_PICTURE") && !fieldMap["METADATA_BLOCK_PICTURE"].isEmpty()) {
            const auto &field = fieldMap["METADATA_BLOCK_PICTURE"].front();
            const QByteArray base64Data = QByteArray::fromRawData(field.toCString(), field.size());
            const QByteArray rawBlock = QByteArray::fromBase64(base64Data);
            TagLib::ByteVector byteVector(rawBlock.constData(), rawBlock.size());
            TagLib::FLAC::Picture pic;
            if (pic.parse(byteVector) && !pic.data().isEmpty()) {
                rawCoverBytes = QByteArray(pic.data().data(), pic.data().size());
                rawCoverMime = QString::fromStdWString(pic.mimeType().toWString());
            }
        } else if (fieldMap.contains("COVERART") && !fieldMap["COVERART"].isEmpty()) {
            const auto &field = fieldMap["COVERART"].front();
            const QByteArray base64Data = QByteArray::fromRawData(field.toCString(), field.size());
            rawCoverBytes = QByteArray::fromBase64(base64Data);
            rawCoverMime = QStringLiteral("image/jpeg");
        }
    };

    auto extractApeArt = [&](TagLib::APE::Tag *tag) {
        if (!tag) return;
        const auto &items = tag->itemListMap();
        for (const char *key : {"COVER ART (FRONT)", "COVER ART (OTHER)"}) {
            if (items.contains(key)) {
                const TagLib::ByteVector raw = items[key].binaryData();
                const int nul = raw.find('\0');
                if (nul >= 0 && nul + 1 < static_cast<int>(raw.size())) {
                    rawCoverBytes = QByteArray(raw.data() + nul + 1, raw.size() - nul - 1);
                    rawCoverMime = QStringLiteral("image/jpeg");
                    return;
                }
            }
        }
    };

    if (!m_hasCover) {
        if (ext == QStringLiteral("mp3") || ext == QStringLiteral("tta")) {
            TagLib::MPEG::File mpegFile(fileName);
            if (mpegFile.isValid()) extractId3v2Art(mpegFile.ID3v2Tag());
        } else if (ext == QStringLiteral("flac")) {
            TagLib::FLAC::File flacFile(fileName);
            if (flacFile.isValid()) {
                const auto &pics = flacFile.pictureList();
                if (!pics.isEmpty()) {
                    auto *pic = pics.front();
                    if (pic && !pic->data().isEmpty()) {
                        rawCoverBytes = QByteArray(pic->data().data(), pic->data().size());
                        rawCoverMime = QString::fromStdWString(pic->mimeType().toWString());
                    }
                } else if (flacFile.xiphComment()) {
                    extractXiphArt(flacFile.xiphComment());
                }
            }
        } else if (ext == QStringLiteral("ogg") || ext == QStringLiteral("oga")) {
            TagLib::Ogg::Vorbis::File oggFile(fileName);
            if (oggFile.isValid()) extractXiphArt(oggFile.tag());
        } else if (ext == QStringLiteral("opus")) {
            TagLib::Ogg::Opus::File opusFile(fileName);
            if (opusFile.isValid()) extractXiphArt(opusFile.tag());
        } else if (ext == QStringLiteral("wav")) {
            TagLib::RIFF::WAV::File wavFile(fileName);
            if (wavFile.isValid()) extractId3v2Art(wavFile.ID3v2Tag());
        } else if (ext == QStringLiteral("aiff") || ext == QStringLiteral("aif")) {
            TagLib::RIFF::AIFF::File aiffFile(fileName);
            if (aiffFile.isValid()) extractId3v2Art(aiffFile.tag());
        } else if (ext == QStringLiteral("m4a") || ext == QStringLiteral("alac") || ext == QStringLiteral("mp4")) {
            TagLib::MP4::File mp4File(fileName);
            if (mp4File.isValid() && mp4File.tag()) {
                const auto &items = mp4File.tag()->itemMap();
                auto it = items.find("covr");
                if (it != items.end()) {
                    const auto covrList = it->second.toCoverArtList();
                    if (!covrList.isEmpty()) {
                        const auto &art = covrList.front();
                        rawCoverBytes = QByteArray(art.data().data(), art.data().size());
                        rawCoverMime = art.format() == TagLib::MP4::CoverArt::PNG
                            ? QStringLiteral("image/png") : QStringLiteral("image/jpeg");
                    }
                }
            }
        } else if (ext == QStringLiteral("wma")) {
            TagLib::ASF::File asfFile(fileName);
            if (asfFile.isValid() && asfFile.tag()) {
                const auto &attrMap = asfFile.tag()->attributeListMap();
                if (attrMap.contains("WM/Picture") && !attrMap["WM/Picture"].isEmpty()) {
                    const TagLib::ASF::Picture pic = attrMap["WM/Picture"].front().toPicture();
                    if (pic.isValid() && !pic.picture().isEmpty()) {
                        rawCoverBytes = QByteArray(pic.picture().data(), pic.picture().size());
                        rawCoverMime = QString::fromStdWString(pic.mimeType().toWString());
                    }
                }
            }
        } else if (ext == QStringLiteral("ape")) {
            TagLib::APE::File apeFile(fileName);
            if (apeFile.isValid()) extractApeArt(apeFile.APETag());
        } else if (ext == QStringLiteral("wv")) {
            TagLib::WavPack::File wvFile(fileName);
            if (wvFile.isValid()) extractApeArt(wvFile.APETag());
        } else if (ext == QStringLiteral("mpc")) {
            TagLib::MPC::File mpcFile(fileName);
            if (mpcFile.isValid()) extractApeArt(mpcFile.APETag());
        }
    }

    // 3. Сохраняем миниатюру обложки в кэш (без тяжелого Base64, если кэш успешен)
    if (!m_hasCover && !rawCoverBytes.isEmpty()) {
        const QString albumKey = (m_artist + QStringLiteral(" - ") + m_album).trimmed();
        coverCachePath = DatabaseManager::instance().saveCoverThumbnail(albumKey, rawCoverBytes);
        if (!coverCachePath.isEmpty()) {
            m_coverArtUrl = DatabaseManager::toCoverUri(coverCachePath);
            m_hasCover = true;
        } else {
            setCoverArt(rawCoverBytes, rawCoverMime);
        }
    } else if (!m_hasCover) {
        // Если встроенной обложки нет, проверяем кэш в БД
        if (!dbTrack.coverCachePath.isEmpty() && QFileInfo::exists(dbTrack.coverCachePath)) {
            coverCachePath = dbTrack.coverCachePath;
            m_coverArtUrl = DatabaseManager::toCoverUri(dbTrack.coverCachePath);
            m_hasCover = true;
        }

        // Если и в БД нет, ищем файл обложки рядом с треком на диске
        if (!m_hasCover) {
            const QDir dir = fileInfo.dir();
            const QString base = fileInfo.completeBaseName();
            const QString baseClean = QString(base).replace(QLatin1Char('\xa0'), QLatin1Char(' '));
            const QStringList candidates = {
                dir.filePath(base + QStringLiteral("_cover.jpg")),
                dir.filePath(baseClean + QStringLiteral("_cover.jpg")),
                dir.filePath(base + QStringLiteral(".jpg")),
                dir.filePath(baseClean + QStringLiteral(".jpg")),
                dir.filePath(QStringLiteral("cover.jpg")),
                dir.filePath(QStringLiteral("cover.png")),
                dir.filePath(QStringLiteral("folder.jpg")),
                dir.filePath(QStringLiteral("folder.png"))
            };
            for (const QString &cand : candidates) {
                if (QFileInfo::exists(cand) && QFileInfo(cand).size() > 500) {
                    coverCachePath = cand;
                    m_coverArtUrl = QUrl::fromLocalFile(cand).toString();
                    m_hasCover = true;
                    break;
                }
            }
        }
    }

    TrackRecord rec;
    rec.filePath = QDir::fromNativeSeparators(localFilePath);
    rec.title = m_trackTitle;
    rec.artist = m_artist;
    rec.album = m_album;
    rec.durationMs = duration();
    rec.fileSize = fileInfo.size();
    rec.mtime = fileInfo.lastModified().toMSecsSinceEpoch();
    rec.coverCachePath = coverCachePath;

    // Записываем в базу данных только если трека там ещё нет (например, перетаскивание из Проводника),
    // не оповещая всю БД через databaseUpdated, чтобы не сбрасывать позицию скролла в ListView
    if (dbTrack.id <= 0) {
        DatabaseManager::instance().insertOrUpdateTracksBatch({rec}, false);
        const TrackRecord updated = DatabaseManager::instance().getTrackByPath(localFilePath);
        m_currentTrackId = updated.id;
        emit currentTrackIdChanged();
    }

    emit trackTitleChanged();
    emit artistChanged();
    emit albumChanged();
    emit coverArtUrlChanged();
    emit hasCoverChanged();
    emit replayGainChanged();
    emit durationChanged(duration());
    emit positionChanged(position());
    updateEffectiveVolume();
}

void AudioPlayer::setCoverArt(const QByteArray &data, QString mimeType)
{
    if (data.isEmpty()) {
        return;
    }

    // Автоопределение MIME-типа по сигнатуре байтов, если он пуст
    if (mimeType.isEmpty() || mimeType == QStringLiteral("image/")) {
        if (data.startsWith("\x89PNG")) {
            mimeType = QStringLiteral("image/png");
        } else {
            mimeType = QStringLiteral("image/jpeg");
        }
    }

    // Формируем Data URL для прямого использования в QML компоненте Image
    m_coverArtUrl = QStringLiteral("data:%1;base64,%2")
        .arg(mimeType, QString::fromLatin1(data.toBase64()));
    m_hasCover = true;
}

int AudioPlayer::crossfadeMs() const
{
    return m_crossfadeMs;
}

void AudioPlayer::setCrossfadeMs(int ms)
{
    const int clamped = qBound(0, ms, 12000);
    if (m_crossfadeMs != clamped) {
        m_crossfadeMs = clamped;
        QSettings settings;
        settings.setValue(QStringLiteral("audio/crossfadeMs"), m_crossfadeMs);
        emit crossfadeMsChanged();
    }
}

void AudioPlayer::fadeVolume(float targetVolume, int durationMs, std::function<void()> onFinished)
{
    m_fadeAnim.stop();
    m_fadeAnim.disconnect();

    auto applyDspVol = [this](float v) {
        m_currentDspFadeVolume.store(v, std::memory_order_release);
        if (m_eqWorkerObj) {
            QMetaObject::invokeMethod(m_eqWorkerObj, [this, v]() {
                if (m_wasapiEngine && m_wasapiEngine->isOpen()) {
                    m_wasapiEngine->setVolume(v);
                }
                if (m_eqAudioSink) {
                    m_eqAudioSink->setVolume(v);
                }
            }, Qt::QueuedConnection);
        }
    };

    const bool dspActive = isDspOutputActive();
    const float currentVol = dspActive
        ? m_currentDspFadeVolume.load(std::memory_order_acquire)
        : (m_audioOutput ? m_audioOutput->volume() : 0.0f);

    if (durationMs <= 0 || !m_audioOutput) {
        if (dspActive) {
            if (m_audioOutput) {
                m_audioOutput->setVolume(0.0f);
            }
            applyDspVol(targetVolume);
        } else {
            m_currentDspFadeVolume.store(targetVolume, std::memory_order_release);
            if (m_audioOutput) {
                m_audioOutput->setVolume(targetVolume);
            }
        }
        if (onFinished) onFinished();
        return;
    }

    m_fadeAnim.setStartValue(currentVol);
    m_fadeAnim.setEndValue(targetVolume);
    m_fadeAnim.setDuration(durationMs);
    // S-кривая InOutSine даёт максимально мягкий слуховой переход без резкого обрыва
    m_fadeAnim.setEasingCurve(QEasingCurve::InOutSine);

    connect(&m_fadeAnim, &QVariantAnimation::valueChanged, this, [this, applyDspVol](const QVariant &val) {
        const float v = val.toFloat();
        if (isDspOutputActive()) {
            if (m_audioOutput) {
                m_audioOutput->setVolume(0.0f);
            }
            applyDspVol(v);
        } else {
            m_currentDspFadeVolume.store(v, std::memory_order_release);
            if (m_audioOutput) {
                m_audioOutput->setVolume(v);
            }
        }
    });

    if (onFinished) {
        connect(&m_fadeAnim, &QVariantAnimation::finished, this, [onFinished]() {
            onFinished();
        });
    }

    m_fadeAnim.start();
}

void AudioPlayer::play()
{
    if (m_isDsdTrack) {
        if (!m_dsdDecoder.isOpen()) {
            return;
        }
        m_isFadingToPause = false;
        m_dsdPlaying = true;
        m_eqPlayingFlag.store(true, std::memory_order_release);
        m_currentDspFadeVolume.store(effectiveVolume(), std::memory_order_release);
        if (m_eqWorkerObj) {
            const float vol = effectiveVolume();
            QMetaObject::invokeMethod(m_eqWorkerObj, [this, vol]() {
                if (m_wasapiEngine && m_wasapiEngine->isOpen()) {
                    m_wasapiEngine->setPaused(false);
                    m_wasapiEngine->setVolume(vol);
                }
                if (m_eqAudioSink) {
                    if (m_eqAudioSink->state() == QAudio::SuspendedState) m_eqAudioSink->resume();
                    m_eqAudioSink->setVolume(vol);
                }
            }, Qt::QueuedConnection);
        }
        if (m_dsdPumpTimer && !m_dsdPumpTimer->isActive()) {
            m_dsdPumpTimer->start();
        }
        emit isPlayingChanged();
        return;
    }

    if (!m_player) {
        return;
    }

    m_isFadingToPause = false;
    m_eqPlayingFlag.store(true, std::memory_order_release);
    const float target = effectiveVolume();
    const int fadeTime = m_crossfadeMs > 0 ? qBound(120, m_crossfadeMs / 4, 280) : 120;

    // Всегда стартуем воспроизведение с нулевой громкости для мягкого, бесшовного нарастания звука
    if (m_isCrossfading && m_standbyPlayer && m_standbyPlayer->playbackState() != QMediaPlayer::PlayingState) {
        m_standbyPlayer->play();
    }
    if (m_player->playbackState() != QMediaPlayer::PlayingState) {
        m_fadeAnim.stop();
        m_currentDspFadeVolume.store(0.0f, std::memory_order_release);
        if (m_audioOutput) {
            m_audioOutput->setVolume(0.0f);
        }
        if (m_eqWorkerObj) {
            QMetaObject::invokeMethod(m_eqWorkerObj, [this]() {
                if (m_eqAudioSink) {
                    if (m_eqAudioSink->state() == QAudio::SuspendedState) {
                        m_eqAudioSink->resume();
                    }
                    m_eqAudioSink->setVolume(0.0f);
                }
            }, Qt::QueuedConnection);
        }
        m_player->play();
        fadeVolume(target, fadeTime);
    } else {
        // При смене трека на лету или отмене затухания паузы
        m_player->play();
        fadeVolume(target, fadeTime);
    }

    // Страховочный таймер: если при включённом EQ буферы QAudioBufferOutput не поступили за 600 мс,
    // автоматически возвращаем звук на нативный QAudioOutput, чтобы трек не играл в тишине.
    if (isDspOutputActive()) {
        const quint64 playGen = m_dspGeneration.load(std::memory_order_acquire);
        QTimer::singleShot(600, this, [this, playGen]() {
            if (isDspOutputActive()
                && m_dspGeneration.load(std::memory_order_acquire) == playGen
                && m_player && m_player->playbackState() == QMediaPlayer::PlayingState
                && !m_eqFirstBufferReceived.load(std::memory_order_acquire)) {
                qWarning() << "AudioPlayer: DSP buffers timeout, falling back to native QAudioOutput";
                m_eqFallbackBypass.store(true, std::memory_order_release);
                updateEffectiveVolume();
            }
        });
    }
    emit isPlayingChanged();
}

void AudioPlayer::stop()
{
    if (m_isDsdTrack) {
        m_dsdPlaying = false;
        m_eqPlayingFlag.store(false, std::memory_order_release);
        if (m_dsdPumpTimer) m_dsdPumpTimer->stop();
        m_dsdDecoder.seekMs(0);
        resetEqualizerBuffers();
        emit positionChanged(0);
        emit isPlayingChanged();
        return;
    }

    cancelCrossfade();
    m_pendingAutoPlayStart = false;
    m_pendingFadeInOnReady = false;
    m_isFadingToPause = false;
    if (m_player && m_player->playbackState() == QMediaPlayer::PlayingState) {
        fadeVolume(0.0f, 200, [this]() {
            m_eqPlayingFlag.store(false, std::memory_order_release);
            resetEqualizerBuffers();
            if (m_player) {
                m_player->stop();
            }
            m_fadeAnim.stop();
            m_fadeAnim.disconnect();
            emit isPlayingChanged();
        });
    } else {
        m_eqPlayingFlag.store(false, std::memory_order_release);
        m_fadeAnim.stop();
        m_fadeAnim.disconnect();
        resetEqualizerBuffers();
        if (m_player) {
            m_player->stop();
        }
        emit isPlayingChanged();
    }
}

void AudioPlayer::handlePlaybackFailure(const QString &filePath, const QString &errorString)
{
    m_pendingRestorePosition = 0;
    m_pendingAutoPlay = false;
    emit trackPlaybackError(filePath, errorString.isEmpty() ? tr("Не удалось воспроизвести файл") : errorString);

    if (m_playbackQueue.isEmpty()) {
        return;
    }

    m_consecutivePlaybackFailures++;
    if (m_consecutivePlaybackFailures >= m_playbackQueue.count()) {
        qWarning() << "Все треки в очереди завершились ошибкой. Остановка воспроизведения во избежание зацикливания.";
        m_consecutivePlaybackFailures = 0;
        stop();
        return;
    }

    const int currentIdx = m_playbackQueue.currentIndex();
    QTimer::singleShot(250, this, [this, currentIdx]() {
        if (m_player && m_player->playbackState() == QMediaPlayer::StoppedState) {
            if (m_playbackQueue.currentIndex() == currentIdx) {
                m_playbackQueue.playNext(true);
            }
        }
    });
}

void AudioPlayer::pause()
{
    if (m_isDsdTrack) {
        if (m_dsdPlaying) {
            m_dsdPlaying = false;
            m_eqPlayingFlag.store(false, std::memory_order_release);
            if (m_dsdPumpTimer) m_dsdPumpTimer->stop();
            if (m_eqWorkerObj) {
                QMetaObject::invokeMethod(m_eqWorkerObj, [this]() {
                    if (m_wasapiEngine && m_wasapiEngine->isOpen()) {
                        m_wasapiEngine->setPaused(true);
                    }
                    if (m_eqAudioSink && m_eqAudioSink->state() == QAudio::ActiveState) {
                        m_eqAudioSink->suspend();
                    }
                }, Qt::QueuedConnection);
            }
            emit isPlayingChanged();
        }
        return;
    }

    if (!m_player) {
        return;
    }

    m_pendingFadeInOnReady = false;
    if (m_pendingAutoPlayStart) {
        m_pendingAutoPlayStart = false;
        m_player->pause();
        emit isPlayingChanged();
        return;
    }

    if (m_player->playbackState() == QMediaPlayer::PlayingState && !m_isFadingToPause) {
        m_isFadingToPause = true;
        emit isPlayingChanged(); // Мгновенный отклик иконки кнопки в интерфейсе (пауза)

        const int fadeTime = m_crossfadeMs > 0 ? qBound(200, m_crossfadeMs, 500) : 250;
        fadeVolume(0.0f, fadeTime, [this]() {
            if (m_player && m_isFadingToPause) {
                m_eqPlayingFlag.store(false, std::memory_order_release);
                m_player->pause();
                flushEqualizerBuffersOnly();
                if (m_isCrossfading && m_standbyPlayer) {
                    m_standbyPlayer->pause();
                }
            }
            m_isFadingToPause = false;
            emit isPlayingChanged();
        });
    }
}

void AudioPlayer::togglePlayPause()
{
    if (m_isDsdTrack) {
        if (m_dsdPlaying) {
            pause();
        } else {
            play();
        }
        return;
    }

    if (!m_player) {
        return;
    }

    if (m_isFadingToPause) {
        // Если пользователь нажал воспроизведение в момент затухания в паузу — отменяем паузу и нарастаем звук обратно
        m_isFadingToPause = false;
        play();
        return;
    }

    if (m_player->playbackState() == QMediaPlayer::PlayingState) {
        pause();
    } else {
        play();
    }
}

void AudioPlayer::setPosition(qint64 position)
{
    if (m_isDsdTrack) {
        if (m_dsdDecoder.isOpen()) {
            m_dsdDecoder.seekMs(position);
            m_lastReportedPos = m_dsdDecoder.positionMs();
            resetEqualizerBuffers();
            emit positionChanged(m_lastReportedPos);
        }
        return;
    }

    cancelCrossfade();
    if (m_player && m_player->isSeekable()) {
        m_lastReportedPos = position;
        if (m_posElapsedTimer.isValid()) {
            m_posElapsedTimer.restart();
        }
        // При перемотке фиксируем уже сыгранное время, чтобы скачок позиции не искажал замер
        if (m_activePlayTimer.isValid()) {
            m_realListenedMs += m_activePlayTimer.restart();
        }
        resetEqualizerBuffers();
        m_player->setPosition(position);
    }
}

void AudioPlayer::flushCurrentPlaySession(bool isManualSkip)
{
    if (!m_hasActivePlaySession || m_currentTrackId <= 0) {
        return;
    }

    if (m_activePlayTimer.isValid()) {
        m_realListenedMs += m_activePlayTimer.elapsed();
        m_activePlayTimer.invalidate();
    }

    const qint64 dur = m_currentTrackDurationMs > 0 ? m_currentTrackDurationMs : duration();
    // Порог: не менее 30 секунд или не менее 50% длительности (что наступит раньше)
    const qint64 thresholdMs = std::min<qint64>(30000, dur > 0 ? (dur / 2) : 30000);

    const bool completed = (m_realListenedMs >= thresholdMs);
    const bool skipped = isManualSkip ? !completed : false;

    PlayRecord rec;
    rec.trackId = m_currentTrackId;
    rec.startedAt = m_sessionStartedAtSec;
    rec.listenedMs = m_realListenedMs;
    rec.completed = completed;
    rec.skipped = skipped;
    rec.source = m_playbackSource;

    // Неблокирующая асинхронная запись в базу данных через глобальный пул потоков
    QThreadPool::globalInstance()->start([rec]() {
        DatabaseManager::instance().recordPlay(rec);
    });

    m_hasActivePlaySession = false;
    m_realListenedMs = 0;
}

int AudioPlayer::currentTrackRating() const
{
    return m_currentTrackRating;
}

int AudioPlayer::currentTrackId() const
{
    return m_currentTrackId;
}

void AudioPlayer::toggleLike()
{
    setRating(m_currentTrackRating == 1 ? 0 : 1);
}

void AudioPlayer::toggleDislike()
{
    setRating(m_currentTrackRating == -1 ? 0 : -1);
}

void AudioPlayer::setRating(int rating)
{
    if (m_currentTrackRating != rating) {
        m_currentTrackRating = rating;
        emit currentTrackRatingChanged();
    }
    if (m_currentTrackId > 0) {
        setTrackRating(m_currentTrackId, rating);
    }
}

void AudioPlayer::setTrackRating(int trackId, int rating)
{
    DatabaseManager::instance().setTrackRating(trackId, rating);
}

void AudioPlayer::setTrackRating(const QString &filePath, int rating)
{
    if (filePath.trimmed().isEmpty()) {
        return;
    }
    const TrackRecord tr = DatabaseManager::instance().getTrackByPath(filePath);
    if (tr.id > 0) {
        DatabaseManager::instance().setTrackRating(tr.id, rating);
    }
}

void AudioPlayer::updateEffectiveVolume()
{
    // Не сбиваем активный кроссфейд, затухание или предстартовую тишину перед fade-in
    if (m_isCrossfading || m_isFadingToPause || m_pendingAutoPlayStart || m_pendingFadeInOnReady
        || m_fadeAnim.state() == QAbstractAnimation::Running) {
        return;
    }

    const float vol = effectiveVolume();
    m_currentDspFadeVolume.store(vol, std::memory_order_release);

    if (isDspOutputActive()) {
        // Глушим прямой выход QAudioOutput, чтобы не было двойного звука, сохраняя ход таймера декодера
        if (m_audioOutput) {
            m_audioOutput->setVolume(0.0f);
        }
        if (m_eqWorkerObj) {
            QMetaObject::invokeMethod(m_eqWorkerObj, [this, vol]() {
                if (m_wasapiEngine && m_wasapiEngine->isOpen()) {
                    m_wasapiEngine->setVolume(vol);
                }
                if (m_eqAudioSink) {
                    m_eqAudioSink->setVolume(vol);
                }
            }, Qt::QueuedConnection);
        }
    } else if (m_audioOutput) {
        m_audioOutput->setVolume(vol);
    }
}

float AudioPlayer::effectiveVolume() const
{
    // Если активен DSP-эквалайзер, предусиление применяется внутри него до мягкого лимитера
    const float preamp = m_eqDsp.isEnabled() ? 1.0f : m_preampFactor;
    const float gain = m_replayGainEnabled ? m_replayGainFactor : 1.0f;
    return qBound(0.0f, m_userVolume * preamp * gain, 1.0f);
}

void AudioPlayer::setReplayGainEnabled(bool enabled)
{
    if (m_replayGainEnabled != enabled) {
        m_replayGainEnabled = enabled;
        QSettings settings;
        settings.setValue(QStringLiteral("audio/replayGainEnabled"), enabled);
        emit replayGainEnabledChanged();
        updateEffectiveVolume();
    }
}

void AudioPlayer::setVolume(float volume)
{
    if (!m_audioOutput) {
        return;
    }

    const float clampedVolume = qBound(0.0f, volume, 1.0f);
    if (!qFuzzyCompare(m_userVolume, clampedVolume)) {
        m_userVolume = clampedVolume;
        if (!m_isFadingToPause && m_player && m_player->playbackState() == QMediaPlayer::PlayingState) {
            m_fadeAnim.stop();
            updateEffectiveVolume();
        }
        emit volumeChanged(m_userVolume);

        // Сохраняем громкость в настройки приложения
        QSettings settings;
        settings.setValue(QStringLiteral("audio/volume"), clampedVolume);
    }
}

void AudioPlayer::setPreampFactor(float factor)
{
    m_preampFactor = qBound(0.1f, factor, 2.5f);
    updateEffectiveVolume();
}

QString AudioPlayer::formatTime(qint64 milliseconds) const
{
    if (milliseconds < 0) {
        milliseconds = 0;
    }

    const qint64 totalSeconds = milliseconds / 1000;
    const qint64 hours = totalSeconds / 3600;
    const qint64 minutes = (totalSeconds % 3600) / 60;
    const qint64 seconds = totalSeconds % 60;

    if (hours > 0) {
        return QStringLiteral("%1:%2:%3")
            .arg(hours)
            .arg(minutes, 2, 10, QChar('0'))
            .arg(seconds, 2, 10, QChar('0'));
    }

    return QStringLiteral("%1:%2")
        .arg(minutes, 2, 10, QChar('0'))
        .arg(seconds, 2, 10, QChar('0'));
}

int AudioPlayer::handleDroppedUrls(const QList<QUrl> &urls, bool appendOnly)
{
    if (urls.isEmpty()) {
        return 0;
    }

    const QStringList supportedExts = {
        QStringLiteral("mp3"), QStringLiteral("flac"), QStringLiteral("wav"),
        QStringLiteral("m4a"), QStringLiteral("alac"), QStringLiteral("ogg"),
        QStringLiteral("oga"), QStringLiteral("aac"), QStringLiteral("aiff"),
        QStringLiteral("aif"), QStringLiteral("wma"), QStringLiteral("opus"),
        QStringLiteral("wv"), QStringLiteral("ape"), QStringLiteral("mpc"),
        QStringLiteral("tta")
    };

    QStringList filesToPlay;

    auto collectFilesFromDir = [&](const QString &dirPath, auto &self) -> void {
        QDir dir(dirPath);
        const QFileInfoList entries = dir.entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot | QDir::Readable, QDir::Name);
        for (const QFileInfo &entry : entries) {
            if (entry.isDir()) {
                self(entry.absoluteFilePath(), self);
            } else if (entry.isFile()) {
                const QString ext = entry.suffix().toLower();
                if (supportedExts.contains(ext)) {
                    filesToPlay.append(entry.absoluteFilePath());
                }
            }
        }
    };

    for (const QUrl &url : urls) {
        const QString localPath = url.isLocalFile() ? url.toLocalFile() : url.toString();
        const QFileInfo info(localPath);
        if (info.isDir()) {
            collectFilesFromDir(info.absoluteFilePath(), collectFilesFromDir);
        } else if (info.isFile()) {
            const QString ext = info.suffix().toLower();
            if (supportedExts.contains(ext)) {
                filesToPlay.append(info.absoluteFilePath());
            }
        }
    }

    if (filesToPlay.isEmpty()) {
        return 0;
    }

    // Формируем список треков для очереди
    QVariantList queueTracks;
    queueTracks.reserve(filesToPlay.size());

    for (const QString &filePath : filesToPlay) {
        TrackRecord tr = DatabaseManager::instance().getTrackByPath(filePath);
        if (tr.id <= 0) {
            // Быстро читаем базовые теги через TagLib
            const QFileInfo fi(filePath);
            tr.filePath = filePath;
            tr.title = fi.completeBaseName();
            tr.fileSize = fi.size();
            tr.mtime = fi.lastModified().toSecsSinceEpoch();

            const std::wstring widePath = QDir::toNativeSeparators(filePath).toStdWString();
            TagLib::FileName fileName(widePath.c_str());
            TagLib::FileRef fileRef(fileName);
            if (!fileRef.isNull()) {
                if (fileRef.tag()) {
                    TagLib::Tag *tag = fileRef.tag();
                    const QString t = QString::fromStdWString(tag->title().toWString()).trimmed();
                    if (!t.isEmpty()) tr.title = t;
                    tr.artist = QString::fromStdWString(tag->artist().toWString()).trimmed();
                    tr.album = QString::fromStdWString(tag->album().toWString()).trimmed();
                    tr.year = static_cast<int>(tag->year());
                    tr.trackNumber = static_cast<int>(tag->track());
                }
                if (fileRef.audioProperties()) {
                    tr.durationMs = fileRef.audioProperties()->lengthInMilliseconds();
                }
            }
            // Сохраняем в базу данных
            tr.id = DatabaseManager::instance().insertOrUpdateTrack(tr);
        }

        QVariantMap item;
        item[QStringLiteral("id")] = tr.id;
        item[QStringLiteral("filePath")] = tr.filePath;
        item[QStringLiteral("title")] = tr.title.isEmpty() ? QFileInfo(tr.filePath).completeBaseName() : tr.title;
        item[QStringLiteral("artist")] = tr.artist;
        item[QStringLiteral("album")] = tr.album;
        item[QStringLiteral("durationMs")] = tr.durationMs;
        item[QStringLiteral("durationText")] = formatTime(tr.durationMs);
        item[QStringLiteral("rating")] = tr.rating;
        queueTracks.append(item);
    }

    const int totalCount = queueTracks.size();

    if (appendOnly && !m_playbackQueue.isEmpty()) {
        const int prevCount = m_playbackQueue.count();
        for (const QVariant &item : queueTracks) {
            m_playbackQueue.addTrack(item.toMap());
        }
        if (!isPlaying()) {
            playQueueIndex(prevCount);
        }
    } else {
        setQueue(queueTracks, 0);
    }

    return totalCount;
}

void AudioPlayer::playNextInQueue(const QVariantMap &track)
{
    if (track.isEmpty()) return;
    const int curIdx = m_playbackQueue.currentIndex();
    if (curIdx >= 0 && curIdx < m_playbackQueue.count()) {
        m_playbackQueue.insertTrack(curIdx + 1, track);
    } else {
        m_playbackQueue.addTrack(track);
    }
}

void AudioPlayer::addToQueue(const QVariantMap &track)
{
    if (track.isEmpty()) return;
    m_playbackQueue.addTrack(track);
}

void AudioPlayer::showInExplorer(const QString &localFilePath)
{
    if (localFilePath.isEmpty()) return;
    const QString nativePath = QDir::toNativeSeparators(localFilePath);
    // Открываем проводник с фокусом и выделением файла
    QProcess::startDetached(QStringLiteral("explorer.exe"), { QStringLiteral("/select,"), nativePath });
}

QVariantMap AudioPlayer::getTrackProperties(const QString &localFilePath)
{
    QVariantMap result;
    if (localFilePath.isEmpty() || !QFile::exists(localFilePath)) {
        return result;
    }

    const QFileInfo fi(localFilePath);
    result[QStringLiteral("filePath")] = QDir::toNativeSeparators(localFilePath);
    result[QStringLiteral("fileName")] = fi.fileName();
    result[QStringLiteral("format")] = fi.suffix().toUpper();

    // Размер файла
    const qint64 bytes = fi.size();
    if (bytes >= 1024 * 1024) {
        result[QStringLiteral("fileSizeText")] = QStringLiteral("%1 МБ").arg(QString::number(bytes / (1024.0 * 1024.0), 'f', 2));
    } else {
        result[QStringLiteral("fileSizeText")] = QStringLiteral("%1 КБ").arg(QString::number(bytes / 1024.0, 'f', 1));
    }

    result[QStringLiteral("lastModified")] = fi.lastModified().toString(QStringLiteral("dd.MM.yyyy hh:mm"));

    // Извлекаем свойства аудио через TagLib
    const std::wstring widePath = QDir::toNativeSeparators(localFilePath).toStdWString();
    TagLib::FileName fileName(widePath.c_str());
    TagLib::FileRef fileRef(fileName);

    if (!fileRef.isNull()) {
        if (fileRef.tag()) {
            TagLib::Tag *tag = fileRef.tag();
            result[QStringLiteral("title")] = QString::fromStdWString(tag->title().toWString()).trimmed();
            result[QStringLiteral("artist")] = QString::fromStdWString(tag->artist().toWString()).trimmed();
            result[QStringLiteral("album")] = QString::fromStdWString(tag->album().toWString()).trimmed();
            result[QStringLiteral("genre")] = QString::fromStdWString(tag->genre().toWString()).trimmed();
            result[QStringLiteral("year")] = static_cast<int>(tag->year());
            result[QStringLiteral("trackNumber")] = static_cast<int>(tag->track());
        }
        if (fileRef.audioProperties()) {
            TagLib::AudioProperties *props = fileRef.audioProperties();
            const int durMs = props->lengthInMilliseconds();
            result[QStringLiteral("durationText")] = formatTime(durMs);
            result[QStringLiteral("bitrate")] = QStringLiteral("%1 кбит/с").arg(props->bitrate());
            result[QStringLiteral("sampleRate")] = QStringLiteral("%1 Гц").arg(props->sampleRate());
            result[QStringLiteral("channels")] = QStringLiteral("%1 (%2)")
                .arg(props->channels())
                .arg(props->channels() == 2 ? QStringLiteral("Стерео") : (props->channels() == 1 ? QStringLiteral("Моно") : QStringLiteral("Многоканальный")));
        }
    }

    if (result.value(QStringLiteral("title")).toString().isEmpty()) {
        result[QStringLiteral("title")] = fi.completeBaseName();
    }

    return result;
}

bool AudioPlayer::updateTrackTags(const QString &localFilePath,
                                  const QString &newTitle,
                                  const QString &newArtist,
                                  const QString &newAlbum,
                                  int newYear,
                                  const QString &newGenre,
                                  int newTrackNumber)
{
    if (localFilePath.isEmpty() || !QFile::exists(localFilePath)) {
        return false;
    }

    const bool saved = runWithFileUnlocked(localFilePath, [&]() {
        const std::wstring widePath = QDir::toNativeSeparators(localFilePath).toStdWString();
        TagLib::FileName fileName(widePath.c_str());
        TagLib::FileRef fileRef(fileName);

        if (fileRef.isNull() || !fileRef.tag()) {
            return false;
        }

        TagLib::Tag *tag = fileRef.tag();
        tag->setTitle(TagLib::String(newTitle.trimmed().toStdWString()));
        tag->setArtist(TagLib::String(newArtist.trimmed().toStdWString()));
        tag->setAlbum(TagLib::String(newAlbum.trimmed().toStdWString()));
        tag->setGenre(TagLib::String(newGenre.trimmed().toStdWString()));
        tag->setYear(newYear > 0 ? newYear : 0);
        tag->setTrack(newTrackNumber > 0 ? newTrackNumber : 0);

        return fileRef.save();
    });
    if (!saved) {
        return false;
    }

    // Обновляем запись в базе данных SQLite
    TrackRecord tr = DatabaseManager::instance().getTrackByPath(localFilePath);
    if (tr.id > 0) {
        tr.title = newTitle.trimmed();
        tr.artist = newArtist.trimmed();
        tr.album = newAlbum.trimmed();
        tr.year = newYear;
        tr.genre = newGenre.trimmed();
        tr.trackNumber = newTrackNumber;
        tr.mtime = QFileInfo(localFilePath).lastModified().toSecsSinceEpoch();
        DatabaseManager::instance().insertOrUpdateTrack(tr);
    }

    // Если сейчас играет именно этот трек, обновляем отображение
    if (m_currentFilePath == localFilePath) {
        m_trackTitle = newTitle.trimmed().isEmpty() ? QFileInfo(localFilePath).completeBaseName() : newTitle.trimmed();
        m_artist = newArtist.trimmed();
        m_album = newAlbum.trimmed();
        emit trackTitleChanged();
        emit artistChanged();
        emit albumChanged();
    }

    return true;
}

// ================== ТАЙМЕР СНА (SLEEP TIMER) ==================

QString AudioPlayer::sleepTimerFormatted() const
{
    if (m_sleepTimerStopAfterTrack) {
        return tr("После трека");
    }
    if (m_sleepTimerRemainingSec <= 0) {
        return QString();
    }
    const int mins = m_sleepTimerRemainingSec / 60;
    const int secs = m_sleepTimerRemainingSec % 60;
    return QStringLiteral("%1:%2")
        .arg(mins, 2, 10, QChar('0'))
        .arg(secs, 2, 10, QChar('0'));
}

void AudioPlayer::startSleepTimer(int minutes)
{
    m_sleepTimerStopAfterTrack = false;
    if (minutes <= 0) {
        cancelSleepTimer();
        return;
    }
    m_sleepTimerRemainingSec = minutes * 60;
    if (!m_sleepTimer) {
        m_sleepTimer = new QTimer(this);
        m_sleepTimer->setInterval(1000);
        connect(m_sleepTimer, &QTimer::timeout, this, [this]() {
            if (m_sleepTimerRemainingSec > 0) {
                m_sleepTimerRemainingSec--;
                emit sleepTimerChanged();
                if (m_sleepTimerRemainingSec <= 0) {
                    cancelSleepTimer();
                    fadeVolume(0.0f, 600, [this]() {
                        if (m_player) {
                            m_player->pause();
                        }
                    });
                }
            }
        });
    }
    m_sleepTimer->start();
    emit sleepTimerChanged();
}

void AudioPlayer::cancelSleepTimer()
{
    m_sleepTimerRemainingSec = 0;
    m_sleepTimerStopAfterTrack = false;
    if (m_sleepTimer && m_sleepTimer->isActive()) {
        m_sleepTimer->stop();
    }
    emit sleepTimerChanged();
}

void AudioPlayer::setSleepTimerStopAfterTrack(bool enabled)
{
    if (m_sleepTimerStopAfterTrack == enabled)
        return;
    m_sleepTimerStopAfterTrack = enabled;
    if (enabled && m_sleepTimer && m_sleepTimer->isActive()) {
        m_sleepTimer->stop();
        m_sleepTimerRemainingSec = 0;
    }
    emit sleepTimerChanged();
}

void AudioPlayer::setCloseToTray(bool enabled)
{
    if (m_closeToTray == enabled)
        return;
    m_closeToTray = enabled;
    QSettings settings;
    settings.setValue(QStringLiteral("window/closeToTray"), m_closeToTray);
    emit closeToTrayChanged();
}

// ================== УПРАВЛЕНИЕ КЭШЕМ ОБЛОЖЕК ==================

qint64 AudioPlayer::getCoverCacheSizeBytes() const
{
    const QString cacheDir = DatabaseManager::instance().coverCacheDirectory();
    QDir dir(cacheDir);
    if (!dir.exists())
        return 0;

    qint64 total = 0;
    const QFileInfoList list = dir.entryInfoList(QDir::Files | QDir::NoDotAndDotDot);
    for (const QFileInfo &fi : list) {
        total += fi.size();
    }
    return total;
}

QString AudioPlayer::getCoverCacheSizeFormatted() const
{
    const qint64 bytes = getCoverCacheSizeBytes();
    if (bytes >= 1024 * 1024) {
        return QStringLiteral("%1 МБ").arg(QString::number(bytes / (1024.0 * 1024.0), 'f', 1));
    } else if (bytes >= 1024) {
        return QStringLiteral("%1 КБ").arg(QString::number(bytes / 1024.0, 'f', 0));
    } else {
        return QStringLiteral("%1 байт").arg(bytes);
    }
}

bool AudioPlayer::clearCoverCache()
{
    const QString cacheDir = DatabaseManager::instance().coverCacheDirectory();
    QDir dir(cacheDir);
    if (!dir.exists())
        return true;

    bool ok = true;
    const QFileInfoList list = dir.entryInfoList(QDir::Files | QDir::NoDotAndDotDot);
    for (const QFileInfo &fi : list) {
        if (!QFile::remove(fi.absoluteFilePath())) {
            ok = false;
        }
    }
    emit coverCacheCleared();
    return ok;
}



// ==================== УПРАВЛЕНИЕ УСТРОЙСТВАМИ ВЫВОДА ЗВУКА ====================

QVariantList AudioPlayer::audioDevices() const
{
    return m_audioDevicesList;
}

QString AudioPlayer::currentAudioDeviceName() const
{
    if (m_audioOutput && !m_audioOutput->device().isNull()) {
        return m_audioOutput->device().description();
    }
    return QMediaDevices::defaultAudioOutput().description();
}

QString AudioPlayer::currentAudioDeviceId() const
{
    if (m_audioOutput && !m_audioOutput->device().isNull()) {
        return QString::fromLatin1(m_audioOutput->device().id().toHex());
    }
    return QString::fromLatin1(QMediaDevices::defaultAudioOutput().id().toHex());
}

QString AudioPlayer::currentAudioDeviceIcon() const
{
    return detectDeviceIcon(currentAudioDeviceName());
}

QString AudioPlayer::detectDeviceIcon(const QString &description) const
{
    const QString lower = description.toLower();
    if (lower.contains(QStringLiteral("headphone")) ||
        lower.contains(QStringLiteral("наушник")) ||
        lower.contains(QStringLiteral("earphone")) ||
        lower.contains(QStringLiteral("buds")) ||
        lower.contains(QStringLiteral("airpods")) ||
        lower.contains(QStringLiteral("iem")) ||
        lower.contains(QStringLiteral("headset")) ||
        lower.contains(QStringLiteral("гарнитур"))) {
        return QStringLiteral("output_buds");
    }
    if (lower.contains(QStringLiteral("dac")) ||
        lower.contains(QStringLiteral("usb")) ||
        lower.contains(QStringLiteral("spdif")) ||
        lower.contains(QStringLiteral("s/pdif")) ||
        lower.contains(QStringLiteral("optical")) ||
        lower.contains(QStringLiteral("цифров"))) {
        return QStringLiteral("devices");
    }
    return QStringLiteral("output_speaker");
}

void AudioPlayer::updateAudioDevicesList()
{
    m_audioDevicesList.clear();
    const auto outputs = QMediaDevices::audioOutputs();
    const QAudioDevice currentDev = (m_audioOutput && !m_audioOutput->device().isNull())
        ? m_audioOutput->device()
        : QMediaDevices::defaultAudioOutput();

    for (const auto &dev : outputs) {
        QVariantMap item;
        const QString hexId = QString::fromLatin1(dev.id().toHex());
        item[QStringLiteral("id")] = hexId;
        item[QStringLiteral("name")] = dev.description();
        item[QStringLiteral("isDefault")] = dev.isDefault();
        item[QStringLiteral("isSelected")] = (dev == currentDev);
        item[QStringLiteral("iconName")] = detectDeviceIcon(dev.description());
        m_audioDevicesList.append(item);
    }

    emit audioDevicesChanged();
    emit audioDeviceChanged();
}

void AudioPlayer::selectAudioDevice(const QString &deviceId)
{
    if (!m_audioOutput) return;

    const auto outputs = QMediaDevices::audioOutputs();
    for (const auto &dev : outputs) {
        if (QString::fromLatin1(dev.id().toHex()) == deviceId) {
            m_audioOutput->setDevice(dev);
            if (m_standbyAudioOutput) {
                m_standbyAudioOutput->setDevice(dev);
            }
            {
                QMutexLocker devLock(&m_eqDeviceMutex);
                m_eqConfiguredDevice = dev;
            }
            resetEqualizerBuffers();
            m_eqFallbackBypass.store(false, std::memory_order_release);
            QSettings settings;
            settings.setValue(QStringLiteral("audio/outputDeviceId"), deviceId);
            updateAudioDevicesList();
            updateEffectiveVolume();
            return;
        }
    }
}

void AudioPlayer::selectDefaultAudioDevice()
{
    if (!m_audioOutput) return;
    const auto defDev = QMediaDevices::defaultAudioOutput();
    m_audioOutput->setDevice(defDev);
    if (m_standbyAudioOutput) {
        m_standbyAudioOutput->setDevice(defDev);
    }
    {
        QMutexLocker devLock(&m_eqDeviceMutex);
        m_eqConfiguredDevice = defDev;
    }
    resetEqualizerBuffers();
    m_eqFallbackBypass.store(false, std::memory_order_release);
    QSettings settings;
    settings.remove(QStringLiteral("audio/outputDeviceId"));
    updateAudioDevicesList();
    updateEffectiveVolume();
}

void AudioPlayer::refreshAudioDevices()
{
    updateAudioDevicesList();
}


void AudioPlayer::setPlaybackRate(qreal rate)
{
    rate = qBound(0.5, rate, 2.0);
    if (qAbs(m_playbackRate - rate) < 0.001) {
        return;
    }

    m_playbackRate = rate;
    if (m_player) {
        m_player->setPlaybackRate(m_playbackRate);
    }
    QSettings s;
    s.setValue(QStringLiteral("audio/playbackRate"), m_playbackRate);
    emit playbackRateChanged();
}

void AudioPlayer::cyclePlaybackRate()
{
    // Циклическое переключение популярных скоростей: 1.0x -> 1.25x -> 1.5x -> 2.0x -> 0.75x -> 1.0x
    static const std::vector<qreal> speeds = {1.0, 1.25, 1.5, 2.0, 0.75};
    qreal nextSpeed = 1.0;
    for (size_t i = 0; i < speeds.size(); ++i) {
        if (qAbs(m_playbackRate - speeds[i]) < 0.05) {
            nextSpeed = speeds[(i + 1) % speeds.size()];
            break;
        }
    }
    setPlaybackRate(nextSpeed);
}

void AudioPlayer::setSkipSilence(bool enabled)
{
    if (m_skipSilence == enabled) {
        return;
    }

    m_skipSilence = enabled;
    QSettings s;
    s.setValue(QStringLiteral("audio/skipSilence"), m_skipSilence);
    emit skipSilenceChanged();

    if (m_skipSilence) {
        if (m_currentStartTrimMs == 0 && m_silenceDetector && !m_currentFilePath.isEmpty()) {
            if (!m_silenceDetector->hasCached(m_currentFilePath, m_currentStartTrimMs, m_currentEndTrimMs)) {
                m_silenceDetector->analyzeFile(m_currentFilePath, duration());
            }
        }
        checkAndApplyStartSilenceTrim();
    }
}

void AudioPlayer::onSilenceDetected(const QString &filePath, qint64 startTrimMs, qint64 endTrimMs)
{
    if (filePath != m_currentFilePath) {
        return;
    }

    m_currentStartTrimMs = startTrimMs;
    m_currentEndTrimMs = endTrimMs;

    if (m_skipSilence) {
        checkAndApplyStartSilenceTrim();
    }
}

void AudioPlayer::checkAndApplyStartSilenceTrim()
{
    if (!m_skipSilence || m_currentStartTrimMs <= 300) {
        return;
    }
    if (!m_player) {
        return;
    }

    // Если воспроизведение находится в начале трека до окончания тишины, перематываем к началу музыки
    if (m_player->position() < m_currentStartTrimMs) {
        m_player->setPosition(m_currentStartTrimMs);
        m_lastReportedPos = m_currentStartTrimMs;
        emit positionChanged(m_currentStartTrimMs);
    }
}

void AudioPlayer::setupActivePlayerConnections()
{
    for (const auto &conn : m_playerConnections) {
        disconnect(conn);
    }
    m_playerConnections.clear();

    if (!m_player) {
        m_eqPlayingFlag.store(false, std::memory_order_release);
        return;
    }

    m_eqPlayingFlag.store(m_player->playbackState() == QMediaPlayer::PlayingState, std::memory_order_release);

    // Изменение состояния воспроизведения
    m_playerConnections.append(connect(m_player, &QMediaPlayer::playbackStateChanged, this, [this](QMediaPlayer::PlaybackState state) {
        m_eqPlayingFlag.store(state == QMediaPlayer::PlayingState, std::memory_order_release);
        if (state == QMediaPlayer::PlayingState) {
            m_consecutivePlaybackFailures = 0;
            m_wasPlayingBeforeQuit = true;
            m_activePlayTimer.restart();
            m_posElapsedTimer.restart();
            if (m_player->position() > 0) {
                m_lastReportedPos = m_player->position();
            }
            m_smoothPosTimer->start();
            if (m_playbackWatchdogTimer && !m_playbackWatchdogTimer->isActive()) {
                m_watchdogLastPos = -1;
                m_watchdogStallCount = 0;
                m_playbackWatchdogTimer->start();
            }
        } else {
            if (m_playbackWatchdogTimer && m_playbackWatchdogTimer->isActive()) {
                m_playbackWatchdogTimer->stop();
            }
            if (state == QMediaPlayer::PausedState) {
                m_wasPlayingBeforeQuit = false;
            }
            m_smoothPosTimer->stop();
            m_posElapsedTimer.invalidate();
            if (m_activePlayTimer.isValid()) {
                m_realListenedMs += m_activePlayTimer.elapsed();
                m_activePlayTimer.invalidate();
            }
            if (state == QMediaPlayer::StoppedState) {
                flushEqualizerBuffersOnly();
            }
        }
        emit isPlayingChanged();
    }));

    // Отслеживание позиции и триггер бесшовного перехода (Gapless / Crossfade)
    m_playerConnections.append(connect(m_player, &QMediaPlayer::positionChanged, this, [this](qint64 position) {
        if (m_pendingRestorePosition > 0) {
            applyPendingRestorePosition();
            return;
        }
        if (position > 0) {
            m_lastReportedPos = position;
        }
        m_posElapsedTimer.restart();

        // Пропуск тишины в конце трека (Skip silence at lead-out)
        if (m_skipSilence && m_currentEndTrimMs > 0 && position >= m_currentEndTrimMs) {
            const qint64 trackDur = duration();
            if (trackDur > 0 && (trackDur - m_currentEndTrimMs > 1000)) {
                m_currentEndTrimMs = 0;
                playNext();
                return;
            }
        }

        // Проверка точки перехода для Gapless / Crossfade
        const qint64 trackDur = duration();
        if (trackDur > 3000 && !m_isCrossfading && !m_playbackQueue.isEmpty()) {
            const qint64 remainingMs = trackDur - position;
            const qint64 xfadeDuration = m_crossfadeMs;

            // 1. Предзагрузка следующего трека на standby player
            const qint64 preloadWindow = (xfadeDuration > 0) ? (xfadeDuration + 2500) : 2500;
            if (remainingMs <= preloadWindow && !m_standbyPreloaded) {
                preloadNextTrack();
            }

            // 2. Старт перехода
            if (xfadeDuration > 0) {
                if (remainingMs <= xfadeDuration && m_standbyPreloaded) {
                    startCrossfade(xfadeDuration);
                }
            } else {
                const auto standbyStatus = m_standbyPlayer ? m_standbyPlayer->mediaStatus() : QMediaPlayer::NoMedia;
                const bool standbyReady = (standbyStatus == QMediaPlayer::LoadedMedia
                                        || standbyStatus == QMediaPlayer::BufferedMedia);
                if (remainingMs <= 120 && m_standbyPreloaded && standbyReady) {
                    performGaplessTransition();
                }
            }
        }

        emit positionChanged(position);
    }));

    // Длительность
    m_playerConnections.append(connect(m_player, &QMediaPlayer::durationChanged, this, [this](qint64 duration) {
        applyPendingRestorePosition();
        emit durationChanged(duration);
    }));

    // Возможность перемотки
    m_playerConnections.append(connect(m_player, &QMediaPlayer::seekableChanged, this, [this](bool seekable) {
        if (seekable) {
            applyPendingRestorePosition();
        }
    }));

    // Ошибки воспроизведения
    m_playerConnections.append(connect(m_player, &QMediaPlayer::errorOccurred, this, [this](QMediaPlayer::Error error, const QString &errorString) {
        qWarning() << "QMediaPlayer error:" << error << errorString << "file:" << m_currentFilePath;
        if (m_player->playbackState() == QMediaPlayer::PlayingState) {
            return;
        }
        if (m_player->mediaStatus() == QMediaPlayer::InvalidMedia
            || m_player->playbackState() == QMediaPlayer::StoppedState) {
            handlePlaybackFailure(m_currentFilePath, errorString);
        }
    }));

    // Статус медиа и завершение трека
    m_playerConnections.append(connect(m_player, &QMediaPlayer::mediaStatusChanged, this, [this](QMediaPlayer::MediaStatus status) {
        if (status == QMediaPlayer::LoadedMedia || status == QMediaPlayer::BufferedMedia) {
            applyPendingRestorePosition();
            if (m_player) {
                m_player->setPlaybackRate(m_playbackRate);
            }
            if (m_skipSilence) {
                checkAndApplyStartSilenceTrim();
            }
            if (m_pendingFadeInOnReady) {
                m_pendingFadeInOnReady = false;
                const int fadeInMs = m_crossfadeMs > 0 ? qBound(120, m_crossfadeMs / 4, 260) : 130;
                fadeVolume(effectiveVolume(), fadeInMs);
            }
            if (m_pendingAutoPlayStart && m_pendingRestorePosition <= 0
                && m_player && m_player->playbackState() != QMediaPlayer::PlayingState) {
                m_pendingAutoPlayStart = false;
                play();
            } else {
                m_pendingAutoPlayStart = false;
            }
        } else if (status == QMediaPlayer::InvalidMedia) {
            qWarning() << "QMediaPlayer::InvalidMedia for:" << m_currentFilePath;
            m_pendingRestorePosition = 0;
            m_pendingAutoPlay = false;
            emit trackPlaybackError(m_currentFilePath, tr("Не удалось открыть аудиофайл"));
            if (!m_playbackQueue.isEmpty()) {
                QTimer::singleShot(500, this, [this]() {
                    if (m_player && m_player->playbackState() == QMediaPlayer::StoppedState) {
                        m_playbackQueue.playNext(true);
                    }
                });
            }
        } else if (status == QMediaPlayer::EndOfMedia) {
            flushCurrentPlaySession(false);
            emit trackFinished();
            if (m_sleepTimerStopAfterTrack) {
                cancelSleepTimer();
                fadeVolume(0.0f, 400, [this]() {
                    if (m_player) {
                        m_player->pause();
                    }
                });
                return;
            }
            if (m_standbyPreloaded && !m_isCrossfading) {
                performGaplessTransition();
            } else if (!m_isCrossfading && !m_playbackQueue.isEmpty()) {
                m_playbackQueue.playNext(true);
            }
        }
    }));

    // Синхронизируем длительность и позицию нового активного плеера с UI
    emit durationChanged(duration());
    emit positionChanged(position());
}

void AudioPlayer::preloadNextTrack()
{
    if (m_standbyPreloaded || m_isCrossfading || m_playbackQueue.isEmpty()) {
        return;
    }

    const int nextIdx = m_playbackQueue.nextIndex();
    if (nextIdx < 0 || nextIdx >= m_playbackQueue.tracks().size()) {
        return;
    }

    const QVariantMap item = m_playbackQueue.tracks().at(nextIdx).toMap();
    const QString nextFilePath = item.value(QStringLiteral("filePath")).toString();
    const bool isNextOnline = item.value(QStringLiteral("isOnline")).toBool()
        || nextFilePath.startsWith(QLatin1String("online:"), Qt::CaseInsensitive)
        || nextFilePath.startsWith(QLatin1String("http://"), Qt::CaseInsensitive)
        || nextFilePath.startsWith(QLatin1String("https://"), Qt::CaseInsensitive);

    if (isNextOnline) {
        const QString nextArtist = item.value(QStringLiteral("artist")).toString();
        const QString nextTitle = item.value(QStringLiteral("title")).toString();
        SpotifyManager *sm = SpotifyManager::instance();
        if (sm && !nextArtist.isEmpty() && !nextTitle.isEmpty()) {
            sm->prefetchTrackStream(nextArtist, nextTitle);
        }
        return;
    }

    if (nextFilePath.isEmpty() || !QFile::exists(nextFilePath)) {
        return;
    }

    m_standbyFilePath = nextFilePath;
    m_standbyQueueIndex = nextIdx;
    m_standbyPreloaded = true;

    // Вычисляем ReplayGain для следующего трека
    m_standbyReplayGainFactor = 1.0f;
#ifdef Q_OS_WIN
    const std::wstring wideNextPath = QDir::toNativeSeparators(nextFilePath).toStdWString();
    TagLib::FileRef f(wideNextPath.c_str());
#else
    const QByteArray utf8NextPath = nextFilePath.toUtf8();
    TagLib::FileRef f(utf8NextPath.constData());
#endif
    if (!f.isNull() && f.file() && f.file()->properties().contains("REPLAYGAIN_TRACK_GAIN")) {
        const QString gainStr = QString::fromStdString(f.file()->properties()["REPLAYGAIN_TRACK_GAIN"].front().to8Bit(true));
        const QString numStr = gainStr.split(QLatin1Char(' ')).first();
        bool ok = false;
        const double gainDb = numStr.toDouble(&ok);
        if (ok) {
            m_standbyReplayGainFactor = static_cast<float>(std::pow(10.0, gainDb / 20.0));
        }
    }

    if (m_standbyAudioOutput) {
        m_standbyAudioOutput->setVolume(0.0f);
    }
    if (m_standbyPlayer) {
        m_standbyPlayer->setSource(QUrl::fromLocalFile(nextFilePath));
        m_standbyPlayer->setPlaybackRate(m_playbackRate);
        m_standbyPlayer->pause(); // буферизация в памяти
    }
}

void AudioPlayer::startCrossfade(qint64 durationMs)
{
    if (m_isCrossfading || !m_standbyPreloaded || durationMs <= 0) {
        return;
    }

    m_isCrossfading = true;
    m_eqCrossfadingFlag.store(true, std::memory_order_release);
    m_crossfadeHandoffDone = false;
    m_crossfadeDurationMs = durationMs;
    m_crossfadeElapsed = 0;
    m_crossfadeClock.restart();

    // На время двойного кроссфейда переводим вывод на нативный QAudioOutput и очищаем DSP-буфер
    if (m_eqDsp.isEnabled() || m_wasapiExclusive.load(std::memory_order_acquire)) {
        if (m_player) {
            m_player->setAudioBufferOutput(nullptr);
        }
        if (m_eqWorkerObj) {
            QMetaObject::invokeMethod(m_eqWorkerObj, [this]() {
                flushWorkerBuffersOnly();
                if (m_wasapiEngine && m_wasapiEngine->isOpen()) {
                    m_wasapiEngine->close();
                    m_wasapiEngineDevice = QAudioDevice{};
                    m_wasapiEngineFormat = QAudioFormat{};
                }
            }, Qt::BlockingQueuedConnection);
        }
        if (m_audioOutput) {
            m_audioOutput->setVolume(effectiveVolume());
        }
    }

    if (m_standbyPlayer) {
        m_standbyPlayer->setPlaybackRate(m_playbackRate);
        m_standbyPlayer->play();
    }

    if (m_crossfadeTimer) {
        m_crossfadeTimer->start();
    }
}

void AudioPlayer::performCrossfadeHandoff()
{
    if (m_standbyFilePath.isEmpty()) {
        return;
    }

    m_isTransitionHandoff = true;
    readMetadata(m_standbyFilePath);
    m_currentFilePath = m_standbyFilePath;
    emit currentFilePathChanged();
    emit durationChanged(duration());
    emit positionChanged(position());

    m_playbackQueue.playNext(true);
    m_isTransitionHandoff = false;
}

void AudioPlayer::finishCrossfade()
{
    if (!m_isCrossfading) {
        return;
    }

    if (!m_crossfadeHandoffDone) {
        m_crossfadeHandoffDone = true;
        performCrossfadeHandoff();
    }

    // Сначала меняем роли и переподключаем сигналы, чтобы stop() старого плеера не сбросил DSP-буферы нового
    std::swap(m_player, m_standbyPlayer);
    std::swap(m_audioOutput, m_standbyAudioOutput);

    if (m_standbyPlayer) {
        m_standbyPlayer->setAudioBufferOutput(nullptr);
    }
    const bool needDspTap = m_eqDsp.isEnabled() || m_wasapiExclusive.load(std::memory_order_acquire);
    if (m_player) {
        m_player->setAudioBufferOutput(needDspTap ? m_audioBufferOutput : nullptr);
    }

    m_replayGainFactor = m_standbyReplayGainFactor;
    m_isCrossfading = false;
    m_eqCrossfadingFlag.store(false, std::memory_order_release);
    m_standbyPreloaded = false;
    m_standbyFilePath.clear();
    m_standbyQueueIndex = -1;

    setupActivePlayerConnections();
    if (m_standbyPlayer) {
        m_standbyPlayer->stop();
    }
    if (m_standbyAudioOutput) {
        m_standbyAudioOutput->setVolume(0.0f);
    }
    m_eqFallbackBypass.store(false, std::memory_order_release);
    updateEffectiveVolume();
    emit isPlayingChanged();
}

void AudioPlayer::performGaplessTransition()
{
    if (!m_standbyPreloaded || m_standbyFilePath.isEmpty()) {
        return;
    }

    const QString incomingPath = m_standbyFilePath;
    const float incomingGainFactor = m_standbyReplayGainFactor;
    const bool needDspTap = m_eqDsp.isEnabled() || m_wasapiExclusive.load(std::memory_order_acquire);
    const float standbyGain = m_replayGainEnabled ? incomingGainFactor : 1.0f;
    const float targetVol = isDspOutputActive()
        ? 0.0f
        : qBound(0.0f, m_userVolume * m_preampFactor * standbyGain, 1.0f);

    // Подключаем захват буферов до запуска standbyPlayer, чтобы не потерять первые сэмплы трека
    if (m_standbyPlayer) {
        m_standbyPlayer->setAudioBufferOutput(needDspTap ? m_audioBufferOutput : nullptr);
        m_standbyPlayer->setPlaybackRate(m_playbackRate);
    }
    if (m_standbyAudioOutput) {
        m_standbyAudioOutput->setVolume(targetVol);
    }
    if (m_standbyPlayer) {
        m_standbyPlayer->play();
    }

    // Меняем роли плееров и перепривязываем сигналы ДО stop() старого плеера и чтения метаданных
    std::swap(m_player, m_standbyPlayer);
    std::swap(m_audioOutput, m_standbyAudioOutput);

    m_replayGainFactor = incomingGainFactor;
    m_standbyPreloaded = false;
    m_standbyFilePath.clear();
    m_standbyQueueIndex = -1;
    m_eqFallbackBypass.store(false, std::memory_order_release);

    setupActivePlayerConnections();
    if (m_standbyPlayer) {
        m_standbyPlayer->setAudioBufferOutput(nullptr);
        m_standbyPlayer->stop();
    }
    if (m_standbyAudioOutput) {
        m_standbyAudioOutput->setVolume(0.0f);
    }

    m_isTransitionHandoff = true;
    readMetadata(incomingPath);
    m_currentFilePath = incomingPath;
    emit currentFilePathChanged();
    emit durationChanged(duration());
    emit positionChanged(position());
    m_playbackQueue.playNext(true);
    m_isTransitionHandoff = false;

    updateEffectiveVolume();
    emit isPlayingChanged();
}

void AudioPlayer::cancelCrossfade()
{
    if (m_crossfadeTimer && m_crossfadeTimer->isActive()) {
        m_crossfadeTimer->stop();
    }
    m_isCrossfading = false;
    m_eqCrossfadingFlag.store(false, std::memory_order_release);
    m_crossfadeHandoffDone = false;
    if (m_standbyPlayer) {
        m_standbyPlayer->stop();
    }
    if (m_standbyAudioOutput) {
        m_standbyAudioOutput->setVolume(0.0f);
    }
    m_standbyPreloaded = false;
    m_standbyFilePath.clear();
    m_standbyQueueIndex = -1;
    updateEffectiveVolume();
}

bool AudioPlayer::autoDownloadVinylArt() const
{
    return VinylArtManager::instance()->autoDownloadVinylArt();
}

void AudioPlayer::setAutoDownloadVinylArt(bool enabled)
{
    VinylArtManager::instance()->setAutoDownloadVinylArt(enabled);
}

void AudioPlayer::resetVinylArt()
{
    VinylArtManager::instance()->resetVinylArt(m_currentFilePath, m_artist, m_album);
}

bool AudioPlayer::setCustomVinylArt(const QString &sourceImagePath)
{
    return VinylArtManager::instance()->setCustomVinylArt(m_currentFilePath, m_artist, m_album, sourceImagePath, m_trackTitle);
}

void AudioPlayer::searchVinylArt()
{
    VinylArtManager::instance()->searchVinylArt(m_currentFilePath, m_artist, m_album, m_trackTitle);
}

void AudioPlayer::clearVinylCache()
{
    VinylArtManager::instance()->clearVinylCache();
}

void AudioPlayer::quitApplication()
{
    QCoreApplication::quit();
}

bool AudioPlayer::deleteTrack(int trackId, bool deleteFileFromDisk)
{
    if (m_currentTrackId == trackId) {
        stop();
        m_currentFilePath.clear();
        m_hasTrack = false;
        m_trackTitle.clear();
        m_artist.clear();
        m_album.clear();
        m_coverArtUrl.clear();
        m_hasCover = false;
        m_currentTrackId = -1;
        emit isPlayingChanged();
        emit trackTitleChanged();
        emit artistChanged();
        emit albumChanged();
        emit coverArtUrlChanged();
        emit hasCoverChanged();
        emit currentTrackIdChanged();
    }
    return DatabaseManager::instance().deleteTrack(trackId, deleteFileFromDisk);
}

bool AudioPlayer::wasapiExclusive() const
{
    return m_wasapiExclusive.load(std::memory_order_acquire);
}

void AudioPlayer::setWasapiExclusive(bool enabled)
{
    if (m_wasapiExclusive.load(std::memory_order_acquire) == enabled) {
        return;
    }
    m_wasapiExclusive.store(enabled, std::memory_order_release);
    if (m_player && !m_isDsdTrack) {
        const bool needTap = m_eqDsp.isEnabled() || enabled;
        m_player->setAudioBufferOutput(needTap ? m_audioBufferOutput : nullptr);
    }
    m_eqFallbackBypass.store(false, std::memory_order_release);
    resetEqualizerBuffers();
    if (!enabled) {
        setActiveOutputModeText(QString());
    }
    updateEffectiveVolume();
    emit wasapiExclusiveChanged();
}

int AudioPlayer::wasapiBufferMs() const
{
    return m_wasapiBufferMs.load(std::memory_order_acquire);
}

void AudioPlayer::setWasapiBufferMs(int ms)
{
    const int clamped = qBound(25, ms, 500);
    if (m_wasapiBufferMs.load(std::memory_order_acquire) == clamped) {
        return;
    }
    m_wasapiBufferMs.store(clamped, std::memory_order_release);
    if (m_wasapiExclusive.load(std::memory_order_acquire)) {
        resetEqualizerBuffers();
    }
    emit wasapiBufferMsChanged();
}

QString AudioPlayer::activeOutputModeText() const
{
    return m_activeOutputModeText;
}

void AudioPlayer::setActiveOutputModeText(const QString &text)
{
    if (m_activeOutputModeText != text) {
        m_activeOutputModeText = text;
        emit activeOutputModeTextChanged();
    }
}

bool AudioPlayer::isDspOutputActive() const
{
    return (m_eqDsp.isEnabled() || m_wasapiExclusive.load(std::memory_order_acquire))
        && !m_eqCrossfadingFlag.load(std::memory_order_acquire)
        && !m_eqFallbackBypass.load(std::memory_order_acquire);
}

void AudioPlayer::updateEqualizer(bool enabled,
                                  double preampDb,
                                  const QVariantList &gains,
                                  double bassDb,
                                  double trebleDb,
                                  double balance,
                                  bool mono)
{
    const bool wasEnabled = m_eqDsp.isEnabled();

    std::vector<double> gainVec;
    gainVec.reserve(gains.size());
    for (const QVariant &v : gains) {
        gainVec.push_back(v.toDouble());
    }

    // При уже включённом эквалайзере меняем только целевые коэффициенты — плавное сглаживание
    // внутри AudioEqualizerDsp перестроит фильтры без сброса буферов и без щелчков.
    m_eqDsp.configure(enabled, preampDb, gainVec, bassDb, trebleDb, balance, mono);

    if (enabled != wasEnabled) {
        if (m_player && !m_isDsdTrack) {
            const bool needTap = enabled || m_wasapiExclusive.load(std::memory_order_acquire);
            m_player->setAudioBufferOutput(needTap ? m_audioBufferOutput : nullptr);
        }
        m_eqFallbackBypass.store(false, std::memory_order_release);
        resetEqualizerBuffers();
    }
    updateEffectiveVolume();
}

void AudioPlayer::updateAdvancedDsp(bool limiterEnabled,
                                    bool crossfeedEnabled,
                                    double crossfeedLevel,
                                    const QString &autoEqRaw,
                                    double autoEqPreampDb)
{
    std::vector<AudioEqualizerDsp::PeqBandSpec> specs;
    if (!autoEqRaw.isEmpty()) {
        const QStringList items = autoEqRaw.split(QLatin1Char(';'), Qt::SkipEmptyParts);
        specs.reserve(items.size());
        for (const QString &item : items) {
            const QStringList parts = item.split(QLatin1Char(','));
            if (parts.size() == 4) {
                AudioEqualizerDsp::PeqBandSpec sp;
                sp.type = parts[0].toInt();
                sp.freq = parts[1].toDouble();
                sp.gainDb = parts[2].toDouble();
                sp.q = parts[3].toDouble();
                specs.push_back(sp);
            }
        }
    }
    m_eqDsp.setAdvancedDsp(limiterEnabled, crossfeedEnabled, crossfeedLevel, specs, autoEqPreampDb);
}

void AudioPlayer::checkPlaybackWatchdog()
{
    if (m_isDsdTrack || !m_player || m_player->playbackState() != QMediaPlayer::PlayingState || m_isFadingToPause) {
        m_watchdogStallCount = 0;
        return;
    }

    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    const qint64 curPos = m_player->position();

    // Не сбрасываем буферы, если позиция декодера реально движется (защита от ложных срабатываний на старте трека)
    if (isDspOutputActive() && m_eqFirstBufferReceived.load(std::memory_order_acquire)) {
        const qint64 lastBufMs = m_eqLastBufferTimeMs.load(std::memory_order_acquire);
        if (lastBufMs > 0 && (nowMs - lastBufMs) > 2000 && m_watchdogLastPos >= 0 && curPos == m_watchdogLastPos) {
            qWarning() << "AudioPlayer: DSP buffer stream stalled at" << curPos << "ms — auto-recovering";
            if (m_watchdogRecoveryCount < 1) {
                ++m_watchdogRecoveryCount;
                m_eqLastBufferTimeMs.store(nowMs, std::memory_order_release);
                resetEqualizerBuffers();
                if (m_player->isSeekable()) {
                    m_player->setPosition(curPos);
                }
            } else {
                m_eqFallbackBypass.store(true, std::memory_order_release);
                resetEqualizerBuffers();
                updateEffectiveVolume();
            }
            return;
        }
    }

    // 2. Контроль зависания самой позиции декодера QMediaPlayer (подвисший буфер / демуксер)
    const auto st = m_player->mediaStatus();
    if (st == QMediaPlayer::BufferingMedia || st == QMediaPlayer::LoadingMedia) {
        m_watchdogStallCount = 0;
        return;
    }

    if (m_watchdogLastPos >= 0 && curPos == m_watchdogLastPos) {
        ++m_watchdogStallCount;
        if (m_watchdogStallCount >= 3 && m_watchdogRecoveryCount < 2) {
            qWarning() << "AudioPlayer: playback frozen at" << curPos << "ms — nudging decoder";
            ++m_watchdogRecoveryCount;
            m_watchdogStallCount = 0;
            resetEqualizerBuffers();
            if (m_player->isSeekable()) {
                m_player->setPosition(curPos);
            }
        }
    } else {
        m_watchdogLastPos = curPos;
        m_watchdogStallCount = 0;
    }
}

void AudioPlayer::flushWorkerBuffersOnly()
{
    // Сбрасываем только накопленные буферы и состояние фильтров без переоткрытия совместимого аудиоустройства
    if (m_eqFlushTimer && m_eqFlushTimer->isActive()) {
        m_eqFlushTimer->stop();
    }
    m_eqPendingPcmData.clear();
    m_eqDsp.reset();
    if (m_eqAudioSink && m_eqAudioSink->state() != QAudio::StoppedState) {
        m_eqAudioSink->reset();
    }
    m_eqSinkDevice = nullptr;
    m_eqLastSinkWriteTimer.invalidate();
}

void AudioPlayer::flushEqualizerBuffersOnly(bool synchronous)
{
    m_eqFirstBufferReceived.store(false, std::memory_order_release);
    m_eqLastBufferTimeMs.store(0, std::memory_order_release);
    m_dspFlushGeneration.fetch_add(1, std::memory_order_release);
    if (m_eqWorkerObj) {
        const auto connType = (synchronous && QThread::currentThread() != m_eqWorkerThread)
            ? Qt::BlockingQueuedConnection
            : Qt::QueuedConnection;
        QMetaObject::invokeMethod(m_eqWorkerObj, [this]() {
            flushWorkerBuffersOnly();
            m_workerFlushGeneration = m_dspFlushGeneration.load(std::memory_order_acquire);
        }, connType);
    }
}

void AudioPlayer::resetWorkerAudioSink()
{
    // Вызывается строго в выделенном аудиопотоке m_eqWorkerThread
    if (m_eqFlushTimer && m_eqFlushTimer->isActive()) {
        m_eqFlushTimer->stop();
    }
    m_eqPendingPcmData.clear();
    m_eqDsp.reset();
    if (m_wasapiEngine && m_wasapiEngine->isOpen()) {
        m_wasapiEngine->close();
    }
    m_wasapiEngineDevice = QAudioDevice{};
    m_wasapiEngineFormat = QAudioFormat{};
    if (m_eqAudioSink) {
        m_eqAudioSink->stop();
        m_eqAudioSink->reset();
        m_eqAudioSink.reset();
    }
    m_eqSinkDevice = nullptr;
    m_eqAudioSinkFormat = QAudioFormat{};
    m_eqSinkDeviceId.clear();
    m_eqLastSinkWriteTimer.invalidate();
}

void AudioPlayer::resetEqualizerBuffers()
{
    // Инкремент поколения мгновенно отсеивает устаревшие буферы, ещё лежащие в очереди потока
    m_eqFirstBufferReceived.store(false, std::memory_order_release);
    m_eqLastBufferTimeMs.store(0, std::memory_order_release);
    m_dspGeneration.fetch_add(1, std::memory_order_release);
    if (m_eqWorkerObj) {
        QMetaObject::invokeMethod(m_eqWorkerObj, [this]() {
            resetWorkerAudioSink();
            m_workerDspGeneration = m_dspGeneration.load(std::memory_order_acquire);
        }, Qt::QueuedConnection);
    }
}

void AudioPlayer::flushPendingEqAudio()
{
    if (!m_eqAudioSink || !isDspOutputActive() || !m_eqPlayingFlag.load(std::memory_order_acquire)
        || m_eqPendingPcmData.isEmpty()) {
        if (m_eqFlushTimer && m_eqFlushTimer->isActive()) {
            m_eqFlushTimer->stop();
        }
        return;
    }

    const auto err = m_eqAudioSink->error();
    if (err == QAudio::OpenError || err == QAudio::FatalError || err == QAudio::IOError) {
        qWarning() << "AudioPlayer: QAudioSink error during flush, resetting sink:" << err;
        const QAudioFormat fmt = m_eqAudioSinkFormat;
        QByteArray pendingCopy = m_eqPendingPcmData;
        resetWorkerAudioSink();
        QAudioDevice dev;
        {
            QMutexLocker devLock(&m_eqDeviceMutex);
            dev = m_eqConfiguredDevice;
        }
        if (dev.isNull()) dev = QMediaDevices::defaultAudioOutput();
        if (fmt.isValid()) {
            writeFloatBufferToWasapiOrSink(pendingCopy, fmt, dev);
        }
        return;
    }

    if (m_eqAudioSink->state() == QAudio::SuspendedState) {
        m_eqAudioSink->resume();
    } else if (m_eqAudioSink->state() == QAudio::StoppedState) {
        m_eqSinkDevice = m_eqAudioSink->start();
    }
    if (!m_eqSinkDevice) {
        if (m_eqFlushTimer && m_eqFlushTimer->isActive()) {
            m_eqFlushTimer->stop();
        }
        return;
    }

    const qint64 freeBytes = m_eqAudioSink->bytesFree();
    if (freeBytes > 0) {
        const qint64 chunkSize = qMin<qint64>(freeBytes, m_eqPendingPcmData.size());
        const qint64 written = m_eqSinkDevice->write(m_eqPendingPcmData.constData(), chunkSize);
        if (written > 0) {
            m_eqPendingPcmData.remove(0, static_cast<int>(written));
            m_eqLastSinkWriteTimer.restart();
        }
    } else if (m_eqLastSinkWriteTimer.isValid() && m_eqLastSinkWriteTimer.elapsed() > 600) {
        // Если WASAPI-приёмник перестал принимать байты >600 мс — переоткрываем QAudioSink
        qWarning() << "AudioPlayer: QAudioSink stalled (0 bytesFree for >600ms), recreating sink";
        const QAudioFormat fmt = m_eqAudioSinkFormat;
        QByteArray pendingCopy = m_eqPendingPcmData;
        resetWorkerAudioSink();
        QAudioDevice dev;
        {
            QMutexLocker devLock(&m_eqDeviceMutex);
            dev = m_eqConfiguredDevice;
        }
        if (dev.isNull()) dev = QMediaDevices::defaultAudioOutput();
        if (fmt.isValid()) {
            writeFloatBufferToWasapiOrSink(pendingCopy, fmt, dev);
        }
        return;
    }

    if (m_eqFlushTimer) {
        if (m_eqPendingPcmData.isEmpty()) {
            m_eqFlushTimer->stop();
        } else if (!m_eqFlushTimer->isActive()) {
            m_eqFlushTimer->start();
        }
    }
}

void AudioPlayer::writeFloatBufferToWasapiOrSink(const QByteArray &pcmBytes, const QAudioFormat &fmt, const QAudioDevice &dev)
{
    const int channels = fmt.channelCount();
    const int frames = fmt.framesForBytes(pcmBytes.size());
    if (frames <= 0 || channels <= 0) {
        return;
    }

    sampleBufferBeat(pcmBytes, fmt);

    // 1. Попытка прямого битового вывода через WASAPI Exclusive (если включён пользователем)
    if (m_wasapiExclusive.load(std::memory_order_acquire) && m_wasapiEngine) {
        const bool needReopen = !m_wasapiEngine->isOpen()
                             || m_wasapiEngineDevice.id() != dev.id()
                             || m_wasapiEngineFormat != fmt;
        bool wasapiReady = !needReopen;
        if (needReopen) {
            QString errText;
            wasapiReady = m_wasapiEngine->open(dev, fmt.sampleRate(), channels,
                                               m_wasapiBufferMs.load(std::memory_order_acquire), &errText);
            if (wasapiReady) {
                m_wasapiEngineDevice = dev;
                m_wasapiEngineFormat = fmt;
                m_wasapiEngine->setVolume(m_currentDspFadeVolume.load(std::memory_order_acquire));
                const QString modeText = QStringLiteral("WASAPI Exclusive • %1")
                    .arg(m_wasapiEngine->negotiatedFormatText());
                QMetaObject::invokeMethod(this, [this, modeText]() {
                    setActiveOutputModeText(modeText);
                }, Qt::QueuedConnection);
            } else {
                qWarning() << "AudioPlayer: WASAPI Exclusive unavailable, falling back to Shared:" << errText;
                const QString fallbackText = tr("WASAPI Shared (эксклюзивный режим недоступен)");
                QMetaObject::invokeMethod(this, [this, fallbackText]() {
                    setActiveOutputModeText(fallbackText);
                }, Qt::QueuedConnection);
            }
        }

        if (wasapiReady) {
            // Конвертируем Float / Int16 / Int32 в Float32 для кольца WasapiExclusiveEngine
            const float *floatPtr = nullptr;
            const int totalSamples = frames * channels;
            if (fmt.sampleFormat() == QAudioFormat::Float) {
                floatPtr = reinterpret_cast<const float *>(pcmBytes.constData());
            } else {
                m_dsdPcmScratch.resize(totalSamples * static_cast<int>(sizeof(float)));
                float *dst = reinterpret_cast<float *>(m_dsdPcmScratch.data());
                if (fmt.sampleFormat() == QAudioFormat::Int16) {
                    const qint16 *src = reinterpret_cast<const qint16 *>(pcmBytes.constData());
                    for (int i = 0; i < totalSamples; ++i) dst[i] = src[i] / 32768.0f;
                } else if (fmt.sampleFormat() == QAudioFormat::Int32) {
                    const qint32 *src = reinterpret_cast<const qint32 *>(pcmBytes.constData());
                    for (int i = 0; i < totalSamples; ++i) dst[i] = static_cast<float>(src[i] / 2147483648.0);
                }
                floatPtr = dst;
            }
            if (floatPtr) {
                m_wasapiEngine->writeFloatFrames(floatPtr, frames);
                return;
            }
        }
    }

    // 2. Стандартный путь Shared QAudioSink (при выключенном Exclusive или авто-фоллбэке)
    if (!dev.isFormatSupported(fmt)) {
        if (!m_eqFallbackBypass.exchange(true, std::memory_order_acq_rel)) {
            qWarning() << "AudioPlayer: EQ audio format not supported by device, bypassing DSP:" << fmt;
            resetWorkerAudioSink();
            QMetaObject::invokeMethod(this, [this]() {
                updateEffectiveVolume();
            }, Qt::QueuedConnection);
        }
        return;
    }

    if (!m_eqAudioSink || m_eqAudioSinkFormat != fmt || m_eqSinkDeviceId != dev.id()) {
        if (m_eqAudioSink) {
            m_eqAudioSink->stop();
            m_eqAudioSink->reset();
            m_eqAudioSink.reset();
        }
        m_eqPendingPcmData.clear();
        m_eqSinkDevice = nullptr;

        m_eqAudioSink = std::make_unique<QAudioSink>(dev, fmt);
        // Буфер 160 мс в отдельном потоке балансирует плавность без длинного «хвоста» при смене трека
        const qint64 targetBytes = fmt.bytesForDuration(160000);
        if (targetBytes > 0) {
            m_eqAudioSink->setBufferSize(static_cast<qsizetype>(targetBytes));
        }
        m_eqAudioSink->setVolume(m_currentDspFadeVolume.load(std::memory_order_acquire));
        m_eqSinkDevice = m_eqAudioSink->start();
        m_eqLastSinkWriteTimer.restart();

        if (!m_eqSinkDevice || m_eqAudioSink->error() == QAudio::OpenError || m_eqAudioSink->error() == QAudio::FatalError) {
            qWarning() << "AudioPlayer: failed to start QAudioSink for EQ DSP, bypassing:" << m_eqAudioSink->error();
            m_eqAudioSink.reset();
            m_eqSinkDevice = nullptr;
            m_eqFallbackBypass.store(true, std::memory_order_release);
            QMetaObject::invokeMethod(this, [this]() {
                updateEffectiveVolume();
            }, Qt::QueuedConnection);
            return;
        }

        m_eqAudioSinkFormat = fmt;
        m_eqSinkDeviceId = dev.id();
    }

    m_eqPendingPcmData.append(pcmBytes);
    const qint64 maxPendingBytes = qMax<qint64>(fmt.bytesForDuration(2000000), 524288);
    if (m_eqPendingPcmData.size() > maxPendingBytes) {
        const qint64 excess = m_eqPendingPcmData.size() - maxPendingBytes;
        const qint64 alignedExcess = (fmt.bytesPerFrame() > 0)
            ? (excess - (excess % fmt.bytesPerFrame()))
            : excess;
        if (alignedExcess > 0) {
            m_eqPendingPcmData.remove(0, static_cast<int>(alignedExcess));
        }
    }

    if (m_eqAudioSink->state() == QAudio::SuspendedState) {
        m_eqAudioSink->resume();
    } else if (m_eqAudioSink->state() == QAudio::StoppedState) {
        m_eqSinkDevice = m_eqAudioSink->start();
    }

    const qint64 freeBytes = m_eqAudioSink->bytesFree();
    if (freeBytes > 0 && m_eqSinkDevice) {
        const qint64 chunkSize = qMin<qint64>(freeBytes, m_eqPendingPcmData.size());
        const qint64 written = m_eqSinkDevice->write(m_eqPendingPcmData.constData(), chunkSize);
        if (written > 0) {
            m_eqPendingPcmData.remove(0, static_cast<int>(written));
            m_eqLastSinkWriteTimer.restart();
        }
    }

    if (m_eqFlushTimer) {
        if (!m_eqPendingPcmData.isEmpty() && !m_eqFlushTimer->isActive()) {
            m_eqFlushTimer->start();
        } else if (m_eqPendingPcmData.isEmpty()) {
            m_eqFlushTimer->stop();
        }
    }
}

void AudioPlayer::pumpDsdAudio()
{
    if (!m_isDsdTrack || !m_dsdPlaying || !m_dsdDecoder.isOpen()) {
        return;
    }

    QAudioDevice dev;
    {
        QMutexLocker devLock(&m_eqDeviceMutex);
        dev = m_eqConfiguredDevice;
    }
    if (dev.isNull()) {
        dev = QMediaDevices::defaultAudioOutput();
    }

    const bool canTryDop = m_wasapiExclusive.load(std::memory_order_acquire)
                        && !m_eqDsp.isEnabled()
                        && m_dsdDecoder.dopSampleRate() > 0;
    const int channels = m_dsdDecoder.metadata().channels;

    // 1. Нативный DSD-over-PCM (DoP v1.1) через WASAPI Exclusive при отключённом эквалайзере
    if (canTryDop && !m_dsdDopAttempted) {
        m_dsdDopAttempted = true;
        const int dopRate = m_dsdDecoder.dopSampleRate();
        const int bufMs = m_wasapiBufferMs.load(std::memory_order_acquire);
        const QString formatLabel = m_dsdDecoder.metadata().formatLabel;
        if (m_eqWorkerObj) {
            bool opened = false;
            QMetaObject::invokeMethod(m_eqWorkerObj, [this, dev, dopRate, channels, bufMs, &opened]() {
                QString errText;
                opened = m_wasapiEngine && m_wasapiEngine->open(dev, dopRate, channels, bufMs, &errText, true);
                if (opened) {
                    m_wasapiEngineDevice = dev;
                    m_wasapiEngineFormat = QAudioFormat{};
                }
            }, Qt::BlockingQueuedConnection);
            if (opened) {
                m_dsdDopActive = true;
                setActiveOutputModeText(QStringLiteral("WASAPI Exclusive • DoP %1 (%2 кГц)")
                                            .arg(formatLabel)
                                            .arg(dopRate / 1000.0, 0, 'f', 1));
            }
        }
    } else if (!canTryDop && m_dsdDopActive) {
        // Если пользователь включил эквалайзер или отключил WASAPI Exclusive на лету — переключаемся в PCM
        m_dsdDopActive = false;
        m_dsdDopAttempted = false;
        resetEqualizerBuffers();
    }

    if (m_dsdDopActive) {
        constexpr int kDopFrames = 2048;
        std::vector<int32_t> dopWords(static_cast<size_t>(kDopFrames) * channels);
        const int framesRead = m_dsdDecoder.readDopFrames(dopWords.data(), kDopFrames);
        if (framesRead < 0) {
            m_dsdPlaying = false;
            if (m_dsdPumpTimer) m_dsdPumpTimer->stop();
            handlePlaybackFailure(m_currentFilePath, tr("Ошибка декодирования DSD DoP"));
            return;
        }
        if (framesRead == 0) {
            m_dsdPlaying = false;
            if (m_dsdPumpTimer) m_dsdPumpTimer->stop();
            flushCurrentPlaySession(false);
            emit trackFinished();
            emit isPlayingChanged();
            if (!m_playbackQueue.isEmpty()) {
                m_playbackQueue.playNext(true);
            }
            return;
        }
        dopWords.resize(static_cast<size_t>(framesRead) * channels);
        const quint64 gen = m_dspGeneration.load(std::memory_order_acquire);
        if (m_eqWorkerObj) {
            QMetaObject::invokeMethod(m_eqWorkerObj, [this, dopWords = std::move(dopWords), framesRead, gen]() {
                if (m_workerDspGeneration != gen || !m_eqPlayingFlag.load(std::memory_order_acquire)) {
                    return;
                }
                if (m_wasapiEngine && m_wasapiEngine->isOpen() && m_wasapiEngine->isRawPassThrough()) {
                    m_wasapiEngine->writeRaw24In32Frames(dopWords.data(), framesRead);
                }
            }, Qt::QueuedConnection);
        }
        const qint64 posMs = m_dsdDecoder.positionMs();
        m_lastReportedPos = posMs;
        emit positionChanged(posMs);
        return;
    }

    const QAudioFormat fmt = m_dsdDecoder.outputPcmFormat();
    constexpr int kChunkFrames = 2048;

    QByteArray pcmRaw;
    pcmRaw.resize(kChunkFrames * channels * static_cast<int>(sizeof(float)));
    const int framesRead = m_dsdDecoder.readPcmFrames(reinterpret_cast<float *>(pcmRaw.data()), kChunkFrames);

    if (framesRead < 0) {
        m_dsdPlaying = false;
        if (m_dsdPumpTimer) m_dsdPumpTimer->stop();
        handlePlaybackFailure(m_currentFilePath, tr("Ошибка декодирования DSD-потока"));
        return;
    }

    if (framesRead == 0) {
        m_dsdPlaying = false;
        if (m_dsdPumpTimer) m_dsdPumpTimer->stop();
        flushCurrentPlaySession(false);
        emit trackFinished();
        emit isPlayingChanged();
        if (!m_playbackQueue.isEmpty()) {
            m_playbackQueue.playNext(true);
        }
        return;
    }

    pcmRaw.resize(framesRead * channels * static_cast<int>(sizeof(float)));
    QByteArray outPcm = pcmRaw;
    if (m_eqDsp.isEnabled()) {
        const QAudioBuffer buf(pcmRaw, fmt);
        QByteArray dspOut;
        if (m_eqDsp.processAudioBuffer(buf, dspOut) && !dspOut.isEmpty()) {
            outPcm = std::move(dspOut);
        }
    }

    const quint64 gen = m_dspGeneration.load(std::memory_order_acquire);
    if (m_eqWorkerObj) {
        QMetaObject::invokeMethod(m_eqWorkerObj, [this, outPcm, fmt, dev, gen]() {
            if (m_workerDspGeneration != gen) {
                resetWorkerAudioSink();
                m_workerDspGeneration = gen;
            }
            if (!m_eqPlayingFlag.load(std::memory_order_acquire)) {
                return;
            }
            writeFloatBufferToWasapiOrSink(outPcm, fmt, dev);
        }, Qt::QueuedConnection);
    }

    const qint64 posMs = m_dsdDecoder.positionMs();
    m_lastReportedPos = posMs;
    emit positionChanged(posMs);
}

void AudioPlayer::handleAudioBufferReceived(const QAudioBuffer &buffer)
{
    // Метод выполняется в выделенном аудиопотоке m_eqWorkerThread (HighPriority)
    const quint64 currentGen = m_dspGeneration.load(std::memory_order_acquire);
    const quint64 currentFlushGen = m_dspFlushGeneration.load(std::memory_order_acquire);
    if (m_workerDspGeneration != currentGen) {
        resetWorkerAudioSink();
        m_workerDspGeneration = currentGen;
        m_workerFlushGeneration = currentFlushGen;
    } else if (m_workerFlushGeneration != currentFlushGen) {
        flushWorkerBuffersOnly();
        m_workerFlushGeneration = currentFlushGen;
    }

    if (!isDspOutputActive() || !m_eqPlayingFlag.load(std::memory_order_acquire)
        || !buffer.isValid() || buffer.byteCount() <= 0) {
        return;
    }

    m_eqFirstBufferReceived.store(true, std::memory_order_release);
    m_eqLastBufferTimeMs.store(QDateTime::currentMSecsSinceEpoch(), std::memory_order_release);

    const QAudioFormat fmt = buffer.format();
    if (!fmt.isValid()) {
        return;
    }

    QAudioDevice dev;
    {
        QMutexLocker devLock(&m_eqDeviceMutex);
        dev = m_eqConfiguredDevice;
    }
    if (dev.isNull()) {
        dev = QMediaDevices::defaultAudioOutput();
    }

    QByteArray processedPcm;
    if (m_eqDsp.isEnabled()) {
        if (!m_eqDsp.processAudioBuffer(buffer, processedPcm) || processedPcm.isEmpty()) {
            return;
        }
    } else {
        // Режим WASAPI Exclusive без эквалайзера (чистый bit-perfect проброс)
        processedPcm = QByteArray(buffer.constData<const char>(), buffer.byteCount());
    }

    writeFloatBufferToWasapiOrSink(processedPcm, fmt, dev);
}

void AudioPlayer::setVisualizerActive(bool active)
{
    if (m_visualizerActive != active) {
        m_visualizerActive = active;
        emit visualizerActiveChanged();
        updateTimersState();
    }
}

void AudioPlayer::setWindowMinimized(bool minimized)
{
    if (m_windowMinimized != minimized) {
        m_windowMinimized = minimized;
        emit windowMinimizedChanged();
        updateTimersState();
    }
}

void AudioPlayer::updateTimersState()
{
    const bool shouldRun = isPlaying() && !m_windowMinimized;
    if (shouldRun) {
        if (m_meterTimer && !m_meterTimer->isActive()) {
            m_meterTimer->start();
        }
    } else {
        if (m_meterTimer && m_meterTimer->isActive()) {
            m_meterTimer->stop();
        }
        m_dspPeak.store(0.0f, std::memory_order_relaxed);
        m_dspBassPeak.store(0.0f, std::memory_order_relaxed);
        m_dspBassLp = 0.0f;
        if (m_audioLevel != 0.0) {
            m_audioLevel = 0.0;
            m_audioLevelLeft = 0.0;
            m_audioLevelRight = 0.0;
            emit audioLevelChanged();
        }
        if (m_beatLevel != 0.0) {
            m_beatLevel = 0.0;
            emit beatLevelChanged();
        }
    }
}

void AudioPlayer::releaseAudioMeter()
{
#ifdef Q_OS_WIN
    for (void *ptr : m_audioMeters) {
        if (ptr) {
            static_cast<PulseAudioMeterInformation *>(ptr)->Release();
        }
    }
#endif
    m_audioMeters.clear();
}

void AudioPlayer::sampleBufferBeat(const QByteArray &pcmBytes, const QAudioFormat &fmt)
{
    const int channels = fmt.channelCount();
    const int frames = fmt.framesForBytes(pcmBytes.size());
    if (frames <= 0 || channels <= 0) {
        return;
    }

    // Берём до 48 равномерных отсчётов на буфер — нулевые аллокации и <0.001% CPU
    const int step = qMax(1, frames / 48);
    float peak = 0.0f;
    float bassPeak = 0.0f;
    const auto sf = fmt.sampleFormat();

    auto sampleAt = [&](int frameIdx) -> float {
        const int base = frameIdx * channels;
        if (sf == QAudioFormat::Float) {
            const float *p = reinterpret_cast<const float *>(pcmBytes.constData());
            return (channels >= 2) ? 0.5f * (p[base] + p[base + 1]) : p[base];
        } else if (sf == QAudioFormat::Int16) {
            const qint16 *p = reinterpret_cast<const qint16 *>(pcmBytes.constData());
            return ((channels >= 2) ? 0.5f * (p[base] + p[base + 1]) : static_cast<float>(p[base])) / 32768.0f;
        } else if (sf == QAudioFormat::Int32) {
            const qint32 *p = reinterpret_cast<const qint32 *>(pcmBytes.constData());
            return static_cast<float>(((channels >= 2) ? 0.5 * (p[base] + p[base + 1]) : static_cast<double>(p[base])) / 2147483648.0);
        }
        return 0.0f;
    };

    for (int i = 0; i < frames; i += step) {
        const float s = sampleAt(i);
        const float a = std::fabs(s);
        if (a > peak) peak = a;
        // Простейший low-pass фильтр (~150 Гц) для выделения бочки и баса
        m_dspBassLp += 0.14f * (s - m_dspBassLp);
        const float ba = std::fabs(m_dspBassLp);
        if (ba > bassPeak) bassPeak = ba;
    }

    const float prevPeak = m_dspPeak.load(std::memory_order_relaxed);
    m_dspPeak.store(qMax(peak, prevPeak * 0.65f), std::memory_order_relaxed);
    const float prevBass = m_dspBassPeak.load(std::memory_order_relaxed);
    m_dspBassPeak.store(qMax(bassPeak, prevBass * 0.65f), std::memory_order_relaxed);
}

void AudioPlayer::updateAudioMeter()
{
    if (!isPlaying() || m_windowMinimized) {
        updateTimersState();
        return;
    }

    float peak = 0.0f;
    float bassEnergy = 0.0f;

    if (isDspOutputActive() || m_isDsdTrack) {
        peak = m_dspPeak.exchange(m_dspPeak.load(std::memory_order_relaxed) * 0.80f, std::memory_order_relaxed);
        bassEnergy = m_dspBassPeak.exchange(m_dspBassPeak.load(std::memory_order_relaxed) * 0.80f, std::memory_order_relaxed);
    } else {
#ifdef Q_OS_WIN
        if (m_audioMeters.isEmpty()) {
            IMMDeviceEnumerator *enumerator = nullptr;
            if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                           __uuidof(IMMDeviceEnumerator), reinterpret_cast<void **>(&enumerator))) && enumerator) {
                IMMDevice *device = nullptr;
                if (SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device)) && device) {
                    PulseAudioMeterInformation *meter = nullptr;
                    if (SUCCEEDED(device->Activate(kIID_IAudioMeterInformation, CLSCTX_ALL, nullptr,
                                                   reinterpret_cast<void **>(&meter))) && meter) {
                        m_audioMeters.append(meter);
                    }
                    device->Release();
                }
                enumerator->Release();
            }
        }
        if (!m_audioMeters.isEmpty() && m_audioMeters.first()) {
            auto *meter = static_cast<PulseAudioMeterInformation *>(m_audioMeters.first());
            float p = 0.0f;
            if (SUCCEEDED(meter->GetPeakValue(&p))) {
                peak = p;
                bassEnergy = p;
            }
        }
#endif
    }

    const float energy = qBound(0.0f, (bassEnergy > 0.0f ? bassEnergy : peak), 1.0f);

    // Адаптивный детектор ритма: выделяем пики относительно скользящего среднего громкости трека
    m_energyAvg = m_energyAvg * 0.91f + energy * 0.09f;
    const float ratio = energy / qMax(0.015f, m_energyAvg);
    float targetBeat = qBound(0.0f, (ratio - 1.02f) * 2.1f, 1.0f);
    targetBeat = qMax(targetBeat, qBound(0.0f, energy * 0.55f, 1.0f));

    const double nextLevel = qBound(0.0, static_cast<double>(peak), 1.0);
    const double nextBeat = (targetBeat > m_beatLevel)
        ? (0.40 * m_beatLevel + 0.60 * static_cast<double>(targetBeat))
        : (m_beatLevel * 0.82);

    if (qAbs(nextLevel - m_audioLevel) > 0.01) {
        m_audioLevel = nextLevel;
        m_audioLevelLeft = nextLevel;
        m_audioLevelRight = nextLevel;
        emit audioLevelChanged();
    }
    if (qAbs(nextBeat - m_beatLevel) > 0.01) {
        m_beatLevel = nextBeat;
        emit beatLevelChanged();
    }
}
