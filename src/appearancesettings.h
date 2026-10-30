#pragma once

#include <QObject>
#include <QColor>
#include <QString>
#include <QSettings>
#include <QtQml/qqmlregistration.h>

/**
 * @brief Класс управления настройками внешнего вида плеера:
 * визуальные стили (Liquid Glass, Material, Минимализм),
 * палитры оформления (Розовый, Нежно-розовый, Лаванда, Океан, Мята),
 * прозрачность стекла, анимации и раздельные цвета светлого/тёмного фона.
 */
class AppearanceSettings : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QString visualStyle READ visualStyle WRITE setVisualStyle NOTIFY changed)
    Q_PROPERTY(QString preset READ preset NOTIFY changed)
    Q_PROPERTY(QColor accent READ accent WRITE setAccent NOTIFY changed)
    Q_PROPERTY(QColor companion READ companion WRITE setCompanion NOTIFY changed)
    Q_PROPERTY(QColor darkBackground READ darkBackground WRITE setDarkBackground NOTIFY changed)
    Q_PROPERTY(QColor lightBackground READ lightBackground WRITE setLightBackground NOTIFY changed)
    Q_PROPERTY(double glassOpacity READ glassOpacity WRITE setGlassOpacity NOTIFY changed)
    Q_PROPERTY(bool animationsEnabled READ animationsEnabled WRITE setAnimationsEnabled NOTIFY changed)
    Q_PROPERTY(bool ambientMotion READ ambientMotion WRITE setAmbientMotion NOTIFY changed)
    Q_PROPERTY(double animationSpeed READ animationSpeed WRITE setAnimationSpeed NOTIFY changed)
    Q_PROPERTY(bool wordByWordKaraoke READ wordByWordKaraoke WRITE setWordByWordKaraoke NOTIFY changed)

public:
    explicit AppearanceSettings(QObject *parent = nullptr);
    ~AppearanceSettings() override = default;

    QString visualStyle() const { return m_visualStyle; }
    void setVisualStyle(const QString &style);

    QString preset() const { return m_preset; }

    QColor accent() const { return m_accent; }
    void setAccent(const QColor &c);

    QColor companion() const { return m_companion; }
    void setCompanion(const QColor &c);

    QColor darkBackground() const { return m_darkBackground; }
    void setDarkBackground(const QColor &c);

    QColor lightBackground() const { return m_lightBackground; }
    void setLightBackground(const QColor &c);

    double glassOpacity() const { return m_glassOpacity; }
    void setGlassOpacity(double val);

    bool animationsEnabled() const { return m_animationsEnabled; }
    void setAnimationsEnabled(bool enabled);

    bool ambientMotion() const { return m_ambientMotion; }
    void setAmbientMotion(bool enabled);

    double animationSpeed() const { return m_animationSpeed; }
    void setAnimationSpeed(double val);

    bool wordByWordKaraoke() const { return m_wordByWordKaraoke; }
    void setWordByWordKaraoke(bool enabled);

    Q_INVOKABLE void applyPreset(const QString &name);
    Q_INVOKABLE void reset();
    Q_INVOKABLE void save();

signals:
    void changed();

private:
    void load();

    QString m_visualStyle{QStringLiteral("liquid")};
    QString m_preset{QStringLiteral("rose")};
    QColor m_accent{QStringLiteral("#F39BC2")};
    QColor m_companion{QStringLiteral("#CBB7F5")};
    QColor m_darkBackground{QStringLiteral("#17101D")};
    QColor m_lightBackground{QStringLiteral("#FFF3F8")};
    double m_glassOpacity{0.78};
    bool m_animationsEnabled{true};
    bool m_ambientMotion{true};
    double m_animationSpeed{1.0};
    bool m_wordByWordKaraoke{true};
};
