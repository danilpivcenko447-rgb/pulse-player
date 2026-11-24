import QtQuick

// Анимированный мини-эквалайзер (Waveform Bars)
// Ритмично пульсирует при воспроизведении трека, при паузе плавно опускается в базовое состояние
Item {
    id: root

    property bool playing: false
    property color barColor: Theme.accent
    property int barCount: 4
    property int barWidth: 3
    property int barSpacing: 2
    property int maxHeight: 15

    implicitWidth: barCount * barWidth + (barCount - 1) * barSpacing
    implicitHeight: maxHeight

    Row {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: root.barSpacing

        Repeater {
            model: root.barCount

            Rectangle {
                id: bar
                width: root.barWidth
                radius: root.barWidth / 2
                color: root.barColor
                anchors.bottom: parent.bottom

                // Индивидуальные параметры амплитуды и скорости для живого естественного движения
                readonly property real minH: 3
                readonly property real maxH: {
                    const factors = [0.85, 1.0, 0.65, 0.95, 0.75];
                    const factor = factors[index % factors.length];
                    return Math.max(minH + 2, root.maxHeight * factor);
                }
                readonly property int animDuration: 280 + (index * 85) % 220

                height: minH

                Behavior on height {
                    enabled: !root.playing
                    NumberAnimation { duration: Theme.duration(250); easing.type: Easing.OutCubic }
                }

                SequentialAnimation on height {
                    running: root.playing && Theme.animationsEnabled && root.visible
                    loops: Animation.Infinite

                    NumberAnimation {
                        to: bar.maxH
                        duration: bar.animDuration
                        easing.type: Easing.InOutQuad
                    }
                    NumberAnimation {
                        to: bar.minH + ((index % 2) ? 2 : 0)
                        duration: Math.round(bar.animDuration * 0.85)
                        easing.type: Easing.InOutQuad
                    }
                }
            }
        }
    }
}
