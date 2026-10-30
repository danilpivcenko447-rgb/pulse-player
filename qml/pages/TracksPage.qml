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
                        player.play();
                    }
                }
            }
        }

        // Выпадающий список сортировки в стиле ExpressiveMenu:
        // тёмная полупрозрачная панель со скруглением, двойная окантовка,
        // hover-подсветка пунктов и плавные анимации раскрытия
        ComboBox {
            id: sortComboBox
            Layout.alignment: Qt.AlignRight
            Layout.preferredWidth: 210
            Accessible.name: qsTr("Сортировка треков")
            model: [qsTr("Порядок библиотеки"), qsTr("По названию"), qsTr("По исполнителю"), qsTr("По альбому"), qsTr("По длительности"), qsTr("Сначала изменённые")]
            onActivated: trackModel.sortMode = ["default", "title", "artist", "album", "duration", "newest"][currentIndex]

            // Полупрозрачный фон и окантовка как у ExpressiveMenu
            background: Rectangle {
                implicitHeight: 40
                radius: Theme.radiusSmall
                color: Qt.rgba(Theme.surfaceContainerHighest.r, Theme.surfaceContainerHighest.g, Theme.surfaceContainerHighest.b, 0.92)
                border.color: sortComboBox.hovered
                    ? (Theme.isDark ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0, 0, 0, 0.20))
                    : (Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12))
                border.width: 1
                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
            }

            contentItem: Text {
                leftPadding: 12
                rightPadding: 34
                topPadding: 10
                bottomPadding: 10
                text: sortComboBox.displayText
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                color: Theme.textPrimary
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }

            // Индикатор-стрелка, как в референсе
            indicator: Canvas {
                x: sortComboBox.width - width - 10
                y: (sortComboBox.height - height) / 2
                width: 12
                height: 8
                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    ctx.strokeStyle = Theme.textSecondary;
                    ctx.lineWidth = 1.6;
                    ctx.beginPath();
                    ctx.moveTo(0, 0);
                    ctx.lineTo(width / 2, height);
                    ctx.lineTo(width, 0);
                    ctx.stroke();
                }
                Connections {
                    target: sortComboBox.popup
                    function onOpened() { arrowCanvas.requestPaint() }
                    function onClosed() { arrowCanvas.requestPaint() }
                }
                opacity: sortComboBox.popup.visible ? 1 : 0.9
            }
            // доступ к Canvas из Connections выше
            property Canvas arrowCanvas: null
            Component.onCompleted: arrowCanvas = indicator

            // Выпадающая панель в стиле ExpressiveMenu
            popup: Popup {
                y: sortComboBox.height + 6
                width: sortComboBox.width
                padding: 6
                implicitHeight: contentItem.implicitHeight + 12

                background: Rectangle {
                    radius: Theme.radiusLarge
                    color: Qt.rgba(Theme.surfaceContainerHighest.r, Theme.surfaceContainerHighest.g, Theme.surfaceContainerHighest.b, 0.92)
                    border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
                    border.width: 1

                    // Внутренняя светлая окантовка, как в ExpressiveMenu
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        radius: Theme.radiusLarge - 1
                        color: "transparent"
                        border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(255, 255, 255, 0.4)
                        border.width: 1
                    }
                }

                contentItem: ListView {
                    clip: true
                    implicitHeight: contentHeight
                    model: sortComboBox.popup.visible ? sortComboBox.delegateModel : null
                    currentIndex: sortComboBox.highlightedIndex
                    interactive: false
                }
            }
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
