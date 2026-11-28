import QtQuick
import MusicPlayer

// Обёртка над единым компонентом GlassPanel для меню, диалогов, тостов и карточек (без дублирования стекла)
Item {
    id: root
    property color surfaceColor: Theme.surfaceContainer
    property bool glassEnabled: Theme.liquidGlass
    property bool elevationShadow: false
    property color dynamicTint: "transparent"
    property real radius: Theme.radiusCard
    property bool refraction: elevationShadow
    property bool live: true

    GlassPanel {
        anchors.fill: parent
        cornerRadius: root.radius
        glassEnabled: root.glassEnabled
        elevationShadow: root.elevationShadow
        refraction: root.refraction
        live: root.live
        tint: {
            const baseTint = root.elevationShadow
                ? Theme.alpha(Theme.isDark ? Qt.rgba(0.06, 0.06, 0.09, 1) : Qt.rgba(0.98, 0.98, 0.99, 1), Theme.isDark ? 0.44 : 0.56)
                : Theme.glassTint;
            if (root.dynamicTint !== "transparent" && root.dynamicTint.a > 0) {
                return Theme.alpha(Theme.mix(Qt.rgba(baseTint.r, baseTint.g, baseTint.b, 1), root.dynamicTint, 0.25), baseTint.a);
            }
            return baseTint;
        }
        fallbackTint: root.glassEnabled ? Theme.glassFallbackTint : root.surfaceColor
    }
}
