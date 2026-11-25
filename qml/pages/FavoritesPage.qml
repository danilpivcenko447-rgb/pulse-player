import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var favoriteTrackModel
    required property var trackContextMenu

    function currentScrollY() {
        return favoriteListView ? favoriteListView.contentY : 0;
    }

    function setScrollY(y) {
        if (favoriteListView) {
            var maxY = Math.max(0, favoriteListView.contentHeight - favoriteListView.height);
            favoriteListView.contentY = Math.min(y, maxY);
        }
    }

    function formatTotalDuration() {
        if (!favoriteTrackModel || favoriteTrackModel.count === 0) return "";
        var totalMs = 0;
        var maxCheck = Math.min(favoriteTrackModel.count, 200);
        for (var i = 0; i < maxCheck; ++i) {
            var tr = favoriteTrackModel.get(i);
            if (tr && tr.durationMs) totalMs += tr.durationMs;
        }
        var totalSec = Math.round(totalMs / 1000);
        var m = Math.floor(totalSec / 60);
        var h = Math.floor(m / 60);
        m = m % 60;
        if (h > 0) {
            return qsTr("%1 ч %2 мин").arg(h).arg(m);
        } else {
            return qsTr("%1 мин").arg(m);
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.pagePadding
        anchors.rightMargin: Theme.pagePadding
        anchors.topMargin: 24
        anchors.bottomMargin: 16
        spacing: 12

        // Верхняя hero-панель избранных треков (единый стиль с DailyPlaylistPage и PlaylistsPage)
        Card {
            Layout.fillWidth: true
            implicitHeight: favHeroCol.implicitHeight + 28
            level: "high"

            ColumnLayout {
                id: favHeroCol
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
                        id: favCoverBox
                        Layout.preferredWidth: 84
                        Layout.preferredHeight: 84

                        Item {
                            id: favCoverContent
                            anchors.fill: parent
                            visible: false
                            layer.enabled: true

                            Rectangle {
                                anchors.fill: parent
                                color: Theme.pillFill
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
                                        color: Theme.cardFill
                                        clip: true

                                        Image {
                                            id: cellImage
                                            anchors.fill: parent
                                            source: (index < favoriteTrackModel.count && favoriteTrackModel.get(index).coverUri) ? favoriteTrackModel.get(index).coverUri : ""
                                            sourceSize: Qt.size(84, 84)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            cache: true
                                        }

                                        Icon {
                                            anchors.centerIn: parent
                                            name: index === 0 ? "favorite" : "music_note"
                                            size: 18
                                            visible: cellImage.status !== Image.Ready
                                            color: index === 0 ? Theme.primary : Theme.textTertiary
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            id: favCoverMask
                            anchors.fill: parent
                            radius: Theme.radiusMedium
                            color: "black"
                            visible: false
                            layer.enabled: true
                        }

                        MultiEffect {
                            anchors.fill: parent
                            source: favCoverContent
                            maskEnabled: true
                            maskSource: favCoverMask
                        }
                    }

                    // Информационный блок, строго выровненный по левому краю рядом с обложкой
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter
                        spacing: 4

                        RowLayout {
                            Layout.alignment: Qt.AlignLeft
                            spacing: 8

                            Chip {
                                text: qsTr("КОЛЛЕКЦИЯ")
                                iconName: "favorite"
                                checked: true
                            }

                            Text {
                                text: "•  " + (Theme.tracks(favoriteTrackModel.count) + (root.formatTotalDuration() !== "" ? (" • " + root.formatTotalDuration()) : ""))
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textTertiary
                                verticalAlignment: Text.AlignVCenter
                            }

                            Item { Layout.fillWidth: true }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Любимые треки")
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.fontHeader
                            font.bold: true
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            Layout.alignment: Qt.AlignLeft
                        }

                        Text {
                            text: favoriteTrackModel.count > 0
                                ? qsTr("Ваша персональная коллекция понравившихся композиций")
                                : qsTr("Нажимайте на сердечко у любых треков, чтобы добавлять их сюда")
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
                    visible: favoriteTrackModel.count > 0

                    ExpressiveButton {
                        variant: "filled"
                        iconName: "play_arrow"
                        text: qsTr("Слушать всё")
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
                        onClicked: {
                            var list = favoriteTrackModel.getAllTracksAsList();
                            if (list.length > 0) {
                                player.shuffle = true;
                                player.setQueue(list, Math.floor(Math.random() * list.length));
                                player.play();
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }
                }
            }
        }

        // Заголовок таблицы треков в стиле Spotify (#, НАЗВАНИЕ, АЛЬБОМ, ДЛИТЕЛЬНОСТЬ)
        Rectangle {
            Layout.fillWidth: true
            height: 28
            color: "transparent"
            visible: favoriteTrackModel.count > 0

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

                // Отступ для миниатюры обложки трека (40px)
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
                color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.08) : Qt.rgba(0, 0, 0, 0.06)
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
            cacheBuffer: 1200
            reuseItems: true
            bottomMargin: Theme.bottomScrollMargin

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
