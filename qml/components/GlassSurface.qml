import QtQuick
import QtQuick.Effects
import MusicPlayer

Rectangle {
    id: root
    property color surfaceColor: Theme.surfaceContainer
    property bool glassEnabled: Theme.liquidGlass
    radius: Theme.radiusCard
    color: glassEnabled ? "transparent" : surfaceColor
    border.width: 1
    border.color: glassEnabled ? Theme.glassBorder : Theme.outlineVariant

    // Захватываем только декоративный фон, без содержимого панелей и рекурсивных текстур.
    ShaderEffectSource {
        id: backdropTexture
        visible: false
        sourceItem: root.glassEnabled ? Theme.backdropItem : null
        sourceRect: {
            if (!Theme.backdropItem) return Qt.rect(0, 0, root.width, root.height);
            const point = root.mapToItem(Theme.backdropItem, 0, 0);
            return Qt.rect(point.x, point.y, root.width, root.height);
        }
        textureSize: Qt.size(Math.max(1, root.width / 2), Math.max(1, root.height / 2))
        live: root.visible && root.glassEnabled
        hideSource: false
    }
    Rectangle {
        id: roundedMask
        anchors.fill: parent
        radius: root.radius
        visible: false
        layer.enabled: root.glassEnabled
        color: "white"
    }
    MultiEffect {
        anchors.fill: parent
        z: -1
        visible: root.glassEnabled && Theme.backdropItem !== null
        source: backdropTexture
        blurEnabled: root.glassEnabled
        blur: 0.8
        blurMax: 48
        autoPaddingEnabled: false
        maskEnabled: root.glassEnabled
        maskSource: roundedMask
    }
    Rectangle {
        anchors.fill: parent
        z: -1
        radius: root.radius
        visible: root.glassEnabled
        color: Theme.alpha(root.surfaceColor, AppearanceSettings.glassOpacity)
        border.width: 1
        border.color: Theme.glassBorder
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        z: -1
        radius: Math.max(0, root.radius - 1)
        visible: root.glassEnabled
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(1, 1, 1, Theme.isDark ? 0.075 : 0.38) }
            GradientStop { position: 0.48; color: "transparent" }
            GradientStop { position: 1; color: Theme.alpha(Theme.secondary, 0.035) }
        }
    }
}
