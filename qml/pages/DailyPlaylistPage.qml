import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var playlistManager
    required property var trackContextMenu
    required property var exportPlaylistDialog
    required property var importPlaylistDialog

    property string statusMessage: ""

    function currentScrollY() {
        return dailyListView ? dailyListView.contentY : 0;
    }

    function setScrollY(y) {
        if (dailyListView) {
            let maxY = Math.max(0, dailyListView.contentHeight - dailyListView.height);
            dailyListView.contentY = Math.min(y, maxY);
        }
    }

    Timer {
        id: statusTimer
        interval: 3500
        onTriggered: root.statusMessage = ""
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.pagePadding
        anchors.rightMargin: Theme.pagePadding
        anchors.topMargin: 24
        anchors.bottomMargin: 16
        spacing: 14

        // Верхняя hero-панель плейлиста дня
        Card {
            Layout.fillWidth: true
            implicitHeight: dailyHeroCol.implicitHeight + 28
            level: "high"

            ColumnLayout {
                id: dailyHeroCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 14

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 16

                    // Коллаж обложек 2x2 с аппаратным скруглением
                    Item {
                        id: dailyCoverBox
                        Layout.preferredWidth: 84
                        Layout.preferredHeight: 84

                        Item {
                            id: dailyCoverContent
                            anchors.fill: parent
                            visible: false
                            layer.enabled: true

                            Rectangle {
                                anchors.fill: parent
                                color: Theme.cardFill
                            }

                            Grid {
                                anchors.fill: parent
                                columns: 2
                                rows: 2

                                Repeater {
                                    model: 4
                                    delegate: Rectangle {
                                        width: 42
                                        height: 42
                                        color: Theme.pillFill
                                        clip: true

                                        Image {
                                            id: cellImage
                                            anchors.fill: parent
                                            source: (index < playlistManager.dailyCovers.length) ? playlistManager.dailyCovers[index] : ""
                                            sourceSize: Qt.size(84, 84)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            cache: true
                                        }

                                        Icon {
                                            anchors.centerIn: parent
                                            name: index === 0 ? "auto_awesome" : (index === 1 ? "music_note" : (index === 2 ? "favorite" : "album"))
                                            size: 18
                                            visible: cellImage.status !== Image.Ready
                                            color: Theme.textTertiary
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            id: dailyCoverMask
                            anchors.fill: parent
                            radius: Theme.radiusMedium
                            color: "black"
                            visible: false
                            layer.enabled: true
                        }

                        MultiEffect {
                            anchors.fill: parent
                            source: dailyCoverContent
                            maskEnabled: true
                            maskSource: dailyCoverMask
                        }
                    }

                    // Информационный блок, выровненный строго по левому краю рядом с обложкой
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignLeft
                            spacing: 8

                            Chip {
                                text: qsTr("ПЕРСОНАЛЬНЫЙ МИКС")
                                iconName: "auto_awesome"
                                checked: true
                            }

                            Text {
                                text: "•  " + playlistManager.dailyDateFormatted
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textTertiary
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                Layout.fillWidth: true
                            }
                        }

                        Text {
                            text: qsTr("Плейлист дня")
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.fontHeader
                            font.bold: true
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignLeft
                        }

                        Text {
                            text: Theme.tracks(playlistManager.dailyTrackCount) + qsTr(" • %2 • Собрано по вашим предпочтениям").arg(playlistManager.dailyDurationFormatted)
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignLeft
                        }
                    }
                }

                // Панель действий
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    ExpressiveButton {
                        variant: "filled"
                        iconName: "play_arrow"
                        text: qsTr("Слушать всё")
                        enabled: playlistManager.dailyTrackCount > 0
                        onClicked: playlistManager.playDailyPlaylist(player)
                    }

                    ExpressiveButton {
                        variant: "tonal"
                        iconName: "shuffle"
                        text: qsTr("Перемешать")
                        enabled: playlistManager.dailyTrackCount > 0
                        onClicked: playlistManager.shuffleDailyPlaylist(player)
                    }

                    ExpressiveButton {
                        variant: "tonal"
                        iconName: "refresh"
                        text: qsTr("Новый микс")
                        onClicked: {
                            playlistManager.regenerateDailyPlaylist();
                            root.statusMessage = qsTr("Плейлист дня обновлён!");
                            statusTimer.restart();
                        }
                    }

                    Item { Layout.fillWidth: true }

                    IconButton {
                        iconName: "save"
                        tooltipText: qsTr("Сохранить копию в плейлисты")
                        onClicked: {
                            if (playlistManager.saveDailyPlaylistCopy()) {
                                root.statusMessage = qsTr("Копия сохранена в ваши плейлисты!");
                                statusTimer.restart();
                            }
                        }
                    }

                    IconButton {
                        iconName: "download"
                        tooltipText: qsTr("Экспортировать в файл .m3u8")
                        onClicked: {
                            exportPlaylistDialog.playlistIdToExport = 1;
                            exportPlaylistDialog.suggestedFileName = "Playlist_of_the_Day.m3u8";
                            exportPlaylistDialog.open();
                        }
                    }
                }
            }
        }

        // Статусное сообщение
        Text {
            Layout.fillWidth: true
            visible: root.statusMessage !== ""
            text: root.statusMessage
            font.pixelSize: Theme.fontCaption
            font.bold: true
            color: Theme.primary
            horizontalAlignment: Text.AlignHCenter
        }

        // Заголовок таблицы треков в стиле Spotify (#, НАЗВАНИЕ, АЛЬБОМ, ДЛИТЕЛЬНОСТЬ)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 28
            color: "transparent"
            visible: playlistManager.dailyTrackCount > 0

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 16
                spacing: 12

                Text {
                    text: "#"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.textTertiary
                    Layout.preferredWidth: 28
                    horizontalAlignment: Text.AlignRight
                }

                // Отступ под обложку (40px)
                Item {
                    Layout.preferredWidth: 40
                    Layout.preferredHeight: 1
                }

                Text {
                    text: qsTr("НАЗВАНИЕ")
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.bold: true
                    color: Theme.textTertiary
                    Layout.fillWidth: true
                }

                Text {
                    text: qsTr("АЛЬБОМ")
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.bold: true
                    color: Theme.textTertiary
                    Layout.preferredWidth: 180
                    visible: parent.width > 700
                }

                // Отступ под формат / Like (32px)
                Item {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 1
                }

                Icon {
                    name: "history"
                    size: 14
                    color: Theme.textTertiary
                    Layout.preferredWidth: 44
                    Layout.alignment: Qt.AlignRight
                }
            }

            Rectangle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                height: 1
                color: Theme.glassBorderColor
            }
        }

        // Список треков плейлиста дня
        ListView {
            id: dailyListView
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: playlistManager.dailyTracks
            spacing: 2
            clip: true
            reuseItems: true
            cacheBuffer: 1200
            bottomMargin: Theme.bottomScrollMargin

            ScrollBar.vertical: ScrollBar {
                active: dailyListView.moving || hovered
            }

            delegate: TrackRow {
                width: dailyListView.width - (dailyListView.ScrollBar.vertical.visible ? 12 : 0)
                trackData: modelData
                trackIndex: index
                isCurrentTrack: player.hasTrack && (player.currentFilePath === modelData.filePath)
                isPlaying: isCurrentTrack && player.isPlaying
                isLiked: modelData.rating === 1
                isDisliked: modelData.rating === -1

                onPlayClicked: {
                    playlistManager.playTrackAt(index, player);
                }

                onLikeClicked: {
                    player.setTrackRating(modelData.filePath, isLiked ? 0 : 1);
                }

                onContextMenuRequested: (mx, my) => {
                    trackContextMenu.openForTrack(modelData, this, mx, my);
                }
            }

            EmptyState {
                visible: playlistManager.dailyTrackCount === 0
                iconName: "auto_awesome"
                title: qsTr("Плейлист дня пуст")
                subtitle: qsTr("Слушайте больше треков, чтобы алгоритм составил персональную подборку")
            }
        }
    }
}
