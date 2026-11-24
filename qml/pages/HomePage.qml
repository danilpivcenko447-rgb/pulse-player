import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import MusicPlayer
import "../components"

ScrollView {
    id: root

    required property var player
    required property var playlistManager
    required property var trackModel
    required property var statsManager

    signal openDailyPlaylist()
    signal openTracks()
    signal openFavorites()
    signal openPulseWrapped()

    contentWidth: availableWidth
    clip: true
    topPadding: 16
    bottomPadding: 16
    leftPadding: 16
    rightPadding: 16

    ColumnLayout {
        width: root.availableWidth
        spacing: 24

        // Приветствие по времени суток
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            Text {
                text: {
                    const hour = new Date().getHours();
                    if (hour >= 5 && hour < 12) return qsTr("Доброе утро");
                    if (hour >= 12 && hour < 18) return qsTr("Добрый день");
                    if (hour >= 18 && hour < 23) return qsTr("Добрый вечер");
                    return qsTr("Доброй ночи");
                }
                font.family: Theme.fontDisplay
                font.pixelSize: 28
                font.bold: true
                color: Theme.textPrimary
            }

            Text {
                text: qsTr("Ваша музыка всегда с вами")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                color: Theme.textSecondary
            }
        }

        // Большая Hero-карточка: Плейлист дня
        Card {
            Layout.fillWidth: true
            implicitHeight: 120
            level: "high"
            interactive: true
            onClicked: root.openDailyPlaylist()

            RowLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 16

                // 2x2 коллаж обложек
                Item {
                    id: dailyCollageBox
                    width: 88
                    height: 88
                    implicitWidth: 88
                    implicitHeight: 88
                    Layout.preferredWidth: 88
                    Layout.preferredHeight: 88
                    Layout.alignment: Qt.AlignVCenter

                    Item {
                        id: dailyCollageContent
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true

                        Rectangle {
                            anchors.fill: parent
                            color: Theme.surfaceContainerHighest
                        }

                        Grid {
                            anchors.fill: parent
                            columns: 2
                            rows: 2

                            Repeater {
                                model: 4
                                delegate: Rectangle {
                                    width: 44
                                    height: 44
                                    color: Theme.surfaceContainer

                                    Image {
                                        id: cellImage
                                        anchors.fill: parent
                                        source: (playlistManager && playlistManager.dailyCovers && index < playlistManager.dailyCovers.length) ? playlistManager.dailyCovers[index] : ""
                                        sourceSize: Qt.size(88, 88)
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
                        id: dailyCollageMask
                        anchors.fill: parent
                        radius: Theme.radiusMedium
                        color: "black"
                        visible: false
                        layer.enabled: true
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: dailyCollageContent
                        maskEnabled: true
                        maskSource: dailyCollageMask
                    }
                }

                // Инфо плейлиста
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    RowLayout {
                        spacing: 8
                        Chip {
                            text: qsTr("МИКС ДНЯ")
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
                        font.pixelSize: 20
                        font.bold: true
                        color: Theme.textPrimary
                    }

                    Text {
                        text: Theme.tracks(playlistManager.dailyTrackCount) + qsTr(" • %2 • Персональная подборка").arg(playlistManager.dailyDurationFormatted)
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                    }
                }

                // Распорка для выравнивания кнопок точно по правому краю карточки
                Item {
                    Layout.fillWidth: true
                }

                // Кнопки управления (прижаты к правому краю карточки)
                RowLayout {
                    Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                    spacing: 8

                    ExpressiveButton {
                        variant: "filled"
                        iconName: "play_arrow"
                        text: qsTr("Слушать")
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
                }
            }
        }

        // Карточка Pulse Wrapped (Итоги прослушиваний)
        Card {
            Layout.fillWidth: true
            implicitHeight: 92
            level: "high"
            interactive: true
            onClicked: root.openPulseWrapped()

            RowLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 16

                Rectangle {
                    Layout.preferredWidth: 56
                    Layout.preferredHeight: 56
                    Layout.alignment: Qt.AlignVCenter
                    radius: Theme.radiusMedium
                    color: Theme.alpha(Theme.primary, 0.18)
                    border.color: Theme.alpha(Theme.primary, 0.40)
                    border.width: 1

                    Icon {
                        anchors.centerIn: parent
                        name: "auto_awesome"
                        size: 26
                        color: Theme.primary
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 4

                    RowLayout {
                        spacing: 8
                        Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter

                        Text {
                            text: qsTr("Pulse Wrapped")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 18
                            font.bold: true
                            color: Theme.textPrimary
                            Layout.alignment: Qt.AlignVCenter
                        }

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            implicitHeight: 20
                            implicitWidth: badgeText.implicitWidth + 14
                            radius: 10
                            color: Theme.primary

                            Text {
                                id: badgeText
                                anchors.centerIn: parent
                                text: qsTr("ИТОГИ")
                                font.family: Theme.fontFamily
                                font.pixelSize: 9
                                font.bold: true
                                color: Theme.primaryText
                            }
                        }
                    }

                    Text {
                        text: qsTr("Ваши музыкальные итоги: главный артист, топ-5 треков и время в наушниках")
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                ExpressiveButton {
                    variant: "tonal"
                    iconName: "play_arrow"
                    text: qsTr("Смотреть")
                    Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                    onClicked: root.openPulseWrapped()
                }
            }
        }

        // Секция: Быстрый старт (карточки с четкой окантовкой)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 12

            Text {
                text: qsTr("Быстрый старт")
                font.family: Theme.fontDisplay
                font.pixelSize: 18
                font.bold: true
                color: Theme.textPrimary
            }

            GridLayout {
                Layout.fillWidth: true
                columns: root.availableWidth > 800 ? 4 : 2
                rowSpacing: 12
                columnSpacing: 12

                // 1. Вся музыка
                Card {
                    Layout.fillWidth: true
                    implicitHeight: 74
                    level: "container"
                    interactive: true
                    onClicked: root.openTracks()

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 12

                        Rectangle {
                            implicitWidth: 46
                            implicitHeight: 46
                            radius: Theme.radiusMedium
                            color: Theme.primaryContainer

                            Icon {
                                anchors.centerIn: parent
                                name: "music_note"
                                size: 24
                                color: Theme.primaryContainerText
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: qsTr("Вся музыка")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: Theme.tracks(trackModel.count)
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                }

                // 2. Случайный трек
                Card {
                    Layout.fillWidth: true
                    implicitHeight: 74
                    level: "container"
                    interactive: true
                    onClicked: {
                        if (trackModel.count > 0) {
                            player.shuffle = true;
                            player.setQueue(trackModel.getAllTracksAsList(), Math.floor(Math.random() * trackModel.count));
                            player.play();
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 12

                        Rectangle {
                            implicitWidth: 46
                            implicitHeight: 46
                            radius: Theme.radiusMedium
                            color: Theme.secondaryContainer

                            Icon {
                                anchors.centerIn: parent
                                name: "shuffle"
                                size: 24
                                color: Theme.secondaryContainerText
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: qsTr("Случайный трек")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: qsTr("Включить наугад")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                }

                // 3. Любимые треки
                Card {
                    Layout.fillWidth: true
                    implicitHeight: 74
                    level: "container"
                    interactive: true
                    onClicked: root.openFavorites()

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 12

                        Rectangle {
                            implicitWidth: 46
                            implicitHeight: 46
                            radius: Theme.radiusMedium
                            color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.20)

                            Icon {
                                anchors.centerIn: parent
                                name: "favorite"
                                size: 24
                                color: Theme.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: qsTr("Избранное")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: qsTr("Любимая музыка")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                }
            }
        }

        // Секция: Продолжить прослушивание (если активен трек)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 10
            visible: player && player.hasTrack

            Text {
                text: qsTr("Продолжить прослушивание")
                font.family: Theme.fontDisplay
                font.pixelSize: 18
                font.bold: true
                color: Theme.textPrimary
            }

            Card {
                Layout.fillWidth: true
                implicitHeight: 80
                level: "high"
                interactive: true
                onClicked: player.togglePlayPause()

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 14

                    // Обложка трека
                    Rectangle {
                        Layout.preferredWidth: 52
                        Layout.preferredHeight: 52
                        radius: Theme.radiusMedium
                        color: Theme.surfaceContainerHighest

                        RoundedImage {
                            anchors.fill: parent
                            radius: Theme.radiusMedium
                            source: (player && player.coverArtUrl) ? player.coverArtUrl : ""
                            sourceSize: Qt.size(104, 104)
                            visible: player && player.hasCover
                            fillMode: Image.PreserveAspectCrop
                            cache: true
                        }

                        Icon {
                            anchors.centerIn: parent
                            name: "music_note"
                            size: 26
                            color: Theme.textTertiary
                            visible: !player || !player.hasCover
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            text: (player && player.hasTrack) ? player.trackTitle : ""
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            text: (player && player.hasTrack) ? (player.artist + (player.album ? ("  •  " + player.album) : "")) : ""
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    // Кнопка Play/Pause
                    Rectangle {
                        implicitWidth: 44
                        implicitHeight: 44
                        radius: 22
                        color: Theme.primary

                        Icon {
                            anchors.centerIn: parent
                            name: (player && player.isPlaying) ? "pause" : "play_arrow"
                            size: 24
                            color: Theme.primaryText
                        }
                    }
                }
            }
        }

        Item { Layout.preferredHeight: 16 }
    }
}
