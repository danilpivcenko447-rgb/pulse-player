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
    implicitHeight: 210
    implicitWidth: 160

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10

        // Круглое фото исполнителя
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Math.min(parent.width - 16, 120)
            Layout.preferredHeight: Layout.preferredWidth
            radius: width / 2
            color: Theme.surfaceContainerHighest
            // скругление через RoundedImage

            RoundedImage {
                radius: parent.radius
                anchors.fill: parent
                source: root.photoUrl
                fillMode: Image.PreserveAspectCrop
                visible: root.photoUrl !== ""
                cache: true
            }

            Icon {
                anchors.centerIn: parent
                name: "person"
                size: 52
                color: Theme.textTertiary
                visible: root.photoUrl === ""
            }
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: root.name
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            font.bold: true
            color: Theme.textPrimary
            elide: Text.ElideRight
        }

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: Theme.tracks(root.trackCount)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            color: Theme.textSecondary
            elide: Text.ElideRight
        }
    }
}
