#include "paletteextractor.h"

#include <QGuiApplication>
#include <QStyleHints>
#include <QSettings>
#include <QUrl>
#include <QFileInfo>
#include <QDir>
#include <QStandardPaths>
#include <QCryptographicHash>
#include <QThreadPool>
#include <QRunnable>
#include <QImageReader>
#include <QBuffer>
#if __has_include(<QQmlEngine>)
#include <QQmlEngine>
#endif
#include <QtMath>
#include <cmath>
#include <vector>
#include <algorithm>

PaletteExtractor *PaletteExtractor::s_instance = nullptr;
QString PaletteExtractor::s_customCoverCacheDir;

PaletteExtractor *PaletteExtractor::instance()
{
    return s_instance;
}

PaletteExtractor *PaletteExtractor::create(QQmlEngine *engine, QJSEngine *)
{
    if (!s_instance) {
        new PaletteExtractor();
    }
#if __has_include(<QQmlEngine>)
    if (engine && s_instance) {
        engine->setObjectOwnership(s_instance, QQmlEngine::CppOwnership);
    }
#else
    Q_UNUSED(engine);
#endif
    return s_instance;
}

// Линейная интерполяция между двумя цветами в пространстве RGB
static inline QColor lerpColor(const QColor &c1, const QColor &c2, float t)
{
    const float inv = 1.0f - t;
    return QColor::fromRgbF(
        std::clamp(c1.redF() * inv + c2.redF() * t, 0.0f, 1.0f),
        std::clamp(c1.greenF() * inv + c2.greenF() * t, 0.0f, 1.0f),
        std::clamp(c1.blueF() * inv + c2.blueF() * t, 0.0f, 1.0f),
        1.0f
    );
}

M3Palette M3Palette::interpolate(const M3Palette &from, const M3Palette &to, float t)
{
    M3Palette res;
    res.primary = lerpColor(from.primary, to.primary, t);
    res.onPrimary = lerpColor(from.onPrimary, to.onPrimary, t);
    res.primaryContainer = lerpColor(from.primaryContainer, to.primaryContainer, t);
    res.onPrimaryContainer = lerpColor(from.onPrimaryContainer, to.onPrimaryContainer, t);

    res.secondary = lerpColor(from.secondary, to.secondary, t);
    res.secondaryContainer = lerpColor(from.secondaryContainer, to.secondaryContainer, t);
    res.onSecondaryContainer = lerpColor(from.onSecondaryContainer, to.onSecondaryContainer, t);

    res.tertiary = lerpColor(from.tertiary, to.tertiary, t);

    res.surface = lerpColor(from.surface, to.surface, t);
    res.surfaceContainerLow = lerpColor(from.surfaceContainerLow, to.surfaceContainerLow, t);
    res.surfaceContainer = lerpColor(from.surfaceContainer, to.surfaceContainer, t);
    res.surfaceContainerHigh = lerpColor(from.surfaceContainerHigh, to.surfaceContainerHigh, t);
    res.surfaceContainerHighest = lerpColor(from.surfaceContainerHighest, to.surfaceContainerHighest, t);

    res.onSurface = lerpColor(from.onSurface, to.onSurface, t);
    res.onSurfaceVariant = lerpColor(from.onSurfaceVariant, to.onSurfaceVariant, t);
    res.outline = lerpColor(from.outline, to.outline, t);
    res.outlineVariant = lerpColor(from.outlineVariant, to.outlineVariant, t);
    return res;
}

