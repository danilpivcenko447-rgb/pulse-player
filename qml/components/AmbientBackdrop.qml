import QtQuick
import QtQuick.Effects
import MusicPlayer

Item {
    id: root
    clip: true

    property var player: null
    readonly property bool isMinimized: !!(player && player.windowMinimized)

    // 0. Непрозрачная подложка окна (исключает прозрачные участки при захвате ShaderEffectSource для стекла)
    Rectangle {
        anchors.fill: parent
        color: Theme.background
        z: -3
    }

    // 1. Базовый многослойный градиент в цветах текущей обложки (без кругов и шаров)
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.alpha(Theme.primary, Theme.liquidGlass ? 0.24 : 0.06) }
            GradientStop { position: 0.48; color: Theme.mix(Theme.background, Theme.primaryContainer, Theme.liquidGlass ? 0.22 : 0.05) }
            GradientStop { position: 1.0; color: Theme.alpha(Theme.secondary, Theme.liquidGlass ? 0.20 : 0.04) }
        }
    }

    // 2. Диагонально-горизонтальный цветовой перелив
    Rectangle {
        anchors.fill: parent
        opacity: Theme.liquidGlass ? 0.55 : 0.15
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.alpha(Theme.tertiary, 0.22) }
            GradientStop { position: 0.45; color: "transparent" }
            GradientStop { position: 1.0; color: Theme.alpha(Theme.primary, 0.22) }
        }
    }

    // 3. Органический размытый цветовой поток из самой обложки (без геометрических кругов, ~100 КБ)
    Item {
        id: coverFlow
        anchors.fill: parent
        visible: !root.isMinimized && root.visible && Theme.liquidGlass && !!(root.player && root.player.hasCover)
        opacity: 0.26
        clip: true
        layer.enabled: visible
        layer.textureSize: Qt.size(128, 96)
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 48
            blurMultiplier: 1.5
            blur: 1.0
            saturation: 0.40
        }

        Image {
            anchors.fill: parent
            source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
            sourceSize: Qt.size(96, 96)
            fillMode: Image.PreserveAspectCrop
            smooth: true
            mipmap: false
            scale: 1.35
        }

        Image {
            anchors.fill: parent
            source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
            sourceSize: Qt.size(96, 96)
            fillMode: Image.PreserveAspectCrop
            smooth: true
            mipmap: false
            opacity: 0.50
            rotation: 180
            scale: 1.55
        }
    }
}
