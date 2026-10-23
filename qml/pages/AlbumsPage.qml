import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var albumModel
    required property var albumTrackModel
    required property var trackContextMenu

    property int selectedAlbumId: -1
    property var selectedAlbumData: null

    function resetSelection() {
        selectedAlbumId = -1;
        selectedAlbumData = null;
    }

    // 1А: Сетка альбомов (Grid view)
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12
        visible: root.selectedAlbumId === -1

        SectionHeader {
            title: qsTr("Альбомы")
            subtitle: qsTr("%1 альбомов в коллекции").arg(albumModel.count)
        }

        GridView {
            id: albumsGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: albumModel
            cellWidth: Math.floor(width / Math.max(2, Math.floor(width / 160)))
            cellHeight: cellWidth + 68
            clip: true

            ScrollBar.vertical: ScrollBar { active: albumsGrid.moving || albumsGrid.hovered }

            delegate: Item {
                width: albumsGrid.cellWidth
                height: albumsGrid.cellHeight

                AlbumCard {
                    anchors.fill: parent
                    anchors.margins: 6
                    title: model.title
                    artist: model.artist || qsTr("Неизвестный исполнитель")
                    coverUrl: model.coverUri || ""
                    year: model.year || 0
                    trackCount: model.trackCount || 0

                    onClicked: {
                        root.selectedAlbumId = model.id;
                        root.selectedAlbumData = albumModel.get(index);
                        albumTrackModel.showAlbumTracks(model.id);
                    }

                    onPlayClicked: {
                        albumTrackModel.showAlbumTracks(model.id);
                        player.shuffle = false;
                        player.setQueue(albumTrackModel.getAllTracksAsList(), 0);
                    }
                }
            }

            EmptyState {
                visible: albumModel.count === 0
                iconName: "album"
                title: qsTr("Альбомы не найдены")
                subtitle: qsTr("Добавьте папки с музыкой в настройках библиотеки")
            }
        }
    }

    // 1Б: Детальный просмотр альбома
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 16
        visible: root.selectedAlbumId !== -1

        // Кнопка назад
        ExpressiveButton {
            variant: "text"
            iconName: "arrow_back"
            text: qsTr("Назад к альбомам")
            onClicked: root.resetSelection()
        }

        // Шапка альбома
        Card {
            Layout.fillWidth: true
            implicitHeight: 140
            level: "high"

            RowLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 18

                Rectangle {
                    Layout.preferredWidth: 108
                    Layout.preferredHeight: 108
                    radius: Theme.radiusLarge
                    color: Theme.surfaceContainerHighest
                    clip: true

                    Icon {
                        anchors.centerIn: parent
                        name: "album"
                        size: 48
                        color: Theme.textTertiary
                        visible: !root.selectedAlbumData || !root.selectedAlbumData.coverUri
                    }

                    Image {
                        anchors.fill: parent
                        source: root.selectedAlbumData ? (root.selectedAlbumData.coverUri || "") : ""
                        visible: !!(root.selectedAlbumData && root.selectedAlbumData.coverUri)
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: root.selectedAlbumData ? root.selectedAlbumData.title : ""
                        font.family: Theme.fontDisplay
                        font.pixelSize: 22
                        font.bold: true
                        color: Theme.textPrimary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: root.selectedAlbumData ? root.selectedAlbumData.artist : ""
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSubtitle
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: {
                            if (!root.selectedAlbumData) return "";
                            var yr = root.selectedAlbumData.year > 0 ? (root.selectedAlbumData.year + " год  •  ") : "";
                            return yr + qsTr("%1 треков").arg(albumTrackModel.count);
                        }
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textTertiary
                    }

                    RowLayout {
                        spacing: 8
                        Layout.topMargin: 4

                        ExpressiveButton {
                            variant: "filled"
                            iconName: "play_arrow"
                            text: qsTr("Играть альбом")
                            onClicked: {
                                player.shuffle = false;
                                player.setQueue(albumTrackModel.getAllTracksAsList(), 0);
                            }
                        }

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "shuffle"
                            text: qsTr("Перемешать")
                            onClicked: {
                                player.shuffle = true;
                                player.setQueue(albumTrackModel.getAllTracksAsList(), Math.floor(Math.random() * albumTrackModel.count));
                            }
                        }
                    }
                }
            }
        }

        // Список треков альбома
        ListView {
            id: albumTracksListView
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: albumTrackModel
            spacing: 2
            clip: true
            reuseItems: true

            ScrollBar.vertical: ScrollBar { active: albumTracksListView.moving || albumTracksListView.hovered }

            delegate: TrackRow {
                width: albumTracksListView.width - (albumTracksListView.ScrollBar.vertical.visible ? 12 : 0)
                trackData: albumTrackModel.get(index)
                trackIndex: model.trackNumber > 0 ? (model.trackNumber - 1) : index
                showAlbum: false
                isCurrentTrack: player.hasTrack && (player.currentFilePath === model.filePath)
                isPlaying: isCurrentTrack && player.isPlaying
                isLiked: model.rating === 1
                isDisliked: model.rating === -1

                onPlayClicked: {
                    player.setQueue(albumTrackModel.getAllTracksAsList(), index);
                }

                onLikeClicked: {
                    player.setTrackRating(model.filePath, isLiked ? 0 : 1);
                }

                onContextMenuRequested: (mx, my) => {
                    trackContextMenu.openForTrack(albumTrackModel.get(index), this, mx, my);
                }
            }
        }
    }
}
