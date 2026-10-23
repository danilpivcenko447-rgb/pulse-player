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
        spacing: 2

        Text {
            text: root.title
            font.family: Theme.fontDisplay
            font.pixelSize: 22
            font.bold: true
            color: Theme.textPrimary
        }

        Text {
            text: root.subtitle
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            color: Theme.textSecondary
            visible: root.subtitle !== ""
        }
    }

    RowLayout {
        id: actionContainer
        spacing: 8
    }
}
