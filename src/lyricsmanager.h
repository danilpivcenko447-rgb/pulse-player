#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QUrl>
#include <QList>
#include <QSet>
#include <QHash>
#include <QTimer>
#include <QPointer>
#include <QColor>
#include <functional>
#include <QtQml/qqmlregistration.h>

class QNetworkAccessManager;
class QNetworkReply;

/**
 * @brief Слог внутри слова с собственными временными границами (посимвольные сдвиги)
 */
struct LyricSyllableEntry
{
    qint64 startTimeMs = 0; // Время начала слога
    qint64 endTimeMs = 0;   // Время окончания слога
    int startChar = 0;      // Начальный индекс символа в слове
    int endChar = 0;        // Конечный индекс символа в слове
};

/**
 * @brief Структура отдельного слова в строке караоке с временными границами
 */
struct LyricWordEntry
{
    qint64 startTimeMs = 0; // Время начала произношения/пения слова
    qint64 endTimeMs = 0;   // Время окончания слова
    QString word;           // Текст слова
    QList<LyricSyllableEntry> syllables; // Слоги внутри слова (пусто, если слово не делилось)
};

/**
 * @brief Структура одной строки синхронизированного текста (.lrc)
 */
struct LyricLineEntry
{
    qint64 baseTimeMs = 0;       // Исходная временная метка из файла
    qint64 timeMs = 0;           // Итоговое время с учётом сдвига
    qint64 endTimeMs = 0;        // Время окончания строки
    QString text;                // Текст строки
    QList<LyricWordEntry> words; // Список слов со своими таймингами для караоке
    bool isInstrumental = false; // Флаг инструментального проигрыша (паузы без слов)
    QString translation;         // Перевод строки на русский язык
};

/**
 * @brief Менеджер текстов песен с каскадным онлайн-поиском, детекцией инструменталов,
 * ручным поиском и детальной диагностикой причин отсутствия текста.
 */
class LyricsManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // Свойства состояния и текста
    Q_PROPERTY(bool isLoading READ isLoading NOTIFY isLoadingChanged)
    Q_PROPERTY(bool hasLyrics READ hasLyrics NOTIFY lyricsChanged)
    Q_PROPERTY(bool isSynced READ isSynced NOTIFY lyricsChanged)
    Q_PROPERTY(bool isInstrumental READ isInstrumental NOTIFY lyricsChanged)
    Q_PROPERTY(int currentLineIndex READ currentLineIndex NOTIFY currentLineIndexChanged)
    Q_PROPERTY(QString plainLyrics READ plainLyrics NOTIFY lyricsChanged)
    Q_PROPERTY(QVariantList lines READ lines NOTIFY lyricsChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY statusTextChanged)
    Q_PROPERTY(QString failureReason READ failureReason NOTIFY statusTextChanged)
    Q_PROPERTY(QString sourceName READ sourceName NOTIFY lyricsChanged)
    Q_PROPERTY(QString matchedTrackInfo READ matchedTrackInfo NOTIFY lyricsChanged)
    Q_PROPERTY(qint64 offsetMs READ offsetMs NOTIFY offsetChanged)
    Q_PROPERTY(bool fetchOnline READ fetchOnline WRITE setFetchOnline NOTIFY fetchOnlineChanged)
    Q_PROPERTY(bool providerLrcRed READ providerLrcRed WRITE setProviderLrcRed NOTIFY providersConfigChanged)
    Q_PROPERTY(bool providerLrclib READ providerLrclib WRITE setProviderLrclib NOTIFY providersConfigChanged)
    Q_PROPERTY(bool providerKugou READ providerKugou WRITE setProviderKugou NOTIFY providersConfigChanged)
    Q_PROPERTY(bool preferSyncedLyrics READ preferSyncedLyrics WRITE setPreferSyncedLyrics NOTIFY preferSyncedLyricsChanged)
    Q_PROPERTY(bool autoGenerateLyrics READ autoGenerateLyrics WRITE setAutoGenerateLyrics NOTIFY autoGenerateLyricsChanged)
    Q_PROPERTY(bool hasLocalLrcFile READ hasLocalLrcFile NOTIFY lyricsChanged)
    Q_PROPERTY(bool canSaveBeside READ canSaveBeside NOTIFY lyricsChanged)
    Q_PROPERTY(QString saveNotification READ saveNotification NOTIFY saveNotificationChanged)
    Q_PROPERTY(bool saveNotificationIsError READ saveNotificationIsError NOTIFY saveNotificationChanged)
    Q_PROPERTY(QUrl suggestedFolderUrl READ suggestedFolderUrl NOTIFY lyricsChanged)
    Q_PROPERTY(QUrl suggestedFileUrl READ suggestedFileUrl NOTIFY lyricsChanged)
    Q_PROPERTY(QString suggestedFileName READ suggestedFileName NOTIFY lyricsChanged)

    // Варианты из онлайн-поиска для ручного выбора
    Q_PROPERTY(QVariantList searchResults READ searchResults NOTIFY searchResultsChanged)
    Q_PROPERTY(bool hasSearchResults READ hasSearchResults NOTIFY searchResultsChanged)
    Q_PROPERTY(QString activeSearchProvider READ activeSearchProvider NOTIFY searchResultsChanged)
    Q_PROPERTY(bool isTranslated READ isTranslated NOTIFY translationChanged)
    Q_PROPERTY(QVariantList availableProviders READ availableProviders CONSTANT)

