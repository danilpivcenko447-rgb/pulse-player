import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var favoriteTrackModel
    required property var trackContextMenu

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        // Шапка раздела Избранное
        SectionHeader {
            Layout.fillWidth: true
            title: qsTr("Избранные треки")
            subtitle: favoriteTrackModel.count > 0
                ? qsTr("%1 любимых треков").arg(favoriteTrackModel.count)
                : qsTr("Нет избранных треков")

            ExpressiveButton {
                variant: "filled"
                iconName: "play_arrow"
                text: qsTr("Слушать всё")
                visible: favoriteTrackModel.count > 0
                onClicked: {
                    var list = favoriteTrackModel.getAllTracksAsList();
                    if (list.length > 0) {
                        player.setQueue(list, 0);
                    }
                }
            }

            ExpressiveButton {
                variant: "tonal"
                iconName: "shuffle"
                text: qsTr("Перемешать")
                visible: favoriteTrackModel.count > 0
                onClicked: {
                    var list = favoriteTrackModel.getAllTracksAsList();
                    if (list.length > 0) {
                        player.shuffle = true;
                        player.setQueue(list, Math.floor(Math.random() * list.length));
                        player.play();
                    }
                }
            }
        }

        // Список избранных треков
        ListView {
            id: favoriteListView
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: favoriteTrackModel
            spacing: 2
            clip: true
            reuseItems: true

            ScrollBar.vertical: ScrollBar {
                active: favoriteListView.moving || hovered
            }

            delegate: TrackRow {
                width: favoriteListView.width - (favoriteListView.ScrollBar.vertical.visible ? 12 : 0)
                trackData: favoriteTrackModel.get(index)
                trackIndex: index
                isCurrentTrack: player.hasTrack && (player.currentFilePath === model.filePath)
                isPlaying: isCurrentTrack && player.isPlaying
                isLiked: true

                onPlayClicked: {
                    player.setQueue(favoriteTrackModel.getAllTracksAsList(), index);
                }

                onLikeClicked: {
                    player.setTrackRating(model.filePath, 0);
                }

                onContextMenuRequested: (mx, my) => {
                    trackContextMenu.openForTrack(favoriteTrackModel.get(index), this, mx, my);
                }
            }

            EmptyState {
                visible: favoriteTrackModel.count === 0
                iconName: "favorite_border"
                title: qsTr("Список избранного пуст")
                subtitle: qsTr("Нажимайте на сердечко у любых треков, чтобы добавлять их сюда")
            }
        }
    }
}