PaletteExtractor::PaletteExtractor(QObject *parent)
    : QObject(parent)
{
    s_instance = this;

    QSettings settings;
    m_themeMode = settings.value(QStringLiteral("theme/mode"), QStringLiteral("dark")).toString();
    m_dynamicColors = settings.value(QStringLiteral("theme/dynamicColors"), true).toBool();

    m_systemIsDark = true; // Тёмная тема по умолчанию
#ifdef Q_OS_WIN
    QSettings winTheme(QStringLiteral("HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize"), QSettings::NativeFormat);
    const QVariant appsLight = winTheme.value(QStringLiteral("AppsUseLightTheme"));
    if (appsLight.isValid()) {
        m_systemIsDark = (appsLight.toInt() == 0);
    }
#endif

    if (qobject_cast<QGuiApplication*>(QCoreApplication::instance())) {
        if (auto *styleHints = QGuiApplication::styleHints()) {
            if (styleHints->colorScheme() == Qt::ColorScheme::Dark) {
                m_systemIsDark = true;
            } else if (styleHints->colorScheme() == Qt::ColorScheme::Light) {
                m_systemIsDark = false;
            }
            connect(styleHints, &QStyleHints::colorSchemeChanged, this, &PaletteExtractor::onSystemThemeChanged);
        }
    }

    // Инициализация аниматора плавной смены палитры (350 мс, кривая OutCubic)
    m_anim.setDuration(400);
    m_anim.setStartValue(0.0f);
    m_anim.setEndValue(1.0f);
    m_anim.setEasingCurve(QEasingCurve::InOutQuad);
    connect(&m_anim, &QVariantAnimation::valueChanged, this, &PaletteExtractor::onAnimationValueChanged);
    connect(&m_anim, &QVariantAnimation::finished, this, [this]() {
        m_current = m_toPalette;
        emit paletteChanged();
    });

    updateEffectiveTheme();
    m_fromPalette = m_current;
    m_toPalette = m_current;
}

PaletteExtractor::~PaletteExtractor()
{
    if (s_instance == this) {
        s_instance = nullptr;
    }
}

void PaletteExtractor::onSystemThemeChanged()
{
    bool dark = true;
#ifdef Q_OS_WIN
    QSettings winTheme(QStringLiteral("HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize"), QSettings::NativeFormat);
    const QVariant appsLight = winTheme.value(QStringLiteral("AppsUseLightTheme"));
    if (appsLight.isValid()) {
        dark = (appsLight.toInt() == 0);
    }
#endif
    if (auto *styleHints = QGuiApplication::styleHints()) {
        if (styleHints->colorScheme() == Qt::ColorScheme::Dark) {
            dark = true;
        } else if (styleHints->colorScheme() == Qt::ColorScheme::Light) {
            dark = false;
        }
    }
    if (m_systemIsDark != dark) {
        m_systemIsDark = dark;
        emit systemIsDarkChanged();
        if (m_themeMode == QStringLiteral("system")) {
            updateEffectiveTheme();
        }
    }
}

void PaletteExtractor::setThemeMode(const QString &mode)
{
    if (m_themeMode != mode && (mode == QStringLiteral("dark") || mode == QStringLiteral("light") || mode == QStringLiteral("system"))) {
        m_themeMode = mode;
        QSettings settings;
        settings.setValue(QStringLiteral("theme/mode"), m_themeMode);
        emit themeModeChanged();
        updateEffectiveTheme();
    }
}

void PaletteExtractor::setDynamicColors(bool enabled)
{
    if (m_dynamicColors != enabled) {
        m_dynamicColors = enabled;
        QSettings settings;
        settings.setValue(QStringLiteral("theme/dynamicColors"), m_dynamicColors);
        emit dynamicColorsChanged();
        updateEffectiveTheme();
    }
}

void PaletteExtractor::updateEffectiveTheme()
{
    bool newDark = true;
    if (m_themeMode == QStringLiteral("light")) {
        newDark = false;
    } else if (m_themeMode == QStringLiteral("system")) {
        newDark = m_systemIsDark;
    } else {
        newDark = true;
    }

    const bool themeChanged = (m_effectiveIsDark != newDark);
    m_effectiveIsDark = newDark;

    const float h = m_dynamicColors ? m_hue : 280.0f;
    const float c = m_dynamicColors ? m_chroma : 48.0f;
    const M3Palette target = generatePalette(h, c, m_effectiveIsDark);
    applyPaletteAnimated(target, !m_anim.state());

    if (themeChanged) {
        emit effectiveIsDarkChanged();
    }
}

