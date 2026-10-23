import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var trackModel
    required property var trackContextMenu

    signal requestPlayDaily()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        // Заголовок раздела и кнопка перемешивания
        SectionHeader {
            title: qsTr("Все треки")
            subtitle: qsTr("%1 треков в библиотеке").arg(trackModel.count)

            ExpressiveButton {
                variant: "filled"
                iconName: "shuffle"
                text: qsTr("Перемешать всё")
                visible: trackModel.count > 0
                onClicked: {
                    player.shuffle = true;
                    player.setQueue(trackModel.getAllTracksAsList(), Math.floor(Math.random() * trackModel.count));
                    player.play();
                }
            }
        }

        // Список всех треков
        ListView {
            id: tracksListView
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: trackModel
            spacing: 2
            clip: true
            displayMarginBeginning: 200
            displayMarginEnd: 200
            reuseItems: true

            ScrollBar.vertical: ScrollBar {
                active: tracksListView.moving || tracksListView.hovered
            }

            delegate: TrackRow {
                width: tracksListView.width - (tracksListView.ScrollBar.vertical.visible ? 12 : 0)
                trackData: trackModel.get(index)
                trackIndex: index
                isCurrentTrack: player.hasTrack && (player.currentFilePath === model.filePath)
                isPlaying: isCurrentTrack && player.isPlaying
                isLiked: model.rating === 1
                isDisliked: model.rating === -1

                onPlayClicked: {
                    player.setQueue(trackModel.getAllTracksAsList(), index);
                }

                onLikeClicked: {
                    player.setTrackRating(model.filePath, isLiked ? 0 : 1);
                }

                onContextMenuRequested: (mx, my) => {
                    trackContextMenu.openForTrack(trackModel.get(index), this, mx, my);
                }
            }

            // Состояние пустой библиотеки
            EmptyState {
                visible: trackModel.count === 0
                iconName: "music_note"
                title: qsTr("Библиотека пуста")
                subtitle: qsTr("Добавьте папки с музыкой в настройках, чтобы начать прослушивание")
                actionText: qsTr("Перейти в настройки")
                onActionClicked: root.parent.currentSection = 6
            }
        }
    }
}