public:
    explicit LyricsManager(QObject *parent = nullptr);
    ~LyricsManager() override;

    bool isLoading() const;
    bool hasLyrics() const;
    bool isSynced() const;
    bool isInstrumental() const;
    int currentLineIndex() const;
    QString plainLyrics() const;
    QVariantList lines() const;
    QString statusText() const;
    QString failureReason() const;
    QString sourceName() const;
    QString matchedTrackInfo() const;
    qint64 offsetMs() const;
    bool fetchOnline() const;
    void setFetchOnline(bool enabled);

    bool providerLrcRed() const { return m_providerLrcRed; }
    void setProviderLrcRed(bool enabled);
    bool providerLrclib() const { return m_providerLrclib; }
    void setProviderLrclib(bool enabled);
    bool preferSyncedLyrics() const { return m_preferSyncedLyrics; }
    void setPreferSyncedLyrics(bool enabled);
    bool autoGenerateLyrics() const { return m_autoGenerateLyrics; }
    void setAutoGenerateLyrics(bool enabled);
    bool providerKugou() const { return m_providerKugou; }
    void setProviderKugou(bool enabled);

    // Установка кастомного QNetworkAccessManager (для тестирования с сетевыми заглушками)
    void setNetworkAccessManager(QNetworkAccessManager *manager);
    bool canSaveBeside() const;
    bool hasLocalLrcFile() const;
    QString saveNotification() const;
    bool saveNotificationIsError() const;
    QUrl suggestedFolderUrl() const;
    QUrl suggestedFileUrl() const;
    QString suggestedFileName() const;

    QVariantList searchResults() const;
    bool hasSearchResults() const;
    QString activeSearchProvider() const { return m_activeSearchProvider; }

    /**
     * @brief Загрузить текст для трека (по цепочке приоритетов с дебаунсингом)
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
     * @brief Принудительный мгновенный повтор поиска (без дебаунсинга, сброс кэша "не найдено")
     */
    Q_INVOKABLE void retrySearch();

    /**
     * @brief Очистить кэш трека и начать поиск заново
     */
    Q_INVOKABLE void deleteAndReSearch();

    /**
     * @brief Пользовательский ручной поиск с произвольным текстом исполнителя и названия (по всем базам параллельно или по конкретному провайдеру)
     */
    Q_INVOKABLE void searchCustom(const QString &customArtist,
                                  const QString &customTitle,
                                  const QString &providerFilter = QString());

    /**
     * @brief Сдвиг синхронизации на +/- deltaMs (сохраняется в кэше трека)
     */
    Q_INVOKABLE void adjustSyncOffset(qint64 deltaMs);

    /**
     * @brief Сброс сдвига синхронизации на 0 мс
     */
    Q_INVOKABLE void resetSyncOffset();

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
     * @brief Ручной ввод или вставка текста песни
     */
    Q_INVOKABLE bool setCustomLyricsText(const QString &rawText);
    Q_INVOKABLE void toggleTranslation();
    Q_INVOKABLE void fetchFromProvider(const QString &providerId);
    Q_INVOKABLE void setInstrumental(bool instrumental = true);
    Q_INVOKABLE void toggleInstrumental();
    Q_INVOKABLE void unmarkInstrumentalAndSearch();
    Q_INVOKABLE void unmarkTrackInstrumental(const QString &filePath, const QString &artist = QString(), const QString &title = QString());
    bool isInstrumentalTrack(const QString &filePath, const QString &artist, const QString &title) const;
    bool isForcedNonInstrumental(const QString &cacheKey, const QString &filePath = QString()) const;
    bool isTranslated() const { return m_isTranslated; }
    QVariantList availableProviders() const;

    /**
     * @brief Сохранить текущий текст в .lrc файл в папку рядом с аудиофайлом
     */
    Q_INVOKABLE bool saveLrcBesideTrack();

    /**
     * @brief Удалить .lrc файл рядом с текущим аудиофайлом с диска и запустить онлайн-поиск
     */
    Q_INVOKABLE bool deleteLocalLrcFile();

    /**
     * @brief Сохранить текущий текст в файл по указанному пути/URL
     */
    Q_INVOKABLE bool saveLrcToFile(const QUrl &fileUrl);

    /**
     * @brief Вшить текущий текст в теги аудиофайла (ID3v2 USLT / FLAC LYRICS / OGG / MP4)
     */
    Q_INVOKABLE bool saveLyricsToTrackTags();

    /**
     * @brief Форматирование строки караоке с пословным выделением в виде RichText/HTML
     * @param lineIndex Индекс строки в списке
     * @param currentPosMs Текущая позиция воспроизведения в миллисекундах
     * @param accentColor Акцентный цвет для поющегося в данный момент слова
     * @param primaryColor Основной цвет для уже спетых слов
     * @param dimColor Приглушённый цвет для предстоящих слов
     */
    Q_INVOKABLE QString formatKaraokeLineHtml(int lineIndex,
                                             qint64 currentPosMs,
                                             const QColor &accentColor,
                                             const QColor &primaryColor,
                                             const QColor &dimColor) const;

    /**
     * @brief Сброс состояния текстов
     */
    Q_INVOKABLE void clear();

    // Публичные статические утилиты для парсинга и тестов
    using FileUnlockHandler = std::function<bool(const QString &, const std::function<bool()> &)>;
    static void setFileUnlockHandler(FileUnlockHandler handler);
    static QString normalizeText(const QString &input);
    static QString cleanArtistName(const QString &artist);
    static QString cleanTrackTitle(const QString &title);
    static bool isInstrumentalLineText(const QString &text);
    static bool parseLrcString(const QString &content, QList<LyricLineEntry> &outLines, qint64 &outLrcOffsetMs);
    static void computeWordTimings(QList<LyricLineEntry> &lines);
    static void insertInstrumentalBreaks(QList<LyricLineEntry> &lines, qint64 totalDurationMs = 0);

