#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>
#include "databasemanager.h"

/**
 * @brief Контроллер статистики прослушиваний для QML интерфейса.
 * Поддерживает фильтрацию по периодам (7 дней, 30 дней, всё время),
 * агрегированные показатели, тепловую карту, графики и топ-10.
 */
class StatsManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(int period READ period WRITE setPeriod NOTIFY periodChanged)
    Q_PROPERTY(QString periodTitle READ periodTitle NOTIFY periodChanged)
    Q_PROPERTY(qint64 totalListenedMs READ totalListenedMs NOTIFY statsUpdated)
    Q_PROPERTY(QString totalTimeFormatted READ totalTimeFormatted NOTIFY statsUpdated)
    Q_PROPERTY(int completedPlays READ completedPlays NOTIFY statsUpdated)
    Q_PROPERTY(int skippedPlays READ skippedPlays NOTIFY statsUpdated)
    Q_PROPERTY(int streakDays READ streakDays NOTIFY statsUpdated)
    Q_PROPERTY(int unplayedCount READ unplayedCount NOTIFY statsUpdated)
    Q_PROPERTY(QString favoriteTimeOfDay READ favoriteTimeOfDay NOTIFY statsUpdated)
    Q_PROPERTY(QVariantList dailyListening READ dailyListening NOTIFY statsUpdated)
    Q_PROPERTY(QVariantList heatmapData READ heatmapData NOTIFY statsUpdated)
    Q_PROPERTY(QVariantList topTracks READ topTracks NOTIFY statsUpdated)
    Q_PROPERTY(QVariantList topArtists READ topArtists NOTIFY statsUpdated)
    Q_PROPERTY(QVariantList topAlbums READ topAlbums NOTIFY statsUpdated)
    Q_PROPERTY(QVariantList genreShares READ genreShares NOTIFY statsUpdated)
    Q_PROPERTY(bool isLoading READ isLoading NOTIFY isLoadingChanged)

public:
    explicit StatsManager(QObject *parent = nullptr);
    ~StatsManager() override = default;

    Q_INVOKABLE int period() const;
    Q_INVOKABLE void setPeriod(int days);
    Q_INVOKABLE QString periodTitle() const;

    qint64 totalListenedMs() const;
    QString totalTimeFormatted() const;
    int completedPlays() const;
    int skippedPlays() const;
    int streakDays() const;
    int unplayedCount() const;
    QString favoriteTimeOfDay() const;

    QVariantList dailyListening() const;
    QVariantList heatmapData() const;
    QVariantList topTracks() const;
    QVariantList topArtists() const;
    QVariantList topAlbums() const;
    QVariantList genreShares() const;

    bool isLoading() const;

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void clearHistory();

signals:
    void periodChanged();
    void statsUpdated();
    void isLoadingChanged();

private:
    static QString formatTimeDetailed(qint64 ms);

    int m_period{7}; // По умолчанию 7 дней
    StatsSummary m_summary;
    QVariantList m_dailyListening;
    QVariantList m_heatmapData;
    QVariantList m_topTracks;
    QVariantList m_topArtists;
    QVariantList m_topAlbums;
    QVariantList m_genreShares;
    bool m_isLoading{false};
};
