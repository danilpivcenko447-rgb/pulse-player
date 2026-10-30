import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var artistModel
    required property var artistTrackModel
    required property var artistImageManager
    required property var trackContextMenu

    property int selectedArtistId: -1
    property var selectedArtistData: null

    function resetSelection() {
        selectedArtistId = -1;
        selectedArtistData = null;
    }

    // 2А: Список исполнителей
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12
        visible: root.selectedArtistId === -1

        SectionHeader {
            Layout.fillWidth: true
            title: qsTr("Исполнители")
            subtitle: artistImageManager.isFetching
                ? qsTr("• Загрузка фото (%1 в очереди)...").arg(artistImageManager.queueCount)
                : Theme.artists(artistModel.count) + qsTr(" в библиотеке")

            ExpressiveButton {
                variant: "tonal"
                iconName: "refresh"
                text: qsTr("Обновить фото")
                visible: artistModel.count > 0
                onClicked: artistImageManager.fetchPhotosForAllArtists()
            }
        }

        GridView {
            id: artistsGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: artistModel
            cellWidth: Math.floor(width / Math.max(2, Math.floor(width / 150)))
            cellHeight: cellWidth + 56
            clip: true

            ScrollBar.vertical: ScrollBar { active: artistsGrid.moving || hovered }

            delegate: Item {
                width: artistsGrid.cellWidth
                height: artistsGrid.cellHeight

                ArtistCard {
                    anchors.fill: parent
                    anchors.margins: 6
                    name: model.name
                    photoUrl: model.coverUri || ""
                    trackCount: model.trackCount || 0
                    albumCount: model.albumCount || 0

                    onClicked: {
                        root.selectedArtistId = model.id;
                        root.selectedArtistData = artistModel.get(index);
                        artistTrackModel.showArtistTracks(model.id);
                        if (!model.hasPhoto) {
                            artistImageManager.fetchPhotoForArtist(model.id, model.name);
                        }
                    }

                    onPlayClicked: {
                        artistTrackModel.showArtistTracks(model.id);
                        player.shuffle = false;
                        player.setQueue(artistTrackModel.getAllTracksAsList(), 0);
                    }
                }
            }

            EmptyState {
                visible: artistModel.count === 0
                iconName: "person"
                title: qsTr("Исполнители не найдены")
                subtitle: qsTr("Добавьте папки с музыкой в настройках библиотеки")
            }
        }
    }

    // 2Б: Детальная страница исполнителя
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 16
        visible: root.selectedArtistId !== -1

        ExpressiveButton {
            variant: "text"
            iconName: "arrow_back"
            text: qsTr("Назад к исполнителям")
            onClicked: root.resetSelection()
        }

        Card {
            Layout.fillWidth: true
            implicitHeight: 130
            level: "high"

            RowLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 18

                Rectangle {
                    Layout.preferredWidth: 96
                    Layout.preferredHeight: 96
                    radius: 48
                    color: Theme.surfaceContainerHighest

                    Icon {
                        anchors.centerIn: parent
                        name: "person"
                        size: 48
                        color: Theme.textTertiary
                        visible: !root.selectedArtistData || !root.selectedArtistData.coverUri
                    }

                    RoundedImage {
                        anchors.fill: parent
                        radius: 48
                        source: root.selectedArtistData ? (root.selectedArtistData.coverUri || "") : ""
                        visible: !!(root.selectedArtistData && root.selectedArtistData.coverUri)
                        fillMode: Image.PreserveAspectCrop
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: root.selectedArtistData ? root.selectedArtistData.name : ""
                        font.family: Theme.fontDisplay
                        font.pixelSize: 22
                        font.bold: true
                        color: Theme.textPrimary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: qsTr("Все треки исполнителя (%1)").arg(artistTrackModel.count)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                    }

                    RowLayout {
                        spacing: 8
                        Layout.topMargin: 4

                        ExpressiveButton {
                            variant: "filled"
                            iconName: "play_arrow"
                            text: qsTr("Играть все треки")
                            onClicked: {
                                player.shuffle = false;
                                player.setQueue(artistTrackModel.getAllTracksAsList(), 0);
                            }
                        }

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "shuffle"
                            text: qsTr("Перемешать")
                            onClicked: {
                                player.shuffle = true;
                                player.setQueue(artistTrackModel.getAllTracksAsList(), Math.floor(Math.random() * artistTrackModel.count));
                                player.play();
                            }
                        }
                    }
                }
            }
        }

        ListView {
            id: artistTracksListView
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: artistTrackModel
            spacing: 2
            clip: true
            reuseItems: true

            ScrollBar.vertical: ScrollBar { active: artistTracksListView.moving || hovered }

            delegate: TrackRow {
                width: artistTracksListView.width - (artistTracksListView.ScrollBar.vertical.visible ? 12 : 0)
                trackData: artistTrackModel.get(index)
                trackIndex: index
                isCurrentTrack: player.hasTrack && (player.currentFilePath === model.filePath)
                isPlaying: isCurrentTrack && player.isPlaying
                isLiked: model.rating === 1
                isDisliked: model.rating === -1

                onPlayClicked: {
                    player.setQueue(artistTrackModel.getAllTracksAsList(), index);
                }

                onLikeClicked: {
                    player.setTrackRating(model.filePath, isLiked ? 0 : 1);
                }

                onContextMenuRequested: (mx, my) => {
                    trackContextMenu.openForTrack(artistTrackModel.get(index), this, mx, my);
                }
            }
        }
    }
}
