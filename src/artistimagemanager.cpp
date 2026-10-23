#include "artistimagemanager.h"

#include <QNetworkAccessManager>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QUrlQuery>
#include <QFileInfo>
#include <QDir>
#include <QFile>
#include <QRegularExpression>
#include <QDebug>

ArtistImageManager::ArtistImageManager(QObject *parent)
    : QObject(parent)
    , m_netManager(new QNetworkAccessManager(this))
    , m_paceTimer(new QTimer(this))
{
    m_paceTimer->setSingleShot(true);
    m_paceTimer->setInterval(200); // 200 мс между сетевыми запросами для вежливого взаимодействия с API
    connect(m_paceTimer, &QTimer::timeout, this, &ArtistImageManager::processNextTask);
}

ArtistImageManager::~ArtistImageManager()
{
    if (m_paceTimer) {
        m_paceTimer->stop();
    }
}

bool ArtistImageManager::isFetching() const
{
    return m_isBusy || !m_queue.isEmpty();
}

int ArtistImageManager::queueCount() const
{
    return m_queue.size();
}

int ArtistImageManager::completedCount() const
{
    return m_completedCount;
}

void ArtistImageManager::setNetworkAccessManager(QNetworkAccessManager *manager)
{
    if (m_netManager && m_netManager->parent() == this) {
        m_netManager->deleteLater();
    }
    m_netManager = manager ? manager : new QNetworkAccessManager(this);
}

void ArtistImageManager::fetchPhotosForAllArtists()
{
    const QList<ArtistRecord> withoutPhotos = DatabaseManager::instance().getArtistsWithoutPhotos();
    if (withoutPhotos.isEmpty()) {
        return;
    }

    bool addedAny = false;
    for (const ArtistRecord &art : withoutPhotos) {
        if (!m_queuedIds.contains(art.id)) {
            m_queuedIds.insert(art.id);
            m_queue.enqueue({art.id, art.name, false});
            addedAny = true;
        }
    }

    if (addedAny) {
        emit queueCountChanged();
        emit isFetchingChanged();
        if (!m_isBusy && !m_paceTimer->isActive()) {
            m_paceTimer->start(50);
        }
    }
}

void ArtistImageManager::fetchPhotoForArtist(int artistId, const QString &name)
{
    if (artistId <= 0 || name.trimmed().isEmpty()) {
        return;
    }

    // Если уже в очереди — перемещаем в начало для быстрого приоритетного скачивания
    m_queuedIds.insert(artistId);
    FetchTask task{artistId, name.trimmed(), false};
    m_queue.prepend(task);

    emit queueCountChanged();
    emit isFetchingChanged();

    if (!m_isBusy && !m_paceTimer->isActive()) {
        m_paceTimer->start(10);
    }
}

QString ArtistImageManager::findLocalArtistImage(int artistId) const
{
    // Проверяем папку с треками этого исполнителя на наличие локальных файлов artist.jpg/png и т.д.
    const QStringList trackPaths = DatabaseManager::instance().getArtistTrackPaths(artistId, 3);
    static const QStringList candidateNames = {
        QStringLiteral("artist.jpg"), QStringLiteral("artist.png"),
        QStringLiteral("band.jpg"), QStringLiteral("band.png"),
        QStringLiteral("author.jpg"), QStringLiteral("author.png"),
        QStringLiteral("folder.jpg"), QStringLiteral("cover.jpg")
    };

    for (const QString &trackPath : trackPaths) {
        const QFileInfo fi(trackPath);
        const QDir trackDir = fi.dir();

        for (const QString &cName : candidateNames) {
            const QString candidate = trackDir.filePath(cName);
            if (QFileInfo::exists(candidate) && QFileInfo(candidate).size() > 1024) {
                // Если имя folder.jpg/cover.jpg, используем только если папка названа именем артиста
                if (cName == QStringLiteral("folder.jpg") || cName == QStringLiteral("cover.jpg")) {
                    const QString dirName = trackDir.dirName().toLower();
                    const ArtistRecord ar = DatabaseManager::instance().getAllArtists().value(0); // эвристика
                    Q_UNUSED(ar);
                    if (!dirName.contains(QStringLiteral("album"), Qt::CaseInsensitive)) {
                        return candidate;
                    }
                } else {
                    return candidate;
                }
            }
        }

        // Также проверяем родительскую папку (если треки лежат по схеме Artist/Album/Track.mp3)
        QDir parentDir = trackDir;
        if (parentDir.cdUp()) {
            for (const QString &cName : candidateNames) {
                const QString candidate = parentDir.filePath(cName);
                if (QFileInfo::exists(candidate) && QFileInfo(candidate).size() > 1024) {
                    return candidate;
                }
            }
        }
    }

    return QString();
}

QString ArtistImageManager::cleanArtistName(const QString &rawName)
{
    QString name = rawName.trimmed();
    // Очищаем совместные треки: берем первого артиста перед feat, ft, with, запятой или слэшем
    static const QRegularExpression sep(QStringLiteral("(\\s+(feat\\.?|ft\\.?|with|vs\\.?|&)\\s+|,|/|;)"), QRegularExpression::CaseInsensitiveOption);
    const int idx = name.indexOf(sep);
    if (idx > 0) {
        return name.left(idx).trimmed();
    }
    return name;
}

