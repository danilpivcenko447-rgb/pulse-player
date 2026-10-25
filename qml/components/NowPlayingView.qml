import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import MusicPlayer

Item {
    id: root

    property var player
    property var lyricsManager: null
    property bool isOpen: false
    property bool queueOpen: false
    property bool showLyrics: false

    signal closeRequested()
    signal openLyricsRequested()
    signal openQueueRequested()

    visible: opacity > 0.001
    opacity: isOpen ? 1.0 : 0.0
    scale: isOpen ? 1.0 : 0.94

    Behavior on opacity { NumberAnimation { duration: Theme.duration(320); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Theme.duration(360); easing.type: Easing.OutCubic } }

    // Перехват клавиши Escape для быстрого закрытия
    Keys.onEscapePressed: root.closeRequested()

    // Блокируем клики под экраном
    MouseArea {
        anchors.fill: parent
        onClicked: {}
    }

    // ================== ФОН С РАЗМЫТОЙ ОБЛОЖКОЙ ==================
    Rectangle {
        anchors.fill: parent
        color: Theme.surface

        // Размытая обложка
        Image {
            id: bgCoverImage
            anchors.fill: parent
            source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
            fillMode: Image.PreserveAspectCrop
            visible: false
        }

        MultiEffect {
            anchors.fill: parent
            source: bgCoverImage
            blurEnabled: root.isOpen && (root.player && root.player.hasCover)
            blurMax: 64
            blur: 1.0
            opacity: (root.player && root.player.hasCover) ? 0.35 : 0.0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.animSlow } }
        }

        // Тональный оверлей для обеспечения контраста Material 3
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.78)
        }
    }

    // ================== ОСНОВНОЙ КОНТЕНТ ==================
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 16

        // 1. Верхняя панель (Header)
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            IconButton {
                iconName: "arrow_back"
                variant: "tonal"
                tooltipText: qsTr("Свернуть (Esc / Ctrl+L)")
                onClicked: root.closeRequested()
            }

            Text {
                text: qsTr("Сейчас играет")
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.fontHeader
                font.bold: true
                color: Theme.textPrimary
                Layout.alignment: Qt.AlignVCenter
            }

            Item { Layout.fillWidth: true }

            IconButton {
                iconName: "lyrics"
                variant: "tonal"
                tooltipText: qsTr("Текст песни")
                onClicked: root.openLyricsRequested()
            }

            IconButton {
                iconName: "queue"
                variant: root.queueOpen ? "filled" : "tonal"
                tooltipText: qsTr("Очередь воспроизведения")
                onClicked: root.openQueueRequested()
            }
        }

        // 2. Центральная область: стандартный вид альбома либо сплит-вид с текстом трека
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Вариант А: Стандартный полноразмерный вид по центру (текст скрыт)
            Item {
                anchors.fill: parent
                visible: !root.showLyrics
                opacity: (!root.showLyrics) ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 32, 440)
                    spacing: 14

                    // Большая обложка альбома с мягкой тенью и аппаратным скруглением 28 px
                    Item {
                        Layout.alignment: Qt.AlignHCenter
                        readonly property real coverSize: Math.min(parent.width, 320)
                        implicitWidth: coverSize
                        implicitHeight: coverSize

                        // Мягкая тень под обложкой
                        Rectangle {
                            anchors.fill: coverInner
                            anchors.topMargin: 8
                            radius: 28
                            color: Qt.rgba(0, 0, 0, 0.35)
                            z: 1
                        }

                        Rectangle {
                            id: coverInner
                            anchors.fill: parent
                            radius: 28
                            color: Theme.surfaceContainerHighest
                            z: 2

                            RoundedImage {
                                id: mainCover
                                anchors.fill: parent
                                radius: 28
                                source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
                                fillMode: Image.PreserveAspectCrop
                                smooth: true
                                mipmap: true
                                visible: root.player && root.player.hasCover
                            }

                            Icon {
                                anchors.centerIn: parent
                                name: "music_note"
                                size: 72
                                color: Theme.textTertiary
                                visible: !root.player || !root.player.hasCover
                            }
                        }
                    }

                    // Название трека и исполнитель
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            text: (root.player && root.player.hasTrack) ? root.player.trackTitle : qsTr("Нет активного трека")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 24
                            font.bold: true
                            color: Theme.textPrimary
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            text: (root.player && root.player.hasTrack) ? (root.player.artist || qsTr("Неизвестный исполнитель")) : ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 16
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    // Чип формата аудио (FLAC/MP3 • битрейт • частота дискретизации)
                    FormatChip {
                        Layout.alignment: Qt.AlignHCenter
                        formatText: (root.player && root.player.currentFormatInfo) ? root.player.currentFormatInfo : ""
                    }

                    // Волнообразный слайдер (WavySlider)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        WavySlider {
                            id: npSlider
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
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

                        // Отметки времени слева и справа под слайдером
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

                    // Ряд кнопок управления: [Prev] [Play/Pause] [Next]
                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 20

                        IconButton {
                            implicitWidth: 54
                            implicitHeight: 54
                            iconSize: 28
                            iconName: "skip_previous"
                            variant: "tonal"
                            tooltipText: qsTr("Предыдущий трек")
                            onClicked: if (root.player) root.player.playPrevious()
                        }

                        Button {
                            id: npPlayPauseBtn
                            implicitWidth: 68
                            implicitHeight: 68
                            padding: 0
                            topPadding: 0
                            bottomPadding: 0
                            leftPadding: 0
                            rightPadding: 0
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
                                radius: 34
                                color: npPlayPauseBtn.hovered ? Qt.lighter(Theme.primary, 1.1) : Theme.primary
                                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            }
                        }

                        IconButton {
                            implicitWidth: 54
                            implicitHeight: 54
                            iconSize: 28
                            iconName: "skip_next"
                            variant: "tonal"
                            tooltipText: qsTr("Следующий трек")
                            onClicked: if (root.player) root.player.playNext()
                        }
                    }

                    // Нижняя группа: [Shuffle] [Repeat] [Favorite]
                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 4

                        IconButton {
                            implicitWidth: 70
                            implicitHeight: 44
                            cornerRadius: 12
                            iconSize: 20
                            iconName: "shuffle"
                            checked: root.player && root.player.shuffle
                            variant: (root.player && root.player.shuffle) ? "filled" : "tonal"
                            tooltipText: qsTr("Случайный порядок")
                            onClicked: if (root.player) root.player.toggleShuffle()
                        }

                        IconButton {
                            implicitWidth: 70
                            implicitHeight: 44
                            cornerRadius: 12
                            iconSize: 20
                            iconName: (root.player && root.player.repeatMode === 2) ? "repeat_one" : "repeat"
                            checked: root.player && root.player.repeatMode > 0
                            variant: (root.player && root.player.repeatMode > 0) ? "filled" : "tonal"
                            tooltipText: qsTr("Режим повтора")
                            onClicked: {
                                if (root.player) {
                                    root.player.repeatMode = (root.player.repeatMode + 1) % 3;
                                }
                            }
                        }

                        IconButton {
                            implicitWidth: 70
                            implicitHeight: 44
                            cornerRadius: 12
                            iconSize: 20
                            iconName: (root.player && root.player.currentTrackRating === 1) ? "favorite" : "favorite_border"
                            checked: root.player && root.player.currentTrackRating === 1
                            variant: (root.player && root.player.currentTrackRating === 1) ? "filled" : "tonal"
                            tooltipText: qsTr("Избранное")
                            onClicked: if (root.player) root.player.toggleLike()
                        }
                    }
                }
            }

            // Вариант Б: Вид с отображением текста трека (Сплит на широком экране или компактный на узком)
            Item {
                anchors.fill: parent
                visible: root.showLyrics
                opacity: root.showLyrics ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                readonly property bool isWide: parent.width >= 760

                // ШИРОКИЙ ЭКРАН (Слева компактный плеер, Справа синхронизированный текст)
                RowLayout {
                    anchors.fill: parent
                    spacing: 32
                    visible: parent.isWide

                    // Левая колонка: Управление и обложка
                    ColumnLayout {
                        Layout.preferredWidth: Math.min(360, parent.width * 0.40)
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 12

                        // Обложка трека
                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            readonly property real splitCoverSize: Math.min(230, parent.width - 32)
                            implicitWidth: splitCoverSize
                            implicitHeight: splitCoverSize

                            Rectangle {
                                anchors.fill: splitCoverInner
                                anchors.topMargin: 6
                                radius: 22
                                color: Qt.rgba(0, 0, 0, 0.30)
                                z: 1
                            }

                            Rectangle {
                                id: splitCoverInner
                                anchors.fill: parent
                                radius: 22
                                color: Theme.surfaceContainerHighest
                                z: 2

                                RoundedImage {
                                    anchors.fill: parent
                                    radius: 22
                                    source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
                                    fillMode: Image.PreserveAspectCrop
                                    smooth: true
                                    mipmap: true
                                    visible: root.player && root.player.hasCover
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    name: "music_note"
                                    size: 54
                                    color: Theme.textTertiary
                                    visible: !root.player || !root.player.hasCover
                                }
                            }
                        }

                        // Название и артист
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3

                            Text {
                                text: (root.player && root.player.hasTrack) ? root.player.trackTitle : qsTr("Нет активного трека")
                                font.family: Theme.fontDisplay
                                font.pixelSize: 20
                                font.bold: true
                                color: Theme.textPrimary
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: (root.player && root.player.hasTrack) ? (root.player.artist || qsTr("Неизвестный исполнитель")) : ""
                                font.family: Theme.fontFamily
                                font.pixelSize: 14
                                color: Theme.textSecondary
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        // Чип формата
                        FormatChip {
                            Layout.alignment: Qt.AlignHCenter
                            formatText: (root.player && root.player.currentFormatInfo) ? root.player.currentFormatInfo : ""
                        }

                        // Слайдер времени
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            WavySlider {
                                id: npSplitSlider
                                Layout.fillWidth: true
                                Layout.preferredHeight: 28
                                from: 0
                                to: (root.player && root.player.duration > 0) ? root.player.duration : 1
                                isPlaying: root.player ? root.player.isPlaying : false

                                Binding on value {
                                    when: !npSplitSlider.pressed && root.player
                                    value: root.player ? root.player.position : 0
                                    restoreMode: Binding.RestoreBinding
                                }

                                onSeekRequested: (val) => {
                                    if (root.player) root.player.setPosition(val);
                                }
                            }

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

                        // Кнопки воспроизведения
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 16

                            IconButton {
                                implicitWidth: 46
                                implicitHeight: 46
                                iconSize: 24
                                iconName: "skip_previous"
                                variant: "tonal"
                                tooltipText: qsTr("Предыдущий трек")
                                onClicked: if (root.player) root.player.playPrevious()
                            }

                            Button {
                                id: npSplitPlayPauseBtn
                                implicitWidth: 58
                                implicitHeight: 58
                                padding: 0
                                scale: pressed ? 0.94 : (hovered ? 1.04 : 1.0)
                                Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                                onClicked: if (root.player) root.player.togglePlayPause()

                                contentItem: Item {
                                    Icon {
                                        anchors.centerIn: parent
                                        name: (root.player && root.player.isPlaying) ? "pause" : "play_arrow"
                                        size: 30
                                        color: Theme.primaryText
                                    }
                                }

                                background: Rectangle {
                                    radius: 29
                                    color: npSplitPlayPauseBtn.hovered ? Qt.lighter(Theme.primary, 1.1) : Theme.primary
                                }
                            }

                            IconButton {
                                implicitWidth: 46
                                implicitHeight: 46
                                iconSize: 24
                                iconName: "skip_next"
                                variant: "tonal"
                                tooltipText: qsTr("Следующий трек")
                                onClicked: if (root.player) root.player.playNext()
                            }
                        }

                        // Shuffle, Repeat, Favorite
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 4

                            IconButton {
                                implicitWidth: 62
                                implicitHeight: 40
                                cornerRadius: 10
                                iconSize: 18
                                iconName: "shuffle"
                                checked: root.player && root.player.shuffle
                                variant: (root.player && root.player.shuffle) ? "filled" : "tonal"
                                tooltipText: qsTr("Случайный порядок")
                                onClicked: if (root.player) root.player.toggleShuffle()
                            }

                            IconButton {
                                implicitWidth: 62
                                implicitHeight: 40
                                cornerRadius: 10
                                iconSize: 18
                                iconName: (root.player && root.player.repeatMode === 2) ? "repeat_one" : "repeat"
                                checked: root.player && root.player.repeatMode > 0
                                variant: (root.player && root.player.repeatMode > 0) ? "filled" : "tonal"
                                tooltipText: qsTr("Режим повтора")
                                onClicked: {
                                    if (root.player) {
                                        root.player.repeatMode = (root.player.repeatMode + 1) % 3;
                                    }
                                }
                            }

                            IconButton {
                                implicitWidth: 62
                                implicitHeight: 40
                                cornerRadius: 10
                                iconSize: 18
                                iconName: (root.player && root.player.currentTrackRating === 1) ? "favorite" : "favorite_border"
                                checked: root.player && root.player.currentTrackRating === 1
                                variant: (root.player && root.player.currentTrackRating === 1) ? "filled" : "tonal"
                                tooltipText: qsTr("Избранное")
                                onClicked: if (root.player) root.player.toggleLike()
                            }
                        }
                    }

                    // Правая колонка: Область текста песни
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusCard
                        color: Qt.rgba(Theme.surfaceContainer.r, Theme.surfaceContainer.g, Theme.surfaceContainer.b, 0.45)
                        border.color: Theme.glassBorder
                        border.width: 1
                        clip: true

                        // Загрузка
                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 12
                            visible: !!(root.lyricsManager && root.lyricsManager.isLoading)

                            BusyIndicator {
                                Layout.alignment: Qt.AlignHCenter
                                running: !!(root.lyricsManager && root.lyricsManager.isLoading)
                            }
                            Text {
                                text: qsTr("Поиск текста...")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                color: Theme.textSecondary
                                Layout.alignment: Qt.AlignHCenter
                            }
                        }

                        // Инструментал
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
                            width: Math.min(parent.width - 32, 400)
                            visible: !root.lyricsManager || (!root.lyricsManager.isLoading && !root.lyricsManager.hasLyrics && !root.lyricsManager.isInstrumental)

                            Icon {
                                Layout.alignment: Qt.AlignHCenter
                                name: "lyrics"
                                size: 48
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
                                text: qsTr("Открыть страницу текста")
                                onClicked: root.openLyricsRequested()
                            }
                        }

                        // Синхронизированный текст (LRC)
                        ListView {
                            id: npLyricsListView
                            anchors.fill: parent
                            visible: !!(root.lyricsManager && !root.lyricsManager.isLoading && root.lyricsManager.hasLyrics && root.lyricsManager.isSynced)
                            clip: true
                            model: root.lyricsManager ? root.lyricsManager.lines : []
                            spacing: 20
                            boundsBehavior: Flickable.StopAtBounds

                            highlightRangeMode: (npLyricsListView.moving || npLyricsListView.flicking) ? ListView.NoHighlightRangeSet : ListView.StrictlyEnforceRange
                            preferredHighlightBegin: Math.round(npLyricsListView.height * 0.40)
                            preferredHighlightEnd: Math.round(npLyricsListView.height * 0.40)
                            highlightMoveDuration: 550
                            highlight: Item { visible: false }
                            currentIndex: root.lyricsManager ? root.lyricsManager.currentLineIndex : -1

                            ScrollBar.vertical: ScrollBar { active: npLyricsListView.moving || hovered }

                            header: Item {
                                width: npLyricsListView.width
                                height: Math.max(40, Math.round(npLyricsListView.height * 0.40))
                            }
                            footer: Item {
                                width: npLyricsListView.width
                                height: Math.max(40, Math.round(npLyricsListView.height * 0.46))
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
                                height: isInstrumentalLine ? 48 : (lyricLineText.implicitHeight + 8)

                                readonly property bool isInstrumentalLine: !!modelData.isInstrumental
                                    || (typeof modelData.text === "string" && /^\s*(\.{2,}|…|[\s\.\u2026♪♫♩♬]+)\s*$/.test(modelData.text))
                                readonly property bool isCurrent: index === (root.lyricsManager ? root.lyricsManager.currentLineIndex : -1)
                                readonly property int lineDist: Math.abs(index - (root.lyricsManager ? root.lyricsManager.currentLineIndex : 0))

                                scale: isCurrent ? 1.06 : (lineDist === 1 ? 0.95 : (lineDist === 2 ? 0.90 : 0.85))
                                opacity: isCurrent ? 1.0 : (lineMouse.containsMouse ? 0.85 : (lineDist === 1 ? 0.55 : (lineDist === 2 ? 0.35 : 0.20)))

                                Behavior on scale { NumberAnimation { duration: Theme.duration(320); easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: Theme.duration(320); easing.type: Easing.OutCubic } }

                                Text {
                                    id: lyricLineText
                                    visible: !lyricLineDelegate.isInstrumentalLine
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.min(parent.width - 48, 640)
                                    textFormat: lyricLineDelegate.isCurrent ? Text.RichText : Text.PlainText
                                    text: lyricLineDelegate.isInstrumentalLine
                                        ? ""
                                        : (lyricLineDelegate.isCurrent && root.lyricsManager
                                            ? root.lyricsManager.formatKaraokeLineHtml(index, root.player ? root.player.position : 0, Theme.primary, Theme.textPrimary, Theme.textTertiary)
                                            : (modelData.text !== "" ? modelData.text : " "))
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.WordWrap
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: lyricLineDelegate.isCurrent ? 24 : 17
                                    font.bold: lyricLineDelegate.isCurrent
                                    color: lyricLineDelegate.isCurrent ? Theme.textPrimary : Theme.textSecondary
                                }

                                InstrumentalBreakIndicator {
                                    visible: lyricLineDelegate.isInstrumentalLine
                                    anchors.centerIn: parent
                                    active: lyricLineDelegate.isCurrent
                                    playing: !!(root.player && root.player.isPlaying)
                                    accentColor: Theme.primary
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

                        // Обычный несинхронизированный текст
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
                                anchors.topMargin: 24
                                width: Math.min(parent.width - 48, 560)
                                text: root.lyricsManager ? root.lyricsManager.plainLyrics : ""
                                horizontalAlignment: Text.AlignHCenter
                                font.family: Theme.fontFamily
                                font.pixelSize: 18
                                lineHeight: 1.5
                                color: Theme.textPrimary
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }

                // УЗКИЙ ЭКРАН (Текст сверху, компактный плеер снизу)
                ColumnLayout {
                    anchors.fill: parent
                    spacing: 12
                    visible: !parent.isWide

                    // Область текста на узком экране
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusCard
                        color: Qt.rgba(Theme.surfaceContainer.r, Theme.surfaceContainer.g, Theme.surfaceContainer.b, 0.45)
                        border.color: Theme.glassBorder
                        border.width: 1
                        clip: true

                        ListView {
                            id: npLyricsNarrowList
                            anchors.fill: parent
                            visible: !!(root.lyricsManager && !root.lyricsManager.isLoading && root.lyricsManager.hasLyrics && root.lyricsManager.isSynced)
                            clip: true
                            model: root.lyricsManager ? root.lyricsManager.lines : []
                            spacing: 16
                            boundsBehavior: Flickable.StopAtBounds

                            highlightRangeMode: (npLyricsNarrowList.moving || npLyricsNarrowList.flicking) ? ListView.NoHighlightRangeSet : ListView.StrictlyEnforceRange
                            preferredHighlightBegin: Math.round(npLyricsNarrowList.height * 0.40)
                            preferredHighlightEnd: Math.round(npLyricsNarrowList.height * 0.40)
                            highlightMoveDuration: 500
                            highlight: Item { visible: false }
                            currentIndex: root.lyricsManager ? root.lyricsManager.currentLineIndex : -1

                            ScrollBar.vertical: ScrollBar { active: npLyricsNarrowList.moving || hovered }

                            header: Item { width: npLyricsNarrowList.width; height: Math.max(30, Math.round(npLyricsNarrowList.height * 0.40)) }
                            footer: Item { width: npLyricsNarrowList.width; height: Math.max(30, Math.round(npLyricsNarrowList.height * 0.46)) }

                            Connections {
                                target: root.lyricsManager
                                function onCurrentLineIndexChanged() {
                                    if (root.lyricsManager && root.lyricsManager.currentLineIndex >= 0 && npLyricsNarrowList.count > root.lyricsManager.currentLineIndex) {
                                        if (!npLyricsNarrowList.moving && !npLyricsNarrowList.flicking) {
                                            npLyricsNarrowList.currentIndex = root.lyricsManager.currentLineIndex;
                                        }
                                    }
                                }
                            }

                            delegate: Item {
                                width: npLyricsNarrowList.width
                                height: lineNarrowText.implicitHeight + 8
                                readonly property bool isCurrent: index === (root.lyricsManager ? root.lyricsManager.currentLineIndex : -1)

                                Text {
                                    id: lineNarrowText
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.min(parent.width - 24, 460)
                                    textFormat: isCurrent ? Text.RichText : Text.PlainText
                                    text: isCurrent && root.lyricsManager
                                        ? root.lyricsManager.formatKaraokeLineHtml(index, root.player ? root.player.position : 0, Theme.primary, Theme.textPrimary, Theme.textTertiary)
                                        : (modelData.text !== "" ? modelData.text : " ")
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.WordWrap
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: isCurrent ? 20 : 15
                                    font.bold: isCurrent
                                    color: isCurrent ? Theme.textPrimary : Theme.textSecondary
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (modelData.time !== undefined && root.player) {
                                            root.player.setPosition(modelData.time);
                                            npLyricsNarrowList.currentIndex = index;
                                        }
                                    }
                                }
                            }
                        }

                        // Обычный текст на узком экране
                        Flickable {
                            anchors.fill: parent
                            visible: !!(root.lyricsManager && !root.lyricsManager.isLoading && root.lyricsManager.hasLyrics && !root.lyricsManager.isSynced)
                            contentWidth: width
                            contentHeight: plainNarrowText.implicitHeight + 40
                            clip: true

                            Text {
                                id: plainNarrowText
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.top: parent.top
                                anchors.topMargin: 16
                                width: Math.min(parent.width - 24, 460)
                                text: root.lyricsManager ? root.lyricsManager.plainLyrics : ""
                                horizontalAlignment: Text.AlignHCenter
                                font.family: Theme.fontFamily
                                font.pixelSize: 16
                                lineHeight: 1.4
                                color: Theme.textPrimary
                                wrapMode: Text.WordWrap
                            }
                        }

                        // Состояние загрузки / отсутствия
                        Text {
                            anchors.centerIn: parent
                            visible: !root.lyricsManager || !root.lyricsManager.hasLyrics
                            text: (root.lyricsManager && root.lyricsManager.isLoading) ? qsTr("Поиск текста...") : qsTr("Текст не найден")
                            font.pixelSize: 16
                            color: Theme.textSecondary
                        }
                    }

                    // Компактные элементы плеера внизу узкого экрана
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: (root.player && root.player.hasTrack) ? (root.player.trackTitle + " — " + root.player.artist) : ""
                            font.pixelSize: 15
                            font.bold: true
                            color: Theme.textPrimary
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        WavySlider {
                            id: npNarrowSlider
                            Layout.fillWidth: true
                            Layout.preferredHeight: 26
                            from: 0
                            to: (root.player && root.player.duration > 0) ? root.player.duration : 1
                            isPlaying: root.player ? root.player.isPlaying : false
                            Binding on value {
                                when: !npNarrowSlider.pressed && root.player
                                value: root.player ? root.player.position : 0
                                restoreMode: Binding.RestoreBinding
                            }
                            onSeekRequested: (val) => {
                                if (root.player) root.player.setPosition(val);
                            }
                        }

                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 12

                            IconButton {
                                iconName: "skip_previous"
                                variant: "tonal"
                                onClicked: if (root.player) root.player.playPrevious()
                            }
                            IconButton {
                                iconName: (root.player && root.player.isPlaying) ? "pause" : "play_arrow"
                                variant: "filled"
                                onClicked: if (root.player) root.player.togglePlayPause()
                            }
                            IconButton {
                                iconName: "skip_next"
                                variant: "tonal"
                                onClicked: if (root.player) root.player.playNext()
                            }
                        }
                    }
                }
            }
        }
    }
}
