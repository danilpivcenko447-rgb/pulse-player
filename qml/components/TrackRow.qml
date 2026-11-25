import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

Rectangle {
    id: root

    property var trackData: null
    property bool isCurrentTrack: false
    property bool isPlaying: false
    property bool isLiked: trackData ? (trackData.rating === 1) : false
    property bool isDisliked: trackData ? (trackData.rating === -1) : false
    property int trackIndex: -1
    property bool showAlbum: true

    signal playClicked()
    signal likeClicked()
    signal dislikeClicked()
    signal contextMenuRequested(real mouseX, real mouseY)

    activeFocusOnTab: true
    Accessible.role: Accessible.ListItem
    Accessible.name: trackData ? trackData.title + ", " + trackData.artist : ""
    Accessible.onPressAction: playClicked()
    Keys.onReturnPressed: playClicked()
    implicitHeight: 56
    Layout.fillWidth: true
    radius: Theme.radiusMedium

    color: isCurrentTrack
        ? Theme.primaryContainer
        : (rowMouse.containsMouse ? Theme.surfaceContainerHighest : "transparent")

    scale: rowMouse.pressed ? 0.99 : 1.0
    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

    MouseArea {
        id: rowMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton

        onClicked: (mouse) => {
            if (mouse.button === Qt.RightButton) {
                root.contextMenuRequested(mouse.x, mouse.y);
            } else {
                root.playClicked();
            }
        }
    }

    RowLayout {
        id: trackRowLayout
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 16
        spacing: 12

        // Позиция / Номер трека
        Text {
            Layout.preferredWidth: 28
            text: root.trackIndex >= 0 ? (root.trackIndex + 1) : ""
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.bold: root.isCurrentTrack
            color: root.isCurrentTrack ? Theme.primary : Theme.textTertiary
            horizontalAlignment: Text.AlignRight
            visible: root.trackIndex >= 0
        }

        // Обложка с кнопкой Play поверх
        Rectangle {
            Layout.preferredWidth: 40
            Layout.preferredHeight: 40
            radius: Theme.radiusSmall
            color: Theme.surfaceContainerHighest
            scale: rowMouse.containsMouse ? 1.06 : 1.0
            Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

            RoundedImage {
                anchors.fill: parent
                radius: Theme.radiusSmall
                source: (root.trackData && root.trackData.coverUri) ? root.trackData.coverUri : ""
                sourceSize: Qt.size(80, 80)
                fillMode: Image.PreserveAspectCrop
                visible: !!(root.trackData && root.trackData.coverUri)
                cache: true
            }

            Icon {
                anchors.centerIn: parent
                name: "music_note"
                size: 20
                color: Theme.textTertiary
                visible: !(root.trackData && root.trackData.coverUri)
            }

            // Оверлей при наведении или воспроизведении.
            // Плавное появление/скрытие через opacity вместо мгновенного visible
            Rectangle {
                anchors.fill: parent
                radius: Theme.radiusSmall
                color: Qt.rgba(0, 0, 0, 0.45)
                visible: overlayOpacity > 0.01
                opacity: overlayOpacity
                // Плавность оверлея обложки при наведении
                property real overlayOpacity: (rowMouse.containsMouse || root.isPlaying) ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                Icon {
                    anchors.centerIn: parent
                    name: root.isPlaying ? "pause" : "play_arrow"
                    size: 20
                    color: Qt.rgba(1, 1, 1, 0.95)
                    visible: !root.isPlaying || rowMouse.containsMouse
                }

                WaveformBars {
                    anchors.centerIn: parent
                    playing: root.isPlaying
                    barCount: 3
                    barWidth: 3
                    barSpacing: 2
                    maxHeight: 14
                    barColor: Qt.rgba(1, 1, 1, 0.95)
                    visible: root.isPlaying && !rowMouse.containsMouse
                }
            }
        }

        // Название трека и исполнитель
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            clip: true

            Text {
                Layout.fillWidth: true
                text: (root.trackData && root.trackData.title) ? root.trackData.title : qsTr("Без названия")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                font.bold: root.isCurrentTrack
                color: root.isCurrentTrack ? Theme.primaryContainerText : Theme.textPrimary
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            Text {
                Layout.fillWidth: true
                text: (root.trackData && root.trackData.artist) ? root.trackData.artist : qsTr("Неизвестный исполнитель")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
                color: root.isCurrentTrack ? Theme.primaryContainerText : Theme.textSecondary
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }

        // Альбом (на широких экранах)
        Text {
            Layout.preferredWidth: 180
            text: (root.trackData && root.trackData.album) ? root.trackData.album : qsTr("Без альбома")
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            color: Theme.textSecondary
            elide: Text.ElideRight
            maximumLineCount: 1
            visible: root.showAlbum && root.width > 700
        }

        // Чип формата (FLAC / MP3 / WAV и т.д.)
        Rectangle {
            visible: !!(root.trackData && root.trackData.format)
            implicitHeight: 20
            implicitWidth: formatText.implicitWidth + 10
            radius: 4
            color: Theme.surfaceContainerHighest

            Text {
                id: formatText
                anchors.centerIn: parent
                text: (root.trackData && root.trackData.format) ? root.trackData.format.toUpperCase() : ""
                font.family: Theme.fontFamily
                font.pixelSize: 9
                font.bold: true
                color: Theme.textSecondary
            }
        }

        // Иконка Like (видна если лайкнут или при ховере)
        // Используем ТОЛЬКО opacity (без visible), чтобы кнопка всегда занимала
        // место в RowLayout — иначе появление/скрытие сердечка сдвигает альбом.
        // z: 1 — кнопка гарантированно выше rowMouse и получает клики.
        IconButton {
            id: likeBtn
            z: 1
            implicitWidth: 32
            implicitHeight: 32
            iconSize: 18
            iconName: root.isLiked ? "favorite" : "favorite_border"
            iconColor: root.isLiked ? Theme.primary : Theme.textTertiary
            // RowMouse теряет hover, когда курсор над самой кнопкой, поэтому
            // учитываем её собственные hovered/pressed — иначе кнопка мерцает
            // и теряет клик
            opacity: (root.isLiked || rowMouse.containsMouse || likeBtn.hovered || likeBtn.pressed) ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
            tooltipText: root.isLiked ? qsTr("Удалить из избранного") : qsTr("В избранное")
            onClicked: {
                likePopAnim.restart();
                root.likeClicked();
            }

            SequentialAnimation {
                id: likePopAnim
                NumberAnimation { target: likeBtn; property: "scale"; to: 0.72; duration: 80; easing.type: Easing.InQuad }
                NumberAnimation { target: likeBtn; property: "scale"; to: 1.30; duration: 150; easing.type: Easing.OutBack; easing.overshoot: 2.0 }
                NumberAnimation { target: likeBtn; property: "scale"; to: 1.00; duration: 100; easing.type: Easing.OutQuad }
            }
        }

        // Длительность
        Text {
            Layout.preferredWidth: 44
            text: (root.trackData && root.trackData.durationText) ? root.trackData.durationText : ""
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            color: root.isCurrentTrack ? Theme.primaryContainerText : Theme.textTertiary
            horizontalAlignment: Text.AlignRight
        }
    }
}
