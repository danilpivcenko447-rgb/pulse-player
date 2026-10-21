#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QUrl>
#include <QList>
#include <QSet>
#include <QTimer>
#include <QPointer>
#include <QtQml/qqmlregistration.h>

class QNetworkAccessManager;
class QNetworkReply;

/**
 * @brief Структура одной строки синхронизированного текста (.lrc)
 */
struct LyricLineEntry
{
    qint64 baseTimeMs = 0; // Исходная временная метка из файла
    qint64 timeMs = 0;     // Итоговое время с учётом сдвига
    QString text;          // Текст строки
};

/**
 * @brief Менеджер текстов песен с поддержкой локальных .lrc, тегов, кэша,
 * строгого сопоставления с LRCLIB, ручного выбора вариантов и сдвига синхронизации.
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
    Q_PROPERTY(QString matchedTrackInfo READ matchedTrackInfo NOTIFY lyricsChanged)
    Q_PROPERTY(qint64 offsetMs READ offsetMs NOTIFY offsetChanged)
    Q_PROPERTY(bool fetchOnline READ fetchOnline WRITE setFetchOnline NOTIFY fetchOnlineChanged)
    Q_PROPERTY(bool canSaveBeside READ canSaveBeside NOTIFY lyricsChanged)

    // Варианты из онлайн-поиска для ручного выбора
    Q_PROPERTY(QVariantList searchResults READ searchResults NOTIFY searchResultsChanged)
    Q_PROPERTY(bool hasSearchResults READ hasSearchResults NOTIFY searchResultsChanged)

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
    QString matchedTrackInfo() const;
    qint64 offsetMs() const;
    bool fetchOnline() const;
    void setFetchOnline(bool enabled);
    bool canSaveBeside() const;

    QVariantList searchResults() const;
    bool hasSearchResults() const;

    /**
     * @brief Загрузить текст для воспроизводимого трека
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
     * @brief Принудительный повтор поиска
     */
    Q_INVOKABLE void retrySearch();

    /**
     * @brief Очистить кэш трека и начать поиск заново
     */
    Q_INVOKABLE void deleteAndReSearch();

    /**
     * @brief Сдвиг синхронизации на +/- deltaMs (сохраняется в кэше трека)
     */
    Q_INVOKABLE void adjustSyncOffset(qint64 deltaMs);

    /**
     * @brief Отклонить текущий текст как неподходящий и открыть варианты выбора
     */
    Q_INVOKABLE void rejectCurrentLyrics();

    /**
     * @brief Применить выбранный пользователем вариант из searchResults
     */
    Q_INVOKABLE void selectSearchResult(int index);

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
    void offsetChanged();
    void searchResultsChanged();

private:
    // Нормализация строк для надёжного сопоставления
    static QString normalizeText(const QString &input);

    // Парсер LRC-формата
    bool parseLrcString(const QString &content, QList<LyricLineEntry> &outLines, qint64 &outLrcOffsetMs);
    void rebuildLinesVariant();

    // 1. Поиск локального .lrc рядом с треком
    bool tryLoadBesideFile(const QString &audioPath);

    // 2. Чтение текстов из тегов аудиофайла
    bool tryLoadFromTags(const QString &audioPath);

    // 3. Чтение из локального кэша в AppData
    bool tryLoadFromAppCache(const QString &cacheKey, bool &isNegativeCached);

    // 4. Планирование онлайн-запроса с задержкой (дебаунсинг 400 мс)
    void scheduleOnlineRequest(quint64 gen, const QString &filePath, const QString &artist, const QString &title, const QString &album, int durationSec);

    // 5. Онлайн-запрос к LRCLIB
    void requestFromLrclib(quint64 gen, const QString &filePath, const QString &artist, const QString &title, const QString &album, int durationSec);
    void fallbackSearchLrclib(quint64 gen, const QString &filePath, const QString &artist, const QString &title, int durationSec);

    // Сохранение в кэш приложения
    void saveToAppCache(const QString &cacheKey,
                        const QString &lyricsText,
                        bool isSynced,
                        const QString &source,
                        const QString &matchedInfo,
                        int currentCandidateId);

    void saveNotFoundToAppCache(const QString &cacheKey);

    // Вспомогательные функции
    QString calculateCacheKey(const QString &filePath, const QString &artist, const QString &title, const QString &album, int durationSec) const;
    QString getAppCacheDir() const;
    void applyLyrics(const QString &rawText,
                     bool isSynced,
                     const QString &source,
                     const QString &matchedInfo = QString(),
                     int candidateId = -1);

private:
    QNetworkAccessManager *m_networkManager = nullptr;
    QPointer<QNetworkReply> m_currentReply;
    QTimer *m_debounceTimer = nullptr;

    quint64 m_currentGeneration = 0; // Идентификатор поколения запроса для защиты от гонок

    bool m_isLoading = false;
    bool m_hasLyrics = false;
    bool m_isSynced = false;
    int m_currentLineIndex = -1;
    qint64 m_offsetMs = 0;

    QString m_plainLyrics;
    QString m_rawLyricsContent; // Исходный текст для сохранения в .lrc
    QList<LyricLineEntry> m_parsedLines;
    QVariantList m_linesVariant;

    QString m_statusText;
    QString m_sourceName;
    QString m_matchedTrackInfo;
    int m_currentLyricsId = -1;
    QSet<int> m_rejectedIds;

    bool m_fetchOnline = true;

    // Варианты из онлайн-поиска
    QVariantList m_searchResults;

    // Контекст текущего трека
    QString m_currentFilePath;
    QString m_currentArtist;
    QString m_currentTitle;
    QString m_currentAlbum;
    qint64 m_currentDurationMs = 0;
};
