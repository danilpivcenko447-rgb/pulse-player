import QtQuick
import MusicPlayer

import QtQuick
import MusicPlayer

// Стеклянная поверхность в аутентичном стиле Liquid Glass / Frosted Glass
// Гарантирует идеальное скругление углов, спекулярный световой градиент и тонкое отражение акцента обложки
Rectangle {
    id: root
    property color surfaceColor: Theme.surfaceContainer
    property bool glassEnabled: Theme.liquidGlass
    property bool elevationShadow: false
    property color dynamicTint: "transparent"

    radius: Theme.radiusCard
    clip: true

    color: {
        if (!glassEnabled) return surfaceColor;
        const opacity = AppearanceSettings.glassOpacity;
        if (Theme.isDark) {
            // В тёмной теме подложка стекла глубокая тёмная (#111116) с тонким акцентным дыханием текущего альбома
            const darkBase = Qt.rgba(17/255, 17/255, 22/255, 1.0);
            const activeTint = (dynamicTint !== "transparent" && dynamicTint.a > 0)
                ? dynamicTint
                : (Theme.primary && Theme.primary.a > 0 ? Theme.primary : surfaceColor);
            const tinted = Theme.mix(darkBase, activeTint, 0.08);
            return Theme.alpha(tinted, opacity);
        }
        if (dynamicTint !== "transparent" && dynamicTint.a > 0) {
            const blended = Theme.mix(surfaceColor, dynamicTint, 0.14);
            return Theme.alpha(blended, opacity);
        }
        return Theme.alpha(surfaceColor, opacity);
    }

    border.width: 1
    border.color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.12) : Qt.rgba(0, 0, 0, 0.10)

    Behavior on color { ColorAnimation { duration: Theme.animFast } }
    Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

    // Мягкая внешняя тень глубины при elevationShadow: true (для всплывающих меню, тостов и панелей)
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 2
        anchors.bottomMargin: 0
        anchors.leftMargin: 0
        anchors.rightMargin: 0
        radius: root.radius
        color: Theme.isDark ? Qt.rgba(0, 0, 0, 0.35) : Qt.rgba(0, 0, 0, 0.10)
        z: -1
        visible: root.elevationShadow
    }

    // Внутренний аккуратный световой контур стекла (Glass bevel / rim reflection)
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, root.radius - 1)
        color: "transparent"
        border.width: 1
        border.color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.07) : Qt.rgba(255, 255, 255, 0.35)
        visible: root.glassEnabled
        z: 0
    }

    // Тонкий внутренний оттенок акцента темы (Subtle ambient light glow)
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, root.radius - 1)
        color: "transparent"
        border.width: 1
        border.color: Theme.alpha(Theme.primary, Theme.isDark ? 0.08 : 0.12)
        visible: root.glassEnabled && Theme.liquidGlass
        z: 1
    }

    // Мягкий спекулярный градиент отражения сверху вниз (Glass reflection sheen)
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, root.radius - 1)
        color: "transparent"
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.09) : Qt.rgba(255, 255, 255, 0.28) }
            GradientStop { position: 0.12; color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.02) : Qt.rgba(255, 255, 255, 0.08) }
            GradientStop { position: 0.35; color: "transparent" }
            GradientStop { position: 0.90; color: "transparent" }
            GradientStop { position: 1.0; color: Theme.isDark ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(0, 0, 0, 0.03) }
        }
        visible: root.glassEnabled
        z: 2
    }
}