void PaletteExtractor::applyPaletteAnimated(const M3Palette &target, bool immediate)
{
    if (immediate) {
        m_anim.stop();
        m_current = target;
        m_fromPalette = target;
        m_toPalette = target;
        emit paletteChanged();
        return;
    }

    if (m_current == target) {
        return;
    }

    if (m_anim.state() == QAbstractAnimation::Running && m_toPalette == target) {
        return;
    }

    m_fromPalette = m_current;
    m_toPalette = target;
    m_anim.stop();
    m_anim.start();
}

void PaletteExtractor::onAnimationValueChanged(const QVariant &value)
{
    const float progress = value.toFloat();
    m_current = M3Palette::interpolate(m_fromPalette, m_toPalette, progress);
    emit paletteChanged();
}

void PaletteExtractor::resetToDefault()
{
    m_lastExtractedUrl.clear();
    m_hue = 280.0f;
    m_chroma = 48.0f;
    const M3Palette target = generatePalette(m_hue, m_chroma, m_effectiveIsDark);
    applyPaletteAnimated(target, false);
}

// ================== HCT (CAM16 + CIE L*) КОЛОРИМЕТРИЧЕСКАЯ МОДЕЛЬ ==================

void PaletteExtractor::rgbToHct(float r, float g, float b, float &h, float &c, float &t)
{
    // 1. sRGB в линейный sRGB
    const auto toLinear = [](float val) -> float {
        return (val <= 0.04045f) ? (val / 12.92f) : std::pow((val + 0.055f) / 1.055f, 2.4f);
    };
    const float rLin = toLinear(std::clamp(r, 0.0f, 1.0f));
    const float gLin = toLinear(std::clamp(g, 0.0f, 1.0f));
    const float bLin = toLinear(std::clamp(b, 0.0f, 1.0f));

    // 2. Линейный sRGB в XYZ (D65, 0..100)
    const float X = (0.41233895f * rLin + 0.35762064f * gLin + 0.18051042f * bLin) * 100.0f;
    const float Y = (0.21260000f * rLin + 0.71520000f * gLin + 0.07220000f * bLin) * 100.0f;
    const float Z = (0.01932141f * rLin + 0.11916382f * gLin + 0.95034478f * bLin) * 100.0f;

    // 3. CIE L* (Тон T, 0..100)
    const float yNorm = Y / 100.0f;
    t = (yNorm > 0.008856f) ? (116.0f * std::cbrt(yNorm) - 16.0f) : (903.3f * yNorm);
    t = std::clamp(t, 0.0f, 100.0f);

    // 4. CAM16 цветовая адаптация для точного оттенка (Hue)
    const float rc =  0.401288f * X + 0.650173f * Y - 0.051461f * Z;
    const float gc = -0.250268f * X + 1.204414f * Y + 0.045854f * Z;
    const float bc = -0.002079f * X + 0.048952f * Y + 0.953127f * Z;

    const auto nonlin = [](float val) -> float {
        const float absVal = std::fabs(val) * 0.388484f / 100.0f;
        const float p = std::pow(absVal, 0.42f);
        return (val >= 0.0f ? 1.0f : -1.0f) * (400.0f * p) / (27.13f + p);
    };

    const float ra = nonlin(rc);
    const float ga = nonlin(gc);
    const float ba = nonlin(bc);

    const float aCoord = ra - (12.0f / 11.0f) * ga + (1.0f / 11.0f) * ba;
    const float bCoord = (1.0f / 9.0f) * (ra + ga - 2.0f * ba);

    float hueRad = std::atan2(bCoord, aCoord);
    h = hueRad * 180.0f / 3.141592653589793f;
    if (h < 0.0f) h += 360.0f;

    // 5. Расчет насыщенности (Chroma) в координатах CIE L*a*b* (совместимо с hctToRgb)
    const float xr = X / 95.047f;
    const float yr = yNorm;
    const float zr = Z / 108.883f;
    const auto fLab = [](float v) -> float {
        return (v > 0.008856f) ? std::cbrt(v) : (7.787f * v + 16.0f / 116.0f);
    };
    const float fx = fLab(xr);
    const float fy = fLab(yr);
    const float fz = fLab(zr);
    const float aStar = 500.0f * (fx - fy);
    const float bStar = 200.0f * (fy - fz);
    c = std::sqrt(aStar * aStar + bStar * bStar);
}

