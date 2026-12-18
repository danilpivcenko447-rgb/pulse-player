#pragma once

#include <QAbstractListModel>
#include <QObject>
#include <QVariantList>
#include <QVariantMap>
#include <QString>
#include <QList>
#include <QRandomGenerator>

class PlaybackQueue;

/**
 * @brief Реактивная модель списка очереди для QML ListView с поддержкой
 * нативных анимаций перемещения (beginMoveRows) и удаления (beginRemoveRows).
 */
class QueueListModel : public QAbstractListModel
{
    Q_OBJECT
public:
    enum Roles {
        TrackRole = Qt::UserRole + 1
    };

    explicit QueueListModel(PlaybackQueue *queue, QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

private:
    friend class PlaybackQueue;
    PlaybackQueue *m_queue{nullptr};
};

/**
 * @brief Класс управления очередью воспроизведения.
 * Поддерживает режимы повтора (Off, All, One), перемешивание (Shuffle),
 * безопасное удаление треков и навигацию вперед/назад.
 */
class PlaybackQueue : public QObject
{
    Q_OBJECT

public:
    enum class RepeatMode {
        Off = 0, // Без повтора: остановка в конце очереди
        All = 1, // Повтор всей очереди
        One = 2  // Повтор одного текущего трека
    };
    Q_ENUM(RepeatMode)

    explicit PlaybackQueue(QObject *parent = nullptr);

    int count() const;
    bool isEmpty() const;
    int currentIndex() const;
    QVariantMap currentItem() const;
    QString currentFilePath() const;

    RepeatMode repeatMode() const;
    void setRepeatMode(RepeatMode mode);
    void cycleRepeatMode();

    bool isShuffle() const;
    void setShuffle(bool enabled);

    // Установка списка треков и начальной позиции
    void setTracks(const QVariantList &tracks, int startIndex = 0);

    // Добавление треков
    void addTrack(const QVariantMap &track);
    void insertTrack(int index, const QVariantMap &track);

    // Безопасное удаление трека по индексу
    bool removeTrack(int index);
    bool removeCurrentTrack();

    // Перемещение трека в очереди
    bool moveTrack(int from, int to);

    // Очистка очереди
    void clear();

    // Навигация
    int nextIndex() const;
    int previousIndex() const;
    bool playNext(bool isAutomaticFinish = false);
    bool playPrevious();
    bool playIndex(int index);

    // Получение всего списка треков (в оригинальном исходном порядке)
    QVariantList tracks() const;

    // Полная случайная перетасовка очереди со стартом с первого случайного трека
    void reshuffle();

    // Восстановление очереди из сохраненной сессии
    void restoreTracks(const QVariantList &tracks, int currentIndex, bool shuffle,
                       const QList<int> &shuffledIndices = {}, int shufflePos = 0);

    // Список треков для отображения в интерфейсе (при включенном Shuffle возвращает перемешанный порядок)
    QVariantList displayTracks() const;
    QVariantMap displayTrackAt(int index) const;
    QAbstractListModel *displayModel() const;

    // Отображаемый индекс текущего трека (при Shuffle возвращает позицию в перемешанном списке)
    int displayIndex() const;

    // Текущая позиция в перемешанном списке (0 .. count-1)
    int shufflePosition() const;

    // Воспроизведение трека по отображаемому индексу
    bool playDisplayIndex(int index);

    // Безопасное удаление трека по отображаемому индексу
    bool removeDisplayIndex(int index);

    // Перемещение трека по отображаемому индексу (учитывает режим Shuffle)
    bool moveDisplayIndex(int from, int to);

    // Список перемешанных индексов (для отладки и тестов)
    QList<int> shuffledIndices() const;

signals:
    void queueChanged();
    void currentIndexChanged(int newIndex);
    void currentTrackChanged(const QVariantMap &item);
    void repeatModeChanged(RepeatMode mode);
    void shuffleChanged(bool shuffle);

private:
    void rebuildShuffleList(int currentTrackOriginalIndex);
    bool removeTrackInternal(int index, bool notifyModelReset);

    QueueListModel *m_model{nullptr};
    QVariantList m_items;
    int m_currentIndex{-1};
    RepeatMode m_repeatMode{RepeatMode::Off};
    bool m_shuffle{false};

    // Перемешанный порядок индексов m_items
    QList<int> m_shuffledIndices;
    // Текущая позиция внутри m_shuffledIndices
    int m_shufflePos{-1};
};
