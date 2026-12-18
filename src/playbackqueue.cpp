#include "playbackqueue.h"
#include <algorithm>
#include <random>

QueueListModel::QueueListModel(PlaybackQueue *queue, QObject *parent)
    : QAbstractListModel(parent)
    , m_queue(queue)
{
}

int QueueListModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid() || !m_queue) {
        return 0;
    }
    return m_queue->count();
}

QVariant QueueListModel::data(const QModelIndex &index, int role) const
{
    if (!m_queue || !index.isValid() || index.row() < 0 || index.row() >= m_queue->count()) {
        return QVariant();
    }
    if (role == TrackRole) {
        return m_queue->displayTrackAt(index.row());
    }
    return QVariant();
}

QHash<int, QByteArray> QueueListModel::roleNames() const
{
    return {
        { TrackRole, "track" }
    };
}

PlaybackQueue::PlaybackQueue(QObject *parent)
    : QObject(parent)
    , m_model(new QueueListModel(this, this))
{
}

int PlaybackQueue::count() const
{
    return m_items.size();
}

bool PlaybackQueue::isEmpty() const
{
    return m_items.isEmpty();
}

int PlaybackQueue::currentIndex() const
{
    return m_currentIndex;
}

QVariantMap PlaybackQueue::currentItem() const
{
    if (m_currentIndex >= 0 && m_currentIndex < m_items.size()) {
        return m_items.at(m_currentIndex).toMap();
    }
    return QVariantMap();
}

QString PlaybackQueue::currentFilePath() const
{
    return currentItem().value(QStringLiteral("filePath")).toString();
}

PlaybackQueue::RepeatMode PlaybackQueue::repeatMode() const
{
    return m_repeatMode;
}

void PlaybackQueue::setRepeatMode(RepeatMode mode)
{
    if (m_repeatMode != mode) {
        m_repeatMode = mode;
        emit repeatModeChanged(m_repeatMode);
    }
}

void PlaybackQueue::cycleRepeatMode()
{
    switch (m_repeatMode) {
    case RepeatMode::Off:
        setRepeatMode(RepeatMode::All);
        break;
    case RepeatMode::All:
        setRepeatMode(RepeatMode::One);
        break;
    case RepeatMode::One:
        setRepeatMode(RepeatMode::Off);
        break;
    }
}

bool PlaybackQueue::isShuffle() const
{
    return m_shuffle;
}

void PlaybackQueue::setShuffle(bool enabled)
{
    if (m_shuffle == enabled) {
        return;
    }

    if (m_model) {
        m_model->beginResetModel();
    }
    m_shuffle = enabled;
    if (m_shuffle && !m_items.isEmpty()) {
        // При включении случайного порядка всегда строим свежий случайный список,
        // сохраняя текущий звучащий трек во главе (на позиции 0),
        // чтобы очередь наглядно обновлялась без прерывания текущего звучания
        rebuildShuffleList(m_currentIndex);
    } else if (!m_shuffle) {
        // При выключении режима случайного порядка очищаем кэш перемешанных индексов
        m_shuffledIndices.clear();
        m_shufflePos = -1;
    }
    if (m_model) {
        m_model->endResetModel();
    }

    emit shuffleChanged(m_shuffle);
    emit queueChanged();
    emit currentIndexChanged(m_currentIndex);
}

void PlaybackQueue::setTracks(const QVariantList &tracks, int startIndex)
{
    if (m_model) {
        m_model->beginResetModel();
    }
    m_items = tracks;

    if (m_items.isEmpty()) {
        m_currentIndex = -1;
        m_shufflePos = -1;
        m_shuffledIndices.clear();
        if (m_model) {
            m_model->endResetModel();
        }
        emit queueChanged();
        emit currentIndexChanged(-1);
        emit currentTrackChanged(QVariantMap());
        return;
    }

    if (startIndex < 0 || startIndex >= m_items.size()) {
        startIndex = 0;
    }

    m_currentIndex = startIndex;

    if (m_shuffle) {
        rebuildShuffleList(m_currentIndex);
    } else {
        m_shuffledIndices.clear();
        m_shufflePos = -1;
    }
    if (m_model) {
        m_model->endResetModel();
    }

    emit queueChanged();
    emit currentIndexChanged(m_currentIndex);
    emit currentTrackChanged(currentItem());
}

void PlaybackQueue::addTrack(const QVariantMap &track)
{
    insertTrack(m_items.size(), track);
}

