import QtQuick
import QtQuick.Layouts
import MusicPlayer

ColumnLayout {
    id: root

    property string iconName: "music_note"
    property string title: ""
    property string subtitle: ""
    property string actionText: ""
    signal actionClicked()

    spacing: Theme.spacingItems
    width: parent ? Math.min(parent.width - 32, 420) : 420
    anchors.centerIn: parent

    Icon {
        Layout.alignment: Qt.AlignHCenter
        name: root.iconName
        size: 56
        color: Theme.textTertiary
    }

    Text {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignHCenter
        horizontalAlignment: Text.AlignHCenter
        text: root.title
        font.family: Theme.fontDisplay
        font.pixelSize: Theme.fontTitle
        font.bold: true
        color: Theme.textPrimary
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
        visible: root.title !== ""
    }

    Text {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignHCenter
        Layout.maximumWidth: 380
        horizontalAlignment: Text.AlignHCenter
        text: root.subtitle
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontBody
        color: Theme.textSecondary
        wrapMode: Text.WordWrap
        maximumLineCount: 3
        elide: Text.ElideRight
        visible: root.subtitle !== ""
    }

    ExpressiveButton {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 8
        variant: "filled"
        text: root.actionText
        visible: root.actionText !== ""
        onClicked: root.actionClicked()
    }
}
