import QtQuick
import QtQuick.Layouts
import MusicPlayer

Card {
    id: root

    property string title: ""
    property string artist: ""
    property string coverUrl: ""
    property int trackCount: 0
    property int year: 0
    signal playClicked()

    interactive: true
    level: "container"
    implicitHeight: 220
    implicitWidth: 170

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: width
            radius: Theme.radiusLarge
            color: Theme.surfaceContainerHighest
            // скругление через RoundedImage

            RoundedImage {
                radius: Theme.radiusLarge
                anchors.fill: parent
                source: root.coverUrl
                fillMode: Image.PreserveAspectCrop
                visible: root.coverUrl !== ""
                cache: true
            }

            Icon {
                anchors.centerIn: parent
                name: "album"
                size: 48
                color: Theme.textTertiary
                visible: root.coverUrl === ""
            }

            // Кнопка быстрого воспроизведения на обложке при ховере
            IconButton {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 8
                variant: "filled"
                iconName: "play_arrow"
                iconSize: 22
                implicitWidth: 38
                implicitHeight: 38
                visible: root.hovered
                onClicked: root.playClicked()
            }
        }

        Text {
            Layout.fillWidth: true
            text: root.title
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            font.bold: true
            color: Theme.textPrimary
            elide: Text.ElideRight
        }

        Text {
            Layout.fillWidth: true
            text: root.artist
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            color: Theme.textSecondary
            elide: Text.ElideRight
        }
    }
}
