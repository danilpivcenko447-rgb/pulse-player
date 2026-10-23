import QtQuick
import QtQuick.Layouts
import MusicPlayer

Rectangle {
    id: root

    property string formatText: ""

    visible: formatText !== ""
    implicitHeight: 28
    implicitWidth: chipRow.implicitWidth + 20
    radius: Theme.radiusPill
    color: Theme.surfaceContainerHighest

    RowLayout {
        id: chipRow
        anchors.centerIn: parent
        spacing: 6

        Icon {
            name: "audio_file"
            size: 14
            color: Theme.textSecondary
        }

        Text {
            text: root.formatText
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.bold: true
            color: Theme.textPrimary
            verticalAlignment: Text.AlignVCenter
        }
    }
}
