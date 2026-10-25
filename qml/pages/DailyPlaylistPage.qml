import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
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

    Timer {
        id: statusTimer
        interval: 3500
        onTriggered: root.statusMessage = ""
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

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

                    // Коллаж обложек 2x2
                    Rectangle {
                        Layout.preferredWidth: 84
                        Layout.preferredHeight: 84
                        radius: Theme.radiusMedium
                        color: Theme.surfaceContainerHighest
                        clip: true

                        Grid {
                            anchors.fill: parent
                            columns: 2
                            rows: 2

                            Repeater {
                                model: 4
                                delegate: Rectangle {
                                    width: 42
                                    height: 42
                                    color: Theme.surfaceContainer
                                    clip: true

                                    Image {
                                        anchors.fill: parent
                                        source: (index < playlistManager.dailyCovers.length) ? playlistManager.dailyCovers[index] : ""
                                        visible: source !== ""
                                        fillMode: Image.PreserveAspectCrop
                                    }

                                    Icon {
                                        anchors.centerIn: parent
                                        name: index === 0 ? "auto_awesome" : (index === 1 ? "music_note" : (index === 2 ? "favorite" : "album"))
                                        size: 18
                                        visible: index >= playlistManager.dailyCovers.length || !playlistManager.dailyCovers[index]
                                        color: Theme.textTertiary
                                    }
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        RowLayout {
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
                            }
                        }

                        Text {
                            text: qsTr("Плейлист дня")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 22
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        Text {
                            text: Theme.tracks(playlistManager.dailyTrackCount) + qsTr(" • %2 • Собрано по вашим предпочтениям").arg(playlistManager.dailyDurationFormatted)
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                            elide: Text.ElideRight
                            Layout.fillWidth: true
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

        // Список треков плейлиста дня
        ListView {
            id: dailyListView
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: playlistManager.dailyTracks
            spacing: 2
            clip: true
            reuseItems: true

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
