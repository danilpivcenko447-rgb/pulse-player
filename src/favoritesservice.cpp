#include "favoritesservice.h"

#include "databasemanager.h"

#include <QDebug>

FavoritesService::FavoritesService(QObject *parent)
    : QObject(parent)
{
    // Синхронизация с изменениями рейтинга в базе данных.
    // Rating может поменяться не только через этот сервис, но и, например,
    // из TrackRow (лайк/дизлайк) или с экрана «Избранное».
    connect(&DatabaseManager::instance(), &DatabaseManager::trackRatingChanged,
            this, &FavoritesService::onTrackRatingChanged);
}

bool FavoritesService::isLiked(int trackId) const
{
    if (trackId <= 0) {
        return false;
    }
    return ratingToLiked(DatabaseManager::instance().getTrackRating(trackId));
}

bool FavoritesService::setLiked(int trackId, bool liked)
{
    if (trackId <= 0) {
        return false;
    }
    const bool current = isLiked(trackId);
    if (current == liked) {
        return true; // Ничего не изменилось — не трогаем базу
    }
    return DatabaseManager::instance().setTrackRating(trackId, likedToRating(liked));
}

bool FavoritesService::toggle(int trackId)
{
    if (trackId <= 0) {
        return false;
    }
    const bool newState = !isLiked(trackId);
    if (!setLiked(trackId, newState)) {
        return isLiked(trackId); // Не удалось сохранить — возвращаем фактическое состояние
    }
    return newState;
}

bool FavoritesService::isLikedByPath(const QString &filePath) const
{
    if (filePath.trimmed().isEmpty()) {
        return false;
    }
    const TrackRecord tr = DatabaseManager::instance().getTrackByPath(filePath);
    return tr.id > 0 && ratingToLiked(tr.rating);
}

bool FavoritesService::toggleByPath(const QString &filePath)
{
    if (filePath.trimmed().isEmpty()) {
        return false;
    }
    const TrackRecord tr = DatabaseManager::instance().getTrackByPath(filePath);
    if (tr.id <= 0) {
        return false;
    }
    return toggle(tr.id);
}

int FavoritesService::count() const
{
    return DatabaseManager::instance().getFavoriteTracks().size();
}

void FavoritesService::onTrackRatingChanged(int trackId, int rating)
{
    if (trackId <= 0) {
        return;
    }
    emit likedChanged(trackId, ratingToLiked(rating));
    emit favoritesChanged();
}
