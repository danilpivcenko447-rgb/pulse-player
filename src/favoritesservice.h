#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

/**
 * @brief Сервис «Избранное» (лайки треков).
 *
 * Не хранит данные сам по себе: это тонкая обёртка над уже существующим
 * постоянным хранилищем — колонкой tracks.rating в базе данных
 * (rating == 1 → трек в избранном, -1 → дизлайк, 0 → нейтрально).
 * Поэтому избранное переживает перезапуск приложения и совпадает
 * со списком на экране «Избранное» (FavoritesPage).
 *
 * Сервис подписан на DatabaseManager::trackRatingChanged, поэтому
 * сигнал likedChanged приходит при любом изменении рейтинга —
 * в том числе если его поменяли из другого места (список треков, экран избранного).
 */
class FavoritesService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // Сколько всего треков в избранном
    Q_PROPERTY(int count READ count NOTIFY favoritesChanged)

public:
    explicit FavoritesService(QObject *parent = nullptr);
    ~FavoritesService() override = default;

    /**
     * @brief Проверяет, находится ли трек в избранном.
     * @param trackId Стабильный идентификатор трека (tracks.id в базе данных).
     */
    Q_INVOKABLE bool isLiked(int trackId) const;

    /**
     * @brief Устанавливает/снимает лайк для трека.
     * @return true, если состояние удалось сохранить.
     */
    Q_INVOKABLE bool setLiked(int trackId, bool liked);

    /** @brief Переключает состояние лайка для трека. Возвращает новое состояние. */
    Q_INVOKABLE bool toggle(int trackId);

    /** @brief То же, но по пути к файлу (удобно там, где нет trackId под рукой). */
    Q_INVOKABLE bool isLikedByPath(const QString &filePath) const;
    Q_INVOKABLE bool toggleByPath(const QString &filePath);

    int count() const;

signals:
    /** @brief Состояние лайка конкретного трека изменилось. */
    void likedChanged(int trackId, bool liked);

    /** @brief Общий сигнал: изменился состав избранного (для счётчиков/списков). */
    void favoritesChanged();

private slots:
    // Реагируем на изменение рейтинга в базе (из любого источника)
    void onTrackRatingChanged(int trackId, int rating);

private:
    static bool ratingToLiked(int rating) { return rating == 1; }
    static int likedToRating(bool liked) { return liked ? 1 : 0; }
};
