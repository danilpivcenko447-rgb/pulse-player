#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QUrl>
#include <QtQml/qqmlregistration.h>

class QNetworkAccessManager;
class QNetworkReply;

/**
 * @brief Структура одной строки синхронизированного текста (.lrc)
 */
struct LyricLineEntry
{
    qint64 timeMs = 0;   // Временная метка в миллисекундах
    QString text;        // Текст строки
};

/**
 * @brief Менеджер текстов песен с поддержкой локальных .lrc, тегов, кэша и LRCLIB.net.
 * Зарегистрирован в QML через макрос QML_ELEMENT.
 */
class LyricsManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // Свойства состояния и текста
    Q_PROPERTY(bool isLoading READ isLoading NOTIFY isLoadingChanged)
    Q_PROPERTY(bool hasLyrics READ hasLyrics NOTIFY lyricsChanged)
    Q_PROPERTY(bool isSynced READ isSynced NOTIFY lyricsChanged)
    Q_PROPERTY(int currentLineIndex READ currentLineIndex NOTIFY currentLineIndexChanged)
    Q_PROPERTY(QString plainLyrics READ plainLyrics NOTIFY lyricsChanged)
    Q_PROPERTY(QVariantList lines READ lines NOTIFY lyricsChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY statusTextChanged)
    Q_PROPERTY(QString sourceName READ sourceName NOTIFY lyricsChanged)
    Q_PROPERTY(bool fetchOnline READ fetchOnline WRITE setFetchOnline NOTIFY fetchOnlineChanged)
    Q_PROPERTY(bool canSaveBeside READ canSaveBeside NOTIFY lyricsChanged)

public:
    explicit LyricsManager(QObject *parent = nullptr);
    ~LyricsManager() override;

    bool isLoading() const;
    bool hasLyrics() const;
    bool isSynced() const;
    int currentLineIndex() const;
    QString plainLyrics() const;
    QVariantList lines() const;
    QString statusText() const;
    QString sourceName() const;
    bool fetchOnline() const;
    void setFetchOnline(bool enabled);
    bool canSaveBeside() const;

    /**
     * @brief Загрузить текст для воспроизводимого трека (по цепочке приоритетов)
     */
    Q_INVOKABLE void loadLyricsForTrack(const QString &filePath,
                                        const QString &artist,
                                        const QString &title,
                                        const QString &album,
                                        qint64 durationMs);

    /**
     * @brief Синхронизация текущей позиции воспроизведения для режима караоке
     */
    Q_INVOKABLE void updatePosition(qint64 positionMs);

    /**
     * @brief Принудительный повтор поиска (в обход кэша "не найдено")
     */
    Q_INVOKABLE void retrySearch();

    /**
     * @brief Ручной выбор .lrc файла пользователем
     */
    Q_INVOKABLE void loadLrcFromFile(const QUrl &fileUrl);

    /**
     * @brief Сохранить текущий текст в .lrc файл в папку рядом с аудиофайлом
     */
    Q_INVOKABLE bool saveLrcBesideTrack();

    /**
     * @brief Сброс состояния текстов
     */
    Q_INVOKABLE void clear();

signals:
    void isLoadingChanged();
    void lyricsChanged();
    void currentLineIndexChanged();
    void statusTextChanged();
    void fetchOnlineChanged();

private:
    // Парсер LRC-формата
    bool parseLrcString(const QString &content, QList<LyricLineEntry> &outLines, qint64 &outOffsetMs);

    // 1. Поиск локального .lrc рядом с треком
    bool tryLoadBesideFile(const QString &audioPath);

    // 2. Чтение текстов из тегов аудиофайла
    bool tryLoadFromTags(const QString &audioPath);

    // 3. Чтение из локального кэша в AppData
    bool tryLoadFromAppCache(const QString &cacheKey, bool &isNegativeCached);

    // 4. Онлайн-запрос к LRCLIB
    void requestFromLrclib(const QString &artist, const QString &title, const QString &album, int durationSec);
    void fallbackSearchLrclib(const QString &artist, const QString &title, int durationSec);

    // Сохранение в кэш приложения
    void saveToAppCache(const QString &cacheKey, const QString &lyricsText, bool isSynced, const QString &source);
    void saveNotFoundToAppCache(const QString &cacheKey);

    // Вспомогательные функции
    QString calculateCacheKey(const QString &artist, const QString &title, const QString &album, int durationSec) const;
    QString getAppCacheDir() const;
    void applyLyrics(const QString &rawText, bool isSynced, const QString &source);

private:
    QNetworkAccessManager *m_networkManager = nullptr;
    QNetworkReply *m_currentReply = nullptr;

    bool m_isLoading = false;
    bool m_hasLyrics = false;
    bool m_isSynced = false;
    int m_currentLineIndex = -1;

    QString m_plainLyrics;
    QString m_rawLyricsContent; // Исходный текст для сохранения в .lrc
    QList<LyricLineEntry> m_parsedLines;
    QVariantList m_linesVariant;

    QString m_statusText;
    QString m_sourceName;
    bool m_fetchOnline = true;

    // Контекст текущего трека
    QString m_currentFilePath;
    QString m_currentArtist;
    QString m_currentTitle;
    QString m_currentAlbum;
    qint64 m_currentDurationMs = 0;
};