static inline int sRgbToGamma(float val)
{
    val = std::clamp(val, 0.0f, 1.0f);
    const float s = (val <= 0.0031308f) ? (12.92f * val) : (1.055f * std::pow(val, 1.0f / 2.4f) - 0.055f);
    return std::clamp(static_cast<int>(std::round(s * 255.0f)), 0, 255);
}

QColor PaletteExtractor::hctToRgb(float hue, float chroma, float tone)
{
    tone = std::clamp(tone, 0.0f, 100.0f);
    if (tone <= 0.001f) {
        return QColor(0, 0, 0);
    }
    if (tone >= 99.99f) {
        return QColor(255, 255, 255);
    }

    const float Y = (tone > 8.0f)
        ? (std::pow((tone + 16.0f) / 116.0f, 3.0f) * 100.0f)
        : ((tone / 903.3f) * 100.0f);

    // При chroma <= 0.001f цвет строго монохромный/нейтральный с яркостью tone (R == G == B)
    const float neutralLin = std::clamp(Y / 100.0f, 0.0f, 1.0f);
    if (chroma <= 0.001f) {
        const int gray = sRgbToGamma(neutralLin);
        return QColor(gray, gray, gray);
    }

    const float rad = hue * 3.141592653589793f / 180.0f;
    const float cosH = std::cos(rad);
    const float sinH = std::sin(rad);

    // Бинарный поиск (бисекция) по хроме для удержания цвета строго в гамме sRGB
    float lowC = 0.0f;
    float highC = std::max(0.0f, chroma);
    float bestR = neutralLin, bestG = neutralLin, bestB = neutralLin;

    for (int iter = 0; iter < 10; ++iter) {
        const float midC = (lowC + highC) * 0.5f;
        const float aStar = midC * cosH;
        const float bStar = midC * sinH;

        const float fy = (tone + 16.0f) / 116.0f;
        const float fx = fy + aStar / 500.0f;
        const float fz = fy - bStar / 200.0f;

        const float xr = (fx * fx * fx > 0.008856f) ? (fx * fx * fx) : ((fx - 16.0f / 116.0f) / 7.787f);
        const float zr = (fz * fz * fz > 0.008856f) ? (fz * fz * fz) : ((fz - 16.0f / 116.0f) / 7.787f);

        const float X = xr * 95.047f;
        const float Z = zr * 108.883f;

        const float rLin = ( 3.2406f * X - 1.5372f * Y - 0.4986f * Z) / 100.0f;
        const float gLin = (-0.9689f * X + 1.8758f * Y + 0.0415f * Z) / 100.0f;
        const float bLin = ( 0.0557f * X - 0.2040f * Y + 1.0570f * Z) / 100.0f;

        if (rLin >= -0.001f && rLin <= 1.001f &&
            gLin >= -0.001f && gLin <= 1.001f &&
            bLin >= -0.001f && bLin <= 1.001f) {
            bestR = rLin;
            bestG = gLin;
            bestB = bLin;
            lowC = midC;
        } else {
            highC = midC;
        }
    }

    return QColor(sRgbToGamma(bestR), sRgbToGamma(bestG), sRgbToGamma(bestB));
}

