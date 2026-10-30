import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import MusicPlayer

Item {
    id: root

    property var player
    property var lyricsManager: null
    property var spatialManager: null
    property bool isOpen: false
    property bool queueOpen: false
    property bool showLyrics: false

    signal closeRequested()
    signal openLyricsRequested()
    signal openQueueRequested()
    signal openTrackPropertiesRequested()
    signal openTagEditorRequested(string filePath)
    signal openEqualizerRequested()

    visible: opacity > 0.001
    opacity: isOpen ? 1.0 : 0.0
    scale: isOpen ? 1.0 : 0.94

    // Сбрасываем режим отображения текста при закрытии оверлея
    onIsOpenChanged: {
        if (!isOpen) {
            root.showLyrics = false;
        }
    }

    Behavior on opacity { NumberAnimation { duration: Theme.duration(320); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Theme.duration(360); easing.type: Easing.OutCubic } }

    // Перехват клавиши Escape для быстрого закрытия
    Keys.onEscapePressed: root.closeRequested()

    // Блокируем клики под оверлеем
    MouseArea {
        anchors.fill: parent
        z: -1
        onClicked: {}
    }

    // ================== ЖИВОЙ АНИМИРОВАННЫЙ MESH GRADIENT ФОН (BITCHORD / APPLE MUSIC) ==================
    MeshGradientBackdrop {
        anchors.fill: parent
        player: root.player
    }

    // ================== МЕНЮ «...» (MORE ACTIONS) ==================
    ExpressiveMenu {
        id: trackActionsMenu
        property string filePath: (root.player && root.player.currentFilePath) ? root.player.currentFilePath : ""

        MenuItem {
            text: qsTr("Свойства аудиофайла...")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/info.svg"
            onTriggered: root.openTrackPropertiesRequested()
        }

        MenuItem {
            text: qsTr("Редактировать теги...")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/edit.svg"
            onTriggered: {
                if (trackActionsMenu.filePath) {
                    root.openTagEditorRequested(trackActionsMenu.filePath);
                }
            }
        }

        MenuItem {
            text: qsTr("Открыть в Проводнике")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/folder_open.svg"
            onTriggered: {
                if (root.player && trackActionsMenu.filePath) {
                    root.player.showInExplorer(trackActionsMenu.filePath);
                }
            }
        }

        MenuItem {
            text: qsTr("Эквалайзер")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/equalizer.svg"
            onTriggered: root.openEqualizerRequested()
        }

        MenuSeparator {}

        MenuItem {
            text: (root.player && root.player.currentTrackRating === 1) ? qsTr("Удалить из избранного") : qsTr("Добавить в избранное")
            icon.source: (root.player && root.player.currentTrackRating === 1)
                ? "qrc:/qt/qml/MusicPlayer/resources/icons/favorite.svg"
                : "qrc:/qt/qml/MusicPlayer/resources/icons/favorite_border.svg"
            onTriggered: if (root.player) root.player.toggleLike()
        }
    }

    // ================== ОСНОВНОЙ КОНТЕНТ ==================
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 12

        // 1. ВЕРХНЯЯ ПАНЕЛЬ (HEADER)
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 48

            // Кнопка сворачивания вниз (chevron down / arrow back)
            IconButton {
                id: collapseBtn
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                iconName: "arrow_back"
                variant: "tonal"
                tooltipText: qsTr("Свернуть (Esc / Ctrl+L)")
                onClicked: root.closeRequested()
            }

            // Заголовок в нормальном режиме
            Text {
                anchors.centerIn: parent
                visible: !root.showLyrics
                text: qsTr("Сейчас играет")
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.fontHeader
                font.bold: true
                color: Theme.textPrimary
                opacity: (!root.showLyrics) ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
            }

            // Компактный заголовок с мини-обложкой и метаданными в режиме текста (Apple Music style)
            RowLayout {
                anchors.left: collapseBtn.right
                anchors.leftMargin: 16
                anchors.right: headerMoreBtn.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                visible: root.showLyrics
                opacity: root.showLyrics ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

                Rectangle {
                    width: 38
                    height: 38
                    radius: 8
                    color: Theme.surfaceContainerHighest
                    clip: true

                    RoundedImage {
                        anchors.fill: parent
                        radius: 8
                        source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        visible: !!(root.player && root.player.hasCover)
                    }

                    Icon {
                        anchors.centerIn: parent
                        name: "music_note"
                        size: 20
                        color: Theme.textTertiary
                        visible: !root.player || !root.player.hasCover
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                        text: (root.player && root.player.hasTrack) ? root.player.trackTitle : qsTr("Нет активного трека")
                        font.family: Theme.fontDisplay
                        font.pixelSize: 15
                        font.bold: true
                        color: Theme.textPrimary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: (root.player && root.player.hasTrack) ? (root.player.artist || qsTr("Неизвестный исполнитель")) : ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }

            // Кнопка «...» в правом верхнем углу в режиме текстов
            IconButton {
                id: headerMoreBtn
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                iconName: "more_horiz"
                variant: "tonal"
                visible: root.showLyrics
                tooltipText: qsTr("Действия с треком")
                onClicked: {
                    trackActionsMenu.x = headerMoreBtn.x - trackActionsMenu.width + headerMoreBtn.width;
                    trackActionsMenu.y = headerMoreBtn.y + headerMoreBtn.height + 6;
                    trackActionsMenu.open();
                }
            }
        }

        // 2. ЦЕНТРАЛЬНАЯ ОБЛАСТЬ (ОБЛОЖКА ИЛИ ТЕКСТЫ)
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // РЕЖИМ 1: БОЛЬШАЯ ОБЛОЖКА И МЕТАДАННЫЕ ПО ЦЕНТРУ
            Item {
                anchors.fill: parent
                visible: opacity > 0.001
                opacity: (!root.showLyrics) ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 48, Math.min(parent.height * 0.72, 420))
                    spacing: 14

                    // Большая обложка альбома с мягкой тенью и скруглением 24 px
                    Item {
                        Layout.alignment: Qt.AlignHCenter
                        readonly property real coverSize: Math.min(parent.width, 320)
                        implicitWidth: coverSize
                        implicitHeight: coverSize

                        // Мягкая объёмная тень под обложкой
                        Rectangle {
                            anchors.fill: coverInner
                            anchors.topMargin: 8
                            radius: 24
                            color: Qt.rgba(0, 0, 0, 0.40)
                            z: 1
                        }

                        Rectangle {
                            id: coverInner
                            anchors.fill: parent
                            radius: 24
                            color: Theme.surfaceContainerHighest
                            clip: true
                            z: 2

                            RoundedImage {
                                id: mainCover
                                anchors.fill: parent
                                radius: 24
                                source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
                                fillMode: Image.PreserveAspectCrop
                                smooth: true
                                mipmap: true
                                visible: !!(root.player && root.player.hasCover)
                            }

                            Icon {
                                anchors.centerIn: parent
                                name: "music_note"
                                size: 80
                                color: Theme.textTertiary
                                visible: !root.player || !root.player.hasCover
                            }
                        }
                    }

                    // Название трека + Исполнитель (выровнено по левому краю) + Кнопка «...» справа (как в BitChord / Apple Music)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3

                            Text {
                                text: (root.player && root.player.hasTrack) ? root.player.trackTitle : qsTr("Нет активного трека")
                                font.family: Theme.fontDisplay
                                font.pixelSize: 22
                                font.bold: true
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: (root.player && root.player.hasTrack) ? (root.player.artist || qsTr("Неизвестный исполнитель")) : ""
                                font.family: Theme.fontFamily
                                font.pixelSize: 16
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        // Круглая кнопка действий «...»
                        IconButton {
                            id: centerMoreBtn
                            implicitWidth: 40
                            implicitHeight: 40
                            iconName: "more_horiz"
                            variant: "tonal"
                            tooltipText: qsTr("Действия с треком")
                            onClicked: {
                                trackActionsMenu.x = centerMoreBtn.x - trackActionsMenu.width + centerMoreBtn.width;
                                trackActionsMenu.y = centerMoreBtn.y + centerMoreBtn.height + 6;
                                trackActionsMenu.open();
                            }
                        }
                    }

                    // Информационный чип аудио-формата (FLAC / Hi-Res / битрейт)
                    FormatChip {
                        Layout.alignment: Qt.AlignLeft
                        player: root.player
                        spatialManager: root.spatialManager
                        formatText: (root.player && root.player.currentFormatInfo) ? root.player.currentFormatInfo : ""
                        onClicked: root.openTrackPropertiesRequested()
                    }
                }
            }

            // РЕЖИМ 2: APPLE MUSIC СТИЛЬ ТЕКСТОВ ПЕСНИ НА ВЕСЬ ЭКРАН
            Item {
                anchors.fill: parent
                visible: opacity > 0.001
                opacity: root.showLyrics ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                // Панель быстрой подстройки синхронизации караоке (BitChord style)
                LyricsOffsetBar {
                    id: npLyricsOffsetBar
                    anchors.top: parent.top
                    anchors.topMargin: 10
                    anchors.right: parent.right
                    anchors.rightMargin: 24
                    z: 30
                    lyricsManager: root.lyricsManager
                    visible: !!(root.lyricsManager && !root.lyricsManager.isLoading && root.lyricsManager.hasLyrics && root.lyricsManager.isSynced)
                }

                // Загрузка текстов
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 12
                    visible: !!(root.lyricsManager && root.lyricsManager.isLoading)

                    BusyIndicator {
                        Layout.alignment: Qt.AlignHCenter
                        running: !!(root.lyricsManager && root.lyricsManager.isLoading)
                    }
                    Text {
                        text: qsTr("Поиск текста песни...")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        color: Theme.textSecondary
                        Layout.alignment: Qt.AlignHCenter
                    }
                }

                // Инструментальная композиция
                EmptyState {
                    visible: !!(root.lyricsManager && !root.lyricsManager.isLoading && root.lyricsManager.isInstrumental)
                    iconName: "music_note"
                    title: qsTr("Инструментальная композиция")
                    subtitle: qsTr("Для этого трека слова не требуются")
                }

                // Текст не найден
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 14
                    width: Math.min(parent.width - 32, 420)
                    visible: !root.lyricsManager || (!root.lyricsManager.isLoading && !root.lyricsManager.hasLyrics && !root.lyricsManager.isInstrumental)

                    Icon {
                        Layout.alignment: Qt.AlignHCenter
                        name: "lyrics"
                        size: 52
                        color: Theme.textTertiary
                    }
                    Text {
                        text: qsTr("Текст не найден")
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontTitle
                        font.bold: true
                        color: Theme.textPrimary
                        Layout.alignment: Qt.AlignHCenter
                    }
                    Text {
                        text: (root.lyricsManager && root.lyricsManager.failureReason) ? root.lyricsManager.failureReason : qsTr("Текст не найден локально или в онлайн-базе")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        color: Theme.textSecondary
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignHCenter
                    }
                    ExpressiveButton {
                        Layout.alignment: Qt.AlignHCenter
                        variant: "tonal"
                        iconName: "search"
                        text: qsTr("Открыть страницу караоке")
                        onClicked: root.openLyricsRequested()
                    }
                }

                // Синхронизированный караоке-текст (LRC)
                ListView {
                    id: npLyricsListView
                    anchors.fill: parent
                    // Симметричный адаптивный контейнер с достаточным запасом для исключения обрезания
                    readonly property real maxContentWidth: Math.min(parent.width - 64, 880)
                    anchors.leftMargin: Math.max(32, Math.round((parent.width - maxContentWidth) / 2))
                    anchors.rightMargin: anchors.leftMargin
                    visible: !!(root.lyricsManager && !root.lyricsManager.isLoading && root.lyricsManager.hasLyrics && root.lyricsManager.isSynced)
                    clip: true
                    model: root.lyricsManager ? root.lyricsManager.lines : []
                    spacing: 22
                    boundsBehavior: Flickable.StopAtBounds

                    highlightRangeMode: (npLyricsListView.moving || npLyricsListView.flicking) ? ListView.NoHighlightRangeSet : ListView.StrictlyEnforceRange
                    preferredHighlightBegin: Math.round(npLyricsListView.height * 0.38)
                    preferredHighlightEnd: Math.round(npLyricsListView.height * 0.38)
                    highlightMoveDuration: 500
                    highlight: Item { visible: false }
                    currentIndex: root.lyricsManager ? root.lyricsManager.currentLineIndex : -1

                    ScrollBar.vertical: ScrollBar { active: npLyricsListView.moving || hovered }

                    header: Item {
                        width: npLyricsListView.width
                        height: Math.max(40, Math.round(npLyricsListView.height * 0.36))
                    }
                    footer: Item {
                        width: npLyricsListView.width
                        height: Math.max(40, Math.round(npLyricsListView.height * 0.44))
                    }

                    Connections {
                        target: root.lyricsManager
                        function onCurrentLineIndexChanged() {
                            if (root.lyricsManager && root.lyricsManager.currentLineIndex >= 0 && npLyricsListView.count > root.lyricsManager.currentLineIndex) {
                                if (!npLyricsListView.moving && !npLyricsListView.flicking) {
                                    npLyricsListView.currentIndex = root.lyricsManager.currentLineIndex;
                                }
                            }
                        }
                    }

                    delegate: Item {
                        id: lyricLineDelegate
                        width: npLyricsListView.width
                        height: isInstrumentalLine ? 48 : (npKaraokeWordLine.visible ? Math.max(42, npKaraokeWordLine.implicitHeight + 12) : (lyricLineText.implicitHeight + 12))

                        readonly property bool isInstrumentalLine: !!modelData.isInstrumental
                            || (typeof modelData.text === "string" && /^\s*(\.{2,}|…|[\s\.\u2026♪♫♩♬]+)\s*$/.test(modelData.text))
                        readonly property bool isCurrent: index === (root.lyricsManager ? root.lyricsManager.currentLineIndex : -1)
                        readonly property int lineDist: Math.abs(index - (root.lyricsManager ? root.lyricsManager.currentLineIndex : 0))
                        readonly property bool isHovered: lineMouse.containsMouse

                        // ВАЖНО: точка масштабирования строго слева, чтобы строка расширялась вправо и никогда не срезала начальную букву слева
                        transformOrigin: Item.Left
                        scale: isCurrent ? 1.07 : (isHovered ? 0.99 : (lineDist === 1 ? 0.95 : (lineDist === 2 ? 0.91 : 0.88)))
                        opacity: isCurrent ? 1.0 : (isHovered ? 0.90 : (lineDist === 1 ? 0.46 : (lineDist === 2 ? 0.26 : 0.14)))

                        Behavior on scale { NumberAnimation { duration: Theme.duration(320); easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(320); easing.type: Easing.OutCubic } }

                        transform: Translate {
                            y: isCurrent ? -3 : 0
                            Behavior on y { NumberAnimation { duration: Theme.duration(320); easing.type: Easing.OutBack; easing.overshoot: 1.15 } }
                        }

                        Item {
                            id: npLineContent
                            anchors.fill: parent

                            layer.enabled: !lyricLineDelegate.isCurrent && !lyricLineDelegate.isHovered && lyricLineDelegate.lineDist <= 4
                            layer.effect: MultiEffect {
                                blurEnabled: true
                                blurMax: 16
                                blur: lyricLineDelegate.lineDist === 1 ? 0.28 : (lyricLineDelegate.lineDist === 2 ? 0.58 : 0.85)
                                blurMultiplier: 1.2
                            }

                            // Пословное караоке в стиле Apple Music и BitChord
                            KaraokeWordLine {
                                id: npKaraokeWordLine
                                visible: !lyricLineDelegate.isInstrumentalLine && lyricLineDelegate.isCurrent
                                         && AppearanceSettings.wordByWordKaraoke
                                         && modelData.words !== undefined && modelData.words.length > 0
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.right: parent.right
                                anchors.rightMargin: Math.round(parent.width * 0.08) + 24
                                words: (modelData && modelData.words) ? modelData.words : []
                                currentPosition: root.player ? root.player.position : 0
                                accentColor: Theme.primary
                                primaryColor: Theme.textPrimary
                                dimColor: Qt.rgba(Theme.textPrimary.r, Theme.textPrimary.g, Theme.textPrimary.b, 0.40)
                                fontFamily: Theme.fontDisplay
                                pixelSize: 23
                                bold: true
                            }

                            // Стандартный текст (для неактивных строк, инструменталов или при отключении пословного режима)
                            Text {
                                id: lyricLineText
                                visible: !lyricLineDelegate.isInstrumentalLine && !npKaraokeWordLine.visible
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.right: parent.right
                                anchors.rightMargin: Math.round(parent.width * 0.08) + 24
                                textFormat: Text.PlainText
                                text: modelData.text !== "" ? modelData.text : " "
                                horizontalAlignment: Text.AlignLeft
                                wrapMode: Text.WordWrap
                                font.family: Theme.fontDisplay
                                font.pixelSize: lyricLineDelegate.isCurrent ? 23 : 19
                                font.bold: true
                                color: lyricLineDelegate.isCurrent ? Theme.textPrimary : Theme.textSecondary
                            }

                            RowLayout {
                                visible: lyricLineDelegate.isInstrumentalLine
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                spacing: 8

                                Icon {
                                    name: "music_note"
                                    size: lyricLineDelegate.isCurrent ? 26 : 20
                                    color: lyricLineDelegate.isCurrent ? Theme.primary : Theme.textTertiary
                                }
                                Text {
                                    text: qsTr("Проигрыш...")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: lyricLineDelegate.isCurrent ? 18 : 15
                                    font.italic: true
                                    color: lyricLineDelegate.isCurrent ? Theme.primary : Theme.textTertiary
                                }
                            }
                        }

                        MouseArea {
                            id: lineMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.time !== undefined && root.player) {
                                    root.player.setPosition(modelData.time);
                                    npLyricsListView.currentIndex = index;
                                }
                            }
                        }
                    }
                }



                // Несинхронизированный сплошной текст
                Flickable {
                    anchors.fill: parent
                    visible: !!(root.lyricsManager && !root.lyricsManager.isLoading && root.lyricsManager.hasLyrics && !root.lyricsManager.isSynced)
                    contentWidth: width
                    contentHeight: plainTextItem.implicitHeight + 60
                    clip: true
                    ScrollBar.vertical: ScrollBar { active: true }

                    Text {
                        id: plainTextItem
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: 20
                        width: Math.min(parent.width - 64, 820)
                        text: root.lyricsManager ? root.lyricsManager.plainLyrics : ""
                        horizontalAlignment: Text.AlignLeft
                        font.family: Theme.fontFamily
                        font.pixelSize: 18
                        lineHeight: 1.5
                        color: Theme.textPrimary
                        wrapMode: Text.WordWrap
                    }
                }
            }
        }

        // 3. НИЖНЯЯ ПАНЕЛЬ УПРАВЛЕНИЯ И ДОК (CONTROLS & FLOATING DOCK)
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: 540
            spacing: 10

            // Волнообразный слайдер (WavySlider)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                WavySlider {
                    id: npSlider
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    from: 0
                    to: (root.player && root.player.duration > 0) ? root.player.duration : 1
                    isPlaying: root.player ? root.player.isPlaying : false

                    Binding on value {
                        when: !npSlider.pressed && root.player
                        value: root.player ? root.player.position : 0
                        restoreMode: Binding.RestoreBinding
                    }

                    onSeekRequested: (val) => {
                        if (root.player) root.player.setPosition(val);
                    }
                }

                // Отметки времени: слева текущее, справа оставшееся
                RowLayout {
                    Layout.fillWidth: true

                    Text {
                        text: (root.player && root.player.hasTrack) ? root.player.positionText : "0:00"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: (root.player && root.player.hasTrack) ? root.player.durationText : "0:00"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                    }
                }
            }

            // Кнопки управления: [Shuffle] [Prev] [Play/Pause] [Next] [Repeat]
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 16

                IconButton {
                    implicitWidth: 42
                    implicitHeight: 42
                    iconSize: 20
                    iconName: "shuffle"
                    checked: !!(root.player && root.player.shuffle)
                    variant: (root.player && root.player.shuffle) ? "filled" : "tonal"
                    tooltipText: qsTr("Случайный порядок")
                    onClicked: if (root.player) root.player.toggleShuffle()
                }

                IconButton {
                    implicitWidth: 52
                    implicitHeight: 52
                    iconSize: 32
                    iconName: "skip_previous"
                    variant: "standard"
                    iconColor: Theme.isDark ? "#FFFFFF" : Theme.textPrimary
                    tooltipText: qsTr("Предыдущий трек")
                    onClicked: if (root.player) root.player.playPrevious()
                }

                Button {
                    id: npPlayPauseBtn
                    implicitWidth: 66
                    implicitHeight: 66
                    padding: 0
                    scale: pressed ? 0.94 : (hovered ? 1.04 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                    onClicked: if (root.player) root.player.togglePlayPause()

                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            name: (root.player && root.player.isPlaying) ? "pause" : "play_arrow"
                            size: 34
                            color: Theme.primaryText
                        }
                    }

                    background: Rectangle {
                        radius: 33
                        color: npPlayPauseBtn.hovered ? Qt.lighter(Theme.primary, 1.1) : Theme.primary
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    }
                }

                IconButton {
                    implicitWidth: 52
                    implicitHeight: 52
                    iconSize: 32
                    iconName: "skip_next"
                    variant: "standard"
                    iconColor: Theme.isDark ? "#FFFFFF" : Theme.textPrimary
                    tooltipText: qsTr("Следующий трек")
                    onClicked: if (root.player) root.player.playNext()
                }

                IconButton {
                    implicitWidth: 42
                    implicitHeight: 42
                    iconSize: 20
                    iconName: (root.player && root.player.repeatMode === 2) ? "repeat_one" : "repeat"
                    checked: !!(root.player && root.player.repeatMode > 0)
                    variant: (root.player && root.player.repeatMode > 0) ? "filled" : "tonal"
                    tooltipText: qsTr("Режим повтора")
                    onClicked: {
                        if (root.player) {
                            root.player.repeatMode = (root.player.repeatMode + 1) % 3;
                        }
                    }
                }

                // Кнопка переключения скорости воспроизведения (0.5×–2.0×)
                ExpressiveButton {
                    implicitHeight: 38
                    implicitWidth: 54
                    text: Number(root.player ? root.player.playbackRate : 1.0).toFixed(2) + "×"
                    variant: (root.player && Math.abs(root.player.playbackRate - 1.0) > 0.01) ? "filled" : "tonal"
                    tooltipText: qsTr("Скорость воспроизведения (нажмите для переключения)")
                    onClicked: {
                        if (root.player) {
                            root.player.cyclePlaybackRate();
                        }
                    }
                }
            }

            // Ползунок громкости с мини-иконками колонок и поддержкой колеса мыши с шагом 3%
            RowLayout {
                id: volRow
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: 380
                spacing: 10

                Icon {
                    name: "volume_off"
                    size: 16
                    color: Theme.textTertiary
                }

                Slider {
                    id: npVolSlider
                    Layout.fillWidth: true
                    from: 0.0
                    to: 1.0
                    value: root.player ? root.player.volume : 1.0
                    onMoved: if (root.player) root.player.setVolume(value)

                    // Управление громкостью колесом мыши с шагом 3% (0.03)
                    WheelHandler {
                        target: npVolSlider
                        orientation: Qt.Vertical
                        onWheel: (event) => {
                            var delta = event.angleDelta.y > 0 ? 0.03 : -0.03;
                            if (root.player) {
                                var newVol = Math.max(0.0, Math.min(1.0, root.player.volume + delta));
                                root.player.setVolume(Math.round(newVol * 100) / 100.0);
                            }
                        }
                    }
                }

                Icon {
                    name: "volume_up"
                    size: 16
                    color: Theme.textTertiary
                }

                IconButton {
                    id: npOutputDeviceBtn
                    implicitWidth: 32
                    implicitHeight: 32
                    iconSize: 18
                    iconName: (root.player && root.player.currentAudioDeviceIcon) ? root.player.currentAudioDeviceIcon : "output_speaker"
                    tooltipText: qsTr("Аудиовыход: %1\nНажмите для выбора устройства").arg((root.player && root.player.currentAudioDeviceName) ? root.player.currentAudioDeviceName : qsTr("По умолчанию"))
                    onClicked: npOutputPicker.open()
                }
            }

            // ПЛАВАЮЩИЙ ДОК НАВИГАЦИИ (FLOATING PILL DOCK) — эталон Apple Music
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                width: 220
                height: 44
                radius: 22
                color: Qt.rgba(Theme.surfaceContainerHighest.r, Theme.surfaceContainerHighest.g, Theme.surfaceContainerHighest.b, 0.65)
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.10)
                border.width: 1

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 8

                    // 1. Кнопка «Текст песни» — мягкая подсветка без кричащих заливок
                    Button {
                        id: lyricsPillBtn
                        implicitWidth: 58
                        implicitHeight: 34
                        padding: 0
                        scale: pressed ? 0.94 : (hovered ? 1.05 : 1.0)
                        Behavior on scale { NumberAnimation { duration: Theme.animFast } }

                        contentItem: Item {
                            Icon {
                                anchors.centerIn: parent
                                name: "lyrics"
                                size: 20
                                color: root.showLyrics ? Theme.primary : (lyricsPillBtn.hovered ? Theme.textPrimary : Theme.textSecondary)
                            }
                        }

                        background: Rectangle {
                            radius: 17
                            color: root.showLyrics
                                ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.22)
                                : (lyricsPillBtn.hovered ? Qt.rgba(1, 1, 1, 0.10) : "transparent")
                            border.color: root.showLyrics
                                ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.40)
                                : "transparent"
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        }

                        Accessible.name: qsTr("Текст песни")
                        onClicked: root.showLyrics = !root.showLyrics
                    }

                    // 2. Кнопка «Пространственный звук (Spatial Audio)» — лаконичный значок
                    Button {
                        id: spatialPillBtn
                        implicitWidth: 58
                        implicitHeight: 34
                        padding: 0
                        scale: pressed ? 0.94 : (hovered ? 1.05 : 1.0)
                        Behavior on scale { NumberAnimation { duration: Theme.animFast } }

                        readonly property bool isActive: !!(root.spatialManager && root.spatialManager.enabled)

                        contentItem: Item {
                            Icon {
                                anchors.centerIn: parent
                                name: "auto_awesome"
                                size: 19
                                color: spatialPillBtn.isActive ? Theme.primary : (spatialPillBtn.hovered ? Theme.textPrimary : Theme.textSecondary)
                            }
                        }

                        background: Rectangle {
                            radius: 17
                            color: spatialPillBtn.isActive
                                ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.22)
                                : (spatialPillBtn.hovered ? Qt.rgba(1, 1, 1, 0.10) : "transparent")
                            border.color: spatialPillBtn.isActive
                                ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.40)
                                : "transparent"
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        }

                        Accessible.name: root.spatialManager
                            ? qsTr("Пространственный звук: %1 (клик — переключить, ПКМ — меню)").arg(root.spatialManager.modeName)
                            : qsTr("Пространственный звук")

                        onClicked: {
                            if (root.spatialManager) {
                                root.spatialManager.cycleMode();
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: spatialQuickMenu.open()
                        }

                        ExpressiveMenu {
                            id: spatialQuickMenu
                            y: -height - 8
                            x: -width / 2 + spatialPillBtn.width / 2

                            MenuItem {
                                text: qsTr("Выключено")
                                checkable: true
                                checked: !root.spatialManager || !root.spatialManager.enabled
                                onTriggered: if (root.spatialManager) root.spatialManager.setEnabled(false)
                            }
                            MenuItem {
                                text: qsTr("Широкая стерео-сцена")
                                checkable: true
                                checked: !!(root.spatialManager && root.spatialManager.enabled && root.spatialManager.mode === 1)
                                onTriggered: {
                                    if (root.spatialManager) {
                                        root.spatialManager.setEnabled(true);
                                        root.spatialManager.setMode(1);
                                    }
                                }
                            }
                            MenuItem {
                                text: qsTr("Наушники 3D (Crossfeed)")
                                checkable: true
                                checked: !!(root.spatialManager && root.spatialManager.enabled && root.spatialManager.mode === 2)
                                onTriggered: {
                                    if (root.spatialManager) {
                                        root.spatialManager.setEnabled(true);
                                        root.spatialManager.setMode(2);
                                    }
                                }
                            }
                            MenuItem {
                                text: qsTr("Концертный зал (Ambience)")
                                checkable: true
                                checked: !!(root.spatialManager && root.spatialManager.enabled && root.spatialManager.mode === 3)
                                onTriggered: {
                                    if (root.spatialManager) {
                                        root.spatialManager.setEnabled(true);
                                        root.spatialManager.setMode(3);
                                    }
                                }
                            }
                        }
                    }

                    // 3. Кнопка «Очередь воспроизведения»
                    Button {
                        id: queuePillBtn
                        implicitWidth: 58
                        implicitHeight: 34
                        padding: 0
                        scale: pressed ? 0.94 : (hovered ? 1.05 : 1.0)
                        Behavior on scale { NumberAnimation { duration: Theme.animFast } }

                        contentItem: Item {
                            Icon {
                                anchors.centerIn: parent
                                name: "queue"
                                size: 20
                                color: root.queueOpen ? Theme.primary : (queuePillBtn.hovered ? Theme.textPrimary : Theme.textSecondary)
                            }
                        }

                        background: Rectangle {
                            radius: 17
                            color: root.queueOpen
                                ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.22)
                                : (queuePillBtn.hovered ? Qt.rgba(1, 1, 1, 0.10) : "transparent")
                            border.color: root.queueOpen
                                ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.40)
                                : "transparent"
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        }

                        Accessible.name: qsTr("Очередь воспроизведения")
                        onClicked: root.openQueueRequested()
                    }
                }
            }
        }
    }

    AudioOutputPicker {
        id: npOutputPicker
        player: root.player
        x: Math.round((parent.width - width) / 2)
        y: Math.round((parent.height - height) / 2)
    }
}
