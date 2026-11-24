#include "artistbiomanager.h"

#include <QNetworkAccessManager>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QUrl>
#include <QUrlQuery>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QSet>
#include <QRegularExpression>
#include <QSettings>
#include <QDebug>

static const QByteArray USER_AGENT = "PulseMusicPlayer/1.0 (Windows desktop; mailto:dev@pulse.local)";

ArtistBioManager::ArtistBioManager(QObject *parent)
    : QObject(parent)
    , m_netManager(new QNetworkAccessManager(this))
{
}

ArtistBioManager::~ArtistBioManager()
{
}

QString ArtistBioManager::cleanArtistName(const QString &rawName)
{
    QString name = rawName.trimmed();

    // Отсекаем соавторов через разделители (например, "Kanye West; Kid Cudi" или "Denzel Curry / JPEGMAFIA")
    if (name.contains(QLatin1Char(';'))) {
        name = name.split(QLatin1Char(';')).first().trimmed();
    }
    if (name.contains(QLatin1Char('/'))) {
        name = name.split(QLatin1Char('/')).first().trimmed();
    }

    // Удаляем фразы feat. / ft. / featuring
    static const QRegularExpression featRegex(
        QStringLiteral(R"(\s+(?:feat\.?|ft\.?|featuring)\s+.+$)"),
        QRegularExpression::CaseInsensitiveOption);
    name.remove(featRegex);

    return name.trimmed();
}

QString ArtistBioManager::extractYearOrDate(const QString &text)
{
    if (text.isEmpty()) return QString();

    // Поиск шаблонов: "род. 8 июня 1977", "родился 1977", "основана в 1985 году", "(born June 8, 1977)"
    static const QRegularExpression bornRu(
        QStringLiteral(R"((?:род\.|родил(?:ся|ась)|образован[ао]|основан[ао]|создан[ао])\s*(?:в\s*)?([0-9]{1,2}\s+[а-яА-ЯёЁ]+\s+[0-9]{4}|[0-9]{4}))"),
        QRegularExpression::CaseInsensitiveOption);
    auto mRu = bornRu.match(text);
    if (mRu.hasMatch()) {
        return mRu.captured(1).trimmed();
    }

    static const QRegularExpression bornEn(
        QStringLiteral(R"((?:born|formed|established)\s*(?:in\s*)?([A-Za-z]+\s+[0-9]{1,2},\s+[0-9]{4}|[0-9]{4}))"),
        QRegularExpression::CaseInsensitiveOption);
    auto mEn = bornEn.match(text);
    if (mEn.hasMatch()) {
        return mEn.captured(1).trimmed();
    }

    return QString();
}

void ArtistBioManager::fetchArtistBio(int artistId, const QString &artistName)
{
    const QString cleanName = cleanArtistName(artistName);
    if (cleanName.isEmpty()) return;

    m_currentArtistId = artistId;
    m_currentArtistName = artistName;
    emit currentArtistChanged();

    const QString cacheKey = cleanName.toLower();
    if (m_cache.contains(cacheKey)) {
        m_currentData = m_cache.value(cacheKey);
        m_currentData.artistId = artistId;
        m_isLoading = false;
        emit isLoadingChanged();
        emit bioChanged();
        return;
    }

    m_activeRequestId++;
    const int reqId = m_activeRequestId;

    m_currentData = ArtistBioData();
    m_currentData.artistId = artistId;
    m_currentData.name = cleanName;

    m_isLoading = true;
    m_pendingTasks = 2; // 1. Википедия, 2. Deezer (похожие артисты)
    emit isLoadingChanged();
    emit bioChanged();

    // 1. Запрос к русской Википедии
    const QString ruWikiUrl = QStringLiteral("https://ru.wikipedia.org/api/rest_v1/page/summary/%1")
                                  .arg(QString::fromUtf8(QUrl::toPercentEncoding(cleanName)));
    QNetworkRequest ruReq{QUrl(ruWikiUrl)};
    ruReq.setRawHeader("User-Agent", USER_AGENT);
    ruReq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);

    QNetworkReply *ruReply = m_netManager->get(ruReq);
    connect(ruReply, &QNetworkReply::finished, this, [this, ruReply, reqId, cleanName]() {
        ruReply->deleteLater();
        if (reqId != m_activeRequestId) return;

        const int status = ruReply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray data = ruReply->readAll();
        handleWikipediaRuReply(reqId, cleanName, data, status);
    });

    // 2. Запрос к Deezer API для поиска похожих исполнителей и тегов
    const QString deezerSearchUrl = QStringLiteral("https://api.deezer.com/search/artist?q=%1")
                                        .arg(QString::fromUtf8(QUrl::toPercentEncoding(cleanName)));
    QNetworkRequest deezerReq{QUrl(deezerSearchUrl)};
    deezerReq.setRawHeader("User-Agent", USER_AGENT);
    deezerReq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);

    QNetworkReply *deezerReply = m_netManager->get(deezerReq);
    connect(deezerReply, &QNetworkReply::finished, this, [this, deezerReply, reqId]() {
        deezerReply->deleteLater();
        if (reqId != m_activeRequestId) return;

        const QByteArray data = deezerReply->readAll();
        handleDeezerSearchReply(reqId, data);
    });
}