M3Palette PaletteExtractor::generatePalette(float hue, float chroma, bool isDark)
{
    M3Palette p;
    // Если насыщенность очень низкая, обложка чёрно-белая/монохромная -> нейтральная палитра
    const bool isMonochrome = (chroma < 8.0f);
    const float tertiaryHue = std::fmod(hue + 60.0f, 360.0f);
    const float effChroma = isMonochrome ? 0.0f : std::clamp(chroma, 24.0f, 64.0f);
    const float secChroma = isMonochrome ? 0.0f : 16.0f;
    // Для темной темы адаптируем насыщенность поверхностей к обложке (Скриншот 5),
    // чтобы фон приобретал глубокий благородный оттенок альбома
    const float surfChroma = isMonochrome ? 0.0f : std::clamp(chroma * 0.22f, 3.5f, 14.0f);
    const float surfStep1 = isMonochrome ? 0.0f : (surfChroma + 1.0f);
    const float surfStep2 = isMonochrome ? 0.0f : (surfChroma + 2.0f);

    if (isDark) {
        // ================== МАТЕРИАЛ 3: ТЁМНАЯ ТЕМА ==================
        // Для монохромной обложки primary — благородный чистый серебристый тон 88
        p.primary = isMonochrome ? hctToRgb(0.0f, 0.0f, 88.0f) : hctToRgb(hue, effChroma, 80.0f);
        p.onPrimary = isMonochrome ? hctToRgb(0.0f, 0.0f, 10.0f) : hctToRgb(hue, effChroma, 15.0f);
        p.primaryContainer = isMonochrome ? hctToRgb(0.0f, 0.0f, 28.0f) : hctToRgb(hue, effChroma * 0.75f, 30.0f);
        p.onPrimaryContainer = isMonochrome ? hctToRgb(0.0f, 0.0f, 92.0f) : hctToRgb(hue, effChroma * 0.5f, 90.0f);

        p.secondary = isMonochrome ? hctToRgb(0.0f, 0.0f, 78.0f) : hctToRgb(hue, secChroma, 80.0f);
        p.secondaryContainer = isMonochrome ? hctToRgb(0.0f, 0.0f, 24.0f) : hctToRgb(hue, secChroma, 30.0f);
        p.onSecondaryContainer = isMonochrome ? hctToRgb(0.0f, 0.0f, 88.0f) : hctToRgb(hue, secChroma, 90.0f);

        p.tertiary = isMonochrome ? hctToRgb(0.0f, 0.0f, 82.0f) : hctToRgb(tertiaryHue, 24.0f, 80.0f);

        // Поверхности: тонированный темный фон (нейтральный тон 6-22)
        p.surface = hctToRgb(hue, surfChroma, 6.0f);
        p.surfaceContainerLow = hctToRgb(hue, surfStep1, 10.0f);
        p.surfaceContainer = hctToRgb(hue, surfStep1, 12.0f);
        p.surfaceContainerHigh = hctToRgb(hue, surfStep2, 16.0f);
        p.surfaceContainerHighest = hctToRgb(hue, surfStep2, 20.0f);

        // Контраст текста (Material 3 Dark Theme):
        // OnSurface: Тон 93 (чёткий высококонтрастный читаемый текст)
        p.onSurface = hctToRgb(hue, surfChroma, 93.0f);
        // OnSurfaceVariant: Тон 80 (читаемый вторичный текст)
        p.onSurfaceVariant = hctToRgb(hue, surfStep2, 80.0f);
        p.outline = hctToRgb(hue, surfStep2, 60.0f);
        p.outlineVariant = hctToRgb(hue, surfStep2, 28.0f);
    } else {
        // ================== МАТЕРИАЛ 3: СВЕТЛАЯ ТЕМА ==================
        p.primary = isMonochrome ? hctToRgb(0.0f, 0.0f, 15.0f) : hctToRgb(hue, effChroma, 40.0f);
        p.onPrimary = QColor(Qt::white);
        p.primaryContainer = isMonochrome ? hctToRgb(0.0f, 0.0f, 88.0f) : hctToRgb(hue, effChroma * 0.75f, 90.0f);
        p.onPrimaryContainer = isMonochrome ? hctToRgb(0.0f, 0.0f, 10.0f) : hctToRgb(hue, effChroma * 0.5f, 10.0f);

        p.secondary = isMonochrome ? hctToRgb(0.0f, 0.0f, 35.0f) : hctToRgb(hue, secChroma, 40.0f);
        p.secondaryContainer = isMonochrome ? hctToRgb(0.0f, 0.0f, 90.0f) : hctToRgb(hue, secChroma, 90.0f);
        p.onSecondaryContainer = isMonochrome ? hctToRgb(0.0f, 0.0f, 15.0f) : hctToRgb(hue, secChroma, 10.0f);

        p.tertiary = isMonochrome ? hctToRgb(0.0f, 0.0f, 25.0f) : hctToRgb(tertiaryHue, 24.0f, 40.0f);

        p.surface = hctToRgb(hue, surfChroma, 98.0f);
        p.surfaceContainerLow = hctToRgb(hue, surfStep1, 96.0f);
        p.surfaceContainer = hctToRgb(hue, surfStep1, 94.0f);
        p.surfaceContainerHigh = hctToRgb(hue, surfStep2, 92.0f);
        p.surfaceContainerHighest = hctToRgb(hue, surfStep2, 90.0f);

        p.onSurface = hctToRgb(hue, surfChroma, 10.0f);
        p.onSurfaceVariant = hctToRgb(hue, surfStep2, 30.0f);
        p.outline = hctToRgb(hue, surfStep2, 50.0f);
        p.outlineVariant = hctToRgb(hue, surfStep2, 80.0f);
    }
    return p;
}