void PlaybackQueue::insertTrack(int index, const QVariantMap &track)
{
    if (index < 0) {
        index = 0;
    }
    if (index > m_items.size()) {
        index = m_items.size();
    }

    if (m_model) {
        m_model->beginResetModel();
    }
    m_items.insert(index, track);

    // Корректировка m_currentIndex при вставке перед текущим элементом
    if (m_currentIndex >= 0 && index <= m_currentIndex) {
        m_currentIndex++;
    } else if (m_currentIndex < 0) {
        m_currentIndex = 0;
    }

    if (m_shuffle) {
        if (m_shuffledIndices.isEmpty()) {
            rebuildShuffleList(m_currentIndex);
        } else {
            // Корректируем существующие индексы: сдвигаем все индексы >= index на 1
            for (int i = 0; i < m_shuffledIndices.size(); ++i) {
                if (m_shuffledIndices[i] >= index) {
                    m_shuffledIndices[i]++;
                }
            }
            // Если вставка прямо после текущего трека (Воспроизвести следующим):
            if (index == m_currentIndex + 1 && m_shufflePos >= 0 && m_shufflePos < m_shuffledIndices.size()) {
                m_shuffledIndices.insert(m_shufflePos + 1, index);
            } else {
                // Иначе добавляем в конец перемешанной очереди (Добавить в очередь)
                m_shuffledIndices.append(index);
            }
        }
    }
    if (m_model) {
        m_model->endResetModel();
    }

    emit queueChanged();
    emit currentIndexChanged(m_currentIndex);
    if (m_items.size() == 1) {
        emit currentTrackChanged(currentItem());
    }
}

bool PlaybackQueue::removeTrack(int index)
{
    return removeTrackInternal(index, true);
}

bool PlaybackQueue::removeTrackInternal(int index, bool notifyModelReset)
{
    if (index < 0 || index >= m_items.size()) {
        return false;
    }

    if (notifyModelReset && m_model) {
        m_model->beginResetModel();
    }
    const bool removingCurrent = (index == m_currentIndex);
    m_items.removeAt(index);

    if (m_items.isEmpty()) {
        m_currentIndex = -1;
        m_shufflePos = -1;
        m_shuffledIndices.clear();
        if (notifyModelReset && m_model) {
            m_model->endResetModel();
        }
        emit queueChanged();
        emit currentIndexChanged(-1);
        emit currentTrackChanged(QVariantMap());
        return true;
    }

    if (removingCurrent) {
        // Если удален последний элемент очереди, переходим к новому последнему
        if (m_currentIndex >= m_items.size()) {
            m_currentIndex = m_items.size() - 1;
        }
        if (m_shuffle) {
            rebuildShuffleList(m_currentIndex);
        }
        if (notifyModelReset && m_model) {
            m_model->endResetModel();
        }
        emit queueChanged();
        emit currentIndexChanged(m_currentIndex);
        emit currentTrackChanged(currentItem());
    } else {
        if (index < m_currentIndex) {
            m_currentIndex--;
        }

        // Обновление карты индексов перемешивания
        int removedShufflePos = -1;
        for (int i = 0; i < m_shuffledIndices.size(); ++i) {
            if (m_shuffledIndices[i] == index) {
                removedShufflePos = i;
            } else if (m_shuffledIndices[i] > index) {
                m_shuffledIndices[i]--;
            }
        }

        if (removedShufflePos >= 0) {
            m_shuffledIndices.removeAt(removedShufflePos);
            if (removedShufflePos < m_shufflePos) {
                m_shufflePos--;
            } else if (m_shufflePos >= m_shuffledIndices.size()) {
                m_shufflePos = m_shuffledIndices.size() - 1;
            }
        }

        if (notifyModelReset && m_model) {
            m_model->endResetModel();
        }
        emit queueChanged();
        emit currentIndexChanged(m_currentIndex);
    }

    return true;
}

bool PlaybackQueue::removeCurrentTrack()
{
    return removeTrack(m_currentIndex);
}

