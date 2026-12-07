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
    required property var whisperGenerator

    property bool focusMode: false
    signal exitFocusMode()
    signal toggleFocusRequested()
    signal showToastRequested(string message)

    function hasOpenPopup() {
        return !!(smartWhisperDialog && smartWhisperDialog.opened) || !!(lyricsMenu && lyricsMenu.opened);
    }

    function closeTopPopup() {
        if (smartWhisperDialog && smartWhisperDialog.opened) { smartWhisperDialog.close(); return true; }
        if (lyricsMenu && lyricsMenu.opened) { lyricsMenu.close(); return true; }
        return false;
    }

    function isPathMatching(p1, p2) {
        if (!p1 || !p2) return false;
        return p1.toString().replace(/\\/g, "/").toLowerCase() === p2.toString().replace(/\\/g, "/").toLowerCase();
    }

    property bool showAlternatives: false
    property bool headerVisible: true
    property bool whisperBannerDismissed: false

    SmartWhisperDialog {
        id: smartWhisperDialog
        lyricsManager: root.lyricsManager
        player: root.player
        whisperGenerator: root.whisperGenerator
        onToastRequested: (msg) => root.showToastRequested(msg)
    }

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
            // При смене трека всегда скрываем плашку Whisper предыдущего трека
            // (если не идёт активная генерация — очищаем статус полностью)
            root.whisperBannerDismissed = true;
            if (whisperGenerator && !whisperGenerator.isGenerating) {
                whisperGenerator.clearStatus();
            }
        }
    }

    // После генерации текста через Whisper — автоматически загружаем .lrc
    Connections {
        target: whisperGenerator
        function onGenerationFinished(lrcPath, success) {
            if (success && lrcPath !== "" && player && player.hasTrack) {
                // QML автоматически конвертирует строку в QUrl для Q_INVOKABLE
                lyricsManager.loadLrcFromFile("file:///" + lrcPath);
            }
        }
    }

    // ================== ЖИВОЙ АНИМИРОВАННЫЙ MESH GRADIENT ФОН ИЗ ОБЛОЖКИ ТРЕКА ==================
    Rectangle {
        id: bgRect
        anchors.fill: parent
        radius: root.focusMode ? 0 : Theme.radiusCard
        color: Theme.surface
        border.color: root.focusMode ? "transparent" : (Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08))
        border.width: root.focusMode ? 0 : 1
        clip: true

        MeshGradientBackdrop {
            anchors.fill: parent
            player: root.player
            active: root.visible && (root.opacity > 0.05)
            intensity: root.focusMode ? 1.0 : 0.60
            scrimOpacity: root.focusMode ? 0.95 : 1.15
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

                // Панель точной подстройки синхронизации караоке
                LyricsOffsetBar {
                    lyricsManager: root.lyricsManager
                    visible: !!(lyricsManager && lyricsManager.hasLyrics && lyricsManager.isSynced)
                }

                // Кнопка генерации караоке-текста из аудио (Whisper)
                IconButton {
                    id: whisperHeaderBtn
                    iconName: "auto_awesome"
                    variant: (whisperGenerator && whisperGenerator.isGenerating) ? "filled" : "tonal"
                    tooltipText: (whisperGenerator && whisperGenerator.isGenerating)
                        ? qsTr("Генерация текста... (%1%)").arg(Math.round(whisperGenerator.progress * 100))
                        : qsTr("Сгенерировать караоке-текст из аудио (Whisper)")
                    enabled: player && player.hasTrack && (!whisperGenerator || !whisperGenerator.isGenerating)
                    onClicked: {
                        if (player && player.hasTrack && whisperGenerator) {
                            smartWhisperDialog.open();
                        }
                    }
                }

                // Кнопка фокус-режима
                IconButton {
                    iconName: "expand"
                    variant: root.focusMode ? "filled" : "tonal"
                    tooltipText: root.focusMode ? qsTr("Выйти из полноэкранного режима") : qsTr("Полноэкранный фокус-режим караоке")
                    onClicked: {
                        if (root.focusMode) {
                            root.exitFocusMode();
                        } else {
                            root.toggleFocusRequested();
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
                            text: qsTr("Убрать статус инструментала и найти текст")
                            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/search.svg"
                            visible: lyricsManager.isInstrumental
                            onTriggered: {
                                lyricsManager.unmarkInstrumentalAndSearch();
                                root.showToastRequested(qsTr("Статус инструментала снят, выполняется поиск текста..."));
                            }
                        }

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

                        MenuSeparator {}

                        MenuItem {
                            text: whisperGenerator.isGenerating
                                ? qsTr("Генерация текста... (%1%)").arg(Math.round(whisperGenerator.progress * 100))
                                : qsTr("Сгенерировать текст из аудио (Whisper)")
                            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/auto_awesome.svg"
                            enabled: player && player.hasTrack && !whisperGenerator.isGenerating
                            onTriggered: {
                                if (player && player.hasTrack) {
                                    smartWhisperDialog.open();
                                }
                            }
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
                    name: lyricsManager.saveNotificationIsError ? "info" : "check"
                    size: 16
                    color: lyricsManager.saveNotificationIsError ? "#FF6B6B" : Theme.primary
                }

                Text {
                    text: lyricsManager.saveNotification
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontCaption
                    font.bold: true
                    color: lyricsManager.saveNotificationIsError ? "#FF6B6B" : Theme.primaryContainerText
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }
        }

        // ================== ПАНЕЛЬ ПРОГРЕССА ГЕНЕРАЦИИ ТЕКСТА (Whisper) ==================
        Rectangle {
            id: whisperBanner
            Layout.fillWidth: true
            implicitHeight: 52
            // Видна только во время генерации (для любого трека) или когда статус принадлежит
            // именно текущему треку. После clearStatus() currentAudioPath сбрасывается в "",
            // поэтому условие currentAudioPath==="" убрано — иначе пустой путь показывал баннер.
            visible: (whisperGenerator.isGenerating
                      || (whisperGenerator.statusText.length > 0
                          && whisperGenerator.currentAudioPath !== ""
                          && root.isPathMatching(whisperGenerator.currentAudioPath, player ? player.currentFilePath : "")))
                     && !root.whisperBannerDismissed
            opacity: visible ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
            radius: Theme.radiusMedium
            color: Qt.rgba(Theme.primaryContainer.r, Theme.primaryContainer.g, Theme.primaryContainer.b, 0.55)
            border.color: Theme.primary
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 10

                // Крутящийся индикатор, пока идёт генерация
                BusyIndicator {
                    running: whisperGenerator.isGenerating
                    visible: whisperGenerator.isGenerating
                    implicitWidth: 22
                    implicitHeight: 22
                    Layout.alignment: Qt.AlignVCenter
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: whisperGenerator.isGenerating
                            ? qsTr("Генерация текста из аудио (Whisper)...")
                            : qsTr("Whisper")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        font.bold: true
                        color: Theme.textPrimary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        // Статус от процесса: модель/устройство/ошибки/результат
                        text: whisperGenerator.statusText
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        visible: whisperGenerator.statusText.length > 0
                    }
                }

                // Кнопка отмены во время генерации
                IconButton {
                    iconName: "close"
                    iconSize: 16
                    implicitWidth: 28
                    implicitHeight: 28
                    visible: whisperGenerator.isGenerating
                    tooltipText: qsTr("Отменить генерацию")
                    onClicked: whisperGenerator.cancel()
                }

                // Кнопка «Вшить в теги» — доступна после успешной генерации,
                // пока текст не вшит в теги аудиофайла
                ExpressiveButton {
                    visible: !whisperGenerator.isGenerating && lyricsManager.hasLyrics
                    variant: "filled"
                    iconName: "audio_file"
                    text: qsTr("Вшить в теги")
                    onClicked: {
                        if (lyricsManager.saveLyricsToTrackTags()) {
                            // Очищаем статус генератора и скрываем плашку
                            whisperGenerator.clearStatus();
                            root.whisperBannerDismissed = true;
                        }
                    }
                }

                // Кнопка скрыть баннер после завершения/ошибки
                IconButton {
                    iconName: "close"
                    iconSize: 16
                    implicitWidth: 28
                    implicitHeight: 28
                    visible: !whisperGenerator.isGenerating
                    tooltipText: qsTr("Скрыть")
                    onClicked: {
                        whisperGenerator.clearStatus();
                        root.whisperBannerDismissed = true;
                    }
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
                            variant: "filled"
                            iconName: "auto_awesome"
                            text: (whisperGenerator && whisperGenerator.isGenerating)
                                ? qsTr("Генерация (%1%)...").arg(Math.round(whisperGenerator.progress * 100))
                                : qsTr("Сгенерировать текст (Whisper)")
                            enabled: player && player.hasTrack && (!whisperGenerator || !whisperGenerator.isGenerating)
                            onClicked: {
                                if (player && player.hasTrack && whisperGenerator) {
                                    smartWhisperDialog.open();
                                }
                            }
                        }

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

                // Индикатор загрузки при поиске вариантов
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.alignment: Qt.AlignCenter
                    visible: lyricsManager.isLoading
                    spacing: 16

                    BusyIndicator {
                        running: lyricsManager.isLoading
                        Layout.alignment: Qt.AlignHCenter
                    }

                    Text {
                        text: lyricsManager.statusText ? lyricsManager.statusText : qsTr("Поиск вариантов текста...")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        color: Theme.textSecondary
                        Layout.alignment: Qt.AlignHCenter
                    }
                }

                // Пустое состояние если ничего не найдено
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.alignment: Qt.AlignCenter
                    visible: !lyricsManager.isLoading && lyricsManager.searchResults.length === 0
                    spacing: 16

                    Icon {
                        name: "search_off"
                        size: 48
                        color: Theme.textTertiary
                        Layout.alignment: Qt.AlignHCenter
                    }

                    Text {
                        text: qsTr("Варианты текста не найдены")
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontSubtitle
                        font.bold: true
                        color: Theme.textPrimary
                        Layout.alignment: Qt.AlignHCenter
                    }

                    Text {
                        text: qsTr("Попробуйте уточнить название или исполнителя в ручном поиске")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        color: Theme.textSecondary
                        horizontalAlignment: Text.AlignHCenter
                        Layout.alignment: Qt.AlignHCenter
                    }

                    ExpressiveButton {
                        Layout.alignment: Qt.AlignHCenter
                        variant: "tonal"
                        iconName: "arrow_back"
                        text: qsTr("Назад к тексту")
                        onClicked: root.showAlternatives = false
                    }
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: !lyricsManager.isLoading && lyricsManager.searchResults.length > 0
                    clip: true
                    spacing: 8
                    model: lyricsManager.searchResults

                    delegate: Card {
                        width: parent ? parent.width : 0
                        implicitHeight: altRow.implicitHeight + 20
                        interactive: true
                        level: "high"
                        onClicked: {
                            lyricsManager.selectSearchResult(index);
                            root.showAlternatives = false;
                        }

                        RowLayout {
                            id: altRow
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 14

                            // Обложка трека / альбома или стильная иконка
                            Rectangle {
                                Layout.preferredWidth: 48
                                Layout.preferredHeight: 48
                                radius: Theme.radiusSmall
                                color: Theme.surfaceContainerHighest
                                clip: true

                                Image {
                                    anchors.fill: parent
                                    source: (player && player.coverArtUrl) ? player.coverArtUrl : ""
                                    visible: player && player.hasCover && (status === Image.Ready)
                                    fillMode: Image.PreserveAspectCrop
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    name: modelData.isSynced ? "auto_awesome" : "lyrics"
                                    size: 24
                                    color: modelData.isSynced ? Theme.primary : Theme.textTertiary
                                    visible: !player || !player.hasCover
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: modelData.trackName || qsTr("Без названия")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSubtitle
                                        font.bold: true
                                        color: Theme.textPrimary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                Text {
                                    text: (modelData.artistName || "") + (modelData.albumName ? ("  •  " + modelData.albumName) : "")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                // Наглядные бейджи: тип (караоке/текст), длительность, совпадение
                                RowLayout {
                                    spacing: 6
                                    Layout.topMargin: 2

                                    // 1. Статус караоке (синхронизирован ли)
                                    Rectangle {
                                        implicitHeight: 22
                                        implicitWidth: syncLabel.implicitWidth + 16
                                        radius: Theme.radiusSmall
                                        color: modelData.isSynced ? Theme.primaryContainer : Theme.surfaceContainerHighest

                                        RowLayout {
                                            anchors.centerIn: parent
                                            spacing: 4

                                            Icon {
                                                name: modelData.isSynced ? "auto_awesome" : "lyrics"
                                                size: 13
                                                color: modelData.isSynced ? Theme.primaryContainerText : Theme.textSecondary
                                            }

                                            Text {
                                                id: syncLabel
                                                text: modelData.isSynced ? qsTr("Караоке (LRC)") : qsTr("Текст песни")
                                                font.pixelSize: 10
                                                font.bold: modelData.isSynced
                                                color: modelData.isSynced ? Theme.primaryContainerText : Theme.textSecondary
                                            }
                                        }
                                    }

                                    // 2. Длительность трека
                                    Rectangle {
                                        visible: !!modelData.durationText
                                        implicitHeight: 22
                                        implicitWidth: durLabel.implicitWidth + 14
                                        radius: Theme.radiusSmall
                                        color: Theme.surfaceContainerHighest

                                        RowLayout {
                                            anchors.centerIn: parent
                                            spacing: 4

                                            Icon {
                                                name: "audio_file"
                                                size: 12
                                                color: Theme.textTertiary
                                            }

                                            Text {
                                                id: durLabel
                                                text: modelData.durationText || ""
                                                font.pixelSize: 10
                                                color: Theme.textSecondary
                                            }
                                        }
                                    }

                                    // 3. Совпадение по длительности с текущим треком
                                    Rectangle {
                                        visible: !!modelData.diffText
                                        implicitHeight: 22
                                        implicitWidth: diffLabel.implicitWidth + 14
                                        radius: Theme.radiusSmall
                                        color: (modelData.diff === 0)
                                            ? Qt.rgba(0.20, 0.78, 0.35, 0.22)
                                            : ((modelData.isWithin5Sec) ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.18) : Theme.surfaceContainerHighest)
                                        border.color: (modelData.diff === 0) ? "#4CAF50" : "transparent"
                                        border.width: (modelData.diff === 0) ? 1 : 0

                                        RowLayout {
                                            anchors.centerIn: parent
                                            spacing: 4

                                            Icon {
                                                name: (modelData.diff === 0) ? "check" : "sort"
                                                size: 12
                                                color: (modelData.diff === 0) ? "#4CAF50" : Theme.textTertiary
                                            }

                                            Text {
                                                id: diffLabel
                                                text: (modelData.diff === 0) ? qsTr("Точное совпадение") : modelData.diffText
                                                font.pixelSize: 10
                                                font.bold: (modelData.diff === 0)
                                                color: (modelData.diff === 0) ? "#4CAF50" : Theme.textSecondary
                                            }
                                        }
                                    }

                                    // 4. Совпадение по альбому
                                    Rectangle {
                                        visible: !!(modelData.albumName && player && player.album && modelData.albumName.toLowerCase() === player.album.toLowerCase())
                                        implicitHeight: 22
                                        implicitWidth: albumMatchLabel.implicitWidth + 14
                                        radius: Theme.radiusSmall
                                        color: Qt.rgba(Theme.secondary.r, Theme.secondary.g, Theme.secondary.b, 0.20)
                                        border.color: Theme.secondary
                                        border.width: 1

                                        RowLayout {
                                            anchors.centerIn: parent
                                            spacing: 4

                                            Icon {
                                                name: "album"
                                                size: 12
                                                color: Theme.secondary
                                            }

                                            Text {
                                                id: albumMatchLabel
                                                text: qsTr("Текущий альбом")
                                                font.pixelSize: 10
                                                font.bold: true
                                                color: Theme.secondary
                                            }
                                        }
                                    }
                                }
                            }

                            ExpressiveButton {
                                variant: modelData.isSynced ? "filled" : "tonal"
                                text: qsTr("Выбрать")
                                iconName: "check"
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
                spacing: 20
                boundsBehavior: Flickable.StopAtBounds

                highlightRangeMode: ListView.NoHighlightRange
                highlight: Item { visible: false }
                currentIndex: lyricsManager.currentLineIndex

                property bool userScrolling: false
                property bool programmaticScroll: false
                // Режим «жёсткой привязки» на время установки вёрстки нового трека (без анимации из старого положения)
                property bool snapMode: false

                function beginSnap() {
                    snapMode = true;
                    lpSnapSettle.restart();
                }

                NumberAnimation {
                    id: lpScrollAnim
                    target: lyricsListView
                    property: "contentY"
                    duration: Theme.duration(440)
                    easing.type: Easing.OutCubic
                }

                Timer {
                    id: lpSnapSettle
                    interval: 260
                    repeat: false
                    onTriggered: {
                        lyricsListView.snapMode = false;
                        if (lyricsListView.visible && !lyricsListView.userScrolling) {
                            lyricsListView.scrollToActiveLine(false);
                        }
                    }
                }

                Timer {
                    id: lpUserScrollCooldown
                    interval: 3500
                    repeat: false
                    onTriggered: {
                        lyricsListView.userScrolling = false;
                        lyricsListView.scrollToActiveLine(true);
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    z: 5
                    acceptedButtons: Qt.NoButton
                    onWheel: (wheel) => {
                        wheel.accepted = false;
                        lpScrollAnim.stop();
                        lyricsListView.userScrolling = true;
                        lpUserScrollCooldown.restart();
                    }
                }

                onContentYChanged: {
                    // Только реальный жест пользователя блокирует автоскролл (не пересчёт вёрстки/смена модели)
                    if (!visible || lpScrollAnim.running || programmaticScroll) return;
                    if (!(dragging || flicking || lpScrollBar.pressed)) return;
                    userScrolling = true;
                    lpUserScrollCooldown.restart();
                }

                onMovementStarted: {
                    if (programmaticScroll) return;
                    lpScrollAnim.stop();
                    userScrolling = true;
                    lpUserScrollCooldown.restart();
                }

                function scrollToActiveLine(animate) {
                    if (!visible || !lyricsManager || count <= 0 || height <= 0) return;
                    if (snapMode) animate = false;
                    const idx = lyricsManager.currentLineIndex;
                    const anchorY = Math.round(height * 0.40);
                    const minY = originY;
                    const maxY = originY + Math.max(0, contentHeight - height);

                    // При старте трека (до первой временной метки idx === -1) центрируем 1-ю строку
                    if (idx < 0 || count <= idx) {
                        const startTargetY = Math.max(minY, Math.min(maxY, -anchorY));
                        if (Math.abs(contentY - startTargetY) < 2) return;
                        programmaticScroll = true;
                        lpScrollAnim.stop();
                        contentY = startTargetY;
                        programmaticScroll = false;
                        return;
                    }

                    if (!currentItem || Math.abs(currentItem.y - (contentY + anchorY)) > height * 1.4) {
                        programmaticScroll = true;
                        lpScrollAnim.stop();
                        positionViewAtIndex(idx, ListView.Center);
                        programmaticScroll = false;
                        if (animate) {
                            Qt.callLater(function() { lyricsListView.scrollToActiveLine(true); });
                            return;
                        }
                    }
                    if (!currentItem) return;
                    const targetY = Math.max(minY, Math.min(maxY, currentItem.y - anchorY));
                    if (Math.abs(contentY - targetY) < 2) return;
                    if (animate) {
                        lpScrollAnim.stop();
                        lpScrollAnim.from = contentY;
                        lpScrollAnim.to = targetY;
                        lpScrollAnim.restart();
                    } else {
                        programmaticScroll = true;
                        lpScrollAnim.stop();
                        contentY = targetY;
                        programmaticScroll = false;
                    }
                }

                ScrollBar.vertical: ScrollBar { id: lpScrollBar; active: lyricsListView.moving || hovered }

                // header/footer больше anchorY (40%), чтобы 1-я и последняя строки стояли ровно по центру
                header: Item {
                    width: lyricsListView.width
                    height: Math.max(40, Math.round(lyricsListView.height * 0.44))
                }

                footer: Item {
                    width: lyricsListView.width
                    height: Math.max(40, Math.round(lyricsListView.height * 0.50))
                }

                onVisibleChanged: if (visible) { beginSnap(); Qt.callLater(function() { scrollToActiveLine(false); }); }
                onCountChanged: if (visible) { beginSnap(); Qt.callLater(function() { scrollToActiveLine(false); }); }
                // Новая модель строк (смена трека) — сразу сбрасываем автоскролл и позицию
                onModelChanged: {
                    lpUserScrollCooldown.stop();
                    lpScrollAnim.stop();
                    userScrolling = false;
                    beginSnap();
                    if (visible) Qt.callLater(function() { scrollToActiveLine(false); });
                }
                onContentHeightChanged: if (visible && snapMode && !userScrolling) Qt.callLater(function() { scrollToActiveLine(false); })
                onOriginYChanged: if (visible && snapMode && !userScrolling) Qt.callLater(function() { scrollToActiveLine(false); })
                onWidthChanged: if (visible && !userScrolling) Qt.callLater(function() { scrollToActiveLine(false); })
                onHeightChanged: if (visible && !userScrolling) Qt.callLater(function() { scrollToActiveLine(false); })

                Connections {
                    target: lyricsManager
                    function onLyricsChanged() {
                        lpUserScrollCooldown.stop();
                        lpScrollAnim.stop();
                        lyricsListView.userScrolling = false;
                        lyricsListView.beginSnap();
                        Qt.callLater(function() { lyricsListView.scrollToActiveLine(false); });
                    }
                    function onTranslationChanged() {
                        Qt.callLater(function() {
                            if (!lyricsListView.userScrolling) lyricsListView.scrollToActiveLine(true);
                        });
                    }
                    function onCurrentLineIndexChanged() {
                        if (!lyricsListView.userScrolling) {
                            Qt.callLater(function() { lyricsListView.scrollToActiveLine(true); });
                        }
                    }
                }

                delegate: Item {
                    id: lyricLineDelegate
                    width: lyricsListView.width
                    height: isInstrumentalLine ? 56 : (Math.max(lineText.implicitHeight, lpKaraokeWordLine.visible ? lpKaraokeWordLine.implicitHeight : 0) + 16)

                    // Проверяем флаг инструментала или текст-маркер проигрыша/паузы ("...", "…", "♪ ♪ ♪")
                    readonly property bool isInstrumentalLine: !!modelData.isInstrumental
                        || (typeof modelData.text === "string" && (
                            modelData.text.trim() === "" ||
                            modelData.text.trim() === "..." ||
                            modelData.text.trim() === "…" ||
                            modelData.text.trim() === ". . ." ||
                            modelData.text.trim() === "♪ ♪ ♪" ||
                            modelData.text.trim() === "//" ||
                            /^\s*(\.{2,}|…|[\s\.\u2026♪♫♩♬]+)\s*$/.test(modelData.text)
                        ))
                    readonly property bool isCurrent: index === lyricsManager.currentLineIndex
                    readonly property int lineDist: Math.abs(index - lyricsManager.currentLineIndex)
                    readonly property bool isHovered: lineMouse.containsMouse

                    // Кинематографичный спад масштаба и прозрачности (в стиле Apple Music и BitChord)
                    scale: isCurrent ? 1.07 : (isHovered ? 0.99 : (lineDist === 1 ? 0.94 : (lineDist === 2 ? 0.90 : 0.86)))
                    opacity: isCurrent ? 1.0 : (isHovered ? 0.90 : (lineDist === 1 ? 0.48 : (lineDist === 2 ? 0.28 : 0.15)))

                    Behavior on scale { NumberAnimation { duration: Theme.duration(360); easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: Theme.duration(360); easing.type: Easing.OutCubic } }

                    // Плавный пружинящий микро-подъём активной строки
                    transform: Translate {
                        y: isCurrent ? -4 : 0
                        Behavior on y { NumberAnimation { duration: Theme.duration(360); easing.type: Easing.OutBack; easing.overshoot: 1.15 } }
                    }

                    // Контейнер с эффектом размытия неактивных строк (Apple Music Depth-of-Field Blur)
                    Item {
                        id: lineContent
                        anchors.fill: parent

                        // Размытие активно только для неактивных строк на дистанции до 4 строк
                        layer.enabled: !lyricLineDelegate.isCurrent && !lyricLineDelegate.isHovered && lyricLineDelegate.lineDist <= 4
                        layer.effect: MultiEffect {
                            blurEnabled: true
                            blurMax: 16
                            blur: lyricLineDelegate.lineDist === 1 ? 0.28 : (lyricLineDelegate.lineDist === 2 ? 0.58 : 0.85)
                            blurMultiplier: 1.25
                        }

                        // Пословное караоке (Apple Music style)
                        KaraokeWordLine {
                            id: lpKaraokeWordLine
                            visible: !lyricLineDelegate.isInstrumentalLine && lyricLineDelegate.isCurrent
                                     && AppearanceSettings.wordByWordKaraoke
                                     && modelData.words !== undefined && modelData.words.length > 0
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: 8
                            width: Math.min(parent.width - 64, 820)
                            words: (modelData && modelData.words) ? modelData.words : []
                            currentPosition: player ? player.position : 0
                            alignment: Text.AlignHCenter
                            accentColor: "#FFFFFF"
                            primaryColor: "#FFFFFF"
                            dimColor: Qt.rgba(255, 255, 255, 0.45)
                            fontFamily: Theme.fontDisplay
                            pixelSize: 26
                            bold: true
                        }

                        Text {
                            id: lineText
                            visible: !lyricLineDelegate.isInstrumentalLine && !lpKaraokeWordLine.visible
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: 8
                            width: Math.min(parent.width - 64, 820)
                            textFormat: Text.PlainText
                            text: lyricLineDelegate.isInstrumentalLine
                                ? ""
                                : (modelData.text !== "" ? modelData.text : " ")
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            font.family: Theme.fontDisplay
                            font.pixelSize: lyricLineDelegate.isCurrent ? 26 : 19
                            font.bold: lyricLineDelegate.isCurrent
                            color: lyricLineDelegate.isCurrent ? Theme.textPrimary : Theme.textSecondary
                            Behavior on color { ColorAnimation { duration: Theme.duration(320); easing.type: Easing.OutCubic } }
                        }

                        // Индикатор инструментального проигрыша (ноты в паузах)
                        InstrumentalBreakIndicator {
                            visible: lyricLineDelegate.isInstrumentalLine
                            anchors.centerIn: parent
                            active: lyricLineDelegate.isCurrent
                            playing: !!(player && player.isPlaying)
                            accentColor: "#FFFFFF"
                        }
                    }

                    MouseArea {
                        id: lineMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (modelData.time !== undefined && player) {
                                lpUserScrollCooldown.stop();
                                lyricsListView.userScrolling = false;
                                player.setPosition(modelData.time);
                                Qt.callLater(() => lyricsListView.scrollToActiveLine(true));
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
                contentHeight: plainLyricsText.implicitHeight + 170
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
