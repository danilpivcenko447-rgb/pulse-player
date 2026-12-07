#include "statsmanager.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSettings>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>
#include <algorithm>
#include <cmath>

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

QVariantMap StatsManager::topArtistPercentile() const
{
    return m_topArtistPercentile;
}

static QString formatCompactCount(qint64 n)
{
    if (n >= 1000000) {
        return QStringLiteral("%1M").arg(QString::number(n / 1000000.0, 'f', 1));
    }
    if (n >= 1000) {
        return QStringLiteral("%1K").arg(QString::number(n / 1000.0, 'f', (n >= 100000) ? 0 : 1));
    }
    return QString::number(n);
}

QVariantMap StatsManager::estimateArtistPercentile(const QString &artistName,
                                                   int userPlays,
                                                   qint64 globalListeners,
                                                   qint64 globalPlaycount,
                                                   const QString &sourceLabel)
{
    QVariantMap out;
    if (artistName.trimmed().isEmpty() || userPlays <= 0) {
        out[QStringLiteral("ready")] = false;
        return out;
    }

    // Среднее число прослушиваний на одного слушателя (из глобальной статистики или дефолтная оценка 18)
    double meanPlays = 18.0;
    if (globalListeners > 0 && globalPlaycount > 0) {
        meanPlays = std::clamp(static_cast<double>(globalPlaycount) / static_cast<double>(globalListeners), 5.0, 220.0);
    }

    // Степенная модель (Парето, alpha = 1.45) — хорошо описывает «длинный хвост» музыкальных прослушиваний
    constexpr double kAlpha = 1.45;
    const double xm = meanPlays * (kAlpha - 1.0) / kAlpha;
    double rawPct = 100.0 * std::pow(xm / std::max(1.0, static_cast<double>(userPlays)), kAlpha);
    rawPct = std::clamp(rawPct, 0.05, 50.0);

    // Округляем до аккуратных ступеней как в Spotify Wrapped
    QString pctText;
    if (rawPct < 0.1) {
        pctText = QStringLiteral("0.05%");
    } else if (rawPct < 0.25) {
        pctText = QStringLiteral("0.1%");
    } else if (rawPct < 0.5) {
        pctText = QStringLiteral("0.5%");
    } else if (rawPct < 1.0) {
        pctText = QStringLiteral("1%");
    } else if (rawPct < 2.0) {
        pctText = QStringLiteral("2%");
    } else if (rawPct < 5.0) {
        pctText = QStringLiteral("%1%").arg(qRound(rawPct));
    } else {
        const int rounded5 = std::max(5, static_cast<int>(std::round(rawPct / 5.0) * 5));
        pctText = QStringLiteral("%1%").arg(std::min(50, rounded5));
    }

    out[QStringLiteral("ready")] = true;
    out[QStringLiteral("artist")] = artistName;
    out[QStringLiteral("percent")] = rawPct;
    out[QStringLiteral("percentText")] = pctText;
    out[QStringLiteral("label")] = QStringLiteral("Вы в топ-%1 слушателей %2!").arg(pctText, artistName);
    if (globalListeners > 0) {
        out[QStringLiteral("detail")] = QStringLiteral("Оценка среди %1 слушателей (%2)")
            .arg(formatCompactCount(globalListeners), sourceLabel);
    } else {
        out[QStringLiteral("detail")] = QStringLiteral("Оценка по %1 прослушиваниям").arg(userPlays);
    }
    out[QStringLiteral("listeners")] = globalListeners;
    out[QStringLiteral("playcount")] = globalPlaycount;
    return out;
}

