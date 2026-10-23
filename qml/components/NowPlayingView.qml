import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import MusicPlayer

Item {
    id: root

    property var player
    property bool isOpen: false

    signal closeRequested()
    signal openLyricsRequested()
    signal openQueueRequested()

    visible: opacity > 0.001
    opacity: isOpen ? 1.0 : 0.0
    scale: isOpen ? 1.0 : 0.94

    Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

    // Перехват клавиши Escape для быстрого закрытия
    Keys.onEscapePressed: root.closeRequested()

    // Блокируем клики под экраном
    MouseArea {
        anchors.fill: parent
        onClicked: {}
    }

    // ================== ФОН С РАЗМЫТОЙ ОБЛОЖКОЙ ==================
    Rectangle {
        anchors.fill: parent
        color: Theme.surface

        // Размытая обложка
        Image {
            id: bgCoverImage
            anchors.fill: parent
            source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
            fillMode: Image.PreserveAspectCrop
            visible: false
        }

        MultiEffect {
            anchors.fill: parent
            source: bgCoverImage
            blurEnabled: true
            blurMax: 64
            blur: 1.0
            opacity: (root.player && root.player.hasCover) ? 0.35 : 0.0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.animSlow } }
        }

        // Тональный оверлей для обеспечения контраста Material 3
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.78)
        }
    }

    // ================== ОСНОВНОЙ КОНТЕНТ ==================
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 16

        // 1. Верхняя панель (Header)
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            IconButton {
                iconName: "arrow_back"
                variant: "tonal"
                tooltipText: qsTr("Свернуть (Esc / Ctrl+L)")
                onClicked: root.closeRequested()
            }

            Text {
                text: qsTr("Сейчас играет")
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.fontHeader
                font.bold: true
                color: Theme.textPrimary
                Layout.alignment: Qt.AlignVCenter
            }

            Item { Layout.fillWidth: true }

            IconButton {
                iconName: "lyrics"
                variant: "tonal"
                tooltipText: qsTr("Текст песни")
                onClicked: root.openLyricsRequested()
            }

            IconButton {
                iconName: "queue"
                variant: "tonal"
                tooltipText: qsTr("Очередь воспроизведения")
                onClicked: root.openQueueRequested()
            }
        }

        // Центрированный контейнер с ограничением по ширине (в стиле PixelPlayer)
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width - 32, 440)
                spacing: 14

                // Большая обложка альбома с мягкой тенью и скруглением 28 px
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    readonly property real coverSize: Math.min(parent.width, 320)
                    implicitWidth: coverSize
                    implicitHeight: coverSize

                    // Мягкая тень под обложкой
                    Rectangle {
                        anchors.fill: coverInner
                        anchors.topMargin: 8
                        radius: 28
                        color: Qt.rgba(0, 0, 0, 0.35)
                        z: 1
                    }

                    Rectangle {
                        id: coverInner
                        anchors.fill: parent
                        radius: 28
                        color: Theme.surfaceContainerHighest
                        clip: true
                        z: 2

                        Image {
                            id: mainCover
                            anchors.fill: parent
                            source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            mipmap: true
                            visible: root.player && root.player.hasCover && status === Image.Ready
                        }

                        Icon {
                            anchors.centerIn: parent
                            name: "music_note"
                            size: 72
                            color: Theme.textTertiary
                            visible: !root.player || !root.player.hasCover
                        }
                    }
                }

                // Название трека и исполнитель
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: (root.player && root.player.hasTrack) ? root.player.trackTitle : qsTr("Нет активного трека")
                        font.family: Theme.fontDisplay
                        font.pixelSize: 24
                        font.bold: true
                        color: Theme.textPrimary
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: (root.player && root.player.hasTrack) ? (root.player.artist || qsTr("Неизвестный исполнитель")) : ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 16
                        color: Theme.textSecondary
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }

                // Чип формата аудио (FLAC/MP3 • битрейт • частота дискретизации)
                FormatChip {
                    Layout.alignment: Qt.AlignHCenter
                    formatText: (root.player && root.player.currentFormatInfo) ? root.player.currentFormatInfo : ""
                }

                // Волнообразный слайдер (WavySlider)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    WavySlider {
                        id: npSlider
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        from: 0
                        to: (root.player && root.player.duration > 0) ? root.player.duration : 1
                        isPlaying: root.player ? root.player.isPlaying : false

                        Binding on value {
                            when: !npSlider.pressed && root.player
                            value: root.player ? root.player.position : 0
                            restoreMode: Binding.RestoreBinding
                        }

                        onSeekRequested: (val) => {
                            if (root.player) root.player.setPosition(val);
                        }
                    }

                    // Отметки времени слева и справа под слайдером
                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: (root.player && root.player.hasTrack) ? root.player.positionText : "0:00"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            text: (root.player && root.player.hasTrack) ? root.player.durationText : "0:00"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                        }
                    }
                }

                // Ряд кнопок управления: [Prev] [Play/Pause] [Next]
                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 20

                    // Prev
                    IconButton {
                        implicitWidth: 54
                        implicitHeight: 54
                        iconSize: 28
                        iconName: "skip_previous"
                        variant: "tonal"
                        tooltipText: qsTr("Предыдущий трек")
                        onClicked: if (root.player) root.player.playPrevious()
                    }

                    // Большой Play/Pause
                    Button {
                        id: npPlayPauseBtn
                        implicitWidth: 68
                        implicitHeight: 68
                        scale: pressed ? 0.92 : (hovered ? 1.05 : 1.0)
                        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutBack; easing.overshoot: 1.4 } }

                        onClicked: if (root.player) root.player.togglePlayPause()

                        contentItem: Icon {
                            anchors.centerIn: parent
                            name: (root.player && root.player.isPlaying) ? "pause" : "play_arrow"
                            size: 34
                            color: Theme.onPrimary
                        }

                        background: Rectangle {
                            radius: 34
                            color: npPlayPauseBtn.hovered ? Qt.lighter(Theme.primary, 1.1) : Theme.primary
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        }
                    }

                    // Next
                    IconButton {
                        implicitWidth: 54
                        implicitHeight: 54
                        iconSize: 28
                        iconName: "skip_next"
                        variant: "tonal"
                        tooltipText: qsTr("Следующий трек")
                        onClicked: if (root.player) root.player.playNext()
                    }
                }

                // Нижняя группа connected buttons: [Shuffle] [Repeat] [Favorite]
                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 4

                    // Shuffle
                    IconButton {
                        implicitWidth: 70
                        implicitHeight: 44
                        cornerRadius: 12
                        iconSize: 20
                        iconName: "shuffle"
                        checked: root.player && root.player.shuffle
                        variant: (root.player && root.player.shuffle) ? "filled" : "tonal"
                        tooltipText: qsTr("Случайный порядок")
                        onClicked: if (root.player) root.player.toggleShuffle()
                    }

                    // Repeat
                    IconButton {
                        implicitWidth: 70
                        implicitHeight: 44
                        cornerRadius: 12
                        iconSize: 20
                        iconName: (root.player && root.player.repeatMode === 2) ? "repeat_one" : "repeat"
                        checked: root.player && root.player.repeatMode > 0
                        variant: (root.player && root.player.repeatMode > 0) ? "filled" : "tonal"
                        tooltipText: qsTr("Режим повтора")
                        onClicked: {
                            if (root.player) {
                                root.player.repeatMode = (root.player.repeatMode + 1) % 3;
                            }
                        }
                    }

                    // Favorite
                    IconButton {
                        implicitWidth: 70
                        implicitHeight: 44
                        cornerRadius: 12
                        iconSize: 20
                        iconName: (root.player && root.player.currentTrackRating === 1) ? "favorite" : "favorite_border"
                        checked: root.player && root.player.currentTrackRating === 1
                        variant: (root.player && root.player.currentTrackRating === 1) ? "filled" : "tonal"
                        tooltipText: qsTr("Избранное")
                        onClicked: if (root.player) root.player.toggleLike()
                    }
                }
            }
        }
    }
}
