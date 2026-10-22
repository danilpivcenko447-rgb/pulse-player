#include "coverimageprovider.h"
#include "databasemanager.h"

#include <QFileInfo>
#include <QDir>
#include <QUrl>

CoverImageProvider::CoverImageProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
}

QImage CoverImageProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    if (id.isEmpty()) {
        return QImage();
    }

    // Декодируем URL-символы (на случай %20 и т.д.)
    QString cleanId = QUrl::fromPercentEncoding(id.toUtf8());

    // На Windows убираем ведущий слэш, если путь вида /C:/...
    if (cleanId.startsWith(QLatin1Char('/')) && cleanId.length() > 2 && cleanId.at(2) == QLatin1Char(':')) {
        cleanId.remove(0, 1);
    }

    QString filePath = cleanId;

    // Если передан только хэш или имя файла без пути — ищем в папке кэша
    if (!QFileInfo::exists(filePath) || QFileInfo(filePath).size() == 0) {
        const QString fromCache = QDir(DatabaseManager::instance().coverCacheDirectory()).filePath(cleanId);
        if (QFileInfo::exists(fromCache) && QFileInfo(fromCache).size() > 0) {
            filePath = fromCache;
        } else if (!cleanId.endsWith(QStringLiteral(".jpg"), Qt::CaseInsensitive)) {
            const QString withExt = fromCache + QStringLiteral(".jpg");
            if (QFileInfo::exists(withExt) && QFileInfo(withExt).size() > 0) {
                filePath = withExt;
            }
        }
    }

    if (!QFileInfo::exists(filePath) || QFileInfo(filePath).size() == 0) {
        return QImage();
    }

    QImage image;
    if (!image.load(filePath)) {
        return QImage();
    }

    if (size) {
        *size = image.size();
    }

    if (requestedSize.isValid() && requestedSize.width() > 0 && requestedSize.height() > 0) {
        return image.scaled(requestedSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    }

    return image;
}
