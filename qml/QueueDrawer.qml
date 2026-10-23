import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Выдвижная панель «Очередь воспроизведения» (Queue Drawer)
Item {
    id: root

    property bool isOpen: false
    signal closeRequested()

    // Предотвращение выхода элементов за границы окна при анимации закрытия
    clip: true

    function scrollToCurrentTrack() {
        if (player.queueIndex >= 0 && queueListView.count > 0) {
            queueListView.positionViewAtIndex(player.queueIndex, ListView.Center);
        }
    }

    onIsOpenChanged: {
        if (isOpen) {
            Qt.callLater(root.scrollToCurrentTrack);
            scrollTimer.restart();
        }
    }

    Timer {
        id: scrollTimer
        interval: 120
        repeat: false
        onTriggered: root.scrollToCurrentTrack()
    }

    anchors.fill: parent
    visible: opacity > 0.001
    opacity: isOpen ? 1.0 : 0.0
    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    // Затемнение фона при открытом Drawer для клика вне панели
    Rectangle {
        id: scrim
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.45)
        opacity: root.isOpen ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 220 } }

        MouseArea {
            anchors.fill: parent
            enabled: root.isOpen
            onClicked: root.closeRequested()
        }
    }

    // Основная выдвигающаяся панель справа
    Rectangle {
        id: drawerPanel
        clip: true
        width: Math.min(360, parent.width * 0.5)
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right

        // Плавная анимация выезда справа
        transform: Translate {
            x: root.isOpen ? 0 : drawerPanel.width
            Behavior on x { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        }

        color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.94)
        border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.10)
        border.width: 1

        // Блик слева
        Rectangle {
            width: 1
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(255, 255, 255, 0.3)
        }

        // Блокируем клики внутри панели, чтобы они не уходили на scrim
        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            // Шапка панели
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                AppIcon {
                    name: "queue"
                    size: 20
                    iconColor: Theme.accent
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: qsTr("Очередь воспроизведения")
                        font.pixelSize: Theme.fontHeader
                        font.bold: true
                        font.family: Theme.fontFamily
                        color: Theme.textPrimary
                    }

                    Text {
                        text: {
                            if (player.queueCount <= 0) return qsTr("Пусто");
                            if (player.shuffle) {
                                return qsTr("%1 треков • В случайном порядке").arg(player.queueCount);
                            }
                            return qsTr("%1 треков в очереди").arg(player.queueCount);
                        }
                        font.pixelSize: Theme.fontCaption
                        font.family: Theme.fontFamily
                        color: player.shuffle ? Theme.accent : Theme.textSecondary
                    }
                }

                // Кнопка быстрого перехода к текущему играющему треку в очереди
                Button {
                    id: scrollToTrackBtn
                    visible: player.queueCount > 0 && player.queueIndex >= 0
                    implicitWidth: 28
                    implicitHeight: 28
                    onClicked: root.scrollToCurrentTrack()
                    ToolTip {
                        visible: scrollToTrackBtn.hovered
                        delay: 300
                        timeout: 4000
                        padding: 6
                        contentItem: Text {
                            text: qsTr("К текущему треку")
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textPrimary
                        }
                        background: Rectangle {
                            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.85)
                            radius: Theme.radiusSmall
                            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                            border.width: 1
                        }
                    }
                    contentItem: AppIcon {
                        anchors.centerIn: parent
                        name: "play_arrow"
                        size: 16
                        iconColor: scrollToTrackBtn.hovered ? Theme.accent : Theme.textSecondary
                    }
                    background: Rectangle {
                        radius: 14
                        color: scrollToTrackBtn.hovered ? (Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.06)) : "transparent"
                    }
                }

                // Кнопка переключения случайного порядка (Shuffle)
                Button {
                    id: shuffleQueueBtn
                    visible: player.queueCount > 0
                    implicitWidth: 28
                    implicitHeight: 28
                    onClicked: {
                        if (!player.isPlaying) {
                            player.shuffle = true;
                            player.reshuffleQueue();
                            player.playQueueIndex(0);
                            player.play();
                        } else {
                            player.toggleShuffle();
                        }
                    }
                    ToolTip {
                        visible: shuffleQueueBtn.hovered
                        delay: 300
                        timeout: 4000
                        padding: 6
                        contentItem: Text {
                            text: player.shuffle ? qsTr("Случайный порядок (ВКЛ)") : qsTr("Включить случайный порядок")
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textPrimary
                        }
                        background: Rectangle {
                            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.85)
                            radius: Theme.radiusSmall
                            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                            border.width: 1
                        }
                    }
                    contentItem: AppIcon {
                        anchors.centerIn: parent
                        name: "shuffle"
                        size: 16
                        iconColor: player.shuffle ? Theme.accent : (shuffleQueueBtn.hovered ? Theme.textPrimary : Theme.textSecondary)
                    }
                    background: Rectangle {
                        radius: 14
                        color: player.shuffle
                            ? (Theme.isDark ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.20) : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14))
                            : (shuffleQueueBtn.hovered ? (Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.06)) : "transparent")
                        border.color: player.shuffle ? Theme.accent : "transparent"
                        border.width: player.shuffle ? 1 : 0
                    }
                }

                // Кнопка очистки очереди
                Button {
                    id: clearQueueBtn
                    visible: player.queueCount > 0
                    implicitHeight: 26
                    text: qsTr("Очистить")
                    onClicked: player.clearQueue()
                    contentItem: Text {
                        text: clearQueueBtn.text
                        font.pixelSize: Theme.fontCaption
                        font.family: Theme.fontFamily
                        color: clearQueueBtn.hovered ? Theme.accent : Theme.textSecondary
                        verticalAlignment: Text.AlignVCenter
                        horizontalAlignment: Text.AlignHCenter
                    }
                    background: Rectangle {
                        radius: Theme.radiusSmall
                        color: clearQueueBtn.hovered ? (Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.06)) : "transparent"
                    }
                }

                // Кнопка закрытия (крестик)
                Button {
                    id: closeQueueBtn
                    implicitWidth: 28
                    implicitHeight: 28
                    onClicked: root.closeRequested()
                    contentItem: Text {
                        text: "✕"
                        font.pixelSize: 14
                        color: closeQueueBtn.hovered ? Theme.textPrimary : Theme.textSecondary
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        radius: 14
                        color: closeQueueBtn.hovered ? (Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.06)) : "transparent"
                    }
                }
            }

            // Разделитель
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
            }

            // Список треков очереди
            ListView {
                id: queueListView
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 4
                boundsBehavior: Flickable.StopAtBounds

                model: player.queueTracks

                ScrollBar.vertical: ScrollBar {
                    active: true
                    width: 6
                }

                delegate: Rectangle {
                    id: queueItemRect
                    width: queueListView.width
                    implicitHeight: 46
                    radius: Theme.radiusSmall
                    color: {
                        const isCurrentPlaying = (modelData.filePath === player.currentFilePath);
                        if (isCurrentPlaying || index === player.queueIndex) {
                            return Theme.isDark ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16) : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12);
                        }
                        return queueItemMouse.containsMouse ? (Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.05)) : "transparent";
                    }

                    Behavior on color { ColorAnimation { duration: 120 } }

                    MouseArea {
                        id: queueItemMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onDoubleClicked: player.playQueueIndex(index)
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton) {
                                trackContextMenu.openForTrack(modelData, queueItemMouse, mouse.x, mouse.y);
                            } else {
                                player.playQueueIndex(index);
                            }
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 8

                        // Индикатор текущего трека: анимированный мини-эквалайзер или номер
                        Item {
                            implicitWidth: 20
                            implicitHeight: 20

                            WaveformBars {
                                anchors.centerIn: parent
                                visible: modelData.filePath === player.currentFilePath
                                playing: player.isPlaying
                                barCount: 3
                                maxHeight: 12
                                barColor: Theme.accent
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: modelData.filePath !== player.currentFilePath
                                text: (index + 1).toString()
                                font.pixelSize: Theme.fontSmall
                                font.family: Theme.fontFamily
                                color: Theme.textSecondary
                            }
                        }

                        // Мини-обложка
                        Rectangle {
                            implicitWidth: 32
                            implicitHeight: 32
                            radius: 4
                            color: Theme.surfaceVariant
                            clip: true

                            Image {
                                anchors.fill: parent
                                source: modelData.coverUri ? modelData.coverUri : ""
                                fillMode: Image.PreserveAspectCrop
                                visible: status === Image.Ready
                            }

                            AppIcon {
                                anchors.centerIn: parent
                                name: "album"
                                size: 16
                                iconColor: Theme.textSecondary
                                visible: !modelData.coverUri
                            }
                        }

                        // Название и исполнитель
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                Layout.fillWidth: true
                                text: modelData.title || qsTr("Без названия")
                                font.pixelSize: Theme.fontBody
                                font.bold: index === player.queueIndex
                                font.family: Theme.fontFamily
                                color: index === player.queueIndex ? Theme.accent : Theme.textPrimary
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: modelData.artist || qsTr("Неизвестный исполнитель")
                                font.pixelSize: Theme.fontSmall
                                font.family: Theme.fontFamily
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                            }
                        }

                        // Кнопка удаления трека из очереди
                        Button {
                            implicitWidth: 24
                            implicitHeight: 24
                            visible: queueItemMouse.containsMouse
                            onClicked: player.removeQueueIndex(index)
                            ToolTip {
                                visible: parent.hovered
                                delay: 300
                                timeout: 4000
                                padding: 6
                                contentItem: Text {
                                    text: qsTr("Удалить из очереди")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textPrimary
                                }
                                background: Rectangle {
                                    color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.85)
                                    radius: Theme.radiusSmall
                                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                    border.width: 1
                                }
                            }
                            contentItem: Text {
                                text: "✕"
                                font.pixelSize: 11
                                color: parent.hovered ? Theme.accent : Theme.textSecondary
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: Rectangle {
                                radius: 12
                                color: parent.hovered ? (Theme.isDark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.08)) : "transparent"
                            }
                        }
                    }
                }
            }

            // Состояние при пустой очереди
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: player.queueCount === 0

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 10

                    AppIcon {
                        Layout.alignment: Qt.AlignHCenter
                        name: "queue"
                        size: 42
                        iconColor: Theme.isDark ? Qt.rgba(1, 1, 1, 0.25) : Qt.rgba(0, 0, 0, 0.25)
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("Очередь воспроизведения пуста")
                        font.pixelSize: Theme.fontHeader
                        font.bold: true
                        font.family: Theme.fontFamily
                        color: Theme.textSecondary
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("Нажмите ПКМ на любом треке,\nчтобы добавить его в очередь")
                        font.pixelSize: Theme.fontSmall
                        font.family: Theme.fontFamily
                        color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.4) : Qt.rgba(0, 0, 0, 0.4)
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }
        }
    }
}
