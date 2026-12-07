import QtQuick
import QtQuick.Layouts
import MusicPlayer

// Компактный стерео Peak-Meter (L/R) с пик-холдом и шкалой True-Peak (dBTP)
Item {
    id: root
    property var player: null
    property bool compact: false

    readonly property real levelL: player ? Math.max(0.0, Math.min(1.0, player.audioLevelLeft)) : 0.0
    readonly property real levelR: player ? Math.max(0.0, Math.min(1.0, player.audioLevelRight)) : 0.0
    readonly property real holdL: player ? Math.max(0.0, Math.min(1.0, player.audioPeakHoldLeft)) : 0.0
    readonly property real holdR: player ? Math.max(0.0, Math.min(1.0, player.audioPeakHoldRight)) : 0.0
    readonly property real tpDb: player ? player.truePeakHoldDb : -60.0
    readonly property bool isHot: tpDb > -1.0
    readonly property bool isClip: tpDb > -0.05

    implicitWidth: compact ? 132 : 168
    implicitHeight: 28

    function toLogScale(lin) {
        if (lin <= 0.001) return 0.0;
        var db = 20.0 * Math.log(lin) / Math.LN10;
        return Math.max(0.0, Math.min(1.0, (db + 48.0) / 48.0));
    }

    RowLayout {
        anchors.fill: parent
        spacing: 8

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 3

            // Канал L
            RowLayout {
                Layout.fillWidth: true
                spacing: 4

                Text {
                    text: "L"
                    font.family: Theme.fontFamily
                    font.pixelSize: 9
                    font.bold: true
                    color: Theme.textSecondary
                    Layout.preferredWidth: 8
                }

                Rectangle {
                    id: trackL
                    Layout.fillWidth: true
                    implicitHeight: 4
                    radius: 2
                    color: Qt.rgba(1, 1, 1, 0.09)
                    clip: true

                    Rectangle {
                        height: parent.height
                        radius: 2
                        width: Math.round(parent.width * root.toLogScale(root.levelL))
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Theme.primary }
                            GradientStop { position: 0.82; color: Theme.primary }
                            GradientStop { position: 0.93; color: "#FFB74D" }
                            GradientStop { position: 1.0; color: "#FF5252" }
                        }
                        Behavior on width { NumberAnimation { duration: 45; easing.type: Easing.OutQuad } }
                    }

                    Rectangle {
                        width: 2
                        height: parent.height
                        radius: 1
                        visible: root.holdL > 0.002
                        x: Math.max(0, Math.min(parent.width - width, Math.round(parent.width * root.toLogScale(root.holdL)) - 1))
                        color: root.holdL > 0.96 ? "#FF5252" : "#FFFFFF"
                        opacity: 0.92
                    }
                }
            }

            // Канал R
            RowLayout {
                Layout.fillWidth: true
                spacing: 4

                Text {
                    text: "R"
                    font.family: Theme.fontFamily
                    font.pixelSize: 9
                    font.bold: true
                    color: Theme.textSecondary
                    Layout.preferredWidth: 8
                }

                Rectangle {
                    id: trackR
                    Layout.fillWidth: true
                    implicitHeight: 4
                    radius: 2
                    color: Qt.rgba(1, 1, 1, 0.09)
                    clip: true

                    Rectangle {
                        height: parent.height
                        radius: 2
                        width: Math.round(parent.width * root.toLogScale(root.levelR))
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Theme.primary }
                            GradientStop { position: 0.82; color: Theme.primary }
                            GradientStop { position: 0.93; color: "#FFB74D" }
                            GradientStop { position: 1.0; color: "#FF5252" }
                        }
                        Behavior on width { NumberAnimation { duration: 45; easing.type: Easing.OutQuad } }
                    }

                    Rectangle {
                        width: 2
                        height: parent.height
                        radius: 1
                        visible: root.holdR > 0.002
                        x: Math.max(0, Math.min(parent.width - width, Math.round(parent.width * root.toLogScale(root.holdR)) - 1))
                        color: root.holdR > 0.96 ? "#FF5252" : "#FFFFFF"
                        opacity: 0.92
                    }
                }
            }
        }

        // True-Peak шкала (dBTP)
        Rectangle {
            visible: !root.compact
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: 48
            implicitHeight: 18
            radius: 6
            color: root.isClip ? Qt.rgba(1.0, 0.32, 0.32, 0.22) : Qt.rgba(1, 1, 1, 0.06)
            border.width: 1
            border.color: root.isClip ? Qt.rgba(1.0, 0.32, 0.32, 0.55) : Qt.rgba(1, 1, 1, 0.10)

            Text {
                anchors.centerIn: parent
                text: (root.tpDb <= -55.0)
                    ? "-∞ TP"
                    : ((root.tpDb >= 0.0 ? "+" : "") + root.tpDb.toFixed(1) + " TP")
                font.family: Theme.fontFamily
                font.pixelSize: 9
                font.bold: true
                color: root.isClip ? "#FF6B6B" : (root.isHot ? "#FFB74D" : Theme.textSecondary)
            }
        }
    }
}
