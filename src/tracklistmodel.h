#pragma once

#include <QAbstractListModel>
#include <QtQml/qqmlregistration.h>
#include "databasemanager.h"

/**
 * @brief Модель списка треков из базы данных SQLite для отображения в QML.
 */
class TrackListModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(QString filterText READ filterText WRITE setFilterText NOTIFY filterTextChanged)
    Q_PROPERTY(QString sortMode READ sortMode WRITE setSortMode NOTIFY sortModeChanged)
    Q_PROPERTY(QString smartFilter READ smartFilter WRITE setSmartFilter NOTIFY smartFilterChanged)

public:
    enum TrackRoles {
        IdRole = Qt::UserRole + 1,
        FilePathRole,
        TitleRole,
        ArtistRole,
        AlbumRole,
        GenreRole,
        DurationMsRole,
        DurationTextRole,
        CoverUriRole,
        TrackNumberRole,
        RatingRole
    };
    Q_ENUM(TrackRoles)

    explicit TrackListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;
    QString filterText() const;
    void setFilterText(const QString &text);
    QString sortMode() const { return m_sortMode; }
    void setSortMode(const QString &mode);

    Q_INVOKABLE void reload();
    Q_INVOKABLE void showAllTracks();
    Q_INVOKABLE void showFavoriteTracks();
    Q_INVOKABLE void showForgottenFavorites();
    Q_INVOKABLE void showRecentlyAddedTracks();
    Q_INVOKABLE void showUnplayedTracks();
    Q_INVOKABLE void showLosslessTracks();
    Q_INVOKABLE void showTracksWithoutCover();
    Q_INVOKABLE void showAlbumTracks(int albumId);
    Q_INVOKABLE void showArtistTracks(int artistId);
    QString smartFilter() const;
    void setSmartFilter(const QString &filter);
    Q_INVOKABLE QVariantMap get(int index) const;
    Q_INVOKABLE QVariantList getAllTracksAsList() const;
    Q_INVOKABLE void setTrackRating(int trackId, int rating);

signals:
    void countChanged();
    void filterTextChanged();
    void sortModeChanged();
    void smartFilterChanged();

private slots:
    void onDatabaseUpdated();
    void onTrackRatingChanged(int trackId, int rating);

private:
    void applyFilter();
    static QString formatDuration(qint64 ms);

    enum class ViewMode { All, Album, Artist, Favorites, Forgotten, RecentlyAdded, Unplayed, Lossless, NoCover };
    ViewMode m_mode{ViewMode::All};
    int m_filterId{0};
    QString m_filterText;
    QString m_sortMode{QStringLiteral("default")};

    QList<TrackRecord> m_baseTracks;
    QList<TrackRecord> m_filteredTracks;
};