void ArtistBioManager::handleWikipediaRuReply(int reqId, const QString &cleanName, const QByteArray &data, int statusCode)
{
    if (reqId != m_activeRequestId) return;

    bool success = false;
    if (statusCode == 200 && !data.isEmpty()) {
        QJsonDocument doc = QJsonDocument::fromJson(data);
        if (doc.isObject()) {
            QJsonObject root = doc.object();
            const QString type = root.value(QStringLiteral("type")).toString();
            const QString extract = root.value(QStringLiteral("extract")).toString();

            if (type != QLatin1String("disambiguation") && !extract.isEmpty()) {
                m_currentData.biography = extract;
                m_currentData.description = root.value(QStringLiteral("description")).toString();
                m_currentData.wikipediaUrl = root.value(QStringLiteral("content_urls"))
                                                 .toObject().value(QStringLiteral("desktop"))
                                                 .toObject().value(QStringLiteral("page")).toString();
                m_currentData.formedYear = extractYearOrDate(extract);
                m_currentData.hasBio = true;
                success = true;
            }
        }
    }

    if (success) {
        finishRequest(reqId);
    } else {
        // Fallback: Запрос к английской Википедии
        const QString enWikiUrl = QStringLiteral("https://en.wikipedia.org/api/rest_v1/page/summary/%1")
                                      .arg(QString::fromUtf8(QUrl::toPercentEncoding(cleanName)));
        QNetworkRequest enReq{QUrl(enWikiUrl)};
        enReq.setRawHeader("User-Agent", USER_AGENT);
        enReq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);

        QNetworkReply *enReply = m_netManager->get(enReq);
        connect(enReply, &QNetworkReply::finished, this, [this, enReply, reqId]() {
            enReply->deleteLater();
            if (reqId != m_activeRequestId) return;

            const int status = enReply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const QByteArray enData = enReply->readAll();
            handleWikipediaEnReply(reqId, enData, status);
        });
    }
}

void ArtistBioManager::handleWikipediaEnReply(int reqId, const QByteArray &data, int statusCode)
{
    if (reqId != m_activeRequestId) return;

    if (statusCode == 200 && !data.isEmpty()) {
        QJsonDocument doc = QJsonDocument::fromJson(data);
        if (doc.isObject()) {
            QJsonObject root = doc.object();
            const QString type = root.value(QStringLiteral("type")).toString();
            const QString extract = root.value(QStringLiteral("extract")).toString();

            if (type != QLatin1String("disambiguation") && !extract.isEmpty()) {
                m_currentData.biography = extract;
                m_currentData.description = root.value(QStringLiteral("description")).toString();
                m_currentData.wikipediaUrl = root.value(QStringLiteral("content_urls"))
                                                 .toObject().value(QStringLiteral("desktop"))
                                                 .toObject().value(QStringLiteral("page")).toString();
                m_currentData.formedYear = extractYearOrDate(extract);
                m_currentData.hasBio = true;
            }
        }
    }

    finishRequest(reqId);
}

void ArtistBioManager::handleDeezerSearchReply(int reqId, const QByteArray &data)
{
    if (reqId != m_activeRequestId) return;

    qint64 deezerId = 0;
    if (!data.isEmpty()) {
        QJsonDocument doc = QJsonDocument::fromJson(data);
        if (doc.isObject()) {
            QJsonArray arr = doc.object().value(QStringLiteral("data")).toArray();
            if (!arr.isEmpty()) {
                deezerId = arr.first().toObject().value(QStringLiteral("id")).toInteger();
            }
        }
    }

    if (deezerId > 0) {
        m_currentData.deezerId = deezerId;

        // Добавляем таск для загрузки дискографии (альбомов)
        m_pendingTasks++;

        // 1. Запрос похожих исполнителей по ID
        const QString relatedUrl = QStringLiteral("https://api.deezer.com/artist/%1/related").arg(deezerId);
        QNetworkRequest relReq{QUrl(relatedUrl)};
        relReq.setRawHeader("User-Agent", USER_AGENT);
        relReq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);

        QNetworkReply *relReply = m_netManager->get(relReq);
        connect(relReply, &QNetworkReply::finished, this, [this, relReply, reqId]() {
            relReply->deleteLater();
            if (reqId != m_activeRequestId) return;

            const QByteArray relData = relReply->readAll();
            handleDeezerRelatedReply(reqId, relData);
        });

        // 2. Запрос дискографии артиста (альбомы, EP, синглы)
        const QString albumsUrl = QStringLiteral("https://api.deezer.com/artist/%1/albums?limit=50").arg(deezerId);
        QNetworkRequest albReq{QUrl(albumsUrl)};
        albReq.setRawHeader("User-Agent", USER_AGENT);
        albReq.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);

        QNetworkReply *albReply = m_netManager->get(albReq);
        connect(albReply, &QNetworkReply::finished, this, [this, albReply, reqId]() {
            albReply->deleteLater();
            if (reqId != m_activeRequestId) return;

            const QByteArray albData = albReply->readAll();
            handleDeezerAlbumsReply(reqId, albData);
        });

        // Завершаем поисковую задачу
        finishRequest(reqId);
    } else {
        finishRequest(reqId);
    }
}

