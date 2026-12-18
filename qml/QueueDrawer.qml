import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

// Выдвижная панель «Очередь воспроизведения» (Queue Drawer)
Item {
    id: root

    property bool isOpen: false
    signal closeRequested()

    z: 100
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
    Behavior on opacity { NumberAnimation { duration: Theme.duration(220); easing.type: Easing.OutCubic } }

    // Затемнение фона при открытом Drawer для клика вне панели
    Rectangle {
        id: scrim
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.45)
        opacity: root.isOpen ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: Theme.duration(220) } }

        MouseArea {
            anchors.fill: parent
            enabled: root.isOpen
            onClicked: root.closeRequested()
        }
    }

    // Выдвигающаяся парящая панель «Очередь» на базе единого компонента GlassPanel
    // Отступы 14 px со всех сторон исключают залом края UV у нижней границы экрана и поддерживают плавающий Liquid Glass вид
    GlassPanel {
        id: drawerPanel
        clip: true
        width: Math.min(460, Math.max(280, parent.width - 28))
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.topMargin: 14
        anchors.bottomMargin: 14
        anchors.rightMargin: 14
        backdrop: Theme.pageBackdropItem
        cornerRadius: Theme.radiusCard
        refraction: true
        elevationShadow: true
        live: root.isOpen
        tint: Theme.alpha(Theme.isDark ? Qt.rgba(0.06, 0.06, 0.09, 1) : Qt.rgba(0.98, 0.98, 0.99, 1), Theme.isDark ? 0.44 : 0.56)

        transform: Translate {
            id: drawerTranslate
            x: root.isOpen ? 0 : (drawerPanel.width + 20)
            Behavior on x { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            // ================== ШАПКА ПАНЕЛИ ==================
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Icon {
                    name: "queue"
                    size: 22
                    color: Theme.primary
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: qsTr("Очередь")
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        font.pixelSize: Theme.fontHeader
                        font.bold: true
                        font.family: Theme.fontFamily
                        color: Theme.textPrimary
                    }

                    Text {
                        text: {
                            if (player.queueCount <= 0) return qsTr("Пусто");
                            if (player.shuffle) {
                                return Theme.tracks(player.queueCount) + qsTr(" • В случайном порядке");
                            }
                            return Theme.tracks(player.queueCount) + qsTr(" в очереди");
                        }
                        font.pixelSize: Theme.fontCaption
                        font.family: Theme.fontFamily
                        color: player.shuffle ? Theme.primary : Theme.textSecondary
                    }
                }

                // Перемешать очередь (случайный порядок)
                IconButton {
                    visible: player.queueCount > 1
                    implicitWidth: 32
                    implicitHeight: 32
                    iconSize: 18
                    iconName: "shuffle"
                    checked: player.shuffle
                    variant: "circle"
                    tooltipText: player.shuffle
                        ? qsTr("Случайный порядок включен (нажмите, чтобы перемешать заново)")
                        : qsTr("Включить случайный порядок")
                    onClicked: {
                        if (!player.shuffle) {
                            player.shuffle = true;
                            root.showQueueToast(qsTr("Случайный порядок включен"));
                        } else {
                            player.reshuffleQueue();
                            root.showQueueToast(qsTr("Очередь перемешана"));
                        }
                    }
                }

                // Сохранить как плейлист
                IconButton {
                    id: savePlBtn
                    visible: player.queueCount > 0
                    implicitWidth: 32
                    implicitHeight: 32
                    iconSize: 18
                    iconName: "save"
                    tooltipText: qsTr("Сохранить как плейлист")
                    onClicked: {
                        var name = qsTr("Очередь %1").arg(Qt.formatDateTime(new Date(), "dd.MM.yyyy hh:mm"));
                        var plId = playlistManager.createPlaylist(name);
                        if (plId > 0) {
                            var trs = player.queueTracks;
                            for (var i = 0; i < trs.length; ++i) {
                                if (trs[i].id) {
                                    playlistManager.addTrackToPlaylist(plId, trs[i].id);
                                }
                            }
                            root.showQueueToast(qsTr("Очередь сохранена как «%1»").arg(name));
                        }
                    }
                }

                // Очистить очередь
                IconButton {
                    visible: player.queueCount > 0
                    implicitWidth: 32
                    implicitHeight: 32
                    iconSize: 18
                    iconName: "delete"
                    tooltipText: qsTr("Очистить очередь")
                    onClicked: player.clearQueue()
                }

                // Закрыть
                IconButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    iconSize: 18
                    iconName: "close"
                    tooltipText: qsTr("Закрыть (Esc)")
                    onClicked: root.closeRequested()
                }
            }

            // Разделитель
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Theme.glassEdge
            }

            // ================== СПИСОК ТРЕКОВ ==================
            ListView {
                id: queueListView
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 4
                boundsBehavior: Flickable.StopAtBounds

                model: player.queueModel

                move: Transition {
                    NumberAnimation { properties: "x,y"; duration: Theme.duration(260); easing.type: Easing.OutCubic }
                }
                moveDisplaced: Transition {
                    NumberAnimation { properties: "x,y"; duration: Theme.duration(260); easing.type: Easing.OutCubic }
                }
                remove: Transition {
                    ParallelAnimation {
                        NumberAnimation { property: "opacity"; to: 0.0; duration: Theme.duration(180); easing.type: Easing.OutCubic }
                        NumberAnimation { property: "scale"; to: 0.94; duration: Theme.duration(180); easing.type: Easing.OutCubic }
                    }
                }
                removeDisplaced: Transition {
                    NumberAnimation { properties: "x,y"; duration: Theme.duration(240); easing.type: Easing.OutCubic }
                }

                ScrollBar.vertical: ScrollBar {
                    active: true
                    width: 6
                }

                delegate: Rectangle {
                    id: queueItemRect
                    width: queueListView.width
                    implicitHeight: 52
                    radius: Theme.radiusMedium
                    readonly property var trackData: model.track || ({})
                    readonly property bool rowHovered: rowHover.hovered || queueItemMouse.containsMouse || playNextBtn.hovered || moveUpBtn.hovered || moveDownBtn.hovered || removeBtn.hovered
                    color: {
                        const isCurrentPlaying = (trackData.filePath === player.currentFilePath);
                        if (isCurrentPlaying || index === player.queueIndex) {
                            return Theme.alpha(Theme.primary, Theme.isDark ? 0.28 : 0.22);
                        }
                        return rowHovered ? Theme.glassButtonHover : "transparent";
                    }

                    Behavior on color { ColorAnimation { duration: Theme.animFast } }

                    // HoverHandler отслеживает наведение на всю строку, не теряя фокус при наведении на дочерние IconButton
                    HoverHandler {
                        id: rowHover
                    }

                    MouseArea {
                        id: queueItemMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onDoubleClicked: player.playQueueIndex(index)
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton) {
                                trackContextMenu.openForTrack(queueItemRect.trackData, queueItemMouse, mouse.x, mouse.y);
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

                        // Индикатор: анимированный мини-эквалайзер или номер
                        Item {
                            implicitWidth: 20
                            implicitHeight: 20

                            WaveformBars {
                                anchors.centerIn: parent
                                visible: queueItemRect.trackData.filePath === player.currentFilePath
                                playing: player.isPlaying
                                barCount: 3
                                maxHeight: 12
                                barColor: Theme.primary
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: queueItemRect.trackData.filePath !== player.currentFilePath
                                text: String(index + 1)
                                font.pixelSize: Theme.fontCaption
                                font.family: Theme.fontFamily
                                color: Theme.textSecondary
                            }
                        }

                        // Мини-обложка (радиус 8)
                        Rectangle {
                            implicitWidth: 36
                            implicitHeight: 36
                            radius: Theme.radiusSmall
                            color: Theme.glassCardFill

                            RoundedImage {
                                id: queueThumb
                                anchors.fill: parent
                                radius: Theme.radiusSmall
                                source: queueItemRect.trackData.coverUri ? queueItemRect.trackData.coverUri : ""
                                fillMode: Image.PreserveAspectCrop
                                visible: hasValidImage
                            }

                            Icon {
                                anchors.centerIn: parent
                                name: "music_note"
                                size: 18
                                color: Theme.glassTextMuted
                                visible: !queueThumb.hasValidImage
                            }
                        }

                        // Название и исполнитель
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                Layout.fillWidth: true
                                text: queueItemRect.trackData.title || qsTr("Без названия")
                                font.pixelSize: Theme.fontBody
                                font.bold: index === player.queueIndex
                                font.family: Theme.fontFamily
                                color: index === player.queueIndex ? Theme.primaryContainerText : Theme.textPrimary
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: queueItemRect.trackData.artist || qsTr("Неизвестный исполнитель")
                                font.pixelSize: Theme.fontCaption
                                font.family: Theme.fontFamily
                                color: index === player.queueIndex ? Theme.primaryContainerText : Theme.textSecondary
                                elide: Text.ElideRight
                            }
                        }

                        // Кнопки управления порядком (Играть следующим / Move Up / Move Down / Remove) при наведении
                        RowLayout {
                            spacing: 2
                            opacity: queueItemRect.rowHovered ? 1.0 : 0.0
                            scale: queueItemRect.rowHovered ? 1.0 : 0.92
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                            // Играть следующим (сразу после текущего)
                            IconButton {
                                id: playNextBtn
                                visible: index !== player.queueIndex
                                enabled: player.queueIndex >= 0 && index !== player.queueIndex + 1
                                implicitWidth: 24
                                implicitHeight: 24
                                iconSize: 14
                                iconName: "skip_next"
                                tooltipText: qsTr("Играть следующим")
                                onClicked: player.moveQueueTrackNext(index)
                            }

                            // Вверх
                            IconButton {
                                id: moveUpBtn
                                enabled: index > 0
                                implicitWidth: 24
                                implicitHeight: 24
                                iconSize: 14
                                iconName: "arrow_upward"
                                tooltipText: qsTr("Переместить выше")
                                onClicked: player.moveQueueTrack(index, index - 1)
                            }

                            // Вниз
                            IconButton {
                                id: moveDownBtn
                                enabled: index < player.queueCount - 1
                                implicitWidth: 24
                                implicitHeight: 24
                                iconSize: 14
                                iconName: "arrow_downward"
                                tooltipText: qsTr("Переместить ниже")
                                onClicked: player.moveQueueTrack(index, index + 1)
                            }

                            // Удалить
                            IconButton {
                                id: removeBtn
                                implicitWidth: 24
                                implicitHeight: 24
                                iconSize: 14
                                iconName: "close"
                                tooltipText: qsTr("Удалить из очереди")
                                onClicked: player.removeQueueIndex(index)
                            }
                        }
                    }
                }
            }

            // Пустое состояние
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: player.queueCount === 0

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 12

                    Icon {
                        Layout.alignment: Qt.AlignHCenter
                        name: "queue"
                        size: 48
                        color: Theme.textTertiary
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
                        text: qsTr("Нажмите правой кнопкой мыши на треке,\nчтобы добавить его в очередь")
                        font.pixelSize: Theme.fontCaption
                        font.family: Theme.fontFamily
                        color: Theme.textTertiary
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }
        }
    }

    function showQueueToast(msg) {
        if (typeof showToast === "function") {
            showToast(msg);
        }
    }
}
