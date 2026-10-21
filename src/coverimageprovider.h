#pragma once

#include <QQuickImageProvider>
#include <QImage>

/**
 * @brief Потокобезопасный провайдер изображений обложек из кэша.
 * Вызывается рабочими потоками Qt Quick автоматически.
 * URL: image://covers/<path_to_image_file>
 */
class CoverImageProvider : public QQuickImageProvider
{
public:
    CoverImageProvider();
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};
