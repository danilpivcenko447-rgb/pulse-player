#pragma once

#include <QObject>
#include <QColor>
#include <QImage>
#include <QByteArray>
#include <QString>
#include <QHash>
#include <QMutex>
#include <QVariantAnimation>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

/**
 * @brief Структура набора цветов тональной палитры Material 3.
 */
struct M3Palette {
    QColor primary;
    QColor onPrimary;
    QColor primaryContainer;
    QColor onPrimaryContainer;

    QColor secondary;
    QColor secondaryContainer;
    QColor onSecondaryContainer;

    QColor tertiary;

    QColor surface;
    QColor surfaceContainerLow;
    QColor surfaceContainer;
    QColor surfaceContainerHigh;
    QColor surfaceContainerHighest;

    QColor onSurface;
    QColor onSurfaceVariant;
    QColor outline;
    QColor outlineVariant;

    bool operator==(const M3Palette &other) const {
        return primary == other.primary &&
               surface == other.surface &&
               secondary == other.secondary &&
               primaryContainer == other.primaryContainer &&
               tertiary == other.tertiary;
    }
    bool operator!=(const M3Palette &other) const {
        return !(*this == other);
    }

    static M3Palette interpolate(const M3Palette &from, const M3Palette &to, float progress);
};

/**
 * @brief Класс PaletteExtractor извлекает доминантный оттенок из обложки альбома
 * с использованием колориметрической модели HCT (CAM16 + CIE L*)
 * и рассчитывает тональные палитры Material 3 для светлой и тёмной тем.
 * Обработка обложки происходит в фоновом потоке с кэшированием по хэшу.
 */
class PaletteExtractor : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // Режим темы: "dark", "light" или "system"
    Q_PROPERTY(QString themeMode READ themeMode WRITE setThemeMode NOTIFY themeModeChanged)
    // Включена ли динамическая адаптация палитры под обложку альбома
    Q_PROPERTY(bool dynamicColors READ dynamicColors WRITE setDynamicColors NOTIFY dynamicColorsChanged)
    // Итоговое состояние: активна ли тёмная тема
    Q_PROPERTY(bool effectiveIsDark READ effectiveIsDark NOTIFY effectiveIsDarkChanged)
    // Тёмная ли системная тема Windows
    Q_PROPERTY(bool systemIsDark READ systemIsDark NOTIFY systemIsDarkChanged)

    // Доминантные параметры исходного цвета (Seed)
    Q_PROPERTY(float dominantHue READ dominantHue NOTIFY paletteChanged)
    Q_PROPERTY(float dominantChroma READ dominantChroma NOTIFY paletteChanged)

    // Роли цветов Material 3
    Q_PROPERTY(QColor primary READ primary NOTIFY paletteChanged)
    Q_PROPERTY(QColor onPrimary READ onPrimary NOTIFY paletteChanged)
    Q_PROPERTY(QColor primaryContainer READ primaryContainer NOTIFY paletteChanged)
    Q_PROPERTY(QColor onPrimaryContainer READ onPrimaryContainer NOTIFY paletteChanged)

    Q_PROPERTY(QColor secondary READ secondary NOTIFY paletteChanged)
    Q_PROPERTY(QColor secondaryContainer READ secondaryContainer NOTIFY paletteChanged)
    Q_PROPERTY(QColor onSecondaryContainer READ onSecondaryContainer NOTIFY paletteChanged)

    Q_PROPERTY(QColor tertiary READ tertiary NOTIFY paletteChanged)

    Q_PROPERTY(QColor surface READ surface NOTIFY paletteChanged)
    Q_PROPERTY(QColor surfaceContainerLow READ surfaceContainerLow NOTIFY paletteChanged)
    Q_PROPERTY(QColor surfaceContainer READ surfaceContainer NOTIFY paletteChanged)
    Q_PROPERTY(QColor surfaceContainerHigh READ surfaceContainerHigh NOTIFY paletteChanged)
    Q_PROPERTY(QColor surfaceContainerHighest READ surfaceContainerHighest NOTIFY paletteChanged)

    Q_PROPERTY(QColor onSurface READ onSurface NOTIFY paletteChanged)
    Q_PROPERTY(QColor onSurfaceVariant READ onSurfaceVariant NOTIFY paletteChanged)
    Q_PROPERTY(QColor outline READ outline NOTIFY paletteChanged)
    Q_PROPERTY(QColor outlineVariant READ outlineVariant NOTIFY paletteChanged)

