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
        CoverUriRole
    };
    Q_ENUM(TrackRoles)

    explicit TrackListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;

    Q_INVOKABLE void reload();
    Q_INVOKABLE QVariantMap get(int index) const;

signals:
    void countChanged();

private slots:
    void onDatabaseUpdated();

private:
    static QString formatDuration(qint64 ms);

    QList<TrackRecord> m_tracks;
};
