#include "foldermodel.h"
#include <QFileInfo>

FolderModel::FolderModel(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(&DatabaseManager::instance(), &DatabaseManager::foldersUpdated,
            this, &FolderModel::onFoldersUpdated);
    reload();
}

int FolderModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid()) {
        return 0;
    }
    return m_folders.size();
}

QVariant FolderModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_folders.size()) {
        return QVariant();
    }

    const FolderRecord &f = m_folders.at(index.row());

    switch (role) {
    case IdRole:
        return f.id;
    case PathRole:
        return f.path;
    case DisplayNameRole:
        return QFileInfo(f.path).fileName().isEmpty() ? f.path : QFileInfo(f.path).fileName();
    default:
        return QVariant();
    }
}

QHash<int, QByteArray> FolderModel::roleNames() const
{
    static const QHash<int, QByteArray> roles = {
        { IdRole, "id" },
        { PathRole, "path" },
        { DisplayNameRole, "displayName" }
    };
    return roles;
}

int FolderModel::count() const
{
    return m_folders.size();
}

void FolderModel::reload()
{
    beginResetModel();
    m_folders = DatabaseManager::instance().getAllFolders();
    endResetModel();
    emit countChanged();
}

void FolderModel::onFoldersUpdated()
{
    reload();
}
