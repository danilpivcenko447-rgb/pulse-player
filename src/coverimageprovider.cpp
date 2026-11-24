#include "coverimageprovider.h"
#include "databasemanager.h"

#include <QFileInfo>
#include <QDir>
#include <QUrl>
#include <QImageReader>

CoverImageProvider::CoverImageProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
    // Расширяем LRU-кэш в оперативной памяти до 128 МБ (128 * 1024 КБ)
    // для мгновенной плавной прокрутки сотен треков и мгновенного отображения обложек
    m_cache.setMaxCost(128 * 1024);
}

void CoverImageProvider::clearMemoryCache()
{
    QMutexLocker locker(&m_cacheMutex);
    m_cache.clear();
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

    QString filePath;
    const bool isBareName = !cleanId.contains(QLatin1Char('/')) && !cleanId.contains(QLatin1Char('\\'));
    if (isBareName) {
        // Прямой путь в кэш без медленного поиска по текущей рабочей директории
        static const QString cacheDir = DatabaseManager::instance().coverCacheDirectory();
        const QString direct = cacheDir + QLatin1Char('/') + cleanId;
        if (QFile::exists(direct)) {
            filePath = direct;
        } else if (!cleanId.endsWith(QStringLiteral(".jpg"), Qt::CaseInsensitive)) {
            const QString withExt = direct + QStringLiteral(".jpg");
            if (QFile::exists(withExt)) {
                filePath = withExt;
            }
        }
    } else {
        filePath = cleanId;
    }

    if (filePath.isEmpty() || !QFile::exists(filePath)) {
        return QImage();
    }

    // Ограничиваем максимальный размер текстур в памяти:
    // Для экранных списков это переданный requestedSize (sourceSize в QML).
    // Если requestedSize не задан, ограничиваем максимум до 1000×1000 (что с запасом покрывает Retina 4K для Now Playing).
    constexpr int kMaxCoverDimension = 1000;
    QSize targetSize = requestedSize;
    if (!targetSize.isValid() || targetSize.width() <= 0 || targetSize.height() <= 0) {
        targetSize = QSize(kMaxCoverDimension, kMaxCoverDimension);
    } else {
        if (targetSize.width() > kMaxCoverDimension || targetSize.height() > kMaxCoverDimension) {
            targetSize = targetSize.scaled(kMaxCoverDimension, kMaxCoverDimension, Qt::KeepAspectRatio);
        }
    }

    const QString cacheKey = QStringLiteral("%1@%2x%3")
                                 .arg(filePath)
                                 .arg(targetSize.width())
                                 .arg(targetSize.height());

    // 1. Проверяем наличие уже декодированной текстуры в оперативной памяти
    {
        QMutexLocker locker(&m_cacheMutex);
        if (QImage *cached = m_cache.object(cacheKey)) {
            if (size) {
                *size = cached->size();
            }
            return *cached;
        }
    }

    // 2. Быстрое чтение с диска через QImageReader с масштабированием при декодировании
    QImageReader reader(filePath);
    reader.setAutoTransform(true);
    const QSize origSize = reader.size();

    if (origSize.isValid() && (origSize.width() > targetSize.width() || origSize.height() > targetSize.height())) {
        const QSize scaled = origSize.scaled(targetSize, Qt::KeepAspectRatio);
        reader.setScaledSize(scaled);
    }

    QImage image = reader.read();
    if (image.isNull()) {
        // Fallback на стандартную загрузку
        image.load(filePath);
        if (targetSize.isValid() && (image.width() > targetSize.width() || image.height() > targetSize.height())) {
            image = image.scaled(targetSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        }
    }

    if (image.isNull()) {
        return QImage();
    }

    // Размер возвращаемого изображения должен в точности соответствовать *size для QQuickImageProvider
    if (size) {
        *size = image.size();
    }

    // 3. Сохраняем в LRU-кэш оперативной памяти для молниеносной прокрутки списков
    const int costKb = static_cast<int>(image.sizeInBytes() / 1024);
    {
        QMutexLocker locker(&m_cacheMutex);
        m_cache.insert(cacheKey, new QImage(image), qMax(1, costKb));
    }

    return image;
}
