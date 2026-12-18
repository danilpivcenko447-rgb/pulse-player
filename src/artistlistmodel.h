#pragma once

#include <QAbstractListModel>
#include <QtQml/qqmlregistration.h>
#include "databasemanager.h"

/**
 * @brief Модель списка исполнителей для отображения в QML.
 */
class ArtistListModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(QString filterText READ filterText WRITE setFilterText NOTIFY filterTextChanged)

public:
    enum ArtistRoles {
        IdRole = Qt::UserRole + 1,
        NameRole,
        AlbumCountRole,
        TrackCountRole,
        CoverUriRole,
        HasPhotoRole
    };
    Q_ENUM(ArtistRoles)

    explicit ArtistListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;
    QString filterText() const;
    void setFilterText(const QString &filter);

    Q_INVOKABLE void reload();
    Q_INVOKABLE QVariantMap get(int index) const;
    Q_INVOKABLE QVariantMap getArtistById(int artistId) const;
    Q_INVOKABLE QVariantMap getArtistByName(const QString &name) const;
    Q_INVOKABLE int indexOfId(int artistId) const;

signals:
    void countChanged();
    void filterTextChanged();

private slots:
    void onDatabaseUpdated();
    void onArtistPhotoChanged(int artistId, const QString &photoCachePath);

private:
    void applyFilter();

    QList<ArtistRecord> m_allArtists;
    QList<ArtistRecord> m_filteredArtists;
    QString m_filterText;
};
