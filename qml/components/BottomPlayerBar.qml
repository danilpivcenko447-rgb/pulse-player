import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import ".."

GlassSurface {
    id: root

    property var player
    property var eqManager
    property var spatialManager: null
    property var wasapiManager: null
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
    signal addCurrentTrackToPlaylist()
    signal toggleFloatingLyrics()
    property bool floatingLyricsActive: false
    property bool coverHidden: false

    implicitHeight: 96
    radius: Theme.radiusCard
    elevationShadow: false
    dynamicTint: "transparent"
    surfaceColor: Theme.surfaceContainerLow
    clip: true

    function getCoverGlobalRect(targetItem) {
        if (!targetItem || !bottomBarCoverItem) return Qt.rect(36, height - 70, 46, 46);
        var p = bottomBarCoverItem.mapToItem(targetItem, 0, 0);
        var w = bottomBarCoverItem.width > 0 ? bottomBarCoverItem.width : 46;
        var h = bottomBarCoverItem.height > 0 ? bottomBarCoverItem.height : 46;
        return Qt.rect(p.x, p.y, w, h);
    }



    // Тонкая линия прогресса сверху панели с таймкодами по краям (как в PixelPlayer)
    Item {
        id: progressBarContainer
        anchors.top: parent.top
        anchors.topMargin: 8
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        height: 18
        z: 10

        Text {
            id: positionTextItem
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: root.player ? root.player.positionText : "00:00"
            color: Qt.rgba(255, 255, 255, 0.72)
            font.pixelSize: 11
            font.family: Theme.fontFamily
            font.weight: Font.Medium
        }

        Text {
            id: durationTextItem
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.player ? root.player.durationText : "00:00"
            color: Qt.rgba(255, 255, 255, 0.72)
            font.pixelSize: 11
            font.family: Theme.fontFamily
            font.weight: Font.Medium
        }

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
            visible: progressHoverHandler.hovered && !positionSlider.pressed && root.player && root.player.hasTrack && root.player.duration > 0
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
                var rawX = positionSlider.x + progressHoverHandler.point.position.x - width / 2;
                return Math.max(0, Math.min(progressBarContainer.width - width, rawX));
            }
            y: -24

            Text {
                id: hoverTimeText
                anchors.centerIn: parent
                text: {
                    if (!root.player || root.player.duration <= 0 || positionSlider.availableWidth <= 0) return "";
                    var ratio = Math.max(0, Math.min(1.0, (progressHoverHandler.point.position.x - positionSlider.leftPadding) / positionSlider.availableWidth));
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

            HoverHandler {
                id: progressHoverHandler
                cursorShape: Qt.PointingHandCursor
            }

            WheelHandler {
                target: positionSlider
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
                width: positionSlider.availableWidth
                height: (positionSlider.hovered || positionSlider.pressed) ? 6 : 4
                radius: height / 2
                color: Qt.rgba(255, 255, 255, 0.13)
                border.color: Qt.rgba(255, 255, 255, 0.10)
                border.width: 1
                clip: false

                Behavior on height { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                // Подсветка прогресса при наведении (hover preview)
                Rectangle {
                    visible: positionSlider.hovered && !positionSlider.pressed && progressHoverHandler.point.position.x > 0
                    x: 0
                    y: 0
                    width: Math.min(progressTrackBg.width, Math.max(0, progressHoverHandler.point.position.x))
                    height: parent.height
                    radius: parent.radius
                    color: Qt.rgba(255, 255, 255, 0.20)
                }

                // Заполненная часть (нейтральный прозрачный / белый стиль, без цвета обложки и без полос)
                Rectangle {
                    id: playedBar
                    readonly property real safeDur: (root.player && root.player.duration > 0) ? root.player.duration : 0
                    readonly property real safeRatio: (safeDur > 0 && root.player)
                        ? Math.max(0.0, Math.min(1.0, root.player.position / safeDur))
                        : 0.0

                    width: Math.min(parent.width, Math.max(0, (positionSlider.pressed ? positionSlider.visualPosition : safeRatio) * parent.width))
                    height: parent.height
                    radius: parent.radius
                    color: Qt.rgba(255, 255, 255, 0.92)

                    Behavior on width {
                        enabled: !positionSlider.pressed && root.player && root.player.isPlaying
                        NumberAnimation { duration: Theme.duration(200); easing.type: Easing.Linear }
                    }
                }
            }

            // Бегунок (чистый белый, без цвета обложки и без полос-бликов)
            handle: Rectangle {
                readonly property real safeDur: (root.player && root.player.duration > 0) ? root.player.duration : 0
                readonly property real safeRatio: (safeDur > 0 && root.player)
                    ? Math.max(0.0, Math.min(1.0, root.player.position / safeDur))
                    : 0.0
                readonly property real ratio: positionSlider.pressed ? positionSlider.visualPosition : safeRatio

                x: positionSlider.leftPadding + ratio * (positionSlider.availableWidth - width)
                y: positionSlider.topPadding + positionSlider.availableHeight / 2 - height / 2
                width: positionSlider.pressed ? 13 : (positionSlider.hovered ? 11 : 0)
                height: width
                radius: width / 2
                color: "#FFFFFF"
                visible: width > 0

                Behavior on width { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
            }
        }
    }

    // Содержимое нижней панели: 3 зоны
    RowLayout {
        anchors.fill: parent
        anchors.topMargin: 26
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        anchors.bottomMargin: 8
        spacing: 12

        // ================== ЛЕВАЯ ЗОНА: Обложка + Название + Лайк ==================
        RowLayout {
            Layout.preferredWidth: 320
            Layout.fillWidth: false
            spacing: 12

            // Кликабельная обложка с индикатором
            Item {
                id: bottomBarCoverItem
                implicitWidth: 46
                implicitHeight: 46
                Layout.preferredWidth: 46
                Layout.preferredHeight: 46

                // Во время переходов и раскрытия «Сейчас играет» обложка скрывается,
                // уступая место плавной летящей hero-обложке, и появляется только при посадке на место
                opacity: root.coverHidden ? 0.0 : 1.0

                // Мягкое неоновое свечение за обложкой текущего трека
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width + 6
                    height: parent.height + 6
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

                    RoundedImage {
                        anchors.fill: parent
                        radius: Theme.radiusMedium
                        source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
                        sourceSize: Qt.size(120, 120)
                        visible: !!(root.player && (root.player.hasCover || (root.player.coverArtUrl && root.player.coverArtUrl.length > 0)))
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        mipmap: true
                    }

                    Icon {
                        anchors.centerIn: parent
                        name: "music_note"
                        size: 24
                        color: Theme.textTertiary
                        visible: !root.player || (!root.player.hasCover && (!root.player.coverArtUrl || root.player.coverArtUrl.length === 0))
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusMedium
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
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Открыть экран Сейчас играет")
                    Accessible.onPressAction: root.openNowPlaying()
                    onClicked: root.openNowPlaying()
                }
            }

            // Название и исполнитель + плашка качества (клик открывает Now Playing)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    id: titleText
                    text: (root.player && root.player.hasTrack) ? root.player.trackTitle : qsTr("Нет активного трека")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    font.bold: true
                    color: titleMouse.containsMouse ? "#FFFFFF" : Qt.rgba(255, 255, 255, 0.90)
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

                    // Информационная плашка формата/качества аудио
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

            // Кнопка Лайк с тактильной анимацией Heart Burst
            HeartBurstButton {
                id: likeBtn
                visible: root.player && root.player.hasTrack
                buttonSize: 36
                iconSize: 20
                readonly property bool isSpotifyTrack: {
                    if (!root.player || !root.player.hasTrack) return false;
                    if (root.player.isSpotifyTrack) return true;
                    if (root.player.isOnline) return true;
                    var fp = root.player.currentFilePath || "";
                    return fp.indexOf("spotify:") === 0 || fp.indexOf("online:") === 0 || fp.indexOf("http://") === 0 || fp.indexOf("https://") === 0;
                }
                isFavorite: {
                    if (isSpotifyTrack) {
                        var _sync = SpotifyManager.likedTracks;
                        return typeof SpotifyManager !== "undefined" && SpotifyManager && SpotifyManager.isSpotifyTrackLiked("", root.player.artist, root.player.trackTitle);
                    }
                    return !!(root.player && root.player.currentTrackRating === 1);
                }
                activeColor: isSpotifyTrack ? Theme.spotifyGreen : Theme.primary
                onClicked: {
                    if (!root.player) return;
                    if (isSpotifyTrack) {
                        SpotifyManager.toggleSpotifyTrackLiked("", root.player.artist, root.player.trackTitle, root.player.album, root.player.coverArtUrl, root.player.duration);
                    } else {
                        var wasLiked = (root.player.currentTrackRating === 1);
                        root.player.setRating(wasLiked ? 0 : 1);
                    }
                }
            }
        }

        // Левая распорка для центрирования
        Item { Layout.fillWidth: true }

        // ================== ЦЕНТРАЛЬНАЯ ЗОНА: Элементы управления ==================
        RowLayout {
            spacing: 12
            Layout.alignment: Qt.AlignHCenter

            // Shuffle — круглая кнопка (акцентная при вкл, темная при выкл)
            IconButton {
                id: shuffleBtn
                implicitWidth: 38
                implicitHeight: 38
                iconSize: 18
                iconName: "shuffle"
                variant: "circle"
                checked: root.player && root.player.shuffle
                tooltipText: (root.player && root.player.shuffle) ? qsTr("Случайный порядок: ВКЛ (Ctrl+S)") : qsTr("Случайный порядок: ВЫКЛ (Ctrl+S)")
                onClicked: if (root.player) root.player.toggleShuffle()
            }

            // Предыдущий трек — плоская чистая иконка без круглого фона
            IconButton {
                id: prevBtn
                enabled: root.player && root.player.hasTrack
                implicitWidth: 38
                implicitHeight: 38
                iconSize: 20
                iconName: "skip_previous"
                variant: "glass"
                tooltipText: qsTr("Предыдущий трек (Ctrl+Left)")
                onClicked: if (root.player) root.player.playPrevious()
            }

            // Большая центральная кнопка Play / Pause — Liquid Glass в стеклянном режиме
            Button {
                id: playPauseBtn
                Accessible.name: root.player && root.player.isPlaying ? qsTr("Пауза") : qsTr("Воспроизвести")
                enabled: root.player && (root.player.hasTrack || root.player.queueCount > 0)
                implicitWidth: 54
                implicitHeight: 54
                padding: 0
                scale: pressed ? 0.93 : (hovered ? 1.05 : 1.0)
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
                        size: 26
                        color: Theme.liquidGlass ? "#FFFFFF" : "#111114"
                    }
                }

                background: Item {
                    GlassPanel {
                        anchors.fill: parent
                        visible: Theme.liquidGlass
                        cornerRadius: width / 2
                        elevationShadow: false
                        live: Theme.ambientMotion
                        tint: playPauseBtn.pressed
                            ? Theme.glassFilledPressed
                            : (playPauseBtn.hovered ? Theme.glassFilledHover : Theme.glassFilledBg)
                        fallbackTint: Theme.glassFilledBg
                        edgeColor: Qt.rgba(1, 1, 1, playPauseBtn.hovered ? 0.30 : 0.20)
                        highlightColor: Qt.rgba(1, 1, 1, 0.36)
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: !Theme.liquidGlass
                        radius: width / 2
                        color: playPauseBtn.pressed
                            ? Qt.rgba(215/255, 215/255, 220/255, 1.0)
                            : (playPauseBtn.hovered ? Qt.rgba(242/255, 242/255, 246/255, 1.0) : "#FFFFFF")
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    }
                }
            }

            // Следующий трек
            IconButton {
                id: nextBtn
                enabled: root.player && root.player.hasTrack
                implicitWidth: 38
                implicitHeight: 38
                iconSize: 20
                iconName: "skip_next"
                variant: "glass"
                tooltipText: qsTr("Следующий трек (Ctrl+Right)")
                onClicked: if (root.player) root.player.playNext()
            }

            // Repeat — круглая кнопка
            IconButton {
                id: repeatBtn
                implicitWidth: 38
                implicitHeight: 38
                iconSize: 18
                iconName: (root.player && root.player.repeatMode === 2) ? "repeat_one" : "repeat"
                variant: "circle"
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

            // Скорость воспроизведения — прозрачная стеклянная плашка справа от repeat
            Item {
                id: speedChip
                implicitWidth: 54
                implicitHeight: 30
                Layout.alignment: Qt.AlignVCenter

                scale: speedMouse.pressed ? 0.94 : (speedMouse.containsMouse ? 1.04 : 1.0)
                Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: speedMouse.pressed
                        ? Qt.rgba(255, 255, 255, 0.05)
                        : (speedMouse.containsMouse ? Qt.rgba(255, 255, 255, 0.14) : Qt.rgba(255, 255, 255, 0.08))
                    border.color: Qt.rgba(255, 255, 255, speedMouse.containsMouse ? 0.24 : 0.12)
                    border.width: 1
                }

                Text {
                    anchors.centerIn: parent
                    text: Number(root.player ? root.player.playbackRate : 1.0).toFixed(2) + "×"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontCaption
                    font.bold: true
                    color: "#FFFFFF"
                }

                MouseArea {
                    id: speedMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (root.player) root.player.cyclePlaybackRate()
                }

                ExpressiveToolTip {
                    visible: speedMouse.containsMouse && !speedMouse.pressed
                    text: qsTr("Скорость воспроизведения (клик для изменения)")
                }
            }
        }

        // Правая распорка с аккуратным мини-визуализатором звука и стерео Peak/True-Peak метром
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            RowLayout {
                anchors.centerIn: parent
                visible: !!(root.player && root.player.hasTrack)
                spacing: 12

                Item {
                    implicitWidth: waveformVisualizer.implicitWidth + 12
                    implicitHeight: 28

                    WaveformBars {
                        id: waveformVisualizer
                        anchors.centerIn: parent
                        barCount: 10
                        barWidth: 3
                        barSpacing: 2
                        maxHeight: 18
                        playing: !!(root.player && root.player.isPlaying)
                        barColor: Theme.primary
                        opacity: (root.player && root.player.isPlaying) ? 0.85 : 0.25
                        Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }
                    }

                    MouseArea {
                        id: waveformMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.openEqualizer()
                    }

                    ExpressiveToolTip {
                        visible: waveformMouse.containsMouse
                        text: qsTr("Живой визуализатор (клик — эквалайзер)")
                    }
                }

                StereoPeakMeter {
                    id: bottomPeakMeter
                    visible: parent.parent.width >= 210
                    compact: parent.parent.width < 265
                    player: root.player
                    opacity: (root.player && root.player.isPlaying) ? 0.95 : 0.40
                    Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }
                }
            }
        }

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

                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }

                WheelHandler {
                    target: volumeSlider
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
                    height: (volumeSlider.hovered || volumeSlider.pressed) ? 5.5 : 3.5
                    radius: height / 2
                    color: Qt.rgba(255, 255, 255, 0.14)

                    Behavior on height { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                    Rectangle {
                        width: Math.min(parent.width, Math.max(0, volumeSlider.visualPosition * parent.width))
                        height: parent.height
                        radius: parent.radius
                        color: Qt.rgba(255, 255, 255, 0.88)
                    }
                }

                handle: Rectangle {
                    x: volumeSlider.leftPadding + volumeSlider.visualPosition * (volumeSlider.availableWidth - width)
                    y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                    width: volumeSlider.pressed ? 13 : (volumeSlider.hovered ? 11 : 9)
                    height: width
                    radius: width / 2
                    color: "#FFFFFF"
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
                color: (volumeSlider.hovered || volumeSlider.pressed) ? "#FFFFFF" : Theme.textSecondary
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
                        text: qsTr("Добавить в плейлист...")
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/playlist_add.svg"
                        enabled: !!(root.player && root.player.hasTrack)
                        onTriggered: root.addCurrentTrackToPlaylist()
                    }

                    MenuSeparator {}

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
                        text: root.floatingLyricsActive ? qsTr("Плавающий текст на рабочем столе: ВКЛ") : qsTr("Плавающий текст на рабочем столе: ВЫКЛ")
                        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/lyrics.svg"
                        onTriggered: root.toggleFloatingLyrics()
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
        wasapiManager: root.wasapiManager
        eqManager: root.eqManager
        x: Math.min(parent.width - width - 16, Math.max(16, outputDeviceBtn.x - width / 2))
        y: -height - 12
    }
}