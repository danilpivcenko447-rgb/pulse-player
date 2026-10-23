import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var lyricsManager
    required property var lrcFileDialog

    property bool focusMode: false
    signal exitFocusMode()

    property bool showAlternatives: false
    property bool headerVisible: true

    // Автоскрытие панели управления в фокус-режиме через 3 секунды бездействия
    Timer {
        id: hideControlsTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (root.focusMode) {
                root.headerVisible = false;
            }
        }
    }

    function wakeControls() {
        root.headerVisible = true;
        if (root.focusMode) {
            hideControlsTimer.restart();
        }
    }

    onFocusModeChanged: {
        if (focusMode) {
            hideControlsTimer.restart();
        } else {
            hideControlsTimer.stop();
            root.headerVisible = true;
        }
    }

    Connections {
        target: player
        function onCurrentFilePathChanged() {
            root.showAlternatives = false;
        }
    }

    // ================== РАЗМЫТЫЙ ФОН ИЗ ОБЛОЖКИ ТРЕКА ==================
    Rectangle {
        anchors.fill: parent
        color: Theme.surface

        Image {
            id: lyricsBgCover
            anchors.fill: parent
            source: (player && player.coverArtUrl) ? player.coverArtUrl : ""
            fillMode: Image.PreserveAspectCrop
            visible: false
        }

        MultiEffect {
            anchors.fill: parent
            source: lyricsBgCover
            blurEnabled: true
            blurMax: 64
            blur: 1.0
            opacity: (player && player.hasCover) ? (root.focusMode ? 0.45 : 0.20) : 0.0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.animSlow } }
        }

        // Тональный оверлей для обеспечения контраста Material 3
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, root.focusMode ? 0.65 : 0.88)
            Behavior on color { ColorAnimation { duration: Theme.animNormal } }
        }
    }

    // Отслеживание движения мыши по всей области для показа верхней панели
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        onPositionChanged: root.wakeControls()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        // ================== ВЕРХНЯЯ СЛУЖЕБНАЯ ПАНЕЛЬ ==================
        RowLayout {
            id: headerRow
            Layout.fillWidth: true
            spacing: 12
            opacity: (!root.focusMode || root.headerVisible) ? 1.0 : 0.0
            visible: opacity > 0.001
            Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

            // Обложка трека (скруглённая в стиле PixelPlayer)
            Rectangle {
                implicitWidth: root.focusMode ? 56 : 50
                implicitHeight: implicitWidth
                radius: Theme.radiusMedium
                color: Theme.surfaceContainerHighest
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.10)
                border.width: 1
                clip: true

                Image {
                    anchors.fill: parent
                    source: (player && player.coverArtUrl) ? player.coverArtUrl : ""
                    visible: player && player.hasCover && status === Image.Ready
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    mipmap: true
                }

                Icon {
                    anchors.centerIn: parent
                    name: "music_note"
                    size: 26
                    color: Theme.textTertiary
                    visible: !player || !player.hasCover
                }
            }

            // Название трека и исполнитель
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: (player && player.hasTrack) ? player.trackTitle : qsTr("Текст песни")
                    font.family: Theme.fontDisplay
                    font.pixelSize: 22
                    font.bold: true
                    color: Theme.textPrimary
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                RowLayout {
                    spacing: 8

                    Text {
                        text: (player && player.hasTrack) ? player.artist : qsTr("Трек не выбран")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                    }

                    // Чип источника текста
                    Chip {
                        visible: lyricsManager.hasLyrics || lyricsManager.isInstrumental
                        text: lyricsManager.isInstrumental ? qsTr("Инструментал") : (lyricsManager.sourceName || qsTr("Синхронизированный текст"))
                        iconName: lyricsManager.isInstrumental ? "music_note" : "lyrics"
                        checked: true
                    }
                }
            }

            // Прямая кнопка быстрого сохранения текста в теги
            IconButton {
                iconName: "audio_file"
                iconSize: 20
                tooltipText: qsTr("Вшить текст песни в теги аудиофайла (TagLib)")
                enabled: lyricsManager.hasLyrics
                visible: lyricsManager.hasLyrics
                onClicked: lyricsManager.saveLyricsToTrackTags()
            }

            // Правые кнопки: Переключение фокус-режима и Меню «⋯»
            RowLayout {
                spacing: 6

                // Кнопка фокус-режима
                IconButton {
                    iconName: root.focusMode ? "close" : "auto_awesome"
                    variant: root.focusMode ? "filled" : "tonal"
                    tooltipText: root.focusMode ? qsTr("Выйти из фокус-режима (Esc / Ctrl+K)") : qsTr("Фокус-режим (Ctrl+K)")
                    onClicked: {
                        if (root.focusMode) {
                            root.exitFocusMode();
                        } else {
                            root.focusMode = true;
                        }
                    }
                }

                // Единое выпадающее меню «⋯» со всеми служебными опциями
                IconButton {
                    id: lyricsMoreBtn
                    iconName: "more_horiz"
                    variant: "tonal"
                    tooltipText: qsTr("Опции текста")
                    onClicked: lyricsMenu.open()

                    ExpressiveMenu {
                        id: lyricsMenu
                        y: lyricsMoreBtn.height + 6
                        x: -width + lyricsMoreBtn.width

                        MenuItem {
                            text: qsTr("Повторить поиск текста")
                            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/refresh.svg"
                            onTriggered: lyricsManager.retrySearch()
                        }

                        MenuItem {
                            text: qsTr("Выбрать .lrc файл...")
                            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/upload.svg"
                            onTriggered: lrcFileDialog.open()
                        }

                        MenuSeparator {}

                        MenuItem {
                            text: qsTr("Сдвинуть назад на 0.5 с")
                            onTriggered: lyricsManager.adjustSyncOffset(-500)
                        }

                        MenuItem {
                            text: qsTr("Сдвинуть вперёд на 0.5 с")
                            onTriggered: lyricsManager.adjustSyncOffset(500)
                        }

                        MenuSeparator {}

                        MenuItem {
                            text: qsTr("Это не тот текст (поиск альтернатив)")
                            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/search.svg"
                            enabled: lyricsManager.hasLyrics
                            onTriggered: {
                                lyricsManager.rejectCurrentLyrics();
                                root.showAlternatives = true;
                            }
                        }

                        MenuItem {
                            text: qsTr("Сохранить .lrc рядом с файлом трека")
                            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/save.svg"
                            enabled: lyricsManager.hasLyrics
                            onTriggered: lyricsManager.saveLrcBesideTrack()
                        }

                        MenuItem {
                            text: qsTr("Вшить текст в теги аудиофайла")
                            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/audio_file.svg"
                            enabled: lyricsManager.hasLyrics
                            onTriggered: lyricsManager.saveLyricsToTrackTags()
                        }

                        MenuItem {
                            text: qsTr("Сбросить кэш и найти заново")
                            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/refresh.svg"
                            enabled: player && player.hasTrack
                            onTriggered: lyricsManager.deleteAndReSearch()
                        }
                    }
                }
            }
        }

        // Баннер подтверждения сохранения в теги / файл
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 34
            visible: lyricsManager.saveNotification !== ""
            radius: Theme.radiusMedium
            color: lyricsManager.saveNotificationIsError ? Qt.rgba(0.8, 0.2, 0.2, 0.25) : Theme.primaryContainer
            border.color: lyricsManager.saveNotificationIsError ? "#FF6B6B" : Theme.primary
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 8

                Icon {
                    name: lyricsManager.saveNotificationIsError ? "error" : "check"
                    size: 16
                    color: lyricsManager.saveNotificationIsError ? "#FF6B6B" : Theme.primary
                }

                Text {
                    text: lyricsManager.saveNotification
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontCaption
                    font.bold: true
                    color: lyricsManager.saveNotificationIsError ? "#FF6B6B" : Theme.onPrimaryContainer
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }
        }

        // ================== ОБЛАСТЬ ОТОБРАЖЕНИЯ ТЕКСТА ==================
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // 1. Состояние: Загрузка
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 12
                visible: lyricsManager.isLoading

                BusyIndicator {
                    Layout.alignment: Qt.AlignHCenter
                    running: lyricsManager.isLoading
                }

                Text {
                    text: qsTr("Поиск текста...")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    color: Theme.textSecondary
                    Layout.alignment: Qt.AlignHCenter
                }
            }

            // 2. Состояние: Инструментал
            EmptyState {
                visible: !lyricsManager.isLoading && lyricsManager.isInstrumental
                iconName: "music_note"
                title: qsTr("Инструментальная композиция")
                subtitle: qsTr("Для этого трека слова не требуются")
            }

            // 3. Состояние: Текст не найден / ручной поиск
            Item {
                anchors.fill: parent
                visible: !lyricsManager.isLoading && !lyricsManager.hasLyrics && !lyricsManager.isInstrumental && !root.showAlternatives

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 14
                    width: Math.min(parent.width - 32, 540)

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
                        text: lyricsManager.failureReason !== "" ? lyricsManager.failureReason : qsTr("Текст не найден локально или в онлайн-базе")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        color: Theme.textSecondary
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignHCenter
                    }

                    // Кнопка перехода к найденным вариантам (если онлайн-база вернула список)
                    ExpressiveButton {
                        visible: lyricsManager.hasSearchResults
                        Layout.alignment: Qt.AlignHCenter
                        variant: "filled"
                        iconName: "search"
                        text: qsTr("Выбрать из найденных вариантов (%1)").arg(lyricsManager.searchResults.length)
                        onClicked: root.showAlternatives = true
                    }

                    // Карточка ручного поиска текста с полями ввода
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: customSearchCol.implicitHeight + 24

                        ColumnLayout {
                            id: customSearchCol
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 8

                            Text {
                                text: qsTr("Ручной поиск текста")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontCaption
                                font.bold: true
                                color: Theme.textSecondary
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                TextField {
                                    id: customArtistField
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("Исполнитель")
                                    text: (player && player.hasTrack) ? player.artist : ""
                                    color: Theme.textPrimary
                                    placeholderTextColor: Theme.textTertiary
                                    background: Rectangle {
                                        radius: Theme.radiusSmall
                                        color: Theme.surfaceContainerHighest
                                        border.color: parent.activeFocus ? Theme.primary : Theme.outlineVariant
                                        border.width: parent.activeFocus ? 2 : 1
                                    }
                                }

                                TextField {
                                    id: customTitleField
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("Название трека")
                                    text: (player && player.hasTrack) ? player.trackTitle : ""
                                    color: Theme.textPrimary
                                    placeholderTextColor: Theme.textTertiary
                                    background: Rectangle {
                                        radius: Theme.radiusSmall
                                        color: Theme.surfaceContainerHighest
                                        border.color: parent.activeFocus ? Theme.primary : Theme.outlineVariant
                                        border.width: parent.activeFocus ? 2 : 1
                                    }
                                }

                                ExpressiveButton {
                                    variant: "tonal"
                                    iconName: "search"
                                    text: qsTr("Искать")
                                    enabled: customTitleField.text.trim().length > 0
                                    onClicked: {
                                        lyricsManager.searchCustom(customArtistField.text.trim(), customTitleField.text.trim());
                                        root.showAlternatives = true;
                                    }
                                }
                            }
                        }
                    }

                    // Дополнительные кнопки действия
                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 12

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "refresh"
                            text: qsTr("Повторить автопоиск")
                            onClicked: lyricsManager.retrySearch()
                        }

                        ExpressiveButton {
                            variant: "outlined"
                            iconName: "upload"
                            text: qsTr("Выбрать .lrc файл")
                            onClicked: lrcFileDialog.open()
                        }
                    }
                }
            }

            // 4. Состояние: Альтернативные варианты поиска
            ColumnLayout {
                anchors.fill: parent
                visible: root.showAlternatives
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    IconButton {
                        iconName: "arrow_back"
                        variant: "tonal"
                        tooltipText: qsTr("Назад к тексту")
                        onClicked: root.showAlternatives = false
                    }

                    Text {
                        text: qsTr("Найденные варианты текста:")
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontHeader
                        font.bold: true
                        color: Theme.textPrimary
                    }
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    model: lyricsManager.searchResults

                    delegate: Card {
                        width: parent ? parent.width : 0
                        implicitHeight: altRow.implicitHeight + 16

                        RowLayout {
                            id: altRow
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 12

                            Icon {
                                name: "lyrics"
                                size: 24
                                color: Theme.primary
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    text: modelData.trackName || qsTr("Без названия")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    color: Theme.textPrimary
                                }

                                Text {
                                    text: (modelData.artistName || "") + (modelData.albumName ? (" • " + modelData.albumName) : "")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                }
                            }

                            ExpressiveButton {
                                variant: "tonal"
                                text: qsTr("Выбрать")
                                onClicked: {
                                    lyricsManager.selectSearchResult(index);
                                    root.showAlternatives = false;
                                }
                            }
                        }
                    }
                }
            }

            // 5. Состояние: Синхронизированный караоке-текст
            ListView {
                id: lyricsListView
                anchors.fill: parent
                visible: !lyricsManager.isLoading && lyricsManager.hasLyrics && lyricsManager.isSynced && !root.showAlternatives
                clip: true
                model: lyricsManager.lines
                spacing: 18
                boundsBehavior: Flickable.StopAtBounds

                preferredHighlightBegin: height * 0.45
                preferredHighlightEnd: height * 0.45
                highlightRangeMode: ListView.ApplyRange
                highlightMoveDuration: 400
                currentIndex: lyricsManager.currentLineIndex

                ScrollBar.vertical: ScrollBar { active: lyricsListView.moving || lyricsListView.hovered }

                header: Item {
                    width: lyricsListView.width
                    height: Math.max(40, Math.round(lyricsListView.height * 0.42))
                }

                footer: Item {
                    width: lyricsListView.width
                    height: Math.max(40, Math.round(lyricsListView.height * 0.48))
                }

                Connections {
                    target: lyricsManager
                    function onCurrentLineIndexChanged() {
                        if (lyricsManager.currentLineIndex >= 0 && lyricsListView.count > lyricsManager.currentLineIndex) {
                            if (!lyricsListView.moving && !lyricsListView.flicking) {
                                lyricsListView.currentIndex = lyricsManager.currentLineIndex;
                            }
                        }
                    }
                }

                delegate: Item {
                    id: lyricLineDelegate
                    width: lyricsListView.width
                    height: lineText.implicitHeight + 8

                    readonly property bool isCurrent: index === lyricsManager.currentLineIndex
                    readonly property int lineDist: Math.abs(index - lyricsManager.currentLineIndex)

                    scale: isCurrent ? 1.08 : (lineDist === 1 ? 0.96 : (lineDist === 2 ? 0.92 : 0.88))
                    opacity: isCurrent ? 1.0 : (lineMouse.containsMouse ? 0.85 : (lineDist === 1 ? 0.52 : (lineDist === 2 ? 0.35 : 0.22)))

                    Behavior on scale { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                    // Активная строка крупная и яркая БЕЗ рамки-плашки
                    Text {
                        id: lineText
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(parent.width - 64, 820)
                        textFormat: lyricLineDelegate.isCurrent ? Text.RichText : Text.PlainText
                        text: lyricLineDelegate.isCurrent
                            ? lyricsManager.formatKaraokeLineHtml(index, player.position, Theme.primary, Theme.textPrimary, Theme.textTertiary)
                            : (modelData.text !== "" ? modelData.text : " ")
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        font.family: Theme.fontDisplay
                        font.pixelSize: lyricLineDelegate.isCurrent ? 26 : 18
                        font.bold: lyricLineDelegate.isCurrent
                        color: lyricLineDelegate.isCurrent ? Theme.textPrimary : Theme.textSecondary
                    }

                    MouseArea {
                        id: lineMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (modelData.time !== undefined && player) {
                                player.setPosition(modelData.time);
                                lyricsListView.currentIndex = index;
                            }
                        }
                    }
                }
            }

            // 6. Состояние: Обычный несинхронизированный текст
            Flickable {
                anchors.fill: parent
                visible: !lyricsManager.isLoading && lyricsManager.hasLyrics && !lyricsManager.isSynced && !root.showAlternatives
                contentWidth: width
                contentHeight: plainLyricsText.implicitHeight + 60
                clip: true

                ScrollBar.vertical: ScrollBar { active: true }

                Text {
                    id: plainLyricsText
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 24
                    width: Math.min(parent.width - 64, 760)
                    text: lyricsManager.plainLyrics
                    horizontalAlignment: Text.AlignHCenter
                    font.family: Theme.fontFamily
                    font.pixelSize: 18
                    lineHeight: 1.5
                    color: Theme.textPrimary
                    opacity: 0.88
                    wrapMode: Text.WordWrap
                }
            }
        }
    }
}
