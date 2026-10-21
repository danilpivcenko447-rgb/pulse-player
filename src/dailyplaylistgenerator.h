#pragma once

#include <QString>
#include <QList>
#include <QPair>
#include <QDate>
#include <QSet>
#include <QMap>
#include "databasemanager.h"

/**
 * @brief Конфигурация параметров алгоритма «Плейлист дня».
 * Все веса, размеры и доли вынесены в единую структуру.
 */
struct DailyPlaylistConfig {
    int playlistSize{30};              // Размер плейлиста (30 треков)
    double familiarRatio{0.60};        // ~60% знакомые и любимые (18 треков)
    double rediscoveryRatio{0.20};     // ~20% переоткрытие: 30+ дней без прослушивания (6 треков)
    double discoveryRatio{0.20};       // ~20% новое по вкусам: не слушались, но близкие жанры/артисты (6 треков)
    int maxTracksPerArtist{2};         // Ограничение разнообразия: не более 2 треков одного артиста
    int cooldownDays{3};               // Не повторять треки из плейлистов последних N дней
    int minHistoryThreshold{100};      // Порог малой истории для включения fallback-добора
    int rediscoveryDays{30};           // Порог дней давности для категории «Давно не слушали»
    double halfLifeDays{21.0};         // Период полураспада веса давности прослушиваний (дни)
};

struct DailyTrackCandidate {
    TrackRecord track;
    double score{0.0};
    int totalPlays{0};
    int completedPlays{0};
    int skippedPlays{0};
    qint64 lastPlayedSec{0};
    bool inRecentAffinity{false};
};

/**
 * @brief Генератор персонального «Плейлиста дня» на основе локальной истории прослушиваний.
 */
class DailyPlaylistGenerator {
public:
    /**
     * @brief Сгенерировать список пар (trackId, reason) для «Плейлиста дня».
     * @param db Менеджер базы данных.
     * @param date Дата дня (для детерминированного сида).
     * @param config Параметры алгоритма.
     * @param customSeed Если > 0, используется как сид вместо даты (кнопка «Обновить»).
     */
    static QList<QPair<int, QString>> generate(
        const DatabaseManager &db,
        const QDate &date = QDate::currentDate(),
        const DailyPlaylistConfig &config = DailyPlaylistConfig(),
        quint32 customSeed = 0
    );

    /**
     * @brief Вычислить детерминированный сид от даты (ГГГГММДД).
     */
    static quint32 dateToSeed(const QDate &date);
};