signals:
    void isLoadingChanged();
    void lyricsChanged();
    void currentLineIndexChanged();
    void statusTextChanged();
    void fetchOnlineChanged();
    void providersConfigChanged();
    void preferSyncedLyricsChanged();
    void autoGenerateLyricsChanged();
    void requestKaraokeGeneration(const QString &audioPath, const QString &artist, const QString &title, const QString &plainLyrics);
    void offsetChanged();
    void searchResultsChanged();
    void translationChanged();
    void saveNotificationChanged();

private:
    void rebuildLinesVariant();

    // 1. Поиск локального .lrc рядом с треком
    bool tryLoadBesideFile(const QString &audioPath);

    // 2. Чтение текстов из тегов аудиофайла
    bool tryLoadFromTags(const QString &audioPath);

    // 3. Чтение из локального кэша в AppData
    bool tryLoadFromAppCache(const QString &cacheKey, bool &isNegativeCached);

    // 4. Планирование онлайн-запроса с дебаунсингом 80 мс
    void scheduleOnlineRequest(quint64 gen, const QString &filePath, const QString &artist, const QString &title, const QString &album, int durationSec);

    // 5. Быстрый каскад онлайн-запросов (Шаг 0: поиск по треку/артисту -> Шаг 1: общий fallback-запрос 'q')
    void startCascade(quint64 gen, const QString &filePath, const QString &artist, const QString &title, const QString &album, int durationSec);
    void executeCascadeStep(int step, quint64 gen, const QString &filePath, const QString &artist, const QString &title, const QString &album, int durationSec);

    // Оценка найденных результатов поиска
    bool evaluateSearchResults(const QJsonArray &array,
                               quint64 gen,
                               const QString &filePath,
                               const QString &artist,
                               const QString &title,
                               const QString &album,
                               int durationSec,
                               int maxToleranceSec,
                               bool isRelaxed);

    // Сохранение в кэш приложения
    void saveToAppCache(const QString &cacheKey,
                        const QString &lyricsText,
                        bool isSynced,
                        bool isInstrumental,
                        const QString &source,
                        const QString &matchedInfo,
                        int currentCandidateId);

    void saveNotFoundToAppCache(const QString &cacheKey);

    // Вспомогательные функции
    QString calculateCacheKey(const QString &filePath, const QString &artist, const QString &title, const QString &album, int durationSec) const;
    QString getAppCacheDir() const;
    QString generateLrcContent() const;
    void showNotification(const QString &message, bool isError = false);
    void applyLyrics(const QString &rawText,
                     bool isSynced,
                     bool isInstrumental,
                     const QString &source,
                     const QString &matchedInfo = QString(),
                     int candidateId = -1);
    void abortCurrentReply();
    void handleSyncedLyricsNotFound();
    void sendTranslationChunk(const QList<QPair<QList<int>, QString>> &chunks, int chunkIndex, bool bypassProxy, quint64 gen, const QString &curPath);

