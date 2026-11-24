import QtQuick
import QtQuick.Controls.Basic as T
import MusicPlayer

// Стилизованный слайдер с ярким контрастным треком и бегунком для тёмной темы
T.Slider {
    id: control

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset,
                            implicitHandleWidth + leftPadding + rightPadding, 160)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset,
                             implicitHandleHeight + topPadding + bottomPadding, 28)

    padding: 4

    background: Rectangle {
        x: control.leftPadding
        y: control.topPadding + control.availableHeight / 2 - height / 2
        width: control.availableWidth
        height: 6
        radius: 3
        color: Qt.rgba(1, 1, 1, 0.16)

        Rectangle {
            width: control.visualPosition * parent.width
            height: parent.height
            color: Qt.rgba(255, 255, 255, 0.90)
            radius: 3
        }
    }

    handle: Rectangle {
        x: control.leftPadding + control.visualPosition * (control.availableWidth - width)
        y: control.topPadding + control.availableHeight / 2 - height / 2
        width: 18
        height: 18
        implicitWidth: 18
        implicitHeight: 18
        radius: 9
        color: control.pressed ? Qt.rgba(215/255, 215/255, 220/255, 1.0) : "#FFFFFF"
        border.color: "#FFFFFF"
        border.width: 2

        scale: control.pressed ? 1.20 : (control.hovered ? 1.12 : 1.0)
        Behavior on scale { NumberAnimation { duration: 120 } }
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }

    WheelHandler {
        target: control
        enabled: control.enabled
        onWheel: (wheel) => {
            const step = control.stepSize > 0 ? control.stepSize : ((control.to - control.from) / 20.0);
            const delta = wheel.angleDelta.y > 0 ? step : -step;
            const newVal = Math.max(control.from, Math.min(control.to, control.value + delta));
            control.value = newVal;
            control.moved();
        }
    }
}
