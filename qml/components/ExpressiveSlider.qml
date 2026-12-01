import QtQuick
import QtQuick.Controls.Basic as T
import MusicPlayer

// Стилизованный слайдер с плавной интерполяцией и точным совмещением трека с центром бегунка
T.Slider {
    id: control

    property real wheelStep: 0.05
    // При перетаскивании следует за курсором без задержки, при клике/колесе плавно скользит
    property real smoothPos: control.visualPosition
    Behavior on smoothPos {
        enabled: !control.pressed && Theme.animationsEnabled
        NumberAnimation { duration: Theme.duration(150); easing.type: Easing.OutCubic }
    }

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset,
                            implicitHandleWidth + leftPadding + rightPadding, 160)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset,
                             implicitHandleHeight + topPadding + bottomPadding, 28)

    padding: 4
    opacity: control.enabled ? 1.0 : 0.45

    background: Rectangle {
        // Трек начинается и заканчивается ровно в центрах крайних положений бегунка, чтобы не торчал хвост
        x: control.leftPadding + (control.handle ? control.handle.width * 0.5 : 9)
        y: control.topPadding + control.availableHeight / 2 - height / 2
        width: Math.max(0, control.availableWidth - (control.handle ? control.handle.width : 18))
        height: 6
        radius: 3
        color: Theme.sliderGroove

        Rectangle {
            width: Math.min(parent.width, Math.max(0, control.smoothPos * parent.width))
            height: parent.height
            color: Theme.alpha(Theme.textPrimary, 0.90)
            radius: 3
        }
    }

    handle: Rectangle {
        x: control.leftPadding + control.smoothPos * Math.max(0, control.availableWidth - width)
        y: control.topPadding + control.availableHeight / 2 - height / 2
        width: 18
        height: 18
        implicitWidth: 18
        implicitHeight: 18
        radius: 9
        color: control.pressed ? Theme.buttonFilledPressed : Theme.buttonFilledBg
        border.color: Theme.buttonFilledBg
        border.width: 2

        scale: !control.enabled ? 1.0 : (control.pressed ? 1.20 : (control.hovered ? 1.12 : 1.0))
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
    }

    HoverHandler {
        cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    WheelHandler {
        target: control
        enabled: control.enabled
        onWheel: (wheel) => {
            const step = control.stepSize > 0 ? control.stepSize : control.wheelStep;
            const delta = wheel.angleDelta.y > 0 ? step : -step;
            const newVal = Math.max(control.from, Math.min(control.to, control.value + delta));
            control.value = newVal;
            control.moved();
        }
    }
}
