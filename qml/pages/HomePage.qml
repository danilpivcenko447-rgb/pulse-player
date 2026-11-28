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

    function currentScrollY() {
        const flick = root.contentItem as Flickable;
        return flick ? flick.contentY : 0;
    }

    function setScrollY(y) {
        const flick = root.contentItem as Flickable;
        if (flick) {
            const maxY = Math.max(0, flick.contentHeight - root.height);
            flick.contentY = Math.min(y, maxY);
        }
    }

    contentWidth: availableWidth
    clip: true
    topPadding: 24
    bottomPadding: Theme.bottomScrollMargin
    leftPadding: Theme.pagePadding
    rightPadding: Theme.pagePadding

    ColumnLayout {
        width: root.availableWidth
        spacing: Theme.spacingBetweenBlocks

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
                anchors.leftMargin: Theme.cardPaddingHorizontal
                anchors.rightMargin: Theme.cardPaddingHorizontal
                anchors.topMargin: Theme.cardPaddingVertical
                anchors.bottomMargin: Theme.cardPaddingVertical
                spacing: 16

                // 2x2 коллаж обложек
                Item {
                    id: dailyCollageBox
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
                            color: Theme.pillFill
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
                                    color: Theme.cardFill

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
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 4
                    clip: true

                    RowLayout {
                        spacing: 8
                        Layout.alignment: Qt.AlignVCenter

                        Chip {
                            text: qsTr("МИКС ДНЯ")
                            iconName: "auto_awesome"
                            checked: true
                        }
                        Text {
                            text: "•  " + playlistManager.dailyDateFormatted
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textTertiary
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        text: qsTr("Плейлист дня")
                        font.family: Theme.fontDisplay
                        font.pixelSize: 20
                        font.bold: true
                        color: Theme.textPrimary
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        Layout.fillWidth: true
                    }

                    Text {
                        text: Theme.tracks(playlistManager.dailyTrackCount) + qsTr(" • %2 • Персональная подборка").arg(playlistManager.dailyDurationFormatted)
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        Layout.fillWidth: true
                    }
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
                anchors.leftMargin: Theme.cardPaddingHorizontal
                anchors.rightMargin: Theme.cardPaddingHorizontal
                anchors.topMargin: Theme.cardPaddingVertical
                anchors.bottomMargin: Theme.cardPaddingVertical
                spacing: 16

                Rectangle {
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 48
                    Layout.alignment: Qt.AlignVCenter
                    radius: 14
                    color: Theme.pillFill

                    Icon {
                        anchors.centerIn: parent
                        name: "auto_awesome"
                        size: 24
                        color: Theme.primary
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 4
                    clip: true

                    RowLayout {
                        spacing: 8
                        Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter

                        Text {
                            text: qsTr("Pulse Wrapped")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 18
                            font.bold: true
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                            maximumLineCount: 1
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
                        maximumLineCount: 2
                        Layout.fillWidth: true
                    }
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

        // Секция: Быстрый старт (3 одинаковые карточки в ряд)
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

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.spacingItems

                // 1. Вся музыка
                Card {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 74
                    level: "container"
                    interactive: true
                    onClicked: root.openTracks()

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.cardPaddingHorizontal
                        anchors.rightMargin: Theme.cardPaddingHorizontal
                        anchors.topMargin: Theme.cardPaddingVertical
                        anchors.bottomMargin: Theme.cardPaddingVertical
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 44
                            Layout.alignment: Qt.AlignVCenter
                            radius: 12
                            color: Theme.pillFill

                            Icon {
                                anchors.centerIn: parent
                                name: "music_note"
                                size: 22
                                color: Theme.textPrimary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2
                            clip: true

                            Text {
                                text: qsTr("Вся музыка")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                Layout.fillWidth: true
                            }
                            Text {
                                text: Theme.tracks(trackModel.count)
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                Layout.fillWidth: true
                            }
                        }
                    }
                }

                // 2. Случайный трек
                Card {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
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
                        anchors.leftMargin: Theme.cardPaddingHorizontal
                        anchors.rightMargin: Theme.cardPaddingHorizontal
                        anchors.topMargin: Theme.cardPaddingVertical
                        anchors.bottomMargin: Theme.cardPaddingVertical
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 44
                            Layout.alignment: Qt.AlignVCenter
                            radius: 12
                            color: Theme.pillFill

                            Icon {
                                anchors.centerIn: parent
                                name: "shuffle"
                                size: 22
                                color: Theme.textPrimary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2
                            clip: true

                            Text {
                                text: qsTr("Случайный трек")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                Layout.fillWidth: true
                            }
                            Text {
                                text: qsTr("Включить наугад")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                Layout.fillWidth: true
                            }
                        }
                    }
                }

                // 3. Любимые треки
                Card {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 74
                    level: "container"
                    interactive: true
                    onClicked: root.openFavorites()

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.cardPaddingHorizontal
                        anchors.rightMargin: Theme.cardPaddingHorizontal
                        anchors.topMargin: Theme.cardPaddingVertical
                        anchors.bottomMargin: Theme.cardPaddingVertical
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 44
                            Layout.alignment: Qt.AlignVCenter
                            radius: 12
                            color: Theme.pillFill

                            Icon {
                                anchors.centerIn: parent
                                name: "favorite"
                                size: 22
                                color: Theme.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2
                            clip: true

                            Text {
                                text: qsTr("Избранное")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                Layout.fillWidth: true
                            }
                            Text {
                                text: qsTr("Любимая музыка")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                maximumLineCount: 1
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
                    anchors.leftMargin: Theme.cardPaddingHorizontal
                    anchors.rightMargin: Theme.cardPaddingHorizontal
                    anchors.topMargin: Theme.cardPaddingVertical
                    anchors.bottomMargin: Theme.cardPaddingVertical
                    spacing: 14

                    // Обложка трека
                    Rectangle {
                        Layout.preferredWidth: 48
                        Layout.preferredHeight: 48
                        Layout.alignment: Qt.AlignVCenter
                        radius: 12
                        color: Theme.pillFill

                        RoundedImage {
                            anchors.fill: parent
                            radius: 12
                            source: (player && player.coverArtUrl) ? player.coverArtUrl : ""
                            sourceSize: Qt.size(96, 96)
                            visible: player && player.hasCover
                            fillMode: Image.PreserveAspectCrop
                            cache: true
                        }

                        Icon {
                            anchors.centerIn: parent
                            name: "music_note"
                            size: 24
                            color: Theme.textTertiary
                            visible: !player || !player.hasCover
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 2
                        clip: true

                        Text {
                            text: (player && player.hasTrack) ? (player.trackTitle || qsTr("Без названия")) : ""
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            Layout.fillWidth: true
                        }

                        Text {
                            text: (player && player.hasTrack) ? ((player.artist || qsTr("Неизвестный исполнитель")) + (player.album ? ("  •  " + player.album) : "")) : ""
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            Layout.fillWidth: true
                        }
                    }

                    // Кнопка Play/Pause в едином стиле Liquid Glass
                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 44
                        implicitHeight: 44
                        radius: 22
                        clip: true
                        color: Theme.liquidGlass ? Theme.glassFilledBg : Theme.buttonFilledBg
                        border.width: Theme.liquidGlass ? 1 : 0
                        border.color: Theme.liquidGlass ? Theme.glassFilledBorder : "transparent"

                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            visible: Theme.liquidGlass
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Theme.alpha(Theme.glassHighlight, 0.28) }
                                GradientStop { position: 0.45; color: Theme.alpha(Theme.glassHighlight, 0.02) }
                                GradientStop { position: 1.0; color: "transparent" }
                            }
                        }

                        Icon {
                            anchors.centerIn: parent
                            name: (player && player.isPlaying) ? "pause" : "play_arrow"
                            size: 22
                            color: Theme.liquidGlass ? Theme.glassFilledText : Theme.buttonFilledText
                        }
                    }
                }
            }
        }

        Item { Layout.preferredHeight: 16 }
    }
}
