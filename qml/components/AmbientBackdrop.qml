import QtQuick
import QtQuick.Effects
import MusicPlayer

Item {
    id: root
    clip: true

    property var player: null
    readonly property bool isMinimized: !!(player && player.windowMinimized)

    // Базовый мягкий вертикальный градиент вместо плоского темного холста, исключающий пустоты
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.alpha(Theme.primary, Theme.liquidGlass ? 0.16 : 0.04) }
            GradientStop { position: 0.50; color: Theme.background }
            GradientStop { position: 1.0; color: Theme.alpha(Theme.secondary, Theme.liquidGlass ? 0.14 : 0.03) }
        }
    }

    Item {
        id: lights
        anchors.fill: parent
        layer.enabled: !root.isMinimized && root.visible
        // Световые пятна сильно размыты — 1/4 разрешения даёт идентичную картинку при 1/16 расхода памяти GPU/ОЗУ
        layer.textureSize: Qt.size(Math.max(128, Math.round(width / 4)), Math.max(128, Math.round(height / 4)))
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 16; blur: 1.0; blurMultiplier: 1.4 }

        // Верхний левый световой акцент
        Rectangle {
            id: roseLight
            width: root.width * 0.66
            height: width
            radius: width / 2
            x: -width * 0.25
            y: -height * 0.42
            color: Theme.alpha(Theme.primary, Theme.liquidGlass ? 0.27 : 0.08)
            transform: Translate {
                id: drift
                SequentialAnimation on x {
                    running: Theme.ambientMotion && root.visible && !root.isMinimized
                    loops: Animation.Infinite
                    NumberAnimation { from: 0; to: 70; duration: Theme.duration(17000); easing.type: Easing.InOutSine }
                    NumberAnimation { from: 70; to: 0; duration: Theme.duration(17000); easing.type: Easing.InOutSine }
                }
            }
        }

        // Правый верхний / центральный акцент
        Rectangle {
            width: root.width * 0.52
            height: width
            radius: width / 2
            x: root.width - width * 0.55
            y: root.height * 0.10
            color: Theme.alpha(Theme.secondary, Theme.liquidGlass ? 0.22 : 0.045)
        }

        // Нижний правый акцент (под областью очереди воспроизведения для плавного равномерного света)
        Rectangle {
            width: root.width * 0.55
            height: width
            radius: width / 2
            x: root.width - width * 0.45
            y: root.height - height * 0.40
            color: Theme.alpha(Theme.primary, Theme.liquidGlass ? 0.20 : 0.04)
        }

        // Нижний центральный акцент
        Rectangle {
            width: root.width * 0.38
            height: width
            radius: width / 2
            x: root.width * 0.25
            y: root.height - height * 0.35
            color: Theme.alpha(Theme.secondary, Theme.liquidGlass ? 0.15 : 0.025)
        }
    }
}
