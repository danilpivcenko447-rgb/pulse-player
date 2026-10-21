#include "audioplayer.h"

#include <QMediaPlayer>
#include <QAudioOutput>
#include <QFileInfo>

AudioPlayer::AudioPlayer(QObject *parent)
    : QObject(parent)
    , m_player(new QMediaPlayer(this))
    , m_audioOutput(new QAudioOutput(this))
{
    // Привязываем аудиовыход к медиаплееру
    m_player->setAudioOutput(m_audioOutput);

    // Устанавливаем громкость по умолчанию (70%)
    m_audioOutput->setVolume(0.7f);

    // Отслеживание изменения состояния воспроизведения (Play / Pause / Stop)
    connect(m_player, &QMediaPlayer::playbackStateChanged, this, [this](QMediaPlayer::PlaybackState) {
        emit isPlayingChanged();
    });

    // Отслеживание прогресса воспроизведения
    connect(m_player, &QMediaPlayer::positionChanged, this, [this](qint64 position) {
        emit positionChanged(position);
    });

    // Отслеживание общей длительности трека
    connect(m_player, &QMediaPlayer::durationChanged, this, [this](qint64 duration) {
        emit durationChanged(duration);
    });

    // Отслеживание изменения громкости
    connect(m_audioOutput, &QAudioOutput::volumeChanged, this, [this](float volume) {
        emit volumeChanged(volume);
    });
}

AudioPlayer::~AudioPlayer() = default;

bool AudioPlayer::isPlaying() const
{
    return m_player && m_player->playbackState() == QMediaPlayer::PlayingState;
}

qint64 AudioPlayer::position() const
{
    return m_player ? m_player->position() : 0;
}

qint64 AudioPlayer::duration() const
{
    return m_player ? m_player->duration() : 0;
}

float AudioPlayer::volume() const
{
    return m_audioOutput ? m_audioOutput->volume() : 0.0f;
}

QString AudioPlayer::trackTitle() const
{
    return m_trackTitle;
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

void AudioPlayer::openFile(const QUrl &fileUrl)
{
    if (fileUrl.isEmpty()) {
        return;
    }

    m_player->setSource(fileUrl);

    // Извлекаем читаемое имя файла для отображения
    const QString fileName = fileUrl.isLocalFile()
        ? QFileInfo(fileUrl.toLocalFile()).fileName()
        : fileUrl.fileName();

    m_trackTitle = fileName.isEmpty() ? fileUrl.toString() : fileName;
    emit trackTitleChanged();

    m_hasTrack = true;
    emit hasTrackChanged();

    // Автоматически запускаем воспроизведение после выбора файла
    play();
}

void AudioPlayer::play()
{
    if (m_player) {
        m_player->play();
    }
}

void AudioPlayer::pause()
{
    if (m_player) {
        m_player->pause();
    }
}

void AudioPlayer::togglePlayPause()
{
    if (!m_player) {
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
    if (m_player && m_player->isSeekable()) {
        m_player->setPosition(position);
    }
}

void AudioPlayer::setVolume(float volume)
{
    if (!m_audioOutput) {
        return;
    }

    // Ограничиваем диапазон громкости от 0.0 до 1.0
    const float clampedVolume = qBound(0.0f, volume, 1.0f);
    m_audioOutput->setVolume(clampedVolume);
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