bool PlaybackQueue::moveTrack(int from, int to)
{
    if (from < 0 || from >= m_items.size() || to < 0 || to >= m_items.size() || from == to) {
        return false;
    }

    const bool animateDirect = !m_shuffle && m_model;
    if (animateDirect) {
        m_model->beginMoveRows(QModelIndex(), from, from, QModelIndex(), to > from ? to + 1 : to);
    } else if (m_model) {
        m_model->beginResetModel();
    }

    m_items.move(from, to);

    if (m_currentIndex == from) {
        m_currentIndex = to;
    } else if (from < m_currentIndex && to >= m_currentIndex) {
        m_currentIndex--;
    } else if (from > m_currentIndex && to <= m_currentIndex) {
        m_currentIndex++;
    }

    if (m_shuffle) {
        for (int i = 0; i < m_shuffledIndices.size(); ++i) {
            if (m_shuffledIndices[i] == from) {
                m_shuffledIndices[i] = to;
            } else if (from < to && m_shuffledIndices[i] > from && m_shuffledIndices[i] <= to) {
                m_shuffledIndices[i]--;
            } else if (from > to && m_shuffledIndices[i] >= to && m_shuffledIndices[i] < from) {
                m_shuffledIndices[i]++;
            }
        }
    }

    if (animateDirect) {
        m_model->endMoveRows();
    } else if (m_model) {
        m_model->endResetModel();
    }

    emit queueChanged();
    emit currentIndexChanged(m_currentIndex);
    return true;
}

void PlaybackQueue::clear()
{
    if (m_model) {
        m_model->beginResetModel();
    }
    m_items.clear();
    m_currentIndex = -1;
    m_shufflePos = -1;
    m_shuffledIndices.clear();
    if (m_model) {
        m_model->endResetModel();
    }

    emit queueChanged();
    emit currentIndexChanged(-1);
    emit currentTrackChanged(QVariantMap());
}

int PlaybackQueue::nextIndex() const
{
    if (m_items.isEmpty()) {
        return -1;
    }

    if (m_repeatMode == RepeatMode::One) {
        return m_currentIndex;
    }

    if (m_shuffle) {
        if (m_shuffledIndices.isEmpty()) {
            return -1;
        }
        const int nextPos = m_shufflePos + 1;
        if (nextPos >= m_shuffledIndices.size()) {
            if (m_repeatMode == RepeatMode::All) {
                return m_shuffledIndices.first();
            }
            return -1;
        }
        return m_shuffledIndices.at(nextPos);
    }

    const int next = m_currentIndex + 1;
    if (next >= m_items.size()) {
        if (m_repeatMode == RepeatMode::All) {
            return 0;
        }
        return -1;
    }
    return next;
}

int PlaybackQueue::previousIndex() const
{
    if (m_items.isEmpty()) {
        return -1;
    }

    if (m_shuffle) {
        if (m_shuffledIndices.isEmpty()) {
            return -1;
        }
        int prevPos = m_shufflePos - 1;
        if (prevPos < 0) {
            if (m_repeatMode == RepeatMode::All) {
                prevPos = m_shuffledIndices.size() - 1;
            } else {
                prevPos = 0;
            }
        }
        return m_shuffledIndices.value(prevPos, 0);
    }

    int prev = m_currentIndex - 1;
    if (prev < 0) {
        if (m_repeatMode == RepeatMode::All) {
            prev = m_items.size() - 1;
        } else {
            prev = 0;
        }
    }
    return prev;
}

bool PlaybackQueue::playNext(bool isAutomaticFinish)
{
    if (m_items.isEmpty()) {
        return false;
    }

    // При окончании трека в режиме повтора одного трека - повторяем его
    if (isAutomaticFinish && m_repeatMode == RepeatMode::One) {
        emit currentIndexChanged(m_currentIndex);
        emit currentTrackChanged(currentItem());
        return true;
    }

    if (m_shuffle) {
        if (m_shuffledIndices.isEmpty()) {
            return false;
        }

        const int nextPos = m_shufflePos + 1;
        if (nextPos >= m_shuffledIndices.size()) {
            if (m_repeatMode == RepeatMode::All) {
                const int lastPlayed = m_shuffledIndices.last();
                rebuildShuffleList(-1);
                // Предотвращение немедленного повторения трека на стыке циклов
                if (m_shuffledIndices.size() > 1 && m_shuffledIndices.first() == lastPlayed) {
                    m_shuffledIndices.swapItemsAt(0, 1);
                }
                m_shufflePos = 0;
                m_currentIndex = m_shuffledIndices.at(0);
                emit queueChanged();
            } else {
                return false;
            }
        } else {
            m_shufflePos = nextPos;
            m_currentIndex = m_shuffledIndices.at(m_shufflePos);
        }
    } else {
        const int next = m_currentIndex + 1;
        if (next >= m_items.size()) {
            if (m_repeatMode == RepeatMode::All) {
                m_currentIndex = 0;
            } else {
                return false;
            }
        } else {
            m_currentIndex = next;
        }
    }

    emit currentIndexChanged(m_currentIndex);
    emit currentTrackChanged(currentItem());
    return true;
}