// ================== ФОНОВОЕ ИЗВЛЕЧЕНИЕ ПАЛИТРЫ И КЭШ ==================

class PaletteWorker : public QRunnable
{
public:
    PaletteWorker(const QString &filePath, const QByteArray &data, const QImage &img, const QString &key, PaletteExtractor *extractor)
        : m_filePath(filePath), m_data(data), m_img(img), m_key(key), m_extractor(extractor)
    {
    }

    void run() override
    {
        QImage thumb;
        if (!m_img.isNull()) {
            thumb = m_img.scaled(64, 64, Qt::IgnoreAspectRatio, Qt::FastTransformation).convertToFormat(QImage::Format_RGB32);
        } else if (!m_filePath.isEmpty()) {
            QImageReader reader(m_filePath);
            if (reader.canRead()) {
                const QSize sz = reader.size();
                if (sz.isValid() && (sz.width() > 64 || sz.height() > 64)) {
                    reader.setScaledSize(sz.scaled(64, 64, Qt::KeepAspectRatio));
                }
                const QImage decoded = reader.read();
                if (!decoded.isNull()) {
                    thumb = decoded.scaled(64, 64, Qt::IgnoreAspectRatio, Qt::FastTransformation).convertToFormat(QImage::Format_RGB32);
                }
            }
        } else if (!m_data.isEmpty()) {
            QBuffer buf(const_cast<QByteArray*>(&m_data));
            buf.open(QIODevice::ReadOnly);
            QImageReader reader(&buf);
            if (reader.canRead()) {
                const QSize sz = reader.size();
                if (sz.isValid() && (sz.width() > 64 || sz.height() > 64)) {
                    reader.setScaledSize(sz.scaled(64, 64, Qt::KeepAspectRatio));
                }
                const QImage decoded = reader.read();
                if (!decoded.isNull()) {
                    thumb = decoded.scaled(64, 64, Qt::IgnoreAspectRatio, Qt::FastTransformation).convertToFormat(QImage::Format_RGB32);
                }
            }
        }

        if (thumb.isNull()) {
            QMetaObject::invokeMethod(m_extractor, [extractor = m_extractor, key = m_key]() {
                if (extractor) {
                    extractor->applyExtractedSeed(0.0f, 0.0f, key, false);
                }
            }, Qt::QueuedConnection);
            return;
        }

        float bestHue = 0.0f;
        float bestChroma = 0.0f;
        bool foundColor = false;

        // 36 корзин по оттенку (0..360, по 10 градусов каждая)
        constexpr int kBins = 36;
        std::vector<float> binScores(kBins, 0.0f);
        std::vector<float> binHueSum(kBins, 0.0f);
        std::vector<float> binChromaSum(kBins, 0.0f);
        std::vector<int> binCounts(kBins, 0);

        int colorfulPixels = 0;

        for (int y = 0; y < thumb.height(); ++y) {
            const auto *line = reinterpret_cast<const QRgb*>(thumb.constScanLine(y));
            for (int x = 0; x < thumb.width(); ++x) {
                const QRgb pixel = line[x];
                const float r = qRed(pixel) / 255.0f;
                const float g = qGreen(pixel) / 255.0f;
                const float b = qBlue(pixel) / 255.0f;

                float h = 0.0f, c = 0.0f, t = 0.0f;
                PaletteExtractor::rgbToHct(r, g, b, h, c, t);

                // Игнорируем пиксели без выраженного цвета (хрома < 6),
                // а также экстремально тёмные (тон < 6) и пересвеченные (тон > 96)
                if (c < 6.0f || t < 6.0f || t > 96.0f) {
                    continue;
                }

                int bin = static_cast<int>(h / 10.0f) % kBins;
                if (bin < 0) bin += kBins;

                // Оценка по популярности и хроме
                const float weight = std::min(1.0f, c / 48.0f);
                binScores[bin] += weight;
                binHueSum[bin] += h * weight;
                binChromaSum[bin] += c * weight;
                binCounts[bin]++;
                colorfulPixels++;
            }
        }

        // Если красочных пикселей достаточно много (не монохромная/чёрно-белая обложка).
        // Анализируем гистограмму оттенков со сглаживанием соседних корзин (циклическая свёртка 10° корзин),
        // чтобы родственные оттенки естественно усиливали друг друга.
        if (colorfulPixels >= 48) {
            std::vector<float> smoothedScores(kBins, 0.0f);
            for (int b = 0; b < kBins; ++b) {
                const int prev = (b - 1 + kBins) % kBins;
                const int next = (b + 1) % kBins;
                smoothedScores[b] = 0.25f * binScores[prev] + 0.5f * binScores[b] + 0.25f * binScores[next];
            }

            int bestBin = -1;
            float maxScore = -1.0f;
            for (int b = 0; b < kBins; ++b) {
                if (smoothedScores[b] > maxScore) {
                    maxScore = smoothedScores[b];
                    bestBin = b;
                }
            }

            if (bestBin >= 0 && binScores[bestBin] > 0.0f && binCounts[bestBin] >= 12) {
                const float candHue = binHueSum[bestBin] / binScores[bestBin];
                const float candChroma = binChromaSum[bestBin] / binScores[bestBin];
                if (candChroma >= 10.0f) {
                    bestHue = candHue;
                    bestChroma = candChroma;
                    foundColor = true;
                }
            }
        }

        // Обновляем состояние на главном потоке:
        QMetaObject::invokeMethod(m_extractor, [extractor = m_extractor, key = m_key, bestHue, bestChroma, foundColor]() {
            if (extractor) {
                extractor->applyExtractedSeed(bestHue, bestChroma, key, foundColor);
            }
        }, Qt::QueuedConnection);
    }

private:
    QString m_filePath;
    QByteArray m_data;
    QImage m_img;
    QString m_key;
    PaletteExtractor *m_extractor;
};

