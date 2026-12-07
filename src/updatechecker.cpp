#include "updatechecker.h"

#include <QCoreApplication>
#include <QDesktopServices>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QUrl>

namespace {
constexpr auto kGithubRepoUrl = "https://github.com/danilpivcenko447-rgb/pulse-player";
constexpr auto kGithubLatestApi = "https://api.github.com/repos/danilpivcenko447-rgb/pulse-player/releases/latest";
} // namespace

UpdateChecker *UpdateChecker::create(QQmlEngine *engine, QJSEngine *)
{
    auto *inst = new UpdateChecker();
    if (engine) {
        engine->setObjectOwnership(inst, QQmlEngine::CppOwnership);
    }
    return inst;
}

UpdateChecker::UpdateChecker(QObject *parent)
    : QObject(parent)
    , m_nam(new QNetworkAccessManager(this))
{
#ifdef PULSE_APP_VERSION
    m_currentVersion = QStringLiteral(PULSE_APP_VERSION);
#else
    m_currentVersion = QStringLiteral("v2026.12.07");
#endif
    m_releasePageUrl = QString::fromLatin1(kGithubRepoUrl) + QStringLiteral("/releases");
    m_statusText = QStringLiteral("Текущая версия: %1").arg(m_currentVersion);
}

bool UpdateChecker::isNewerVersion(const QString &remoteTag, const QString &localTag)
{
    auto parseParts = [](const QString &tag) -> QList<int> {
        QList<int> nums;
        static const QRegularExpression numRx(QStringLiteral("(\\d+)"));
        auto it = numRx.globalMatch(tag);
        while (it.hasNext()) {
            nums.append(it.next().captured(1).toInt());
        }
        return nums;
    };

    const QList<int> r = parseParts(remoteTag);
    const QList<int> l = parseParts(localTag);
    if (r.isEmpty() || l.isEmpty()) {
        return remoteTag.trimmed() != localTag.trimmed() && !remoteTag.trimmed().isEmpty();
    }

    const int n = qMax(r.size(), l.size());
    for (int i = 0; i < n; ++i) {
        const int rv = (i < r.size()) ? r.at(i) : 0;
        const int lv = (i < l.size()) ? l.at(i) : 0;
        if (rv != lv) {
            return rv > lv;
        }
    }
    return false;
}

void UpdateChecker::checkForUpdates()
{
    if (m_isChecking) {
        return;
    }

    if (m_activeReply) {
        m_activeReply->abort();
        m_activeReply->deleteLater();
        m_activeReply = nullptr;
    }

    m_isChecking = true;
    m_updateAvailable = false;
    m_downloadUrl.clear();
    m_releaseNotes.clear();
    m_statusText = QStringLiteral("Проверка обновлений на GitHub...");
    emit stateChanged();

    QNetworkRequest req{QUrl(QString::fromLatin1(kGithubLatestApi))};
    req.setRawHeader("Accept", "application/vnd.github+json");
    req.setRawHeader("User-Agent", "PulseMusicPlayer/1.0 (+https://github.com/danilpivcenko447-rgb/pulse-player)");
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    req.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    req.setTransferTimeout(10000);

    QNetworkReply *reply = m_nam->get(req);
    m_activeReply = reply;

    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        if (m_activeReply == reply) {
            m_activeReply = nullptr;
        }

        const int httpCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray body = reply->readAll();
        const QNetworkReply::NetworkError netErr = reply->error();
        const QString errStr = reply->errorString();
        reply->deleteLater();

        m_isChecking = false;
        m_hasChecked = true;

        if (httpCode == 404) {
            m_latestVersion = m_currentVersion;
            m_updateAvailable = false;
            m_statusText = QStringLiteral("На GitHub пока нет опубликованных релизов. Установлена сборка %1").arg(m_currentVersion);
            emit stateChanged();
            return;
        }

        if (netErr != QNetworkReply::NoError || httpCode < 200 || httpCode >= 300) {
            m_statusText = QStringLiteral("Не удалось проверить обновления: %1").arg(errStr);
            emit stateChanged();
            return;
        }

        const QJsonDocument doc = QJsonDocument::fromJson(body);
        if (!doc.isObject()) {
            m_statusText = QStringLiteral("Некорректный ответ GitHub API");
            emit stateChanged();
            return;
        }

        const QJsonObject obj = doc.object();
        const QString tag = obj.value(QStringLiteral("tag_name")).toString().trimmed();
        const QString htmlUrl = obj.value(QStringLiteral("html_url")).toString().trimmed();
        const QString notes = obj.value(QStringLiteral("body")).toString().trimmed();

        m_latestVersion = !tag.isEmpty() ? tag : m_currentVersion;
        if (!htmlUrl.isEmpty()) {
            m_releasePageUrl = htmlUrl;
        }
        m_releaseNotes = notes;

        // Ищем установщик Pulse-Setup.exe или .zip среди прикреплённых файлов релиза
        QString fallbackZip;
        const QJsonArray assets = obj.value(QStringLiteral("assets")).toArray();
        for (const QJsonValue &av : assets) {
            const QJsonObject aObj = av.toObject();
            const QString aName = aObj.value(QStringLiteral("name")).toString();
            const QString aUrl = aObj.value(QStringLiteral("browser_download_url")).toString();
            if (aName.endsWith(QStringLiteral(".exe"), Qt::CaseInsensitive) && !aUrl.isEmpty()) {
                m_downloadUrl = aUrl;
                break;
            }
            if (fallbackZip.isEmpty() && aName.endsWith(QStringLiteral(".zip"), Qt::CaseInsensitive) && !aUrl.isEmpty()) {
                fallbackZip = aUrl;
            }
        }
        if (m_downloadUrl.isEmpty()) {
            m_downloadUrl = !fallbackZip.isEmpty() ? fallbackZip : m_releasePageUrl;
        }

        m_updateAvailable = isNewerVersion(m_latestVersion, m_currentVersion);
        if (m_updateAvailable) {
            m_statusText = QStringLiteral("Доступна новая версия %1 (у вас %2)").arg(m_latestVersion, m_currentVersion);
        } else {
            m_statusText = QStringLiteral("Установлена последняя версия (%1)").arg(m_currentVersion);
        }

        emit stateChanged();
    });
}

void UpdateChecker::openDownloadOrRelease()
{
    const QString target = !m_downloadUrl.isEmpty() ? m_downloadUrl : m_releasePageUrl;
    if (!target.isEmpty()) {
        QDesktopServices::openUrl(QUrl(target));
    }
}

void UpdateChecker::openRepositoryPage()
{
    QDesktopServices::openUrl(QUrl(QString::fromLatin1(kGithubRepoUrl)));
}
