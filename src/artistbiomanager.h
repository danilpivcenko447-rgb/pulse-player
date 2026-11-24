#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QHash>
#include <QtQml/qqmlregistration.h>

class QNetworkAccessManager;

struct ArtistBioData {
    int artistId{0};
    QString name;
    QString description;
    QString biography;
    QString formedYear;
    QString wikipediaUrl;
    QStringList tags;
    QVariantList similarArtists;
    QVariantList onlineAlbums;
    qint64 deezerId{0};
    bool hasBio{false};
};

/**
 * @brief Менеджер автоматической подгрузки биографий и информации об исполнителях:
 * 1. Получение краткой биографии и описания через Wikipedia REST API (русская + fallback на английскую)
 * 2. Получение тегов жанров и похожих исполнителей через Deezer API / Last.fm
 * 3. Локальное кэширование в памяти для мгновенного переключения между артистами
 */
class ArtistBioManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool isLoading READ isLoading NOTIFY isLoadingChanged)
    Q_PROPERTY(int artistId READ artistId NOTIFY currentArtistChanged)
    Q_PROPERTY(QString artistName READ artistName NOTIFY currentArtistChanged)
    Q_PROPERTY(QString description READ description NOTIFY bioChanged)
    Q_PROPERTY(QString biography READ biography NOTIFY bioChanged)
    Q_PROPERTY(QString formedYear READ formedYear NOTIFY bioChanged)
    Q_PROPERTY(QString wikipediaUrl READ wikipediaUrl NOTIFY bioChanged)
    Q_PROPERTY(QStringList tags READ tags NOTIFY bioChanged)
    Q_PROPERTY(QVariantList similarArtists READ similarArtists NOTIFY bioChanged)
    Q_PROPERTY(QVariantList onlineAlbums READ onlineAlbums NOTIFY bioChanged)
    Q_PROPERTY(bool hasBio READ hasBio NOTIFY bioChanged)

public:
    explicit ArtistBioManager(QObject *parent = nullptr);
    ~ArtistBioManager() override;

    bool isLoading() const { return m_isLoading; }
    int artistId() const { return m_currentArtistId; }
    QString artistName() const { return m_currentArtistName; }
    QString description() const { return m_currentData.description; }
    QString biography() const { return m_currentData.biography; }
    QString formedYear() const { return m_currentData.formedYear; }
    QString wikipediaUrl() const { return m_currentData.wikipediaUrl; }
    QStringList tags() const { return m_currentData.tags; }
    QVariantList similarArtists() const { return m_currentData.similarArtists; }
    QVariantList onlineAlbums() const { return m_currentData.onlineAlbums; }
    bool hasBio() const { return m_currentData.hasBio; }

    Q_INVOKABLE void fetchArtistBio(int artistId, const QString &artistName);
    Q_INVOKABLE void clear();

signals:
    void isLoadingChanged();
    void currentArtistChanged();
    void bioChanged();

private slots:
    void handleWikipediaRuReply(int reqId, const QString &cleanName, const QByteArray &data, int statusCode);
    void handleWikipediaEnReply(int reqId, const QByteArray &data, int statusCode);
    void handleDeezerSearchReply(int reqId, const QByteArray &data);
    void handleDeezerRelatedReply(int reqId, const QByteArray &data);
    void handleDeezerAlbumsReply(int reqId, const QByteArray &data);

private:
    void finishRequest(int reqId);
    static QString cleanArtistName(const QString &rawName);
    static QString extractYearOrDate(const QString &text);

    QNetworkAccessManager *m_netManager{nullptr};
    bool m_isLoading{false};
    int m_currentArtistId{0};
    QString m_currentArtistName;
    ArtistBioData m_currentData;

    int m_activeRequestId{0};
    int m_pendingTasks{0};

    // Кэш биографий артистов по их нормализованному имени
    QHash<QString, ArtistBioData> m_cache;
};
