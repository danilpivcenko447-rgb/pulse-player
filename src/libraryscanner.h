#pragma once

#include <QObject>
#include <QThread>
#include <QUrl>
#include <QSet>
#include <QAtomicInt>
#include <QtQml/qqmlregistration.h>
#include "databasemanager.h"

/**
 * @brief Потокобезопасный рабочий класс сканирования директорий.
 */
class ScannerWorker : public QObject
{
    Q_OBJECT

public:
    explicit ScannerWorker(QObject *parent = nullptr);

public slots:
    void processFolder(const QString &folderPath);
    void processAllFolders(const QStringList &folderPaths);
    void cancel();

signals:
    void scanStarted();
    void scanProgress(int current, int total, const QString &currentFile);
    void scanFinished(int addedOrUpdated, int removed);

private:
    void scanDirectoryRecursive(const QString &dirPath, QStringList &foundFiles);
    TrackRecord parseTrackFile(const QString &filePath, QMap<QString, QString> &albumCoverCache);
    QByteArray extractEmbeddedCover(const QString &filePath, QString &mimeType, QString &albumArtist);
    QString findExternalCover(const QString &folderPath);

    QAtomicInt m_cancelRequested{0};
};

/**
 * @brief Контроллер сканера библиотеки, доступный из QML.
 */
class LibraryScanner : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool isScanning READ isScanning NOTIFY isScanningChanged)
    Q_PROPERTY(qreal progress READ progress NOTIFY progressChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY statusTextChanged)
    Q_PROPERTY(QString currentFile READ currentFile NOTIFY currentFileChanged)

public:
    explicit LibraryScanner(QObject *parent = nullptr);
    ~LibraryScanner() override;

    bool isScanning() const;
    qreal progress() const;
    QString statusText() const;
    QString currentFile() const;

    Q_INVOKABLE bool shouldPromptForMusicFolder() const;
    Q_INVOKABLE void markMusicFolderPromptHandled();

public slots:
    void addFolder(const QUrl &folderUrl);
    void removeFolder(int folderId);
    void rescanFolder(const QString &folderPath);
    void rescanAll();
    void cancel();

    // Статические утилиты разбора исполнителей (используются сканером и тестами)
    static QString parsePrimaryArtist(const QString &rawArtist);
    static QStringList splitArtists(const QString &rawArtist);

signals:
    void isScanningChanged();
    void progressChanged();
    void statusTextChanged();
    void currentFileChanged();

    void scanCompleted(int addedOrUpdated, int removed);

private slots:
    void onScanStarted();
    void onScanProgress(int current, int total, const QString &currentFile);
    void onScanFinished(int addedOrUpdated, int removed);

private:
    QThread m_thread;
    ScannerWorker *m_worker{nullptr};

    bool m_isScanning{false};
    qreal m_progress{0.0};
    QString m_statusText;
    QString m_currentFile;
};