public:
    static PaletteExtractor *instance();
    static PaletteExtractor *create(QQmlEngine *engine = nullptr, QJSEngine *scriptEngine = nullptr);

    explicit PaletteExtractor(QObject *parent = nullptr);
    ~PaletteExtractor() override;

    QString themeMode() const { return m_themeMode; }
    bool dynamicColors() const { return m_dynamicColors; }
    bool effectiveIsDark() const { return m_effectiveIsDark; }
    bool systemIsDark() const { return m_systemIsDark; }

    float dominantHue() const { return m_hue; }
    float dominantChroma() const { return m_chroma; }

    QColor primary() const { return m_current.primary; }
    QColor onPrimary() const { return m_current.onPrimary; }
    QColor primaryContainer() const { return m_current.primaryContainer; }
    QColor onPrimaryContainer() const { return m_current.onPrimaryContainer; }

    QColor secondary() const { return m_current.secondary; }
    QColor secondaryContainer() const { return m_current.secondaryContainer; }
    QColor onSecondaryContainer() const { return m_current.onSecondaryContainer; }

    QColor tertiary() const { return m_current.tertiary; }

    QColor surface() const { return m_current.surface; }
    QColor surfaceContainerLow() const { return m_current.surfaceContainerLow; }
    QColor surfaceContainer() const { return m_current.surfaceContainer; }
    QColor surfaceContainerHigh() const { return m_current.surfaceContainerHigh; }
    QColor surfaceContainerHighest() const { return m_current.surfaceContainerHighest; }

    QColor onSurface() const { return m_current.onSurface; }
    QColor onSurfaceVariant() const { return m_current.onSurfaceVariant; }
    QColor outline() const { return m_current.outline; }
    QColor outlineVariant() const { return m_current.outlineVariant; }

    void setThemeMode(const QString &mode);
    void setDynamicColors(bool enabled);
    void setCoverCacheDirectory(const QString &dir) {
        m_customCoverCacheDir = dir;
        s_customCoverCacheDir = dir;
    }

    // Извлечение палитры
    Q_INVOKABLE void extractFromImage(const QImage &image, const QString &cacheKey = QString());
    Q_INVOKABLE void extractFromData(const QByteArray &data);
    Q_INVOKABLE void extractFromUrl(const QString &urlOrPath);
    Q_INVOKABLE void resetToDefault();

    // HCT Color Space Utilities (CAM16 Hue & Chroma + CIE L* Tone)
    static void rgbToHct(float r, float g, float b, float &h, float &c, float &t);
    static QColor hctToRgb(float hue, float chroma, float tone);

    // Генерация полной палитры M3 по параметрам Seed
    static M3Palette generatePalette(float hue, float chroma, bool isDark);

signals:
    void themeModeChanged();
    void dynamicColorsChanged();
    void effectiveIsDarkChanged();
    void systemIsDarkChanged();
    void paletteChanged();

private slots:
    void onSystemThemeChanged();
    void onAnimationValueChanged(const QVariant &value);

private:
    friend class PaletteWorker;

    void updateEffectiveTheme();
    void applyPaletteAnimated(const M3Palette &target, bool immediate = false);
    void applyExtractedSeed(float hue, float chroma, const QString &key, bool foundColor);

    static PaletteExtractor *s_instance;
    static QString s_customCoverCacheDir;

    QString m_themeMode{QStringLiteral("dark")}; // "dark", "light", "system"
    bool m_dynamicColors{true};
    bool m_effectiveIsDark{true};
    bool m_systemIsDark{true};

    // Параметры исходного цвета (по умолчанию фиолетовый PixelPlayer)
    float m_hue{280.0f};
    float m_chroma{48.0f};

    M3Palette m_current;
    M3Palette m_fromPalette;
    M3Palette m_toPalette;
    QVariantAnimation m_anim;

    QMutex m_cacheMutex;
    QHash<QString, QPair<float, float>> m_seedCache; // cacheKey -> (hue, chroma)
    QString m_customCoverCacheDir;
    QString m_lastExtractedUrl;
};

