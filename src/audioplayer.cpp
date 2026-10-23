#include "audioplayer.h"
#include "databasemanager.h"

#include <QMediaPlayer>
#include <QAudioOutput>
#include <QFileInfo>
#include <QFile>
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
#include <xiphcomment.h>
#include <wavfile.h>

AudioPlayer::AudioPlayer(QObject *parent)
    : QObject(parent)
    , m_player(new QMediaPlayer(this))
    , m_audioOutput(new QAudioOutput(this))
{
    // Привязываем аудиовыход к медиаплееру
    m_player->setAudioOutput(m_audioOutput);

    // Восстанавливаем сохранённый уровень громкости из QSettings (по умолчанию 0.7f = 70%)
    QSettings settings;
    const float savedVolume = settings.value(QStringLiteral("audio/volume"), 0.7f).toFloat();
    m_userVolume = qBound(0.0f, savedVolume, 1.0f);
    m_crossfadeMs = settings.value(QStringLiteral("audio/crossfadeMs"), 0).toInt();
    m_audioOutput->setVolume(m_userVolume);

    // Отслеживание изменения состояния воспроизведения для фиксации реально сыгранного времени
    connect(m_player, &QMediaPlayer::playbackStateChanged, this, [this](QMediaPlayer::PlaybackState state) {
        if (state == QMediaPlayer::PlayingState) {
            m_activePlayTimer.restart();
        } else {
            if (m_activePlayTimer.isValid()) {
                m_realListenedMs += m_activePlayTimer.elapsed();
                m_activePlayTimer.invalidate();
            }
        }
        emit isPlayingChanged();
    });

    // Отслеживание прогресса воспроизведения
    connect(m_player, &QMediaPlayer::positionChanged, this, [this](qint64 position) {
        emit positionChanged(position);
    });

    // Отслеживание общей длительности трека
    connect(m_player, &QMediaPlayer::durationChanged, this, [this](qint64 duration) {
        if (m_pendingRestorePosition > 0 && duration > 0) {
            setPosition(m_pendingRestorePosition);
            m_pendingRestorePosition = 0;
        }
        emit durationChanged(duration);
    });

    // Отслеживание изменения громкости
    connect(m_audioOutput, &QAudioOutput::volumeChanged, this, [this](float volume) {
        emit volumeChanged(volume);
    });

    // Связка с очередью воспроизведения PlaybackQueue
    connect(&m_playbackQueue, &PlaybackQueue::queueChanged, this, [this]() {
        emit queueCountChanged();
        emit queueTracksChanged();
    });
    connect(&m_playbackQueue, &PlaybackQueue::currentIndexChanged, this, [this](int) {
        emit queueIndexChanged();
    });
    connect(&m_playbackQueue, &PlaybackQueue::shuffleChanged, this, [this](bool) {
        emit shuffleChanged();
        emit queueTracksChanged();
        emit queueIndexChanged();
    });
    connect(&m_playbackQueue, &PlaybackQueue::repeatModeChanged, this, [this](PlaybackQueue::RepeatMode) {
        emit repeatModeChanged();
    });
    connect(&m_playbackQueue, &PlaybackQueue::currentTrackChanged, this, [this](const QVariantMap &item) {
        const QString filePath = item.value(QStringLiteral("filePath")).toString();
        if (!filePath.isEmpty()) {
            if (m_isRestoringSession) {
                loadTrack(filePath, m_pendingRestorePosition, false);
            } else {
                openFile(QUrl::fromLocalFile(filePath));
            }
        }
    });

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

    // Отслеживание окончания трека для автовоспроизведения / перемешивания и фиксации прослушивания
    connect(m_player, &QMediaPlayer::mediaStatusChanged, this, [this](QMediaPlayer::MediaStatus status) {
        if (status == QMediaPlayer::EndOfMedia) {
            flushCurrentPlaySession(false); // Завершено воспроизведением до конца
            emit trackFinished();
            if (!m_playbackQueue.isEmpty()) {
                m_playbackQueue.playNext(true);
            }
        }
    });
}

AudioPlayer::~AudioPlayer()
{
    stop();
    saveSession();
    flushCurrentPlaySession(true);
}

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
    if (m_player && m_player->duration() > 0) {
        return m_player->duration();
    }
    return m_tagDurationMs;
}

