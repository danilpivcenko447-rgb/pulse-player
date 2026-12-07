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
    property bool coverHidden: false
    signal playClicked()
    signal menuClicked(var sourceItem)
    signal contextMenuRequested(real mouseX, real mouseY)

    // Геометрия обложки для hero-морфинга при открытии/закрытии альбома
    function getCoverGlobalRect(targetItem) {
        if (!targetItem || !coverBox) return Qt.rect(0, 0, 140, 140);
        var p = coverBox.mapToItem(targetItem, 0, 0);
        return Qt.rect(p.x, p.y, coverBox.width, coverBox.height);
    }

    interactive: true
    level: "container"
    implicitHeight: 220
    implicitWidth: 170

    // Перехват правого клика мыши для вызова контекстного меню
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (mouse) => {
            if (mouse.button === Qt.RightButton) {
                root.contextMenuRequested(mouse.x, mouse.y);
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8
        clip: true

        Rectangle {
            id: coverBox
            Layout.fillWidth: true
            Layout.preferredHeight: width
            radius: Theme.radiusLarge
            color: Theme.liquidGlass ? Qt.rgba(1, 1, 1, 0.06) : Theme.surfaceContainerHighest
            clip: true
            opacity: root.coverHidden ? 0.0 : 1.0

            RoundedImage {
                radius: Theme.radiusLarge
                anchors.fill: parent
                source: root.coverUrl
                sourceSize: Qt.size(360, 360)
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

            // Кнопка меню действий с альбомом на обложке при ховере
            IconButton {
                id: cardMenuBtn
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                variant: "tonal"
                iconName: "more_horiz"
                iconSize: 16
                implicitWidth: 34
                implicitHeight: 34
                visible: root.hovered || cardMenuBtn.hovered || cardMenuBtn.pressed
                tooltipText: qsTr("Действия с альбомом")
                onClicked: root.menuClicked(cardMenuBtn)
            }

            // Кнопка быстрого воспроизведения на обложке при ховере
            IconButton {
                id: cardPlayBtn
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 8
                variant: "filled"
                iconName: "play_arrow"
                iconSize: 18
                implicitWidth: 38
                implicitHeight: 38
                visible: root.hovered || cardPlayBtn.hovered || cardPlayBtn.pressed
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
            maximumLineCount: 1
        }

        Text {
            Layout.fillWidth: true
            text: root.artist
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            color: Theme.textSecondary
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }
}
