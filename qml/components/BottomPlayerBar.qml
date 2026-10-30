import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

GlassSurface {
    id: root

    property var player
    property var eqManager
    property var spatialManager: null
    property bool queueDrawerOpen: false
    property bool isAlwaysOnTop: false
    property bool focusMode: false
    property bool lyricsActive: false

    signal openNowPlaying()
    signal toggleQueueDrawer()
    signal openLyrics()
    signal exitFocusMode()
    signal openEqualizer()
    signal toggleMiniPlayer()
    signal toggleAlwaysOnTop()
    signal openTrackProperties()
    signal openTagEditor()

    implicitHeight: 104
    radius: Theme.radiusCard
    elevationShadow: true
    dynamicTint: (root.player && root.player.hasTrack) ? Theme.primary : "transparent"
    // В темной теме держим поверхность глубокой и темной с тонким контуром
    surfaceColor: Theme.surfaceContainerLow
    border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.09) : Qt.rgba(0, 0, 0, 0.08)
    border.width: 1
    clip: false

    // Тонкая линия прогресса сверху панели
    Item {
        id: progressBarContainer
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        height: 22
        z: 10

        Text {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            text: root.player ? root.player.positionText : "00:00"
            color: Theme.textSecondary; font.pixelSize: 10; font.family: Theme.fontFamily
        }
        Text {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: root.player ? root.player.durationText : "00:00"
            color: Theme.textSecondary; font.pixelSize: 10; font.family: Theme.fontFamily
        }
        // Таймер троттлинга перемотки
        Timer {
            id: seekThrottleTimer
            interval: 70
            repeat: false
            onTriggered: {
                if (positionSlider.pressed && root.player) {
                    root.player.setPosition(positionSlider.value);
                }
            }
        }

        // Всплывающая подсказка с временем при наведении
        Rectangle {
            id: hoverTooltip
            visible: progressMouseArea.containsMouse && !positionSlider.pressed && root.player && root.player.hasTrack && root.player.duration > 0
            z: 30
            width: hoverTimeText.implicitWidth + 12
            height: 22
            radius: Theme.radiusSmall
            color: Theme.surfaceContainerHighest
            border.color: Theme.outlineVariant
            border.width: 1
            opacity: visible ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

            x: {
                var rawX = progressMouseArea.mouseX - width / 2;
                return Math.max(0, Math.min(progressBarContainer.width - width, rawX));
            }
            y: -24

            Text {
                id: hoverTimeText
                anchors.centerIn: parent
                text: {
                    if (!root.player || root.player.duration <= 0 || progressBarContainer.width <= 0) return "";
                    var ratio = Math.max(0, Math.min(1.0, progressMouseArea.mouseX / progressBarContainer.width));
                    return root.player.formatTime(ratio * root.player.duration);
                }
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
                color: Theme.textPrimary
            }
        }

        Slider {
            id: positionSlider
            Accessible.name: qsTr("Позиция воспроизведения")
            Accessible.description: root.player ? root.player.positionText + " / " + root.player.durationText : ""
            anchors.fill: parent
            anchors.leftMargin: 46
            anchors.rightMargin: 46
            anchors.topMargin: 4
            from: 0
            to: (root.player && root.player.duration > 0) ? root.player.duration : 1
            enabled: root.player && root.player.hasTrack && root.player.duration > 0

            Binding on value {
                when: !positionSlider.pressed && root.player
                value: root.player ? root.player.position : 0
                restoreMode: Binding.RestoreBinding
            }

            onMoved: {
                if (!seekThrottleTimer.running) {
                    seekThrottleTimer.start();
                }
            }

            onPressedChanged: {
                if (!pressed && root.player) {
                    seekThrottleTimer.stop();
                    root.player.setPosition(value);
                }
            }

            MouseArea {
                id: progressMouseArea
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                cursorShape: Qt.PointingHandCursor
                onWheel: (wheel) => {
                    if (!root.player || root.player.duration <= 0) return;
                    const step = 5000;
                    const delta = wheel.angleDelta.y > 0 ? step : -step;
                    const newPos = Math.max(0, Math.min(root.player.duration, root.player.position + delta));
                    root.player.setPosition(newPos);
                }
            }

            background: Rectangle {
                id: progressTrackBg
                anchors.centerIn: parent
                width: parent.availableWidth
                height: (positionSlider.hovered || positionSlider.pressed) ? 6 : 3
                radius: height / 2
                color: Theme.surfaceContainerHighest

                Behavior on height { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                // Подсветка прогресса при наведении
                Rectangle {
                    visible: positionSlider.hovered && !positionSlider.pressed && progressMouseArea.mouseX > 0
                    x: 0
                    y: 0
                    width: Math.min(progressTrackBg.width, Math.max(0, progressMouseArea.mouseX))
                    height: parent.height
                    radius: parent.radius
                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.25)
                }

                // Сыгранное время
                Rectangle {
                    readonly property real safeDur: (root.player && root.player.duration > 0) ? root.player.duration : 0
                    readonly property real safeRatio: (safeDur > 0 && root.player)
                        ? Math.max(0.0, Math.min(1.0, root.player.position / safeDur))
                        : 0.0

                    width: Math.min(parent.width, Math.max(0, (positionSlider.pressed ? positionSlider.visualPosition : safeRatio) * parent.width))
                    height: parent.height
                    radius: parent.radius
                    color: Theme.primary

                    Behavior on width {
                        enabled: !positionSlider.pressed && root.player && root.player.isPlaying
                        NumberAnimation { duration: Theme.duration(200); easing.type: Easing.Linear }
                    }
                }
            }

            handle: Rectangle {
                readonly property real safeDur: (root.player && root.player.duration > 0) ? root.player.duration : 0
                readonly property real safeRatio: (safeDur > 0 && root.player)
                    ? Math.max(0.0, Math.min(1.0, root.player.position / safeDur))
                    : 0.0
                readonly property real ratio: positionSlider.pressed ? positionSlider.visualPosition : safeRatio

                x: positionSlider.leftPadding + ratio * (positionSlider.availableWidth - width)
                y: positionSlider.topPadding + positionSlider.availableHeight / 2 - height / 2
                width: positionSlider.pressed ? 14 : (positionSlider.hovered ? 12 : 0)
                height: width
                radius: width / 2
                color: Theme.primary
                visible: width > 0

                Behavior on width { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
            }
        }
    }

    // Содержимое нижней панели: 3 зоны
    RowLayout {
        anchors.fill: parent
        anchors.topMargin: 24
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        anchors.bottomMargin: 8
        spacing: 12

        // ================== ЛЕВАЯ ЗОНА: Обложка + Название + Лайк ==================
        RowLayout {
            Layout.preferredWidth: 330
            Layout.fillWidth: false
            spacing: 12

            // Кликабельная обложка с индикатором
            Item {
                implicitWidth: 48
                implicitHeight: 48

                // Мягкое неоновое свечение за обложкой текущего трека
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width + 8
                    height: parent.height + 8
                    radius: Theme.radiusMedium + 2
                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35)
                    visible: root.player && root.player.isPlaying && root.player.hasCover
                    opacity: visible ? 0.85 : 0.0
                    Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }
                }

                Rectangle {
                    id: coverRect
                    anchors.fill: parent
                    radius: Theme.radiusMedium
                    color: Theme.surfaceContainerHigh
                    clip: true

                    Image {
                        anchors.fill: parent
                        source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
                        visible: root.player && root.player.hasCover && status === Image.Ready
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        mipmap: true
                    }

                    Icon {
                        anchors.centerIn: parent
                        name: "music_note"
                        size: 24
                        color: Theme.textTertiary
                        visible: !root.player || !root.player.hasCover
                    }

                    // Оверлей стрелки при наведении
                    Rectangle {
                        anchors.fill: parent
                        color: Qt.rgba(0, 0, 0, 0.45)
                        opacity: coverMouse.containsMouse ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

                        Icon {
                            anchors.centerIn: parent
                            name: "expand"
                            size: 20
                            color: "#FFFFFF"
                        }
                    }
                }

                MouseArea {
                    id: coverMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openNowPlaying()
                }
            }

            // Название и исполнитель + плашка качества (клик открывает Now Playing)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                Text {
                    id: titleText
                    text: (root.player && root.player.hasTrack) ? root.player.trackTitle : qsTr("Нет активного трека")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    font.bold: true
                    color: titleMouse.containsMouse ? Theme.primary : Theme.textPrimary
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }

                    MouseArea {
                        id: titleMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.openNowPlaying()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        id: artistText
                        text: (root.player && root.player.hasTrack) ? (root.player.artist || qsTr("Неизвестный исполнитель")) : qsTr("Выберите музыку для воспроизведения")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: artistMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true

                        MouseArea {
                            id: artistMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openNowPlaying()
                        }
                    }

                    // Информационная плашка формата/качества аудио (Audio Specs Chip)
                    FormatChip {
                        id: audioSpecsChip
                        compact: true
                        player: root.player
                        spatialManager: root.spatialManager
                        formatText: (root.player && root.player.currentFormatInfo) ? root.player.currentFormatInfo : ""
                        visible: root.player && root.player.hasTrack && formatText !== ""
                        onClicked: root.openTrackProperties()
                    }
                }
            }

            // Кнопка Лайк
            IconButton {
                id: likeBtn
                visible: root.player && root.player.hasTrack
                implicitWidth: 36
                implicitHeight: 36
                iconSize: 20
                iconName: (root.player && root.player.currentTrackRating === 1) ? "favorite" : "favorite_border"
                iconColor: (root.player && root.player.currentTrackRating === 1) ? Theme.primary : Theme.textSecondary
                tooltipText: (root.player && root.player.currentTrackRating === 1) ? qsTr("Удалить из избранного (Ctrl+F)") : qsTr("В избранное (Ctrl+F)")
                onClicked: if (root.player) root.player.toggleLike()
            }
        }

        // Распорка
        Item { Layout.fillWidth: true }

        // ================== ЦЕНТРАЛЬНАЯ ЗОНА: Элементы управления ==================
        RowLayout {
            spacing: 10
            Layout.alignment: Qt.AlignHCenter

            // Случайный порядок
            IconButton {
                id: shuffleBtn
                implicitWidth: 38
                implicitHeight: 38
                iconSize: 20
                iconName: "shuffle"
                checked: root.player && root.player.shuffle
                tooltipText: (root.player && root.player.shuffle) ? qsTr("Случайный порядок: ВКЛ (Ctrl+S)") : qsTr("Случайный порядок: ВЫКЛ (Ctrl+S)")
                onClicked: if (root.player) root.player.toggleShuffle()
            }

            // Предыдущий трек
            IconButton {
                id: prevBtn
                enabled: root.player && root.player.hasTrack
                implicitWidth: 38
                implicitHeight: 38
                iconSize: 22
                iconName: "skip_previous"
                tooltipText: qsTr("Предыдущий трек (Ctrl+Left)")
                onClicked: if (root.player) root.player.playPrevious()
            }

            // Большая центральная кнопка Play / Pause
            Button {
                id: playPauseBtn
                Accessible.name: root.player && root.player.isPlaying ? qsTr("Пауза") : qsTr("Воспроизвести")
                enabled: root.player && (root.player.hasTrack || root.player.queueCount > 0)
                implicitWidth: 52
                implicitHeight: 52
                padding: 0
                topPadding: 0
                bottomPadding: 0
                leftPadding: 0
                rightPadding: 0
                scale: pressed ? 0.94 : (hovered ? 1.04 : 1.0)
                Behavior on scale {
                    NumberAnimation {
                        duration: Theme.animFast
                        easing.type: Easing.OutCubic
                    }
                }

                onClicked: {
                    if (root.player) {
                        root.player.togglePlayPause();
                    }
                }

                contentItem: Item {
                    Icon {
                        anchors.centerIn: parent
                        name: (root.player && root.player.isPlaying) ? "pause" : "play_arrow"
                        size: 28
                        color: Theme.primaryText
                    }
                }

                background: Rectangle {
                    radius: 26
                    color: playPauseBtn.hovered ? Qt.lighter(Theme.primary, 1.08) : Theme.primary
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }

                    // Верхний оптический блик кнопки
                    Rectangle {
                        anchors.top: parent.top
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.topMargin: 1
                        width: parent.width * 0.72
                        height: 1.5
                        radius: 1
                        color: Qt.rgba(1, 1, 1, 0.40)
                    }
                }
            }

            // Следующий трек
            IconButton {
                id: nextBtn
                enabled: root.player && root.player.hasTrack
                implicitWidth: 38
                implicitHeight: 38
                iconSize: 22
                iconName: "skip_next"
                tooltipText: qsTr("Следующий трек (Ctrl+Right)")
                onClicked: if (root.player) root.player.playNext()
            }

            // Повтор
            IconButton {
                id: repeatBtn
                implicitWidth: 38
                implicitHeight: 38
                iconSize: 20
                iconName: (root.player && root.player.repeatMode === 2) ? "repeat_one" : "repeat"
                checked: root.player && root.player.repeatMode > 0
                tooltipText: {
                    if (!root.player) return "";
                    if (root.player.repeatMode === 2) return qsTr("Повтор одного трека (Ctrl+R)");
                    if (root.player.repeatMode === 1) return qsTr("Повтор всей очереди (Ctrl+R)");
                    return qsTr("Повтор выключен (Ctrl+R)");
                }
                onClicked: {
                    if (root.player) {
                        root.player.repeatMode = (root.player.repeatMode + 1) % 3;
                    }
                }
            }
        }

        // Распорка
        Item { Layout.fillWidth: true }

        // ================== ПРАВАЯ ЗОНА: Громкость, Очередь, Текст, Меню ==================
        RowLayout {
            Layout.preferredWidth: 335
            Layout.fillWidth: false
            spacing: 6
            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter

            // Кнопка Mute
            IconButton {
                id: muteBtn
                implicitWidth: 36
                implicitHeight: 36
                iconSize: 20
                iconName: (!root.player || root.player.volume === 0) ? "volume_off" : "volume_up"
                tooltipText: (!root.player || root.player.volume === 0) ? qsTr("Включить звук") : qsTr("Выключить звук")
                onClicked: {
                    if (root.player) {
                        root.player.volume = (root.player.volume === 0 ? 0.7 : 0);
                    }
                }
            }

            // Слайдер громкости с шагом 2% (0.02) и поддержкой колесика мыши
            Slider {
                id: volumeSlider
                Accessible.name: qsTr("Громкость")
                Accessible.description: Math.round(value * 100) + "%"
                Layout.preferredWidth: 92
                from: 0.0
                to: 1.0
                stepSize: 0.02
                snapMode: Slider.SnapAlways

                Binding on value {
                    when: !volumeSlider.pressed && root.player
                    value: root.player ? root.player.volume : 0.7
                    restoreMode: Binding.RestoreBinding
                }

                onMoved: if (root.player) root.player.setVolume(Math.round(value * 50) / 50)

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.NoButton
                    cursorShape: Qt.PointingHandCursor
                    onWheel: (wheel) => {
                        var delta = wheel.angleDelta.y > 0 ? 0.02 : -0.02;
                        if (root.player) {
                            var newVol = Math.round(Math.max(0.0, Math.min(1.0, root.player.volume + delta)) * 50) / 50;
                            root.player.setVolume(newVol);
                        }
                    }
                }

                background: Rectangle {
                    x: volumeSlider.leftPadding
                    y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                    width: volumeSlider.availableWidth
                    height: (volumeSlider.hovered || volumeSlider.pressed) ? 6 : 4
                    radius: height / 2
                    color: Theme.surfaceContainerHighest

                    Behavior on height { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                    Rectangle {
                        width: Math.min(parent.width, Math.max(0, volumeSlider.visualPosition * parent.width))
                        height: parent.height
                        radius: parent.radius
                        color: Theme.primary
                    }
                }

                handle: Rectangle {
                    x: volumeSlider.leftPadding + volumeSlider.visualPosition * (volumeSlider.availableWidth - width)
                    y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                    width: volumeSlider.pressed ? 14 : (volumeSlider.hovered ? 12 : 8)
                    height: width
                    radius: width / 2
                    color: Theme.primary
                    visible: true

                    Behavior on width { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                }
            }

            // Наглядное отображение процентов громкости (шаг 2%)
            Text {
                id: volumePercentText
                text: Math.round((root.player ? root.player.volume : 0.7) * 100) + "%"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
                font.bold: true
                color: (volumeSlider.hovered || volumeSlider.pressed) ? Theme.primary : Theme.textSecondary
                Layout.preferredWidth: 34
                horizontalAlignment: Text.AlignRight
                Layout.alignment: Qt.AlignVCenter
                Behavior on color { ColorAnimation { duration: Theme.animFast } }
            }

            // Кнопка выбора аудиоустройства (наушники / динамики / ЦАП)
            IconButton {
                id: outputDeviceBtn
                implicitWidth: 36
                implicitHeight: 36
                iconSize: 20
                iconName: (root.player && root.player.currentAudioDeviceIcon) ? root.player.currentAudioDeviceIcon : "output_speaker"
                tooltipText: qsTr("Аудиовыход: %1\nНажмите для выбора устройства").arg((root.player && root.player.currentAudioDeviceName) ? root.player.currentAudioDeviceName : qsTr("По умолчанию"))
                onClicked: outputPicker.open()
            }

            // Очередь воспроизведения
            IconButton {
                id: queueBtn
                implicitWidth: 36
                implicitHeight: 36
                iconSize: 20
                iconName: "queue"
                checked: root.queueDrawerOpen
                tooltipText: qsTr("Очередь воспроизведения (Ctrl+Q)")
                onClicked: root.toggleQueueDrawer()
            }

            // Текст песни
            IconButton {
                id: lyricsBtn
                tooltipText: qsTr("Текст песни")
                implicitWidth: 36
                implicitHeight: 36
                iconSize: 20
                iconName: "lyrics"
                variant: root.lyricsActive ? "tonal" : "standard"
                onClicked: root.openLyrics()
            }

            // Кнопка меню «⋯»
            IconButton {
                id: moreMenuBtn
                implicitWidth: 36
                implicitHeight: 36
                iconSize: 20
                iconName: "more_horiz"
                tooltipText: qsTr("Дополнительные действия")
                onClicked: moreMenu.open()

                ExpressiveMenu {
                    id: moreMenu
                    y: -height - 8
                    x: -width + moreMenuBtn.width

                    MenuItem {
                        text: qsTr("Эквалайзер")
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/equalizer.svg"
                        onTriggered: root.openEqualizer()
                    }

                    MenuItem {
                        text: (spatialManager && spatialManager.enabled)
                            ? qsTr("Пространственный звук: %1").arg(spatialManager.modeName)
                            : qsTr("Пространственный звук (Выкл)")
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/auto_awesome.svg"
                        onTriggered: if (spatialManager) spatialManager.cycleMode()
                    }

                    MenuItem {
                        text: qsTr("Скорость: %1×").arg(Number(root.player ? root.player.playbackRate : 1.0).toFixed(2))
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/play_arrow.svg"
                        onTriggered: if (root.player) root.player.cyclePlaybackRate()
                    }

                    MenuItem {
                        text: (root.player && root.player.skipSilence)
                            ? qsTr("Пропуск тишины: ВКЛ")
                            : qsTr("Пропуск тишины: ВЫКЛ")
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/check.svg"
                        onTriggered: if (root.player) root.player.skipSilence = !root.player.skipSilence
                    }

                    MenuItem {
                        text: qsTr("Компактный мини-плеер")
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/expand.svg"
                        onTriggered: root.toggleMiniPlayer()
                    }

                    MenuItem {
                        text: root.isAlwaysOnTop ? qsTr("Поверх всех окон: ВКЛ") : qsTr("Поверх всех окон: ВЫКЛ")
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/check.svg"
                        onTriggered: root.toggleAlwaysOnTop()
                    }

                    MenuItem {
                        text: (root.player && root.player.isSleepTimerActive)
                            ? qsTr("Таймер сна (%1)").arg(root.player.sleepTimerFormatted)
                            : qsTr("Таймер сна...")
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/restart_alt.svg"
                        onTriggered: sleepTimerMenu.open()
                    }

                    MenuSeparator {}

                    MenuItem {
                        text: qsTr("Не рекомендовать этот трек")
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/thumb_down.svg"
                        enabled: root.player && root.player.hasTrack
                        onTriggered: if (root.player) root.player.toggleDislike()
                    }

                    MenuItem {
                        text: qsTr("Редактировать аудио-теги...")
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/edit.svg"
                        enabled: root.player && root.player.hasTrack
                        onTriggered: root.openTagEditor()
                    }

                    MenuItem {
                        text: qsTr("Аудиовыход (%1)...").arg((root.player && root.player.currentAudioDeviceName) ? root.player.currentAudioDeviceName : qsTr("По умолчанию"))
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/" + ((root.player && root.player.currentAudioDeviceIcon) ? root.player.currentAudioDeviceIcon : "output_speaker") + ".svg"
                        onTriggered: outputPicker.open()
                    }

                    MenuItem {
                        text: qsTr("Свойства аудиофайла...")
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/info.svg"
                        enabled: root.player && root.player.hasTrack
                        onTriggered: root.openTrackProperties()
                    }
                }
            }
        }
    }

    AudioOutputPicker {
        id: outputPicker
        player: root.player
        x: Math.min(parent.width - width - 16, Math.max(16, outputDeviceBtn.x - width / 2))
        y: -height - 12
    }
}
