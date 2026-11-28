import QtQuick
import QtQuick.Layouts
import MusicPlayer

Card {
    id: root

    property string name: ""
    property string photoUrl: ""
    property int trackCount: 0
    property int albumCount: 0
    signal playClicked()

    interactive: true
    level: "container"
    implicitHeight: 220
    implicitWidth: 170

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8
        clip: true

        // Фото исполнителя со скруглением как во вкладке Альбомы
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: width
            radius: Theme.radiusLarge
            color: Theme.liquidGlass ? Theme.glassCardFill : Theme.surfaceContainerHighest
            border.width: 0
            clip: true

            RoundedImage {
                id: artistPhoto
                radius: Theme.radiusLarge
                anchors.fill: parent
                source: root.photoUrl
                sourceSize: Qt.size(360, 360)
                fillMode: Image.PreserveAspectCrop
                visible: hasValidImage
                cache: true
            }

            Icon {
                anchors.centerIn: parent
                name: "person"
                size: 48
                color: Theme.glassTextMuted
                visible: !artistPhoto.hasValidImage
            }

            // Кнопка быстрого воспроизведения всех треков исполнителя при ховере
            IconButton {
                id: artistPlayBtn
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 8
                variant: "filled"
                iconName: "play_arrow"
                iconSize: 18
                implicitWidth: 38
                implicitHeight: 38
                visible: root.hovered || artistPlayBtn.hovered || artistPlayBtn.pressed
                onClicked: root.playClicked()
            }
        }

        Text {
            Layout.fillWidth: true
            text: root.name
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            font.bold: true
            color: Theme.textPrimary
            elide: Text.ElideRight
            maximumLineCount: 1
        }

        Text {
            Layout.fillWidth: true
            text: Theme.tracks(root.trackCount)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            color: Theme.textSecondary
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }
}
