#pragma once

#include <QQuickImageProvider>
#include <QImage>
#include <QCache>
#include <QMutex>

/**
 * @brief Потокобезопасный провайдер изображений обложек из кэша.
 * Вызывается рабочими потоками Qt Quick автоматически.
 * Поддерживает многопоточный LRU-кэш в оперативной памяти и быстрое чтение
 * с масштабированием при декодировании через QImageReader.
 * URL: image://covers/<path_to_image_file>
 */
class CoverImageProvider : public QQuickImageProvider
{
public:
    CoverImageProvider();
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

    // Очистка оперативной памяти кэша декодированных обложек
    void clearMemoryCache();

private:
    QCache<QString, QImage> m_cache;
    QMutex m_cacheMutex;
};
