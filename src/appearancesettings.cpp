#include "appearancesettings.h"
#include <algorithm>

AppearanceSettings::AppearanceSettings(QObject *parent)
    : QObject(parent)
{
    load();
}

void AppearanceSettings::load()
{
    QSettings s;
    m_visualStyle = s.value(QStringLiteral("appearance/style"), QStringLiteral("liquid")).toString();
    m_preset = s.value(QStringLiteral("appearance/preset"), QStringLiteral("graphite")).toString();
    m_accent = QColor::fromString(s.value(QStringLiteral("appearance/accent"), QStringLiteral("#B8C4D8")).toString());
    m_companion = QColor::fromString(s.value(QStringLiteral("appearance/companion"), QStringLiteral("#8E9BB0")).toString());
    m_darkBackground = QColor::fromString(s.value(QStringLiteral("appearance/darkBackground"), QStringLiteral("#121316")).toString());
    m_lightBackground = QColor::fromString(s.value(QStringLiteral("appearance/lightBackground"), QStringLiteral("#F4F5F8")).toString());
    m_animationsEnabled = s.value(QStringLiteral("appearance/animations"), true).toBool();
    m_ambientMotion = s.value(QStringLiteral("appearance/motion"), true).toBool();
    // Фиксированная оптимальная плотность стекла (ползунок прозрачности убран из UI)
    m_glassOpacity = 0.82;
    m_animationSpeed = s.value(QStringLiteral("appearance/speed"), 1.0).toDouble();
}

void AppearanceSettings::save()
{
    QSettings s;
    s.setValue(QStringLiteral("appearance/style"), m_visualStyle);
    s.setValue(QStringLiteral("appearance/preset"), m_preset);
    s.setValue(QStringLiteral("appearance/accent"), m_accent.name(QColor::HexRgb).toUpper());
    s.setValue(QStringLiteral("appearance/companion"), m_companion.name(QColor::HexRgb).toUpper());
    s.setValue(QStringLiteral("appearance/darkBackground"), m_darkBackground.name(QColor::HexRgb).toUpper());
    s.setValue(QStringLiteral("appearance/lightBackground"), m_lightBackground.name(QColor::HexRgb).toUpper());
    s.setValue(QStringLiteral("appearance/animations"), m_animationsEnabled);
    s.setValue(QStringLiteral("appearance/motion"), m_ambientMotion);
    s.setValue(QStringLiteral("appearance/opacity"), m_glassOpacity);
    s.setValue(QStringLiteral("appearance/speed"), m_animationSpeed);
}

void AppearanceSettings::setVisualStyle(const QString &style)
{
    if (m_visualStyle != style) {
        m_visualStyle = style;
        save();
        emit changed();
    }
}

void AppearanceSettings::setAccent(const QColor &c)
{
    if (m_accent != c) {
        m_accent = c;
        m_preset = QStringLiteral("custom");
        save();
        emit changed();
    }
}

void AppearanceSettings::setCompanion(const QColor &c)
{
    if (m_companion != c) {
        m_companion = c;
        m_preset = QStringLiteral("custom");
        save();
        emit changed();
    }
}

void AppearanceSettings::setDarkBackground(const QColor &c)
{
    if (m_darkBackground != c) {
        m_darkBackground = c;
        m_preset = QStringLiteral("custom");
        save();
        emit changed();
    }
}

void AppearanceSettings::setLightBackground(const QColor &c)
{
    if (m_lightBackground != c) {
        m_lightBackground = c;
        m_preset = QStringLiteral("custom");
        save();
        emit changed();
    }
}

void AppearanceSettings::setGlassOpacity(double val)
{
    val = std::clamp(val, 0.60, 0.98);
    if (!qFuzzyCompare(m_glassOpacity, val)) {
        m_glassOpacity = val;
        save();
        emit changed();
    }
}

void AppearanceSettings::setAnimationsEnabled(bool enabled)
{
    if (m_animationsEnabled != enabled) {
        m_animationsEnabled = enabled;
        save();
        emit changed();
    }
}

void AppearanceSettings::setAmbientMotion(bool enabled)
{
    if (m_ambientMotion != enabled) {
        m_ambientMotion = enabled;
        save();
        emit changed();
    }
}

void AppearanceSettings::setAnimationSpeed(double val)
{
    val = std::clamp(val, 0.5, 1.5);
    if (!qFuzzyCompare(m_animationSpeed, val)) {
        m_animationSpeed = val;
        save();
        emit changed();
    }
}

void AppearanceSettings::applyPreset(const QString &name)
{
    m_preset = name;
    if (name == QLatin1String("rose")) {
        m_accent = QColor(QStringLiteral("#F39BC2"));
        m_companion = QColor(QStringLiteral("#CBB7F5"));
        m_darkBackground = QColor(QStringLiteral("#17101D"));
        m_lightBackground = QColor(QStringLiteral("#FFF3F8"));
    } else if (name == QLatin1String("blush")) {
        m_accent = QColor(QStringLiteral("#F5BFD6"));
        m_companion = QColor(QStringLiteral("#E7D6F5"));
        m_darkBackground = QColor(QStringLiteral("#20151D"));
        m_lightBackground = QColor(QStringLiteral("#FFF6FA"));
    } else if (name == QLatin1String("lavender")) {
        m_accent = QColor(QStringLiteral("#BCA9FF"));
        m_companion = QColor(QStringLiteral("#F0AED2"));
        m_darkBackground = QColor(QStringLiteral("#131020"));
        m_lightBackground = QColor(QStringLiteral("#F6F2FF"));
    } else if (name == QLatin1String("ocean")) {
        m_accent = QColor(QStringLiteral("#85CEE8"));
        m_companion = QColor(QStringLiteral("#A8B9F6"));
        m_darkBackground = QColor(QStringLiteral("#0D1B25"));
        m_lightBackground = QColor(QStringLiteral("#F0FAFF"));
    } else if (name == QLatin1String("mint")) {
        m_accent = QColor(QStringLiteral("#9BD9C1"));
        m_companion = QColor(QStringLiteral("#C2D9EE"));
        m_darkBackground = QColor(QStringLiteral("#101D1B"));
        m_lightBackground = QColor(QStringLiteral("#F0FCF7"));
    }
    save();
    emit changed();
}

void AppearanceSettings::reset()
{
    m_visualStyle = QStringLiteral("liquid");
    m_glassOpacity = 0.82;
    m_animationsEnabled = true;
    m_ambientMotion = true;
    m_animationSpeed = 1.0;
    m_wordByWordKaraoke = true;
    applyPreset(QStringLiteral("rose"));
}

void AppearanceSettings::setWordByWordKaraoke(bool enabled)
{
    if (m_wordByWordKaraoke != enabled) {
        m_wordByWordKaraoke = enabled;
        save();
        emit changed();
    }
}
