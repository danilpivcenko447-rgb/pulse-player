import QtQuick
import QtQuick.Effects
import MusicPlayer

Item {
    id: root
    clip: true
    Rectangle { anchors.fill: parent; color: Theme.background }
    Item {
        id: lights
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 64; blur: 1.0; blurMultiplier: 1.4 }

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
                    running: Theme.ambientMotion && root.visible
                    loops: Animation.Infinite
                    NumberAnimation { from: 0; to: 70; duration: Theme.duration(17000); easing.type: Easing.InOutSine }
                    NumberAnimation { from: 70; to: 0; duration: Theme.duration(17000); easing.type: Easing.InOutSine }
                }
            }
        }
        Rectangle {
            width: root.width * 0.5
            height: width
            radius: width / 2
            x: root.width - width * 0.65
            y: root.height * 0.35
            color: Theme.alpha(Theme.secondary, Theme.liquidGlass ? 0.24 : 0.045)
        }
        Rectangle {
            width: root.width * 0.32
            height: width
            radius: width / 2
            x: root.width * 0.38
            y: root.height - height * 0.35
            color: Theme.alpha(Theme.primary, Theme.liquidGlass ? 0.14 : 0.025)
        }
    }
}
