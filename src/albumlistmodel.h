#pragma once

#include <QAbstractListModel>
#include <QtQml/qqmlregistration.h>
#include "databasemanager.h"

/**
 * @brief Модель списка альбомов для отображения сеткой в QML.
 */
class AlbumListModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(QString filterText READ filterText WRITE setFilterText NOTIFY filterTextChanged)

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

    explicit AlbumListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;
    QString filterText() const;
    void setFilterText(const QString &filter);

    Q_INVOKABLE void reload();
    Q_INVOKABLE QVariantMap get(int index) const;

signals:
    void countChanged();
    void filterTextChanged();

private slots:
    void onDatabaseUpdated();

private:
    void applyFilter();

    QList<AlbumRecord> m_allAlbums;
    QList<AlbumRecord> m_filteredAlbums;
    QString m_filterText;
};
