#pragma once

#include <QObject>
#include <QUrl>
#include <QString>
#include <QtQml/qqmlregistration.h>

class QMediaPlayer;
class QAudioOutput;

/**
 * @brief Класс управления воспроизведением аудио через QtMultimedia.
 * Зарегистрирован в QML через макрос QML_ELEMENT.
 */
class AudioPlayer : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // Свойства для привязки в QML
    Q_PROPERTY(bool isPlaying READ isPlaying NOTIFY isPlayingChanged)
    Q_PROPERTY(qint64 position READ position WRITE setPosition NOTIFY positionChanged)
    Q_PROPERTY(qint64 duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(float volume READ volume WRITE setVolume NOTIFY volumeChanged)
    Q_PROPERTY(QString trackTitle READ trackTitle NOTIFY trackTitleChanged)
    Q_PROPERTY(QString positionText READ positionText NOTIFY positionChanged)
    Q_PROPERTY(QString durationText READ durationText NOTIFY durationChanged)
    Q_PROPERTY(bool hasTrack READ hasTrack NOTIFY hasTrackChanged)

public:
    explicit AudioPlayer(QObject *parent = nullptr);
    ~AudioPlayer() override;

    bool isPlaying() const;
    qint64 position() const;
    qint64 duration() const;
    float volume() const;
    QString trackTitle() const;
    QString positionText() const;
    QString durationText() const;
    bool hasTrack() const;

public slots:
    // Открытие аудиофайла по URL
    void openFile(const QUrl &fileUrl);

    // Управление воспроизведением
    void play();
    void pause();
    void togglePlayPause();

    // Управление позицией и громкостью
    void setPosition(qint64 position);
    void setVolume(float volume);

signals:
    void isPlayingChanged();
    void positionChanged(qint64 position);
    void durationChanged(qint64 duration);
    void volumeChanged(float volume);
    void trackTitleChanged();
    void hasTrackChanged();

private:
    // Форматирование миллисекунд в строку "мм:сс" или "ч:мм:сс"
    QString formatTime(qint64 milliseconds) const;

    QMediaPlayer *m_player{nullptr};
    QAudioOutput *m_audioOutput{nullptr};
    QString m_trackTitle;
    bool m_hasTrack{false};
};
