import QtQuick
import QtQuick.Layouts
import MusicPlayer

RowLayout {
    id: root

    property string title: ""
    property string subtitle: ""

    default property alias actions: actionContainer.data

    Layout.fillWidth: true
    spacing: 16

    ColumnLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 120
        Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter
        spacing: 2
        clip: true

        Text {
            Layout.fillWidth: true
            text: root.title
            font.family: Theme.fontDisplay
            font.pixelSize: Theme.fontHeader
            font.bold: true
            color: Theme.textPrimary
            elide: Text.ElideRight
            maximumLineCount: 1
        }

        Text {
            Layout.fillWidth: true
            text: root.subtitle
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            color: Theme.textSecondary
            elide: Text.ElideRight
            maximumLineCount: 1
            visible: root.subtitle !== ""
        }
    }

    RowLayout {
        id: actionContainer
        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
        spacing: 8
    }
}
