import QtQuick
import MusicPlayer

Rectangle {
    id: root

    property string formatText: ""

    visible: formatText !== ""
    implicitHeight: 28
    implicitWidth: Math.max(48, chipRow.width + 20)
    radius: Theme.radiusPill
    color: Theme.surfaceContainerHighest

    Row {
        id: chipRow
        anchors.centerIn: parent
        spacing: 6

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            name: "audio_file"
            size: 14
            color: Theme.textSecondary
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.formatText
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.bold: true
            color: Theme.textPrimary
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
}
