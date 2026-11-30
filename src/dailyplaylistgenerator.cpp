#include "dailyplaylistgenerator.h"
#include <QSqlQuery>
#include <QVariant>
#include <QDateTime>
#include <QRandomGenerator>
#include <cmath>
#include <algorithm>

quint32 DailyPlaylistGenerator::dateToSeed(const QDate &date)
{
    // Формируем целочисленный сид из года, месяца и дня (например 20261021)
    return static_cast<quint32>(date.year() * 10000 + date.month() * 100 + date.day());
}

QList<QPair<int, QString>> DailyPlaylistGenerator::generate(
    const DatabaseManager &db,
    const QDate &date,
    const DailyPlaylistConfig &config,
    quint32 customSeed)
{
    QList<QPair<int, QString>> result;

    const auto allTracks = db.getAllTracks();
    if (allTracks.isEmpty()) {
        return result;
    }

    // Инициализация детерминированного генератора случайных чисел
    const quint32 seed = customSeed > 0 ? customSeed : dateToSeed(date);
    QRandomGenerator rng(seed);

    // 1. Исключаем треки с дизлайком (rating == -1)
    QList<TrackRecord> eligibleTracks;
    eligibleTracks.reserve(allTracks.size());
    for (const auto &t : allTracks) {
        if (t.rating != -1) {
            eligibleTracks.append(t);
        }
    }

    if (eligibleTracks.isEmpty()) {
        return result;
    }

    // 2. Проверка истории генераций за последние N дней (cooldown) от целевой даты
    QSet<int> cooldownIds = db.getRecentDailyPlaylistTrackIds(config.cooldownDays, date);
    // Если после кулдауна треков меньше, чем размер плейлиста — ослабляем кулдаун
    if (eligibleTracks.size() - cooldownIds.size() < config.playlistSize) {
        cooldownIds.clear();
    }

    // 3. Сбор статистики воспроизведения по трекам из таблицы plays
    QSqlDatabase sqlDb = db.getDatabase();
    const qint64 nowSec = QDateTime::currentSecsSinceEpoch();
    const double lambda = std::log(2.0) / std::max(1.0, config.halfLifeDays);

    struct TrackStats {
        int totalPlays{0};
        int completedPlays{0};
        int skippedPlays{0};
        qint64 lastPlayedSec{0};
        double recencySum{0.0};
    };

    QMap<int, TrackStats> statsMap;
    int totalHistoryPlays = 0;

    QSqlQuery qPlays(sqlDb);
    qPlays.prepare(QStringLiteral(
        "SELECT track_id, "
        "       COUNT(id) AS total_cnt, "
        "       SUM(completed) AS comp_cnt, "
        "       SUM(skipped) AS skip_cnt, "
        "       MAX(started_at) AS last_ts "
        "FROM plays "
        "GROUP BY track_id;"
    ));
    if (qPlays.exec()) {
        while (qPlays.next()) {
            const int tid = qPlays.value(0).toInt();
            TrackStats s;
            s.totalPlays = qPlays.value(1).toInt();
            s.completedPlays = qPlays.value(2).toInt();
            s.skippedPlays = qPlays.value(3).toInt();
            s.lastPlayedSec = qPlays.value(4).toLongLong();
            totalHistoryPlays += s.completedPlays;
            statsMap.insert(tid, s);
        }
    }

    // Вычисляем сумму давности по отдельным запускам для учета полураспада
    QSqlQuery qRecency(sqlDb);
    qRecency.prepare(QStringLiteral("SELECT track_id, started_at FROM plays;"));
    if (qRecency.exec()) {
        while (qRecency.next()) {
            const int tid = qRecency.value(0).toInt();
            const qint64 ts = qRecency.value(1).toLongLong();
            const double daysAgo = std::max(0.0, static_cast<double>(nowSec - ts) / 86400.0);
            const double weight = std::exp(-lambda * daysAgo);
            if (statsMap.contains(tid)) {
                statsMap[tid].recencySum += weight;
            }
        }
    }

    // 4. Определение предпочтений по артистам и жанрам за последние 30 дней (affinity)
    QSet<QString> topArtists;
    QSet<QString> topGenres;
    const qint64 cutoff30d = nowSec - 30 * 86400;

    QSqlQuery qAffinityAr(sqlDb);
    qAffinityAr.prepare(QStringLiteral(
        "SELECT COALESCE(ar.name, '') AS aname, COUNT(p.id) "
        "FROM plays p "
        "JOIN tracks t ON p.track_id = t.id "
        "JOIN artists ar ON t.artist_id = ar.id "
        "WHERE p.started_at >= :cutoff AND p.completed = 1 "
        "GROUP BY aname ORDER BY COUNT(p.id) DESC LIMIT 15;"
    ));
    qAffinityAr.bindValue(QStringLiteral(":cutoff"), cutoff30d);
    if (qAffinityAr.exec()) {
        while (qAffinityAr.next()) {
            const QString a = qAffinityAr.value(0).toString().trimmed();
            if (!a.isEmpty()) topArtists.insert(a);
        }
    }

    QSqlQuery qAffinityGn(sqlDb);
    qAffinityGn.prepare(QStringLiteral(
        "SELECT COALESCE(g.name, '') AS gname, COUNT(p.id) "
        "FROM plays p "
        "JOIN tracks t ON p.track_id = t.id "
        "JOIN genres g ON t.genre_id = g.id "
        "WHERE p.started_at >= :cutoff AND p.completed = 1 "
        "GROUP BY gname ORDER BY COUNT(p.id) DESC LIMIT 8;"
    ));
    qAffinityGn.bindValue(QStringLiteral(":cutoff"), cutoff30d);
    if (qAffinityGn.exec()) {
        while (qAffinityGn.next()) {
            const QString g = qAffinityGn.value(0).toString().trimmed();
            if (!g.isEmpty()) topGenres.insert(g);
        }
    }

    // 5. Построение кандидатов с расчетом баллов S(t)
    QList<DailyTrackCandidate> candidates;
    candidates.reserve(eligibleTracks.size());

    for (const auto &t : eligibleTracks) {
        if (cooldownIds.contains(t.id)) {
            continue; // Исключаем треки из плейлистов недавних дней
        }

        DailyTrackCandidate c;
        c.track = t;

        const auto it = statsMap.constFind(t.id);
        if (it != statsMap.constEnd()) {
            c.totalPlays = it->totalPlays;
            c.completedPlays = it->completedPlays;
            c.skippedPlays = it->skippedPlays;
            c.lastPlayedSec = it->lastPlayedSec;

            // Формула оценки S(t)
            double compRate = c.totalPlays > 0 ? (static_cast<double>(c.completedPlays) / c.totalPlays) : 0.0;
            c.score = it->recencySum + 2.0 * compRate - 1.5 * c.skippedPlays;
        }

        // Бонус за лайк
        if (t.rating == 1) {
            c.score += 4.0;
        }

        // Бонус за близость артиста или жанра
        const bool artistMatch = !t.artist.isEmpty() && topArtists.contains(t.artist);
        const bool genreMatch = !t.genre.isEmpty() && topGenres.contains(t.genre);
        if (artistMatch || genreMatch) {
            c.inRecentAffinity = true;
            c.score += 2.0;
        }

        candidates.append(c);
    }

    // Если после всех фильтраций кандидатов мало, подключаем треки из кулдауна
    if (candidates.size() < config.playlistSize) {
        for (const auto &t : eligibleTracks) {
            if (cooldownIds.contains(t.id)) {
                DailyTrackCandidate c;
                c.track = t;
                candidates.append(c);
            }
        }
    }

    const int targetTotal = std::min(config.playlistSize, static_cast<int>(candidates.size()));
    QMap<QString, int> artistTrackCount;

    // Вспомогательная лямбда для добавления трека с ограничением maxTracksPerArtist
    auto tryAddTrack = [&](const DailyTrackCandidate &cand, const QString &reason) -> bool {
        const QString artistKey = cand.track.artist.trimmed();
        if (!artistKey.isEmpty() && artistTrackCount.value(artistKey, 0) >= config.maxTracksPerArtist) {
            return false;
        }

        // Проверяем, нет ли уже этого трека
        for (const auto &pair : result) {
            if (pair.first == cand.track.id) return false;
        }

        result.append(qMakePair(cand.track.id, reason));
        if (!artistKey.isEmpty()) {
            artistTrackCount[artistKey] = artistTrackCount.value(artistKey, 0) + 1;
        }
        return true;
    };

    // 6. Режим малой истории (< 100 прослушиваний)
    if (totalHistoryPlays < config.minHistoryThreshold) {
        // Добавляем детерминированный случайный джиттер для равномерного перемешивания
        for (auto &c : candidates) {
            c.score += rng.generateDouble() * 0.5;
            if (c.track.rating == 1) {
                c.score += 10.0; // Приоритет понравившимся трекам
            }
        }

        std::sort(candidates.begin(), candidates.end(), [](const DailyTrackCandidate &a, const DailyTrackCandidate &b) {
            return a.score > b.score;
        });

        for (const auto &c : candidates) {
            if (result.size() >= targetTotal) break;
            const QString reason = (c.track.rating == 1)
                ? QStringLiteral("Любимое")
                : QStringLiteral("Из вашей библиотеки");
            tryAddTrack(c, reason);
        }

        // Если из-за лимита артистов не набрали нужное число, ослабляем лимит артистов
        if (result.size() < targetTotal) {
            for (const auto &c : candidates) {
                if (result.size() >= targetTotal) break;
                bool alreadyIn = false;
                for (const auto &pair : result) {
                    if (pair.first == c.track.id) { alreadyIn = true; break; }
                }
                if (!alreadyIn) {
                    result.append(qMakePair(c.track.id, QStringLiteral("Из вашей библиотеки")));
                }
            }
        }

        return result;
    }

    // 7. Стандартный режим (история >= 100 прослушиваний): распределение по 3 корзинам
    QList<DailyTrackCandidate> bucketFamiliar;     // ~60% Знакомые и любимые
    QList<DailyTrackCandidate> bucketRediscovery;  // ~20% Переоткрытие (не слушались 30+ дней)
    QList<DailyTrackCandidate> bucketDiscovery;    // ~20% Новое по вкусам (0 прослушиваний)
    QList<DailyTrackCandidate> bucketFallback;     // Запасные треки из библиотеки

    const qint64 rediscoveryThresholdSec = static_cast<qint64>(config.rediscoveryDays) * 86400;

    for (const auto &c : candidates) {
        const qint64 daysSincePlayedSec = c.lastPlayedSec > 0 ? (nowSec - c.lastPlayedSec) : 999999999;

        if (c.totalPlays > 0 || c.track.rating == 1) {
            if (daysSincePlayedSec > rediscoveryThresholdSec) {
                bucketRediscovery.append(c);
            } else {
                bucketFamiliar.append(c);
            }
        } else if (c.inRecentAffinity) {
            bucketDiscovery.append(c);
        } else {
            bucketFallback.append(c);
        }
    }

    // Добавляем детерминированный микро-джиттер для разнообразия при равных баллах
    auto applyJitterAndSort = [&](QList<DailyTrackCandidate> &list) {
        for (auto &c : list) {
            c.score += rng.generateDouble() * 0.1;
        }
        std::sort(list.begin(), list.end(), [](const DailyTrackCandidate &a, const DailyTrackCandidate &b) {
            return a.score > b.score;
        });
    };

    applyJitterAndSort(bucketFamiliar);
    applyJitterAndSort(bucketRediscovery);
    applyJitterAndSort(bucketDiscovery);
    applyJitterAndSort(bucketFallback);

    const int targetFamiliar = qRound(targetTotal * config.familiarRatio);
    const int targetRediscovery = qRound(targetTotal * config.rediscoveryRatio);
    const int targetDiscovery = targetTotal - targetFamiliar - targetRediscovery;

    // Набираем корзину 1: Знакомые и любимые
    for (const auto &c : bucketFamiliar) {
        if (result.size() >= targetFamiliar) break;
        tryAddTrack(c, QStringLiteral("Любимое"));
    }

    // Набираем корзину 2: Переоткрытие
    const int goalAfterRediscovery = result.size() + targetRediscovery;
    for (const auto &c : bucketRediscovery) {
        if (result.size() >= goalAfterRediscovery) break;
        tryAddTrack(c, QStringLiteral("Давно не слушали"));
    }

    // Набираем корзину 3: Новое по вкусам
    const int goalAfterDiscovery = result.size() + targetDiscovery;
    for (const auto &c : bucketDiscovery) {
        if (result.size() >= goalAfterDiscovery) break;
        tryAddTrack(c, QStringLiteral("Новое по вкусам"));
    }

    // 8. Добор недостающих слотов из оставшихся кандидатов
    auto fillRemaining = [&](const QList<DailyTrackCandidate> &list, const QString &defaultReason) {
        for (const auto &c : list) {
            if (result.size() >= targetTotal) break;
            tryAddTrack(c, defaultReason);
        }
    };

    fillRemaining(bucketFamiliar, QStringLiteral("Любимое"));
    fillRemaining(bucketRediscovery, QStringLiteral("Давно не слушали"));
    fillRemaining(bucketDiscovery, QStringLiteral("Новое по вкусам"));
    fillRemaining(bucketFallback, QStringLiteral("Из вашей библиотеки"));

    // Если всё ещё меньше из-за строгого лимита артистов, ослабляем ограничение
    if (result.size() < targetTotal) {
        for (const auto &c : candidates) {
            if (result.size() >= targetTotal) break;
            bool alreadyIn = false;
            for (const auto &pair : result) {
                if (pair.first == c.track.id) { alreadyIn = true; break; }
            }
            if (!alreadyIn) {
                result.append(qMakePair(c.track.id, QStringLiteral("Из вашей библиотеки")));
            }
        }
    }

    // 9. Детерминированное перемешивание треков в итоговом плейлисте
    // Чтобы категории были гармонично распределены по всему воспроизведению
    for (int i = result.size() - 1; i > 0; --i) {
        const int j = rng.bounded(i + 1);
        if (i != j) {
            std::swap(result[i], result[j]);
        }
    }

    return result;
}
