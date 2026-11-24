import QtQuick
import QtQuick.Controls.Basic as T
import MusicPlayer

// Стилизованный переключатель с контрастной индикацией и мягкой анимацией
T.Switch {
    id: control

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset,
                            implicitContentWidth + leftPadding + rightPadding, 48)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset,
                             implicitContentHeight + topPadding + bottomPadding, 28)

    padding: 2
    spacing: 8

    indicator: Rectangle {
        implicitWidth: 46
        implicitHeight: 26
        x: control.leftPadding
        y: parent.height / 2 - height / 2
        radius: 13
        color: control.checked ? Theme.primary : Qt.rgba(1, 1, 1, 0.18)
        border.color: control.checked ? Theme.primary : Qt.rgba(1, 1, 1, 0.28)
        border.width: 1

        Behavior on color { ColorAnimation { duration: 160 } }

        Rectangle {
            x: control.checked ? parent.width - width - 3 : 3
            y: 3
            width: 20
            height: 20
            radius: 10
            color: control.checked ? "#FFFFFF" : Qt.rgba(1, 1, 1, 0.75)
            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }
    }
}
