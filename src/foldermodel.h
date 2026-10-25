#pragma once

#include <QAbstractListModel>
#include <QtQml/qqmlregistration.h>
#include "databasemanager.h"

/**
 * @brief Модель списка папок библиотеки для QML.
 */
class FolderModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum FolderRoles {
        IdRole = Qt::UserRole + 1,
        PathRole,
        DisplayNameRole,
        AvailableRole,
        TrackCountRole
    };
    Q_ENUM(FolderRoles)

    explicit FolderModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;

    Q_INVOKABLE void reload();

signals:
    void countChanged();

private slots:
    void onFoldersUpdated();

private:
    QList<FolderRecord> m_folders;
};
