#include "coverimageprovider.h"

#include <QFileInfo>
#include <QQuickTextureFactory>

CoverImageResponse::CoverImageResponse(const QString &id, const QSize &requestedSize)
{
    if (!id.isEmpty()) {
        // id может быть абсолютным путем к миниатюре в кэше
        if (QFileInfo::exists(id)) {
            m_image.load(id);
        }
    }

    if (!m_image.isNull() && requestedSize.isValid()) {
        m_image = m_image.scaled(requestedSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    }

    emit finished();
}

QQuickTextureFactory *CoverImageResponse::textureFactory() const
{
    if (m_image.isNull()) {
        return nullptr;
    }
    return QQuickTextureFactory::textureFactoryForImage(m_image);
}

CoverImageProvider::CoverImageProvider() = default;

QQuickImageResponse *CoverImageProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    return new CoverImageResponse(id, requestedSize);
}
