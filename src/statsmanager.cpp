#include "statsmanager.h"
#include <QTimer>

StatsManager::StatsManager(QObject *parent)
    : QObject(parent)
{
    m_refreshThrottle = new QTimer(this);
    m_refreshThrottle->setSingleShot(true);
    m_refreshThrottle->setInterval(1500);
    connect(m_refreshThrottle, &QTimer::timeout, this, &StatsManager::refresh);

    // Автоматическое обновление статистики не блокирует переключение треков,
    // а откладывается через дебаунс-таймер
    connect(&DatabaseManager::instance(), &DatabaseManager::playRecorded, this, [this]() {
        if (m_refreshThrottle) m_refreshThrottle->start();
    });
    connect(&DatabaseManager::instance(), &DatabaseManager::databaseUpdated, this, [this]() {
        if (m_refreshThrottle) m_refreshThrottle->start();
    });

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

QVariantMap StatsManager::audiophileStats() const
{
    return m_audiophileStats;
}

QVariantMap StatsManager::peakDay() const
{
    return m_peakDay;
}

QVariantMap StatsManager::eraStats() const
{
    return m_eraStats;
}

QVariantMap StatsManager::obsessionTrack() const
{
    return m_obsessionTrack;
}

QString StatsManager::peakHour() const
{
    return m_peakHour.isEmpty() ? QStringLiteral("22:00") : m_peakHour;
}

int StatsManager::patienceIndex() const
{
    const int total = m_summary.completedPlays + m_summary.skippedPlays;
    if (total <= 0) return 100;
    return std::clamp(static_cast<int>(std::round(m_summary.completedPlays * 100.0 / total)), 0, 100);
}

QString StatsManager::patienceTitle() const
{
    const int idx = patienceIndex();
    if (idx >= 75) {
        return tr("Дзен-слушатель");
    } else if (idx >= 50) {
        return tr("Сбалансированный ритм");
    }
    return tr("Быстрый палец");
}

QString StatsManager::patienceDescription() const
{
    const int idx = patienceIndex();
    if (idx >= 75) {
        return tr("Вы смакуете треки от интро до аутро и дослушиваете почти всё до конца (%1% завершено).").arg(idx);
    } else if (idx >= 50) {
        return tr("Вы цените музыку, но не боитесь переключить трек, если он не попал в настроение (%1% завершено).").arg(idx);
    }
    return tr("Вы постоянно в поиске свежих дропов и не терпите скучных моментов (%1% завершено).").arg(idx);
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
    m_audiophileStats = DatabaseManager::instance().getAudiophileStats(m_period);
    m_peakDay = DatabaseManager::instance().getPeakListeningDay(m_period);
    m_eraStats = DatabaseManager::instance().getMusicEraStats(m_period);
    m_obsessionTrack = DatabaseManager::instance().getObsessionTrack(m_period);
    m_peakHour = DatabaseManager::instance().getPeakHourFormatted(m_period);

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