void ArtistImageManager::processNextTask()
{
    if (m_isBusy) {
        return;
    }

    if (m_queue.isEmpty()) {
        m_isBusy = false;
        emit isFetchingChanged();
        return;
    }

    m_currentTask = m_queue.dequeue();
    emit queueCountChanged();

    // 1. Сначала проверяем локальные файлы
    const QString localImg = findLocalArtistImage(m_currentTask.artistId);
    if (!localImg.isEmpty()) {
        finishCurrentTask(true, localImg);
        return;
    }

    // 2. Ищем фото через Deezer API
    m_isBusy = true;
    emit isFetchingChanged();
    searchDeezer(m_currentTask, m_currentTask.artistName);
}

void ArtistImageManager::searchDeezer(const FetchTask &task, const QString &query)
{
    if (!m_netManager) {
        finishCurrentTask(false);
        return;
    }

    const QString encoded = QString::fromUtf8(QUrl::toPercentEncoding(query));
    const QUrl url(QStringLiteral("https://api.deezer.com/search/artist?q=%1").arg(encoded));

    QNetworkRequest req(url);
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/1.0 (Windows x64)"));
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);

    QNetworkReply *reply = m_netManager->get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, task, query]() {
        reply->deleteLater();

        if (reply->error() != QNetworkReply::NoError) {
            // Если ошибка сети, завершаем текущую задачу и планируем следующую
            finishCurrentTask(false);
            return;
        }

        const QByteArray data = reply->readAll();
        const QJsonDocument doc = QJsonDocument::fromJson(data);
        const QJsonArray artists = doc.object().value(QStringLiteral("data")).toArray();

        QString chosenPicUrl;
        const QString targetLower = task.artistName.toLower();

        // Ищем наилучшее совпадение по имени артиста
        for (const QJsonValue &val : artists) {
            const QJsonObject obj = val.toObject();
            const QString artName = obj.value(QStringLiteral("name")).toString();
            const QString pic = obj.value(QStringLiteral("picture_big")).toString();
            const QString picMed = obj.value(QStringLiteral("picture_medium")).toString();
            const QString picUrl = !pic.isEmpty() ? pic : picMed;

            // Отсекаем пустые заглушки без реального хэша (deezer возвращает artist//...)
            if (picUrl.isEmpty() || picUrl.contains(QStringLiteral("/artist//"))) {
                continue;
            }

            if (artName.toLower() == targetLower) {
                chosenPicUrl = picUrl;
                break;
            }

            if (chosenPicUrl.isEmpty()) {
                chosenPicUrl = picUrl; // Первое подходящее совпадение
            }
        }

        // Если не найдено и мы ещё не пробовали очищенное имя (например, "Westside Gunn, Freddie Gibbs" -> "Westside Gunn")
        if (chosenPicUrl.isEmpty() && !task.fallbackTried) {
            const QString cleaned = cleanArtistName(task.artistName);
            if (!cleaned.isEmpty() && cleaned != query) {
                FetchTask retryTask = task;
                retryTask.fallbackTried = true;
                searchDeezer(retryTask, cleaned);
                return;
            }
        }

        if (chosenPicUrl.isEmpty()) {
            finishCurrentTask(false);
            return;
        }

        // Скачиваем найденную фотографию артиста
        downloadImage(task, QUrl(chosenPicUrl));
    });
}

void ArtistImageManager::downloadImage(const FetchTask &task, const QUrl &imageUrl)
{
    if (!m_netManager) {
        finishCurrentTask(false);
        return;
    }

    QNetworkRequest req(imageUrl);
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("MusicPlayer/1.0 (Windows x64)"));
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);

    QNetworkReply *reply = m_netManager->get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, task]() {
        reply->deleteLater();

        if (reply->error() != QNetworkReply::NoError) {
            finishCurrentTask(false);
            return;
        }

        const QByteArray imgData = reply->readAll();
        if (imgData.size() < 1024) {
            finishCurrentTask(false);
            return;
        }

        // Сохраняем фотографию артиста в папку кэша обложек: artist_<id>.jpg
        const QString cacheDir = DatabaseManager::instance().coverCacheDirectory();
        QDir().mkpath(cacheDir);

        const QString targetPath = QDir(cacheDir).filePath(
            QStringLiteral("artist_%1.jpg").arg(task.artistId)
        );

        QFile file(targetPath);
        if (file.open(QIODevice::WriteOnly)) {
            file.write(imgData);
            file.close();
            finishCurrentTask(true, targetPath);
        } else {
            finishCurrentTask(false);
        }
    });
}

void ArtistImageManager::finishCurrentTask(bool success, const QString &photoPath)
{
    if (success && !photoPath.isEmpty()) {
        DatabaseManager::instance().updateArtistPhoto(m_currentTask.artistId, photoPath);
        m_completedCount++;
        emit completedCountChanged();

        const QString coverUri = QStringLiteral("image://covers/") + QFileInfo(photoPath).fileName();
        emit artistPhotoUpdated(m_currentTask.artistId, coverUri);
    }

    m_queuedIds.remove(m_currentTask.artistId);
    m_isBusy = false;
    emit isFetchingChanged();

    // Запускаем обработку следующего элемента через 200 мс
    m_paceTimer->start(200);
}
