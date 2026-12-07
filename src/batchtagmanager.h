#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QUrl>
#include <QtQml/qqmlregistration.h>

/**
 * @brief Массовый пакетный менеджер тегов, RegExp-замены и переименования файлов/папок по шаблону.
 * Позволяет предпросмотреть изменения в таблице «Было -> Стало» и безопасно применить их
 * с обновлением тегов (TagLib), путей на диске и SQLite-базы библиотеки.
 */
class BatchTagManager : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QVariantList items READ items NOTIFY itemsChanged)
    Q_PROPERTY(int totalCount READ totalCount NOTIFY itemsChanged)
    Q_PROPERTY(int selectedCount READ selectedCount NOTIFY itemsChanged)
    Q_PROPERTY(int changedCount READ changedCount NOTIFY itemsChanged)
    Q_PROPERTY(QString lastStatus READ lastStatus NOTIFY lastStatusChanged)

public:
    enum OperationMode {
        ModeTagAndRegex = 0,     // Пакетные поля, RegExp замена и регистр
        ModeFilenameToTags = 1,  // Извлечение тегов из имени файла по шаблону
        ModeRenameAndSort = 2    // Переименование и перенос по папкам по шаблону
    };
    Q_ENUM(OperationMode)

    explicit BatchTagManager(QObject *parent = nullptr);

    QVariantList items() const { return m_items; }
    int totalCount() const { return m_items.size(); }
    int selectedCount() const { return m_selectedCount; }
    int changedCount() const { return m_changedCount; }
    QString lastStatus() const { return m_lastStatus; }

    // Загрузка треков из базы библиотеки с фильтром поиска или списком путей
    Q_INVOKABLE void loadLibraryTracks(const QString &filterText = QString());
    Q_INVOKABLE void loadFilePaths(const QStringList &filePaths);

    // Управление отметками строк
    Q_INVOKABLE void toggleSelected(int index);
    Q_INVOKABLE void setAllSelected(bool selected);

    // Вычисление живого предпросмотра без изменения файлов
    Q_INVOKABLE void computePreview(int mode,
                                      const QString &setArtist,
                                      const QString &setAlbum,
                                      const QString &setGenre,
                                      const QString &setYear,
                                      bool autoTrackNumber,
                                      int titleCaseMode,
                                      const QString &regexField,
                                      const QString &regexPattern,
                                      const QString &regexReplace,
                                      bool useRegex,
                                      bool caseSensitive,
                                      const QString &parseTemplate,
                                      const QString &renameTemplate,
                                      const QUrl &targetRootFolder);

    // Применение отмеченных изменений на диск и в базу данных
    Q_INVOKABLE int applyChanges();

signals:
    void itemsChanged();
    void lastStatusChanged();
    void batchApplied(int updatedCount);

private:
    void recalculateCounts();
    static QString applyCaseTransform(const QString &text, int caseMode);
    static QString sanitizePathSegment(const QString &raw);
    static QString expandRenameTemplate(const QString &tpl,
                                        const QString &title,
                                        const QString &artist,
                                        const QString &album,
                                        const QString &genre,
                                        int year,
                                        int trackNumber,
                                        const QString &extension);
    static bool parseFilenameWithTemplate(const QString &baseName,
                                          const QString &tpl,
                                          QString &outTitle,
                                          QString &outArtist,
                                          QString &outAlbum,
                                          QString &outGenre,
                                          int &outYear,
                                          int &outTrack);

    QVariantList m_items;
    int m_selectedCount{0};
    int m_changedCount{0};
    QString m_lastStatus;
};
