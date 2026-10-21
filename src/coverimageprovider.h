#pragma once

#include <QQuickImageResponse>
#include <QQuickAsyncImageProvider>
#include <QImage>

/**
 * @brief Асинхронный провайдер изображений для обложек из кэша.
 * URL: image://covers/<absolute_or_relative_cover_path>
 */
class CoverImageResponse : public QQuickImageResponse
{
public:
    CoverImageResponse(const QString &id, const QSize &requestedSize);
    QQuickTextureFactory *textureFactory() const override;

private:
    QImage m_image;
};

class CoverImageProvider : public QQuickAsyncImageProvider
{
public:
    CoverImageProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;
};
