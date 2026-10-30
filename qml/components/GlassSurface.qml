import QtQuick
import QtQuick.Effects
import MusicPlayer

// Стеклянная поверхность в стиле Liquid Glass / Frosted Glass
// Референсы BitChord: LiquidGlass.kt (Highlight, DARK_BAR_OPACITY = 0.09f, backdrop blur, elevation shadow)
Rectangle {
    id: root
    property color surfaceColor: Theme.surfaceContainer
    property bool glassEnabled: Theme.liquidGlass
    property bool elevationShadow: false
    property color dynamicTint: "transparent"

    radius: Theme.radiusCard
    color: glassEnabled ? "transparent" : surfaceColor
    border.width: 1
    border.color: glassEnabled ? Theme.glassBorder : Theme.outlineVariant

    // 0. Мягкая диффузная тень для парящих стеклянных панелей (elevation shadow)
    Rectangle {
        id: dropShadowPrimary
        anchors.fill: parent
        anchors.topMargin: 4
        anchors.bottomMargin: -6
        anchors.leftMargin: 2
        anchors.rightMargin: 2
        z: -3
        radius: root.radius + 3
        visible: root.elevationShadow && root.visible
        color: Qt.rgba(0, 0, 0, Theme.isDark ? 0.38 : 0.12)
        opacity: root.elevationShadow ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
    }

    // Дополнительный рассеянный контур тени для глубины в темной теме
    Rectangle {
        id: dropShadowAmbient
        anchors.fill: parent
        anchors.topMargin: 8
        anchors.bottomMargin: -12
        anchors.leftMargin: 6
        anchors.rightMargin: 6
        z: -4
        radius: root.radius + 6
        visible: root.elevationShadow && root.visible && Theme.isDark
        color: Qt.rgba(0, 0, 0, 0.22)
    }

    // 1. Захватываем только декоративный фон, без содержимого панелей и рекурсивных текстур.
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

    // 2. Аппаратное размытие фона (Frosted Glass Blur)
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

    // 3. Полупрозрачная тонированная основа стекла (surface tint + dynamic aura)
    Rectangle {
        id: glassTintBase
        anchors.fill: parent
        z: -1
        radius: root.radius
        visible: root.glassEnabled
        color: Theme.alpha(root.surfaceColor, AppearanceSettings.glassOpacity)
        border.width: 1
        border.color: Theme.glassBorder

        // Легкая белесая матовость в темной теме (sheen), референс BitChord: DARK_BAR_OPACITY = 0.09f
        Rectangle {
            anchors.fill: parent
            radius: root.radius
            visible: Theme.isDark
            color: Qt.rgba(1, 1, 1, 0.055)
        }

        // Динамический оттенок текущей обложки альбома (wash tint)
        Rectangle {
            anchors.fill: parent
            radius: root.radius
            visible: root.dynamicTint !== "transparent" && root.dynamicTint !== Qt.rgba(0,0,0,0)
            color: Qt.rgba(root.dynamicTint.r, root.dynamicTint.g, root.dynamicTint.b, 0.08)
        }
    }

    // 4. Спекулярный оптический блик по верхнему краю (референс Highlight.Default в BitChord)
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        z: -1
        radius: Math.max(0, root.radius - 1)
        visible: root.glassEnabled
        gradient: Gradient {
            // Верхняя фаска ловит свет (стеклянный край)
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, Theme.isDark ? 0.16 : 0.42) }
            GradientStop { position: 0.08; color: Qt.rgba(1, 1, 1, Theme.isDark ? 0.04 : 0.12) }
            GradientStop { position: 0.50; color: "transparent" }
            GradientStop { position: 1.0; color: Theme.alpha(Theme.secondary, Theme.isDark ? 0.025 : 0.06) }
        }
    }
}
