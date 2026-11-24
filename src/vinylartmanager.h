#pragma once

#include <QObject>
#include <QString>
#include <QUrl>
#include <QSet>
#include <QQueue>
#include <QtQml/qqmlregistration.h>

class QNetworkAccessManager;
class QNetworkReply;

/**
 * @brief Менеджер поиска, загрузки и кэширования оригинальных наклеек и изображений винила / дисков (Vinyl Label Art).
 * 
 * Логика работы:
 * 1. Проверяет наличие локальных сканов в папке трека ([track].vinyl.png, vinyl.png, label.png, disc.png и т.д.).
 * 2. Проверяет локальный кэш винила приложения в AppData.
 * 3. Если ничего не найдено:
 *    - Позволяет запустить онлайн-поиск (автоматически или вручную кнопкой рядом с винилом).
 *    - Запрашивает открытую базу MusicBrainz для поиска виниловых релизов (Vinyl / 12" / LP / CD).
 *    - Опрашивает Cover Art Archive (CAA) на наличие сканов физического носителя (тип Medium или Other/Label).
 *    - При успешном нахождении: скачивает изображение, наклеивает на винил и скрывает кнопку.
 *    - При отсутствии оформления: заносит альбом в список проверенных (черный список), скрывает кнопку и больше не повторяет запросы.
 */
class VinylArtManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool autoDownloadVinylArt READ autoDownloadVinylArt WRITE setAutoDownloadVinylArt NOTIFY autoDownloadVinylArtChanged)
    Q_PROPERTY(bool isSearching READ isSearching NOTIFY isSearchingChanged)

public:
    static VinylArtManager *instance();
    explicit VinylArtManager(QObject *parent = nullptr);
    ~VinylArtManager() override;

    bool autoDownloadVinylArt() const;
    void setAutoDownloadVinylArt(bool enabled);

    bool isSearching() const;

    // Локальный поиск: папка с файлом трека и локальный кэш
    QString findLocalVinylArt(const QString &trackFilePath, const QString &artist, const QString &album) const;

    // Проверка, проверялся ли уже этот альбом ранее безрезультатно
    Q_INVOKABLE bool isAlbumBlacklisted(const QString &artist, const QString &album) const;

    // Запрос на поиск и фоновую загрузку в онлайн-базах
    Q_INVOKABLE void requestVinylArt(const QString &trackFilePath, const QString &artist, const QString &album, const QString &title, bool isManual = false);

    // Принудительный ручной поиск по кнопке рядом с винилом
    Q_INVOKABLE void searchVinylArt(const QString &trackFilePath, const QString &artist, const QString &album, const QString &title);

    // Сброс и удаление локального кэша винила/диска для конкретного трека/альбома
    Q_INVOKABLE void resetVinylArt(const QString &trackFilePath, const QString &artist, const QString &album);

    // Установка пользовательского скана винила/диска из локального файла
    Q_INVOKABLE bool setCustomVinylArt(const QString &trackFilePath, const QString &artist, const QString &album, const QString &sourceImagePath, const QString &title = QString());

    // Получение и установка глобального пути скана винила из QSettings
    Q_INVOKABLE QString globalScanPath() const;
    Q_INVOKABLE void setGlobalScanPath(const QString &path);

    // Очистка локального кэша винила
    Q_INVOKABLE void clearVinylCache();

signals:
    void autoDownloadVinylArtChanged();
    void isSearchingChanged();
    void globalScanChanged();
    void vinylArtFound(const QString &trackFilePath, const QString &vinylUrl);
    void vinylArtReset(const QString &trackFilePath, const QString &artist, const QString &album);
    void vinylSearchFinished(const QString &artist, const QString &album, bool found);

private slots:
    void processNextTask();

private:
    struct FetchTask {
        QString trackFilePath;
        QString artist;
        QString album;
        QString title;
        QString safeKey;
        QStringList candidateMbids;
        int currentMbidIndex{0};
        bool isManual{false};
    };

    void startMusicBrainzQuery(const FetchTask &task);
    void checkCoverArtArchive(FetchTask task);
    void downloadImage(const FetchTask &task, const QUrl &imageUrl);
    void finishTask(const FetchTask &task, const QString &cachedPath = QString(), bool verifiedNotFound = false);

    void loadBlacklist();
    void saveBlacklist();

    static QString cacheDirectory();
    static QString safeFileName(const QString &input);

    static VinylArtManager *s_instance;

    bool m_autoDownloadVinylArt{true};
    bool m_isBusy{false};
    QNetworkAccessManager *m_netManager{nullptr};
    QQueue<FetchTask> m_queue;
    QSet<QString> m_activeKeys;
    QSet<QString> m_blacklistedAlbums; // Альбомы, в которых оформление не найдено
};
