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
    opacity: control.enabled ? 1.0 : 0.45

    HoverHandler {
        cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    indicator: Rectangle {
        implicitWidth: 46
        implicitHeight: 26
        x: control.leftPadding
        y: parent.height / 2 - height / 2
        radius: 13
        color: control.checked ? Theme.primary : Theme.pillFillHover
        border.color: control.checked ? Theme.primary : Theme.glassBorderColor
        border.width: 1

        Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

        Rectangle {
            x: control.checked ? parent.width - width - 3 : 3
            y: 3
            width: 20
            height: 20
            radius: 10
            color: control.checked ? Theme.buttonFilledBg : Theme.alpha(Theme.textPrimary, 0.75)
            Behavior on x { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        }
    }
}