void PaletteExtractor::applyExtractedSeed(float hue, float chroma, const QString &key, bool foundColor)
{
    if (foundColor && chroma >= 10.0f) {
        m_hue = hue;
        m_chroma = chroma;
    } else {
        // На обложке нет выраженного цветового тона (чёрная обложка альбома Donda, ч/б фото и т.п.)
        // Используем чистую монохромную палитру без добавления паразитных цветов
        m_hue = 0.0f;
        m_chroma = 0.0f;
    }

    if (!key.isEmpty()) {
        QMutexLocker locker(&m_cacheMutex);
        m_seedCache.insert(key, qMakePair(m_hue, m_chroma));
    }

    const M3Palette target = generatePalette(m_hue, m_chroma, m_effectiveIsDark);
    applyPaletteAnimated(target, false);
}

void PaletteExtractor::extractFromUrl(const QString &urlOrPath)
{
    if (urlOrPath.isEmpty() || !m_dynamicColors) {
        m_lastExtractedUrl.clear();
        resetToDefault();
        return;
    }

    if (urlOrPath == m_lastExtractedUrl && (m_anim.state() == QAbstractAnimation::Running || m_current == m_toPalette)) {
        return;
    }
    m_lastExtractedUrl = urlOrPath;

    const QString cacheKey = urlOrPath;
    {
        QMutexLocker locker(&m_cacheMutex);
        if (m_seedCache.contains(cacheKey)) {
            const auto pair = m_seedCache.value(cacheKey);
            m_hue = pair.first;
            m_chroma = pair.second;
            const M3Palette target = generatePalette(m_hue, m_chroma, m_effectiveIsDark);
            applyPaletteAnimated(target, false);
            return;
        }
    }

    // Обработка Data URL
    if (urlOrPath.startsWith(QStringLiteral("data:"))) {
        const int commaIdx = urlOrPath.indexOf(QLatin1Char(','));
        if (commaIdx >= 0) {
            const QByteArray b64 = urlOrPath.mid(commaIdx + 1).toLatin1();
            extractFromData(QByteArray::fromBase64(b64));
            return;
        }
    }

    QString localPath = urlOrPath;
    if (urlOrPath.startsWith(QStringLiteral("file:///"))) {
        localPath = QUrl(urlOrPath).toLocalFile();
    } else if (urlOrPath.startsWith(QStringLiteral("image://covers/"))) {
        QString cleanId = QUrl::fromPercentEncoding(urlOrPath.mid(15).toUtf8());
        if (cleanId.startsWith(QLatin1Char('/')) && cleanId.length() > 2 && cleanId.at(2) == QLatin1Char(':')) {
            cleanId.remove(0, 1);
        }
        localPath = cleanId;
    }

    // Если передан только хэш или имя файла без пути — ищем в папках кэша обложек
    if (!QFileInfo::exists(localPath) || QFileInfo(localPath).size() == 0) {
        QStringList candidateDirs;
        if (!s_customCoverCacheDir.isEmpty()) {
            candidateDirs.append(s_customCoverCacheDir);
        }
        if (!m_customCoverCacheDir.isEmpty() && !candidateDirs.contains(m_customCoverCacheDir)) {
            candidateDirs.append(m_customCoverCacheDir);
        }
        candidateDirs.append(QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)).filePath(QStringLiteral("covers")));
        candidateDirs.append(QDir(QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)).filePath(QStringLiteral("covers")));

        for (const QString &dirPath : candidateDirs) {
            const QString fromCache = QDir(dirPath).filePath(localPath);
            if (QFileInfo::exists(fromCache) && QFileInfo(fromCache).size() > 0) {
                localPath = fromCache;
                break;
            }
            if (!localPath.endsWith(QStringLiteral(".jpg"), Qt::CaseInsensitive)) {
                const QString withJpg = fromCache + QStringLiteral(".jpg");
                if (QFileInfo::exists(withJpg) && QFileInfo(withJpg).size() > 0) {
                    localPath = withJpg;
                    break;
                }
            }
        }
    }

    // Фоновая загрузка и анализ в пуле потоков - главный поток UI не блокируется ни на 1 мс
    auto *worker = new PaletteWorker(localPath, QByteArray(), QImage(), cacheKey, this);
    QThreadPool::globalInstance()->start(worker);
}

void PaletteExtractor::extractFromData(const QByteArray &data)
{
    if (data.isEmpty() || !m_dynamicColors) {
        m_lastExtractedUrl.clear();
        resetToDefault();
        return;
    }

    const QString cacheKey = QString::fromLatin1(QCryptographicHash::hash(data, QCryptographicHash::Sha1).toHex());
    {
        QMutexLocker locker(&m_cacheMutex);
        if (m_seedCache.contains(cacheKey)) {
            const auto pair = m_seedCache.value(cacheKey);
            m_hue = pair.first;
            m_chroma = pair.second;
            const M3Palette target = generatePalette(m_hue, m_chroma, m_effectiveIsDark);
            applyPaletteAnimated(target, false);
            return;
        }
    }

    auto *worker = new PaletteWorker(QString(), data, QImage(), cacheKey, this);
    QThreadPool::globalInstance()->start(worker);
}

void PaletteExtractor::extractFromImage(const QImage &image, const QString &cacheKey)
{
    if (image.isNull() || !m_dynamicColors) {
        m_lastExtractedUrl.clear();
        resetToDefault();
        return;
    }

    auto *worker = new PaletteWorker(QString(), QByteArray(), image, cacheKey, this);
    QThreadPool::globalInstance()->start(worker);
}
