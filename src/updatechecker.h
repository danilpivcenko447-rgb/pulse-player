#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

class QNetworkAccessManager;
class QNetworkReply;
class QQmlEngine;
class QJSEngine;

/**
 * @brief Менеджер проверки обновлений Pulse через GitHub Releases API.
 */
class UpdateChecker : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool isChecking READ isChecking NOTIFY stateChanged)
    Q_PROPERTY(bool hasChecked READ hasChecked NOTIFY stateChanged)
    Q_PROPERTY(bool updateAvailable READ updateAvailable NOTIFY stateChanged)
    Q_PROPERTY(QString currentVersion READ currentVersion CONSTANT)
    Q_PROPERTY(QString latestVersion READ latestVersion NOTIFY stateChanged)
    Q_PROPERTY(QString releaseNotes READ releaseNotes NOTIFY stateChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY stateChanged)
    Q_PROPERTY(QString downloadUrl READ downloadUrl NOTIFY stateChanged)
    Q_PROPERTY(QString releasePageUrl READ releasePageUrl NOTIFY stateChanged)

public:
    explicit UpdateChecker(QObject *parent = nullptr);
    static UpdateChecker *create(QQmlEngine *engine, QJSEngine *scriptEngine);

    bool isChecking() const { return m_isChecking; }
    bool hasChecked() const { return m_hasChecked; }
    bool updateAvailable() const { return m_updateAvailable; }
    QString currentVersion() const { return m_currentVersion; }
    QString latestVersion() const { return m_latestVersion; }
    QString releaseNotes() const { return m_releaseNotes; }
    QString statusText() const { return m_statusText; }
    QString downloadUrl() const { return m_downloadUrl; }
    QString releasePageUrl() const { return m_releasePageUrl; }

    Q_INVOKABLE void checkForUpdates();
    Q_INVOKABLE void openDownloadOrRelease();
    Q_INVOKABLE void openRepositoryPage();

signals:
    void stateChanged();

private:
    static bool isNewerVersion(const QString &remoteTag, const QString &localTag);

    QNetworkAccessManager *m_nam{nullptr};
    QNetworkReply *m_activeReply{nullptr};
    bool m_isChecking{false};
    bool m_hasChecked{false};
    bool m_updateAvailable{false};
    QString m_currentVersion;
    QString m_latestVersion;
    QString m_releaseNotes;
    QString m_statusText;
    QString m_downloadUrl;
    QString m_releasePageUrl;
};
