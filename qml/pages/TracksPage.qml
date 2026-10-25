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
    signal addFolder()
    signal openFiles()
    signal clearSearch()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        // Заголовок раздела и кнопка перемешивания
        SectionHeader {
            Layout.fillWidth: true
            title: trackModel.filterText.length > 0 ? qsTr("Результаты поиска") : qsTr("Все треки")
            subtitle: trackModel.filterText.length > 0 ? qsTr("Найдено: %1").arg(Theme.tracks(trackModel.count)) : Theme.tracks(trackModel.count)

            ExpressiveButton {
                text: qsTr("Открыть файлы")
                iconName: "audio_file"
                onClicked: root.openFiles()
            }
            ExpressiveButton {
                variant: "filled"
                iconName: "shuffle"
                text: qsTr("Перемешать всё")
                visible: trackModel.count > 0
                onClicked: {
                    if (trackModel.count > 0) {
                        player.shuffle = true;
                        const randIdx = Math.floor(Math.random() * trackModel.count);
                        player.setQueue(trackModel.getAllTracksAsList(), randIdx);
                    }
                }
            }
        }

        ComboBox {
            Layout.alignment: Qt.AlignRight
            Layout.preferredWidth: 210
            Accessible.name: qsTr("Сортировка треков")
            model: [qsTr("Порядок библиотеки"), qsTr("По названию"), qsTr("По исполнителю"), qsTr("По альбому"), qsTr("По длительности"), qsTr("Сначала изменённые")]
            onActivated: trackModel.sortMode = ["default", "title", "artist", "album", "duration", "newest"][currentIndex]
        }
        // Список всех треков
        ListView {
            id: tracksListView
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: trackModel
            currentIndex: -1
            highlightFollowsCurrentItem: false
            spacing: 2
            clip: true
            displayMarginBeginning: 200
            displayMarginEnd: 200
            reuseItems: true

            ScrollBar.vertical: ScrollBar {
                active: tracksListView.moving || hovered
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
                title: trackModel.filterText.length > 0 ? qsTr("Ничего не найдено") : qsTr("Библиотека пуста")
                subtitle: trackModel.filterText.length > 0 ? qsTr("Измените запрос или очистите поиск") : qsTr("Добавьте папку или перетащите сюда музыку из Проводника")
                actionText: trackModel.filterText.length > 0 ? qsTr("Очистить поиск") : qsTr("Добавить папку")
                onActionClicked: { if (trackModel.filterText.length > 0) root.clearSearch(); else root.addFolder(); }
            }
        }
    }
}