float AudioPlayer::volume() const
{
    return m_audioOutput ? m_audioOutput->volume() : 0.0f;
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
    if (m_player && m_player->playbackState() == QMediaPlayer::PlayingState) {
        const int fadeTime = m_crossfadeMs > 0 ? qMin(m_crossfadeMs, 300) : 120;
        fadeVolume(0.0f, fadeTime, [this, tracks, startIndex]() {
            m_playbackQueue.setTracks(tracks, startIndex);
        });
    } else {
        m_playbackQueue.setTracks(tracks, startIndex);
    }
}

void AudioPlayer::playQueueIndex(int index)
{
    if (m_player && m_player->playbackState() == QMediaPlayer::PlayingState) {
        const int fadeTime = m_crossfadeMs > 0 ? qMin(m_crossfadeMs, 300) : 120;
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
        return;
    }
    if (m_player && m_player->playbackState() == QMediaPlayer::PlayingState) {
        const int fadeTime = m_crossfadeMs > 0 ? m_crossfadeMs : 150;
        fadeVolume(0.0f, fadeTime, [this]() {
            m_playbackQueue.playNext(false);
        });
    } else {
        m_playbackQueue.playNext(false);
    }
}

void AudioPlayer::playPrevious()
{
    if (m_playbackQueue.isEmpty()) {
        return;
    }

    if (position() > 3000) {
        setPosition(0);
        return;
    }

    if (m_player && m_player->playbackState() == QMediaPlayer::PlayingState) {
        const int fadeTime = m_crossfadeMs > 0 ? m_crossfadeMs : 150;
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
    loadTrack(localPath, 0, true);
}

void AudioPlayer::loadTrack(const QString &localFilePath, qint64 startPosition, bool autoPlay)
{
    if (localFilePath.isEmpty()) {
        return;
    }

    // 1. Сначала читаем метаданные через TagLib (заполняются trackTitle, artist, album, duration, обложка)
    readMetadata(localFilePath);

    // 2. Устанавливаем путь и флаг наличия трека ДО эмита сигналов (чтобы обработчики видели hasTrack == true)
    m_currentFilePath = localFilePath;
    const bool wasHasTrack = m_hasTrack;
    m_hasTrack = true;
    if (!wasHasTrack) {
        emit hasTrackChanged();
    }
    emit currentFilePathChanged();

    // 3. Передаём источник плееру
    m_player->setSource(QUrl::fromLocalFile(localFilePath));

    if (startPosition > 0) {
        m_pendingRestorePosition = startPosition;
    }

    if (autoPlay) {
        play();
    } else {
        m_player->pause();
    }
}

void AudioPlayer::saveSession()
{
    if (m_currentFilePath.isEmpty() && m_playbackQueue.isEmpty()) {
        return;
    }

    // Сохраняем полную сессию в JSON-файл в каталоге данных приложения
    const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(appData);
    const QString sessionFilePath = appData + QStringLiteral("/session.json");

    QJsonObject rootObj;
    rootObj[QStringLiteral("lastFilePath")] = m_currentFilePath;
    rootObj[QStringLiteral("lastPosition")] = position();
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

    QFile file(sessionFilePath);
    if (file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        file.write(QJsonDocument(rootObj).toJson(QJsonDocument::Compact));
        file.close();
    }

    // Дублируем базовые настройки в QSettings
    QSettings settings;
    settings.setValue(QStringLiteral("session/lastFilePath"), m_currentFilePath);
    settings.setValue(QStringLiteral("session/lastPosition"), position());
    settings.setValue(QStringLiteral("session/shuffle"), m_playbackQueue.isShuffle());
    settings.setValue(QStringLiteral("session/repeatMode"), static_cast<int>(m_playbackQueue.repeatMode()));
    settings.setValue(QStringLiteral("session/queueIndex"), m_playbackQueue.currentIndex());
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
        // Восстанавливаем сохранённый порядок, включая shuffle и точную позицию
        m_playbackQueue.restoreTracks(restoredQueue, queueIndex, shuffle, shuffledIndices, shufflePos);
        m_isRestoringSession = false;
    } else if (!lastFile.isEmpty() && QFile::exists(lastFile)) {
        m_playbackQueue.setShuffle(shuffle);
        loadTrack(lastFile, lastPos, false);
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
    item[QStringLiteral("coverUri")] = !rec.coverCachePath.isEmpty()
        ? (QStringLiteral("image://covers/") + QFileInfo(rec.coverCachePath).fileName())
        : QString();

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
            } else {
                m_currentFormatInfo = fileInfo.suffix().toUpper();
                emit currentFormatInfoChanged();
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
                if (!parts.isEmpty()) {
                    m_artist = parts.first().trimmed();
                } else {
                    m_artist = rawArtist;
                }

                m_album = QString::fromStdWString(tag->album().toWString()).trimmed();
            }
        }
    }

    // 2. Чтение встроенной обложки в зависимости от формата аудио
    const QString ext = fileInfo.suffix().toLower();
    QByteArray rawCoverBytes;

    if (ext == QStringLiteral("mp3")) {
        TagLib::MPEG::File mpegFile(fileName);
        if (mpegFile.isValid() && mpegFile.ID3v2Tag()) {
            const auto &frameMap = mpegFile.ID3v2Tag()->frameListMap();
            if (frameMap.contains("APIC") && !frameMap["APIC"].isEmpty()) {
                auto *picFrame = dynamic_cast<TagLib::ID3v2::AttachedPictureFrame*>(frameMap["APIC"].front());
                if (picFrame && !picFrame->picture().isEmpty()) {
                    rawCoverBytes = QByteArray(picFrame->picture().data(), picFrame->picture().size());
                    setCoverArt(
                        rawCoverBytes,
                        QString::fromStdWString(picFrame->mimeType().toWString())
                    );
                }
            }
        }
    } else if (ext == QStringLiteral("flac")) {
        TagLib::FLAC::File flacFile(fileName);
        if (flacFile.isValid()) {
            const auto &pics = flacFile.pictureList();
            if (!pics.isEmpty()) {
                auto *pic = pics.front();
                if (pic && !pic->data().isEmpty()) {
                    rawCoverBytes = QByteArray(pic->data().data(), pic->data().size());
                    setCoverArt(
                        rawCoverBytes,
                        QString::fromStdWString(pic->mimeType().toWString())
                    );
                }
            }
        }
    } else if (ext == QStringLiteral("ogg")) {
        TagLib::Ogg::Vorbis::File oggFile(fileName);
        if (oggFile.isValid() && oggFile.tag()) {
            const auto &fieldMap = oggFile.tag()->fieldListMap();
            if (fieldMap.contains("METADATA_BLOCK_PICTURE") && !fieldMap["METADATA_BLOCK_PICTURE"].isEmpty()) {
                const auto &field = fieldMap["METADATA_BLOCK_PICTURE"].front();
                const QByteArray base64Data = QByteArray::fromRawData(field.toCString(), field.size());
                const QByteArray rawBlock = QByteArray::fromBase64(base64Data);
                TagLib::ByteVector byteVector(rawBlock.constData(), rawBlock.size());
                TagLib::FLAC::Picture pic;
                if (pic.parse(byteVector) && !pic.data().isEmpty()) {
                    rawCoverBytes = QByteArray(pic.data().data(), pic.data().size());
                    setCoverArt(
                        rawCoverBytes,
                        QString::fromStdWString(pic.mimeType().toWString())
                    );
                }
            } else if (fieldMap.contains("COVERART") && !fieldMap["COVERART"].isEmpty()) {
                const auto &field = fieldMap["COVERART"].front();
                const QByteArray base64Data = QByteArray::fromRawData(field.toCString(), field.size());
                rawCoverBytes = QByteArray::fromBase64(base64Data);
                setCoverArt(rawCoverBytes, QStringLiteral("image/jpeg"));
            }
        }
    } else if (ext == QStringLiteral("wav")) {
        TagLib::RIFF::WAV::File wavFile(fileName);
        if (wavFile.isValid() && wavFile.ID3v2Tag()) {
            const auto &frameMap = wavFile.ID3v2Tag()->frameListMap();
            if (frameMap.contains("APIC") && !frameMap["APIC"].isEmpty()) {
                auto *picFrame = dynamic_cast<TagLib::ID3v2::AttachedPictureFrame*>(frameMap["APIC"].front());
                if (picFrame && !picFrame->picture().isEmpty()) {
                    rawCoverBytes = QByteArray(picFrame->picture().data(), picFrame->picture().size());
                    setCoverArt(
                        rawCoverBytes,
                        QString::fromStdWString(picFrame->mimeType().toWString())
                    );
                }
            }
        }
    }

    // 3. Сохраняем миниатюру обложки в кэш и записываем трек в SQLite БД
    QString coverCachePath;
    if (!rawCoverBytes.isEmpty()) {
        const QString albumKey = (m_artist + QStringLiteral(" - ") + m_album).trimmed();
        coverCachePath = DatabaseManager::instance().saveCoverThumbnail(albumKey, rawCoverBytes);
    } else {
        // Если встроенной обложки нет, проверяем кэш в БД
        TrackRecord dbRec = DatabaseManager::instance().getTrackByPath(localFilePath);
        if (!dbRec.coverCachePath.isEmpty() && QFileInfo::exists(dbRec.coverCachePath)) {
            coverCachePath = dbRec.coverCachePath;
            m_coverArtUrl = QStringLiteral("image://covers/") + QFileInfo(dbRec.coverCachePath).fileName();
            m_hasCover = true;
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

    DatabaseManager::instance().insertOrUpdateTrack(rec);

    emit trackTitleChanged();
    emit artistChanged();
    emit albumChanged();
    emit coverArtUrlChanged();
    emit hasCoverChanged();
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
    const int clamped = qBound(0, ms, 5000);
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

    if (durationMs <= 0 || !m_audioOutput) {
        if (m_audioOutput) {
            m_audioOutput->setVolume(targetVolume);
        }
        if (onFinished) onFinished();
        return;
    }

    m_fadeAnim.setStartValue(m_audioOutput->volume());
    m_fadeAnim.setEndValue(targetVolume);
    m_fadeAnim.setDuration(durationMs);
    m_fadeAnim.setEasingCurve(QEasingCurve::InOutQuad);

    connect(&m_fadeAnim, &QVariantAnimation::valueChanged, this, [this](const QVariant &val) {
        if (m_audioOutput) {
            m_audioOutput->setVolume(val.toFloat());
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
    if (m_player) {
        if (m_player->playbackState() != QMediaPlayer::PlayingState) {
            m_fadeAnim.stop();
            if (m_audioOutput) {
                m_audioOutput->setVolume(0.0f);
            }
            m_player->play();
            fadeVolume(m_userVolume, m_crossfadeMs > 0 ? m_crossfadeMs : 180);
        } else {
            // Если плеер уже воспроизводит (например, переключен трек), восстанавливаем громкость
            fadeVolume(m_userVolume, m_crossfadeMs > 0 ? m_crossfadeMs : 180);
        }
    }
}

void AudioPlayer::stop()
{
    m_fadeAnim.stop();
    m_fadeAnim.disconnect();
    if (m_player) {
        m_player->stop();
    }
}

void AudioPlayer::pause()
{
    if (m_player && m_player->playbackState() == QMediaPlayer::PlayingState) {
        const int fadeTime = m_crossfadeMs > 0 ? qMin(m_crossfadeMs, 400) : 150;
        fadeVolume(0.0f, fadeTime, [this]() {
            if (m_player) {
                m_player->pause();
                if (m_audioOutput) {
                    m_audioOutput->setVolume(m_userVolume);
                }
            }
        });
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
        // При перемотке фиксируем уже сыгранное время, чтобы скачок позиции не искажал замер
        if (m_activePlayTimer.isValid()) {
            m_realListenedMs += m_activePlayTimer.restart();
        }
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
    if (m_currentTrackId > 0) {
        setTrackRating(m_currentTrackId, rating);
    }
}

void AudioPlayer::setTrackRating(int trackId, int rating)
{
    DatabaseManager::instance().setTrackRating(trackId, rating);
}

void AudioPlayer::setVolume(float volume)
{
    if (!m_audioOutput) {
        return;
    }

    const float clampedVolume = qBound(0.0f, volume, 1.0f);
    m_userVolume = clampedVolume;
    m_fadeAnim.stop();
    m_audioOutput->setVolume(qBound(0.0f, clampedVolume * m_preampFactor, 1.0f));

    // Сохраняем громкость в настройки приложения
    QSettings settings;
    settings.setValue(QStringLiteral("audio/volume"), clampedVolume);
}

void AudioPlayer::setPreampFactor(float factor)
{
    m_preampFactor = qBound(0.1f, factor, 2.5f);
    if (m_audioOutput) {
        m_audioOutput->setVolume(qBound(0.0f, m_userVolume * m_preampFactor, 1.0f));
    }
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

void AudioPlayer::handleDroppedUrls(const QList<QUrl> &urls)
{
    if (urls.isEmpty()) {
        return;
    }

    const QStringList supportedExts = {
        QStringLiteral("mp3"), QStringLiteral("flac"), QStringLiteral("wav"),
        QStringLiteral("m4a"), QStringLiteral("ogg"), QStringLiteral("aac"),
        QStringLiteral("wma"), QStringLiteral("opus")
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
        return;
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

    // Запускаем воспроизведение первого перетащенного трека и устанавливаем всю очередь
    setQueue(queueTracks, 0);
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

    const bool saved = fileRef.save();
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