void ArtistBioManager::handleDeezerRelatedReply(int reqId, const QByteArray &data)
{
    if (reqId != m_activeRequestId) return;

    if (!data.isEmpty()) {
        QJsonDocument doc = QJsonDocument::fromJson(data);
        if (doc.isObject()) {
            QJsonArray arr = doc.object().value(QStringLiteral("data")).toArray();
            QVariantList list;
            const int count = qMin(16, arr.size());
            for (int i = 0; i < count; ++i) {
                QJsonObject item = arr.at(i).toObject();
                const QString simName = item.value(QStringLiteral("name")).toString();
                const QString picture = item.value(QStringLiteral("picture_medium")).toString();
                const qint64 simId = item.value(QStringLiteral("id")).toInteger();
                if (!simName.isEmpty()) {
                    QVariantMap m;
                    m[QStringLiteral("name")] = simName;
                    m[QStringLiteral("coverUri")] = picture;
                    m[QStringLiteral("deezerId")] = simId;
                    list.append(m);
                }
            }
            m_currentData.similarArtists = list;
            emit bioChanged();
        }
    }

    finishRequest(reqId);
}

void ArtistBioManager::handleDeezerAlbumsReply(int reqId, const QByteArray &data)
{
    if (reqId != m_activeRequestId) return;

    if (!data.isEmpty()) {
        QJsonDocument doc = QJsonDocument::fromJson(data);
        if (doc.isObject()) {
            QJsonArray arr = doc.object().value(QStringLiteral("data")).toArray();
            QVariantList list;
            QSet<QString> seenTitles;
            for (const QJsonValue &v : arr) {
                QJsonObject item = v.toObject();
                const QString title = item.value(QStringLiteral("title")).toString().trimmed();
                if (title.isEmpty()) continue;

                const QString lowerTitle = title.toLower();
                if (seenTitles.contains(lowerTitle)) continue;
                seenTitles.insert(lowerTitle);

                QVariantMap alb;
                alb[QStringLiteral("id")] = item.value(QStringLiteral("id")).toInteger();
                alb[QStringLiteral("title")] = title;
                QString cover = item.value(QStringLiteral("cover_big")).toString();
                if (cover.isEmpty()) {
                    cover = item.value(QStringLiteral("cover_medium")).toString();
                }
                alb[QStringLiteral("coverUri")] = cover;
                alb[QStringLiteral("coverBig")] = cover;
                alb[QStringLiteral("link")] = item.value(QStringLiteral("link")).toString();
                const QString relDate = item.value(QStringLiteral("release_date")).toString();
                alb[QStringLiteral("releaseDate")] = relDate;
                int year = 0;
                if (relDate.length() >= 4) {
                    year = relDate.left(4).toInt();
                }
                alb[QStringLiteral("year")] = year;
                alb[QStringLiteral("recordType")] = item.value(QStringLiteral("record_type")).toString();
                alb[QStringLiteral("trackCount")] = item.value(QStringLiteral("nb_tracks")).toInt();
                alb[QStringLiteral("fans")] = item.value(QStringLiteral("fans")).toInt();
                alb[QStringLiteral("explicitLyrics")] = item.value(QStringLiteral("explicit_lyrics")).toBool();
                alb[QStringLiteral("isOnline")] = true;
                list.append(alb);
            }
            m_currentData.onlineAlbums = list;
            emit bioChanged();
        }
    }

    finishRequest(reqId);
}

void ArtistBioManager::finishRequest(int reqId)
{
    if (reqId != m_activeRequestId) return;

    m_pendingTasks--;
    if (m_pendingTasks <= 0) {
        m_pendingTasks = 0;
        m_isLoading = false;

        if (!m_currentData.name.isEmpty()) {
            m_cache.insert(m_currentData.name.toLower(), m_currentData);
        }

        emit isLoadingChanged();
        emit bioChanged();
    }
}

void ArtistBioManager::clear()
{
    m_activeRequestId++;
    m_pendingTasks = 0;
    m_isLoading = false;
    m_currentArtistId = 0;
    m_currentArtistName.clear();
    m_currentData = ArtistBioData();

    emit isLoadingChanged();
    emit currentArtistChanged();
    emit bioChanged();
}
