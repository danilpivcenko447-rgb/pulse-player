#pragma once

#include <QAbstractListModel>
#include <QtQml/qqmlregistration.h>
#include "databasemanager.h"

class QNetworkAccessManager;
class QNetworkReply;

/**
 * @brief Модель списка альбомов для отображения сеткой в QML.
 */
class AlbumListModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(QString filterText READ filterText WRITE setFilterText NOTIFY filterTextChanged)
    Q_PROPERTY(bool isFetchingCovers READ isFetchingCovers NOTIFY coverFetchStateChanged)
    Q_PROPERTY(QString coverFetchStatus READ coverFetchStatus NOTIFY coverFetchStateChanged)

public:
    enum AlbumRoles {
        IdRole = Qt::UserRole + 1,
        TitleRole,
        ArtistRole,
        YearRole,
        TrackCountRole,
        CoverUriRole
    };
    Q_ENUM(AlbumRoles)

    enum class ViewMode {
        All,
        Artist
    };

    explicit AlbumListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;
    QString filterText() const;
    void setFilterText(const QString &filter);

    Q_INVOKABLE void reload();
    Q_INVOKABLE void showAllAlbums();
    Q_INVOKABLE void showArtistAlbums(int artistId);
    Q_INVOKABLE QVariantMap get(int index) const;
    Q_INVOKABLE QVariantMap getById(int albumId) const;
    Q_INVOKABLE int indexOfId(int albumId) const;
    Q_INVOKABLE QVariantMap getAlbumByName(const QString &albumTitle, const QString &artistName = QString()) const;
    Q_INVOKABLE QVariantMap getAlbumByTrackId(int trackId) const;
    Q_INVOKABLE QVariantList getTracksForAlbum(int albumId) const;
    Q_INVOKABLE bool deleteAlbum(int albumId, bool deleteFiles = false);

    bool isFetchingCovers() const { return m_fetchingCovers; }
    QString coverFetchStatus() const { return m_coverFetchStatus; }
    Q_INVOKABLE void fetchMissingCovers();
    Q_INVOKABLE void cancelCoverFetch();

signals:
    void countChanged();
    void filterTextChanged();
    void coverFetchStateChanged();

private slots:
    void onDatabaseUpdated();

private:
    void applyFilter();
    void processNextCoverFetch();
    void tryItunesCoverFallback(const AlbumRecord &album, const QString &searchTerm, bool isUnknownAlbum);
    void downloadAndSaveAlbumCover(const AlbumRecord &album, const QString &artworkUrl);
    void finishCoverFetch(const QString &status);

    ViewMode m_mode{ViewMode::All};
    int m_artistId{-1};
    QList<AlbumRecord> m_allAlbums;
    QList<AlbumRecord> m_filteredAlbums;
    QString m_filterText;
    bool m_ignoreNextDatabaseUpdate{false};

    QNetworkAccessManager *m_nam{nullptr};
    QNetworkReply *m_activeCoverReply{nullptr};
    QList<AlbumRecord> m_coverQueue;
    int m_coverTotal{0};
    int m_coverProcessed{0};
    int m_coverFound{0};
    bool m_fetchingCovers{false};
    QString m_coverFetchStatus;
};