bool PlaybackQueue::playPrevious()
{
    if (m_items.isEmpty()) {
        return false;
    }

    if (m_shuffle) {
        if (m_shuffledIndices.isEmpty()) {
            return false;
        }
        int prevPos = m_shufflePos - 1;
        if (prevPos < 0) {
            if (m_repeatMode == RepeatMode::All) {
                prevPos = m_shuffledIndices.size() - 1;
            } else {
                prevPos = 0;
            }
        }
        m_shufflePos = prevPos;
        m_currentIndex = m_shuffledIndices.value(m_shufflePos, 0);
    } else {
        int prev = m_currentIndex - 1;
        if (prev < 0) {
            if (m_repeatMode == RepeatMode::All) {
                prev = m_items.size() - 1;
            } else {
                prev = 0;
            }
        }
        m_currentIndex = prev;
    }

    emit currentIndexChanged(m_currentIndex);
    emit currentTrackChanged(currentItem());
    return true;
}

bool PlaybackQueue::playIndex(int index)
{
    if (index < 0 || index >= m_items.size()) {
        return false;
    }

    m_currentIndex = index;

    if (m_shuffle) {
        // Находим позицию выбранного индекса в перемешанном списке
        const int pos = m_shuffledIndices.indexOf(index);
        if (pos >= 0) {
            m_shufflePos = pos;
        } else {
            rebuildShuffleList(index);
        }
    }

    emit currentIndexChanged(m_currentIndex);
    emit currentTrackChanged(currentItem());
    return true;
}

QVariantList PlaybackQueue::tracks() const
{
    return m_items;
}

void PlaybackQueue::reshuffle()
{
    if (m_items.isEmpty()) {
        return;
    }

    if (m_model) {
        m_model->beginResetModel();
    }
    m_shuffle = true;
    if (m_currentIndex >= 0 && m_currentIndex < m_items.size()) {
        // Перемешиваем очередь заново, оставляя текущий звучащий трек во главе (позиция 0)
        rebuildShuffleList(m_currentIndex);
        m_shufflePos = 0;
    } else {
        // Если воспроизведение не активно, тасуем со случайным выбором первого трека
        rebuildShuffleList(-1);
        m_shufflePos = 0;
        if (!m_shuffledIndices.isEmpty()) {
            m_currentIndex = m_shuffledIndices.first();
            emit currentTrackChanged(currentItem());
        }
    }
    if (m_model) {
        m_model->endResetModel();
    }

    emit shuffleChanged(m_shuffle);
    emit queueChanged();
    emit currentIndexChanged(m_currentIndex);
}

void PlaybackQueue::restoreTracks(const QVariantList &tracks, int currentIndex, bool shuffle,
                                   const QList<int> &shuffledIndices, int shufflePos)
{
    if (tracks.isEmpty()) {
        clear();
        return;
    }

    if (m_model) {
        m_model->beginResetModel();
    }
    m_items = tracks;

    if (currentIndex >= 0 && currentIndex < m_items.size()) {
        m_currentIndex = currentIndex;
    } else {
        m_currentIndex = 0;
    }

    m_shuffle = shuffle;
    if (m_shuffle) {
        if (!shuffledIndices.isEmpty() && shuffledIndices.size() == m_items.size()) {
            m_shuffledIndices = shuffledIndices;
            m_shufflePos = (shufflePos >= 0 && shufflePos < m_shuffledIndices.size()) ? shufflePos : 0;
        } else {
            rebuildShuffleList(m_currentIndex);
        }
    } else {
        m_shuffledIndices.clear();
        m_shufflePos = -1;
    }
    if (m_model) {
        m_model->endResetModel();
    }

    emit queueChanged();
    emit shuffleChanged(m_shuffle);
    emit currentIndexChanged(m_currentIndex);
    emit currentTrackChanged(currentItem());
}

QVariantMap PlaybackQueue::displayTrackAt(int index) const
{
    if (index < 0 || index >= m_items.size()) {
        return QVariantMap();
    }
    if (m_shuffle && !m_shuffledIndices.isEmpty()) {
        if (index < m_shuffledIndices.size()) {
            const int origIdx = m_shuffledIndices.at(index);
            if (origIdx >= 0 && origIdx < m_items.size()) {
                return m_items.at(origIdx).toMap();
            }
        }
        return QVariantMap();
    }
    return m_items.at(index).toMap();
}

