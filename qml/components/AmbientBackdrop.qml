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
        Behavior on color { ColorAnimation { duration: Theme.duration(520); easing.type: Easing.OutCubic } }
    }

    // 1. Базовый многослойный градиент в цветах текущей обложки (плавный морфинг при смене трека)
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: Theme.alpha(Theme.primary, Theme.liquidGlass ? 0.24 : 0.06)
                Behavior on color { ColorAnimation { duration: Theme.duration(550); easing.type: Easing.OutCubic } }
            }
            GradientStop {
                position: 0.48
                color: Theme.mix(Theme.background, Theme.primaryContainer, Theme.liquidGlass ? 0.22 : 0.05)
                Behavior on color { ColorAnimation { duration: Theme.duration(550); easing.type: Easing.OutCubic } }
            }
            GradientStop {
                position: 1.0
                color: Theme.alpha(Theme.secondary, Theme.liquidGlass ? 0.20 : 0.04)
                Behavior on color { ColorAnimation { duration: Theme.duration(550); easing.type: Easing.OutCubic } }
            }
        }
    }

    // 2. Диагонально-горизонтальный цветовой перелив
    Rectangle {
        anchors.fill: parent
        opacity: Theme.liquidGlass ? 0.55 : 0.15
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop {
                position: 0.0
                color: Theme.alpha(Theme.tertiary, 0.22)
                Behavior on color { ColorAnimation { duration: Theme.duration(550); easing.type: Easing.OutCubic } }
            }
            GradientStop { position: 0.45; color: "transparent" }
            GradientStop {
                position: 1.0
                color: Theme.alpha(Theme.primary, 0.22)
                Behavior on color { ColorAnimation { duration: Theme.duration(550); easing.type: Easing.OutCubic } }
            }
        }
    }

    // 3. Органический размытый цветовой поток из обложки с двухбуферным кроссфейдом (без резких скачков при переключении)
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
            // Натуральная насыщенность обложки без перекрашивания серых тонов в розовый
            saturation: 0.04
        }

        property bool showSlotA: true
        property string urlA: ""
        property string urlB: ""
        readonly property string currentUrl: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""

        onCurrentUrlChanged: {
            if (!currentUrl) return;
            if (showSlotA) {
                if (urlA === currentUrl) return;
                urlB = currentUrl;
                showSlotA = false;
            } else {
                if (urlB === currentUrl) return;
                urlA = currentUrl;
                showSlotA = true;
            }
        }
        Component.onCompleted: {
            if (currentUrl) {
                urlA = currentUrl;
                showSlotA = true;
            }
        }

        // Слот A
        Item {
            anchors.fill: parent
            opacity: coverFlow.showSlotA ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Theme.duration(600); easing.type: Easing.OutCubic } }

            Image {
                anchors.fill: parent
                source: coverFlow.urlA
                sourceSize: Qt.size(96, 96)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                mipmap: false
                scale: 1.35
            }
            Image {
                anchors.fill: parent
                source: coverFlow.urlA
                sourceSize: Qt.size(96, 96)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                mipmap: false
                opacity: 0.50
                rotation: 180
                scale: 1.55
            }
        }

        // Слот B
        Item {
            anchors.fill: parent
            opacity: coverFlow.showSlotA ? 0.0 : 1.0
            Behavior on opacity { NumberAnimation { duration: Theme.duration(600); easing.type: Easing.OutCubic } }

            Image {
                anchors.fill: parent
                source: coverFlow.urlB
                sourceSize: Qt.size(96, 96)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                mipmap: false
                scale: 1.35
            }
            Image {
                anchors.fill: parent
                source: coverFlow.urlB
                sourceSize: Qt.size(96, 96)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                mipmap: false
                opacity: 0.50
                rotation: 180
                scale: 1.55
            }
        }
    }
}