void StatsManager::fetchTopArtistPercentile(const QString &artistName, int userPlays)
{
    const QString trimmed = artistName.trimmed();
    if (trimmed.isEmpty() || userPlays <= 0) {
        return;
    }

    const QString reqKey = trimmed.toLower() + QLatin1Char('|') + QString::number(userPlays);
    if (m_lastPercentileKey == reqKey && m_topArtistPercentile.value(QStringLiteral("ready")).toBool()) {
        return;
    }
    m_lastPercentileKey = reqKey;

    // Сразу показываем локальную оценку, пока грузится глобальная статистика
    m_topArtistPercentile = estimateArtistPercentile(trimmed, userPlays, 0, 0, QString());
    emit topArtistPercentileChanged();

    if (!m_net) {
        m_net = new QNetworkAccessManager(this);
    }

    // 1. Если у пользователя настроен Last.fm API Key — берём точные listeners/playcount за 1 запрос
    QSettings settings;
    const QString lastfmKey = settings.value(QStringLiteral("integrations/lastfmApiKey")).toString().trimmed();
    if (!lastfmKey.isEmpty()) {
        QUrl url(QStringLiteral("https://ws.audioscrobbler.com/2.0/"));
        QUrlQuery q;
        q.addQueryItem(QStringLiteral("method"), QStringLiteral("artist.getinfo"));
        q.addQueryItem(QStringLiteral("artist"), trimmed);
        q.addQueryItem(QStringLiteral("api_key"), lastfmKey);
        q.addQueryItem(QStringLiteral("format"), QStringLiteral("json"));
        url.setQuery(q);

        QNetworkRequest req(url);
        req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("PulseMusicPlayer/1.0"));
        req.setTransferTimeout(6000);
        QNetworkReply *reply = m_net->get(req);
        connect(reply, &QNetworkReply::finished, this, [this, reply, trimmed, userPlays, reqKey]() {
            reply->deleteLater();
            if (m_lastPercentileKey != reqKey || reply->error() != QNetworkReply::NoError) return;
            const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
            const QJsonObject stats = root.value(QStringLiteral("artist")).toObject().value(QStringLiteral("stats")).toObject();
            const qint64 listeners = stats.value(QStringLiteral("listeners")).toString().toLongLong();
            const qint64 playcount = stats.value(QStringLiteral("playcount")).toString().toLongLong();
            if (listeners > 0 && playcount > 0) {
                m_topArtistPercentile = estimateArtistPercentile(trimmed, userPlays, listeners, playcount, QStringLiteral("Last.fm"));
                emit topArtistPercentileChanged();
            }
        });
        return;
    }

    // 2. Публичный путь без API-ключа: MusicBrainz (MBID) -> ListenBrainz Popularity API
    QUrl mbUrl(QStringLiteral("https://musicbrainz.org/ws/2/artist/"));
    QUrlQuery mbQ;
    mbQ.addQueryItem(QStringLiteral("query"), QStringLiteral("artist:\"%1\"").arg(trimmed));
    mbQ.addQueryItem(QStringLiteral("fmt"), QStringLiteral("json"));
    mbQ.addQueryItem(QStringLiteral("limit"), QStringLiteral("1"));
    mbUrl.setQuery(mbQ);

    QNetworkRequest mbReq(mbUrl);
    mbReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("PulseMusicPlayer/1.0 (https://github.com/pulse-player)"));
    mbReq.setTransferTimeout(6000);
    QNetworkReply *mbReply = m_net->get(mbReq);
    connect(mbReply, &QNetworkReply::finished, this, [this, mbReply, trimmed, userPlays, reqKey]() {
        mbReply->deleteLater();
        if (m_lastPercentileKey != reqKey || mbReply->error() != QNetworkReply::NoError) return;
        const QJsonArray artists = QJsonDocument::fromJson(mbReply->readAll()).object().value(QStringLiteral("artists")).toArray();
        if (artists.isEmpty()) return;
        const QString mbid = artists.first().toObject().value(QStringLiteral("id")).toString().trimmed();
        if (mbid.isEmpty()) return;

        QNetworkRequest lbReq(QUrl(QStringLiteral("https://api.listenbrainz.org/1/popularity/artist")));
        lbReq.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
        lbReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("PulseMusicPlayer/1.0"));
        lbReq.setTransferTimeout(6000);
        const QByteArray payload = QJsonDocument(QJsonObject{{QStringLiteral("artist_mbids"), QJsonArray{mbid}}}).toJson(QJsonDocument::Compact);

        QNetworkReply *lbReply = m_net->post(lbReq, payload);
        connect(lbReply, &QNetworkReply::finished, this, [this, lbReply, trimmed, userPlays, reqKey]() {
            lbReply->deleteLater();
            if (m_lastPercentileKey != reqKey || lbReply->error() != QNetworkReply::NoError) return;
            const QJsonArray arr = QJsonDocument::fromJson(lbReply->readAll()).array();
            if (arr.isEmpty()) return;
            const QJsonObject obj = arr.first().toObject();
            const qint64 listeners = obj.value(QStringLiteral("total_user_count")).toInteger();
            const qint64 playcount = obj.value(QStringLiteral("total_listen_count")).toInteger();
            if (listeners > 0 && playcount > 0) {
                m_topArtistPercentile = estimateArtistPercentile(trimmed, userPlays, listeners, playcount, QStringLiteral("ListenBrainz"));
                emit topArtistPercentileChanged();
            }
        });
    });
}
