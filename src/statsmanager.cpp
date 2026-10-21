#include "statsmanager.h"

StatsManager::StatsManager(QObject *parent)
    : QObject(parent)
{
    // Автоматическое обновление статистики при появлении новых прослушиваний или обновлении БД
    connect(&DatabaseManager::instance(), &DatabaseManager::playRecorded, this, &StatsManager::refresh);
    connect(&DatabaseManager::instance(), &DatabaseManager::databaseUpdated, this, &StatsManager::refresh);

    refresh();
}

int StatsManager::period() const
{
    return m_period;
}

void StatsManager::setPeriod(int days)
{
    if (m_period != days) {
        m_period = days;
        emit periodChanged();
        refresh();
    }
}

QString StatsManager::periodTitle() const
{
    if (m_period == 7) {
        return tr("За 7 дней");
    } else if (m_period == 30) {
        return tr("За 30 дней");
    }
    return tr("За всё время");
}

qint64 StatsManager::totalListenedMs() const
{
    return m_summary.totalListenedMs;
}

QString StatsManager::totalTimeFormatted() const
{
    return formatTimeDetailed(m_summary.totalListenedMs);
}

int StatsManager::completedPlays() const
{
    return m_summary.completedPlays;
}

int StatsManager::skippedPlays() const
{
    return m_summary.skippedPlays;
}

int StatsManager::streakDays() const
{
    return m_summary.streakDays;
}

int StatsManager::unplayedCount() const
{
    return m_summary.unplayedTracksCount;
}

QString StatsManager::favoriteTimeOfDay() const
{
    return m_summary.favoriteTimeOfDay;
}

QVariantList StatsManager::dailyListening() const
{
    return m_dailyListening;
}

QVariantList StatsManager::heatmapData() const
{
    return m_heatmapData;
}

QVariantList StatsManager::topTracks() const
{
    return m_topTracks;
}

QVariantList StatsManager::topArtists() const
{
    return m_topArtists;
}

QVariantList StatsManager::topAlbums() const
{
    return m_topAlbums;
}

QVariantList StatsManager::genreShares() const
{
    return m_genreShares;
}

bool StatsManager::isLoading() const
{
    return m_isLoading;
}

void StatsManager::refresh()
{
    m_isLoading = true;
    emit isLoadingChanged();

    m_summary = DatabaseManager::instance().getStatsSummary(m_period);
    m_dailyListening = DatabaseManager::instance().getDailyListening(m_period);
    m_heatmapData = DatabaseManager::instance().getHeatmapData(m_period);
    m_topTracks = DatabaseManager::instance().getTopTracks(m_period, 10);
    m_topArtists = DatabaseManager::instance().getTopArtists(m_period, 10);
    m_topAlbums = DatabaseManager::instance().getTopAlbums(m_period, 10);
    m_genreShares = DatabaseManager::instance().getGenreShares(m_period, 8);

    m_isLoading = false;
    emit isLoadingChanged();
    emit statsUpdated();
}

void StatsManager::clearHistory()
{
    DatabaseManager::instance().clearPlaybackHistory();
    refresh();
}

QString StatsManager::formatTimeDetailed(qint64 ms)
{
    if (ms <= 0) {
        return QStringLiteral("0 мин");
    }

    const qint64 totalMinutes = ms / 60000;
    const qint64 hours = totalMinutes / 60;
    const qint64 minutes = totalMinutes % 60;

    if (hours > 0) {
        if (minutes > 0) {
            return QStringLiteral("%1 ч %2 мин").arg(hours).arg(minutes);
        }
        return QStringLiteral("%1 ч").arg(hours);
    }
    return QStringLiteral("%1 мин").arg(minutes > 0 ? minutes : 1);
}