QAbstractListModel *PlaybackQueue::displayModel() const
{
    return m_model;
}

QVariantList PlaybackQueue::displayTracks() const
{
    if (!m_shuffle) {
        return m_items;
    }

    if (m_shuffledIndices.isEmpty() && !m_items.isEmpty()) {
        return m_items;
    }

    QVariantList list;
    list.reserve(m_shuffledIndices.size());
    for (int idx : m_shuffledIndices) {
        if (idx >= 0 && idx < m_items.size()) {
            list.append(m_items.at(idx));
        }
    }
    return list;
}

int PlaybackQueue::displayIndex() const
{
    if (m_shuffle) {
        return m_shufflePos;
    }
    return m_currentIndex;
}

int PlaybackQueue::shufflePosition() const
{
    return m_shufflePos;
}

bool PlaybackQueue::playDisplayIndex(int index)
{
    if (!m_shuffle) {
        return playIndex(index);
    }

    if (index < 0 || index >= m_shuffledIndices.size()) {
        return false;
    }

    m_shufflePos = index;
    m_currentIndex = m_shuffledIndices.at(index);

    emit currentIndexChanged(m_currentIndex);
    emit currentTrackChanged(currentItem());
    return true;
}

bool PlaybackQueue::removeDisplayIndex(int index)
{
    if (!m_shuffle) {
        if (index < 0 || index >= m_items.size()) {
            return false;
        }
        if (m_model) {
            m_model->beginRemoveRows(QModelIndex(), index, index);
        }
        const bool ok = removeTrackInternal(index, false);
        if (m_model) {
            m_model->endRemoveRows();
        }
        return ok;
    }

    if (index < 0 || index >= m_shuffledIndices.size()) {
        return false;
    }

    const int originalIndex = m_shuffledIndices.at(index);
    const bool removingCurrent = (originalIndex == m_currentIndex);
    if (removingCurrent) {
        // При удалении текущего трека в режиме Shuffle список перемешивается заново
        return removeTrackInternal(originalIndex, true);
    }

    if (m_model) {
        m_model->beginRemoveRows(QModelIndex(), index, index);
    }
    const bool ok = removeTrackInternal(originalIndex, false);
    if (m_model) {
        m_model->endRemoveRows();
    }
    return ok;
}

bool PlaybackQueue::moveDisplayIndex(int from, int to)
{
    if (!m_shuffle) {
        return moveTrack(from, to);
    }

    if (from < 0 || from >= m_shuffledIndices.size()
        || to < 0 || to >= m_shuffledIndices.size()
        || from == to) {
        return false;
    }

    if (m_model) {
        m_model->beginMoveRows(QModelIndex(), from, from, QModelIndex(), to > from ? to + 1 : to);
    }
    m_shuffledIndices.move(from, to);

    if (m_shufflePos == from) {
        m_shufflePos = to;
    } else if (from < m_shufflePos && to >= m_shufflePos) {
        m_shufflePos--;
    } else if (from > m_shufflePos && to <= m_shufflePos) {
        m_shufflePos++;
    }

    if (m_model) {
        m_model->endMoveRows();
    }
    emit queueChanged();
    emit currentIndexChanged(m_currentIndex);
    return true;
}

QList<int> PlaybackQueue::shuffledIndices() const
{
    return m_shuffledIndices;
}

void PlaybackQueue::rebuildShuffleList(int currentTrackOriginalIndex)
{
    const int n = m_items.size();
    if (n <= 0) {
        m_shuffledIndices.clear();
        m_shufflePos = -1;
        return;
    }

    QList<int> pool;
    pool.reserve(n);
    for (int i = 0; i < n; ++i) {
        if (i != currentTrackOriginalIndex) {
            pool.append(i);
        }
    }

    // Тасование Фишера-Йетса
    for (int i = pool.size() - 1; i > 0; --i) {
        const int j = QRandomGenerator::global()->bounded(i + 1);
        pool.swapItemsAt(i, j);
    }

    m_shuffledIndices.clear();
    m_shuffledIndices.reserve(n);

    if (currentTrackOriginalIndex >= 0 && currentTrackOriginalIndex < n) {
        m_shuffledIndices.append(currentTrackOriginalIndex);
        m_shuffledIndices.append(pool);
        m_shufflePos = 0;
    } else {
        m_shuffledIndices = pool;
        m_shufflePos = 0;
    }
}