private:
    QNetworkAccessManager *m_networkManager = nullptr;
    QPointer<QNetworkReply> m_currentReply;
    QList<QPointer<QNetworkReply>> m_activeSearchReplies;
    QTimer *m_debounceTimer = nullptr;
    QTimer *m_retryTimer = nullptr;
    QTimer *m_notificationTimer = nullptr;
    int m_retryCount = 0; // Счётчик повторов при временных перегрузках сервера (503/429)

    quint64 m_currentGeneration = 0; // Идентификатор поколения запроса для защиты от гонок

    bool m_isLoading = false;
    bool m_hasLyrics = false;
    bool m_isSynced = false;
    bool m_isInstrumental = false;
    bool m_isTranslated = false;
    int m_currentLineIndex = -1;
    qint64 m_offsetMs = 0;

    QString m_saveNotification;
    bool m_saveNotificationIsError = false;

    QString m_plainLyrics;
    QString m_rawLyricsContent; // Исходный текст для сохранения в .lrc
    QList<LyricLineEntry> m_parsedLines;
    QVariantList m_linesVariant;

    QString m_statusText;
    QString m_failureReason;
    QString m_sourceName;
    QString m_matchedTrackInfo;
    int m_currentLyricsId = -1;
    QSet<int> m_rejectedIds;

    bool m_fetchOnline = true;
    bool m_providerLrcRed = true;
    bool m_providerLrclib = true;
    bool m_providerKugou = true;
    bool m_preferSyncedLyrics = true;
    bool m_autoGenerateLyrics = true;
    QString m_fallbackPlainLyrics;
    QString m_fallbackSource;
    QString m_fallbackMatchedInfo;

    // Провайдеры онлайн-текстов
    void queryLrcCx(quint64 gen, const QString &filePath, const QString &artist, const QString &title, int durationSec, bool isExplicit = false);
    void queryNetEase(quint64 gen, const QString &filePath, const QString &artist, const QString &title, int durationSec, bool isExplicit = false);
    void queryQQMusic(quint64 gen, const QString &filePath, const QString &artist, const QString &title, int durationSec, bool isExplicit = false);
    void queryLrcRed(quint64 gen, const QString &filePath, const QString &artist, const QString &title, int durationSec, bool isExplicit = false);
    void queryKuGou(quint64 gen, const QString &filePath, const QString &artist, const QString &title, int durationSec, bool isExplicit = false);
    void queryLyricsOvh(quint64 gen, const QString &filePath, const QString &artist, const QString &title, bool isExplicit = false);
    void queryLrclibOnly(quint64 gen, const QString &filePath, const QString &artist, const QString &title, const QString &album, int durationSec);
    void registerSearchReply(QNetworkReply *reply);
    void finishOneSearchProvider(quint64 gen, const QString &queryDisplay, const QString &cacheKey);
    void sortAndCacheSearchResults(const QString &cacheKey);
    static bool parseTtmlString(const QString &ttmlContent, QList<LyricLineEntry> &outLines);

    struct MemoryCacheItem {
        QString rawText;
        bool isSynced = false;
        bool isInstrumental = false;
        QString sourceName;
        QString matchedInfo;
        int candidateId = -1;
    };
    QHash<QString, MemoryCacheItem> m_memoryLyricsCache;
    QStringList m_memoryCacheKeys;
    void invalidateMemoryCacheForCurrentTrack();

    // Варианты из онлайн-поиска
    // Треки, для которых пользователь принудительно снял статус инструментала
    QSet<QString> m_forcedNonInstrumentalKeys;
    void saveForcedNonInstrumental();

    QVariantList m_searchResults;
    QString m_activeSearchProvider;
    int m_pendingSearchProviders = 0;
    QHash<QString, QVariantList> m_customSearchCache;

    // Контекст текущего трека
    QString m_currentFilePath;
    QString m_currentArtist;
    QString m_currentTitle;
    QString m_currentAlbum;
    qint64 m_currentDurationMs = 0;
};
