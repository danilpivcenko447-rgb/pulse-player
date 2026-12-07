import QtQuick
import QtQuick.Controls
import MusicPlayer

Item {
    id: root

    property real from: 0.0
    property real to: 1.0
    property real value: 0.0
    property bool isPlaying: false
    property bool pressed: sliderMouse.pressed

    property color activeColor: "#FFFFFF"
    property color inactiveColor: Qt.rgba(255, 255, 255, 0.16)
    property color handleColor: "#FFFFFF"

    signal moved(real val)
    signal seekRequested(real val)

    implicitWidth: 300
    implicitHeight: 32

    readonly property real progressRatio: {
        if (to <= from || to <= 1) return 0.0;
        return Math.max(0.0, Math.min(1.0, (value - from) / (to - from)));
    }

    readonly property real trackY: height / 2
    readonly property real trackWidth: width
    readonly property real progressX: progressRatio * trackWidth

    // Фаза бегущей волны
    property real wavePhase: 0.0
    // Целевая амплитуда: волна только когда трек играет и ползунок не перетаскивают
    readonly property real targetAmplitude: (isPlaying && !pressed) ? 3.5 : 0.0
    property real currentAmplitude: 0.0

    Behavior on currentAmplitude {
        NumberAnimation {
            duration: Theme.duration(300)
            easing.type: Easing.OutCubic
        }
    }

    // Анимация бегущей волны при воспроизведении (~30 FPS: вдвое меньше перерисовок Canvas, скорость волны прежняя)
    Timer {
        id: waveTimer
        interval: 33
        repeat: true
        running: root.visible && root.isPlaying && root.currentAmplitude > 0.05 && Theme.animationsEnabled
        onTriggered: {
            root.wavePhase = (root.wavePhase + 0.14) % (Math.PI * 2);
            canvas.requestPaint();
        }
    }

    onProgressXChanged: canvas.requestPaint()
    onCurrentAmplitudeChanged: canvas.requestPaint()
    onActiveColorChanged: canvas.requestPaint()
    onInactiveColorChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate

        onPaint: {
            var ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);

            var centerY = root.trackY;
            var progX = root.progressX;
            var w = root.width;
            var amp = root.currentAmplitude;
            var phase = root.wavePhase;
            var wavelength = 22.0;

            // 1. Непройденная часть: прямая линия
            if (progX < w) {
                ctx.beginPath();
                ctx.moveTo(Math.max(progX, 0), centerY);
                ctx.lineTo(w, centerY);
                ctx.lineWidth = 4;
                ctx.lineCap = "round";
                ctx.strokeStyle = root.inactiveColor.toString();
                ctx.stroke();
            }

            // 2. Пройденная часть: волна синусоиды
            if (progX > 0) {
                ctx.beginPath();
                ctx.moveTo(0, centerY);

                if (amp > 0.1) {
                    var step = 3.0;
                    for (var x = 0; x <= progX; x += step) {
                        var waveY = centerY + amp * Math.sin((x / wavelength) * (Math.PI * 2) - phase);
                        ctx.lineTo(x, waveY);
                    }
                    ctx.lineTo(progX, centerY);
                } else {
                    ctx.lineTo(progX, centerY);
                }

                ctx.lineWidth = 4;
                ctx.lineCap = "round";
                ctx.strokeStyle = root.activeColor.toString();
                ctx.stroke();
            }
        }
    }

    // Ползунок (ручка управления)
    Rectangle {
        id: handle
        x: Math.max(0, Math.min(root.width - width, root.progressX - width / 2))
        y: root.trackY - height / 2
        width: root.pressed ? 18 : (sliderMouse.containsMouse ? 16 : 12)
        height: root.pressed ? 18 : (sliderMouse.containsMouse ? 16 : 12)
        radius: width / 2
        color: root.handleColor

        Behavior on width { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutBack } }
        Behavior on height { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutBack } }

        // Мягкая внешняя обводка ручки при перетаскивании
        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 8
            height: parent.height + 8
            radius: width / 2
            color: "transparent"
            border.color: Qt.rgba(root.handleColor.r, root.handleColor.g, root.handleColor.b, 0.35)
            border.width: 2
            visible: root.pressed
        }
    }

    MouseArea {
        id: sliderMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor

        function updateValueFromMouse(mouseX) {
            var ratio = Math.max(0.0, Math.min(1.0, mouseX / root.width));
            var newVal = root.from + ratio * (root.to - root.from);
            root.value = newVal;
            root.moved(newVal);
        }

        onPressed: (mouse) => {
            updateValueFromMouse(mouse.x);
        }

        onPositionChanged: (mouse) => {
            if (pressed) {
                updateValueFromMouse(mouse.x);
            }
        }

        onReleased: (mouse) => {
            var ratio = Math.max(0.0, Math.min(1.0, mouse.x / root.width));
            var finalVal = root.from + ratio * (root.to - root.from);
            root.seekRequested(finalVal);
        }

        onWheel: (wheel) => {
            const step = (root.to - root.from) > 10000 ? 5000 : (root.to - root.from) * 0.03;
            const delta = wheel.angleDelta.y > 0 ? step : -step;
            const finalVal = Math.max(root.from, Math.min(root.to, root.value + delta));
            root.value = finalVal;
            root.seekRequested(finalVal);
        }
    }
}
