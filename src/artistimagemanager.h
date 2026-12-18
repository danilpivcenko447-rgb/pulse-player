#pragma once

#include <QObject>
#include <QString>
#include <QQueue>
#include <QSet>
#include <QTimer>
#include <QtQml/qqmlregistration.h>
#include "databasemanager.h"

class QNetworkAccessManager;
class QNetworkReply;

/**
 * @brief Менеджер автоматической загрузки настоящих фотографий исполнителей.
 * Проверяет локальные файлы (artist.jpg, band.jpg) и подтягивает качественные
 * портреты артистов через публичный Deezer API без необходимости в API-ключах.
 */
class ArtistImageManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool isFetching READ isFetching NOTIFY isFetchingChanged)
    Q_PROPERTY(int queueCount READ queueCount NOTIFY queueCountChanged)
    Q_PROPERTY(int completedCount READ completedCount NOTIFY completedCountChanged)

public:
    explicit ArtistImageManager(QObject *parent = nullptr);
    ~ArtistImageManager() override;

    bool isFetching() const;
    int queueCount() const;
    int completedCount() const;

    // Запуск фоновой загрузки фото для всех артистов, у которых их ещё нет
    Q_INVOKABLE void fetchPhotosForAllArtists();

    // Загрузка фото конкретного исполнителя (приоритетно)
    Q_INVOKABLE void fetchPhotoForArtist(int artistId, const QString &name);

    // Установка кастомного QNetworkAccessManager (для тестов)
    void setNetworkAccessManager(QNetworkAccessManager *manager);

signals:
    void isFetchingChanged();
    void queueCountChanged();
    void completedCountChanged();
    void artistPhotoUpdated(int artistId, const QString &coverUri);

private slots:
    void processNextTask();

private:
    struct FetchTask {
        int artistId{0};
        QString artistName;
        bool fallbackTried{false};
    };

    void searchDeezer(const FetchTask &task, const QString &query);
    void downloadImage(const FetchTask &task, const QUrl &imageUrl);
    void finishCurrentTask(bool success, const QString &photoPath = QString());
    QString findLocalArtistImage(int artistId, const QString &artistName) const;
    static QString cleanArtistName(const QString &rawName);

    QNetworkAccessManager *m_netManager{nullptr};
    QQueue<FetchTask> m_queue;
    QSet<int> m_queuedIds;
    QTimer *m_paceTimer{nullptr};
    bool m_isBusy{false};
    FetchTask m_currentTask;
    int m_completedCount{0};
};
