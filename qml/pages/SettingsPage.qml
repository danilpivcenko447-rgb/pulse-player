import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var scanner
    required property var folderModel
    required property var eqManager
    required property var lyricsManager
    required property var statsManager
    required property var folderDialog
    required property var fileDialog
    required property var clearStatsConfirmDialog
    property var spatialManager: null
    property var integrationManager: null
    property var taskbarManager: null
    property var wasapiManager: null
    property var vinylArtManager: null

    signal showToastRequested(string message)
    signal categoryChangedByUser(int category)
    signal openSpotifyRequested()

    // Текущая выбранная категория настроек:
    // 0: Оформление, 1: Звук и плеер, 2: Тексты, 3: Система и кэш, 4: Интеграции, 5: Горячие клавиши, 6: Папки
    property int currentCategory: 0
    onCurrentCategoryChanged: root.categoryChangedByUser(root.currentCategory)

    function hasOpenPopup() {
        return !!(settingsOutputPicker && settingsOutputPicker.opened);
    }

    function closeTopPopup() {
        if (settingsOutputPicker && settingsOutputPicker.opened) {
            settingsOutputPicker.close();
            return true;
        }
        return false;
    }

    function currentScrollY() {
        return settingsFlickable ? settingsFlickable.contentY : 0;
    }

    function setScrollY(y) {
        if (settingsFlickable) {
            let maxY = Math.max(0, settingsFlickable.contentHeight - settingsFlickable.height);
            settingsFlickable.contentY = Math.min(y, maxY);
        }
    }

    // Локальное свойство для отображения размера кэша обложек
    property string cacheSizeText: player ? player.getCoverCacheSizeFormatted() : "0 МБ"

    function refreshCacheSize() {
        if (player) {
            cacheSizeText = player.getCoverCacheSizeFormatted();
        }
    }

    Connections {
        target: player
        function onCoverCacheCleared() {
            root.refreshCacheSize();
        }
    }

    Component.onCompleted: {
        root.refreshCacheSize();
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.pagePadding
        anchors.rightMargin: Theme.pagePadding
        anchors.topMargin: 24
        anchors.bottomMargin: 16
        spacing: 16

        // ================== ЗАГОЛОВОК СТРАНИЦЫ ==================
        SectionHeader {
            Layout.fillWidth: true
            title: qsTr("Настройки")
            subtitle: qsTr("Персонализация, параметры воспроизведения, кэш и управление")
        }

        // ================== ВЕРХНЯЯ ПАНЕЛЬ ВКЛАДОК КАТЕГОРИЙ (Apple/BitChord Style) ==================
        Flow {
            Layout.fillWidth: true
            spacing: 8

            Repeater {
                model: [
                    { idx: 0, title: qsTr("Оформление"), icon: "dark_mode" },
                    { idx: 1, title: qsTr("Звук и плеер"), icon: "equalizer" },
                    { idx: 2, title: qsTr("Тексты"), icon: "lyrics" },
                    { idx: 3, title: qsTr("Система и кэш"), icon: "settings" },
                    { idx: 4, title: qsTr("Интеграции"), icon: "devices" },
                    { idx: 5, title: qsTr("Горячие клавиши"), icon: "drag_indicator" },
                    { idx: 6, title: qsTr("Папки"), icon: "folder" }
                ]

                Chip {
                    text: modelData.title
                    iconName: modelData.icon
                    checked: root.currentCategory === modelData.idx
                    onClicked: root.currentCategory = modelData.idx
                }
            }
        }

        // ================== КОНТЕНТ ВЫБРАННОЙ КАТЕГОРИИ ==================
        Flickable {
            id: settingsFlickable
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: activeCategoryContainer.implicitHeight + Theme.bottomScrollMargin
            boundsBehavior: Flickable.StopAtBounds

            ScrollBar.vertical: ScrollBar { active: settingsFlickable.moving || hovered }

            Item {
                id: activeCategoryContainer
                width: settingsFlickable.width - (settingsFlickable.ScrollBar.vertical.visible ? 14 : 0)
                implicitHeight: {
                    if (root.currentCategory === 0) return appearanceView.implicitHeight;
                    if (root.currentCategory === 1) return audioView.implicitHeight;
                    if (root.currentCategory === 2) return lyricsView.implicitHeight;
                    if (root.currentCategory === 3) return systemView.implicitHeight;
                    if (root.currentCategory === 4) return integrationsView.implicitHeight;
                    if (root.currentCategory === 5) return shortcutsView.implicitHeight;
                    return foldersView.implicitHeight;
                }

                // ================== 1. КАТЕГОРИЯ: ОФОРМЛЕНИЕ ==================
                ColumnLayout {
                    id: appearanceView
                    width: parent.width
                    spacing: 16
                    visible: root.currentCategory === 0
                    opacity: visible ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

                    // Карточка: Темы и палитра
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: appBaseCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: appBaseCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 14

                            // Заголовок карточки с цветной иконкой в стиле Apple/BitChord
                            RowLayout {
                                spacing: 12
                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Qt.rgba(0.55, 0.40, 0.95, 0.18)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "dark_mode"
                                        size: 18
                                        color: "#9D7BFF"
                                    }
                                }
                                ColumnLayout {
                                    spacing: 2
                                    Text {
                                        text: qsTr("Режим темы")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Выберите базовую цветовую схему приложения")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }
                                }
                            }

                            // Режимы темы
                            RowLayout {
                                spacing: 8
                                Chip {
                                    text: qsTr("Тёмная")
                                    iconName: "dark_mode"
                                    checked: Theme.themeMode === "dark"
                                    onClicked: Theme.themeMode = "dark"
                                }
                                Chip {
                                    text: qsTr("Светлая")
                                    iconName: "light_mode"
                                    checked: Theme.themeMode === "light"
                                    onClicked: Theme.themeMode = "light"
                                }
                                Chip {
                                    text: qsTr("Системная")
                                    iconName: "devices"
                                    checked: Theme.themeMode === "system"
                                    onClicked: Theme.themeMode = "system"
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.divider
                            }

                            // Динамические цвета из обложки
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.20)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "auto_awesome"
                                        size: 18
                                        color: Theme.primary
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Динамические цвета из обложки")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Извлекать ключевые оттенки из обложки текущего трека (PixelPlayer style)")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveSwitch {
                                    Accessible.name: qsTr("Цвета из обложки")
                                    checked: Theme.dynamicColors
                                    onToggled: Theme.dynamicColors = checked
                                }
                            }

                            // Индикатор текущей палитры токенов
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Text {
                                    text: qsTr("Активная палитра:")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textTertiary
                                }

                                Repeater {
                                    model: [
                                        { label: "Primary", col: Theme.primary },
                                        { label: "Secondary", col: Theme.secondary },
                                        { label: "Tertiary", col: Theme.tertiary },
                                        { label: "Container", col: Theme.primaryContainer },
                                        { label: "Surface", col: Theme.surface }
                                    ]

                                    Rectangle {
                                        width: 22
                                        height: 22
                                        radius: 11
                                        color: modelData.col
                                        border.width: 1
                                        border.color: Theme.glassBorder

                                        ExpressiveToolTip {
                                            visible: swatchMouse.containsMouse
                                            text: modelData.label
                                            delay: 300
                                        }

                                        MouseArea {
                                            id: swatchMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Карточка: Детальная персонализация (AppearancePanel)
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: personalAppearance.implicitHeight + 40
                        level: "high"
                        AppearancePanel {
                            id: personalAppearance
                            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                            anchors.margins: 20
                        }
                    }

                    // Карточка: Оформление винила и дисков (MusicBrainz / Cover Art Archive)
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: vinylCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: vinylCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 14

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.20)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "album"
                                        size: 20
                                        color: Theme.accent
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Оформление винила и дисков")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Автоматически находить и загружать сканы оригинальных наклеек винила (MusicBrainz / Cover Art Archive)")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveSwitch {
                                    Accessible.name: qsTr("Автозагрузка оформления винила и дисков")
                                    checked: root.player ? root.player.autoDownloadVinylArt : true
                                    onToggled: {
                                        if (root.player) {
                                            root.player.autoDownloadVinylArt = checked;
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.alpha(Theme.outlineVariant, 0.3)
                            }

                            // Блок управления сканом винила для текущего трека
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: qsTr("Скан винила для текущего трека:")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    Rectangle {
                                        radius: 4
                                        color: (root.player && root.player.hasVinylLabel) ? Qt.rgba(0.2, 0.8, 0.4, 0.2) : Qt.rgba(Theme.textTertiary.r, Theme.textTertiary.g, Theme.textTertiary.b, 0.15)
                                        implicitHeight: 22
                                        implicitWidth: vinylStatusText.implicitWidth + 12

                                        Text {
                                            id: vinylStatusText
                                            anchors.centerIn: parent
                                            text: (root.player && root.player.hasVinylLabel) ? qsTr("Скан найден") : qsTr("Не найден (используется обложка)")
                                            font.pixelSize: 11
                                            font.bold: true
                                            color: (root.player && root.player.hasVinylLabel) ? "#4CAF50" : Theme.textSecondary
                                        }
                                    }
                                }

                                Text {
                                    text: (root.player && root.player.hasTrack)
                                        ? ((root.player.artist ? root.player.artist + " — " : "") + (root.player.title || root.player.trackTitle || ""))
                                        : qsTr("Трек не воспроизводится")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    ExpressiveButton {
                                        variant: "filled"
                                        iconName: "add_photo_alternate"
                                        text: qsTr("Выбрать скан вручную...")
                                        enabled: !!(root.player && root.player.hasTrack)
                                        onClicked: settingsVinylDialog.open()
                                    }

                                    ExpressiveButton {
                                        variant: "tonal"
                                        iconName: "search"
                                        text: qsTr("Искать онлайн")
                                        enabled: !!(root.player && root.player.hasTrack)
                                        onClicked: {
                                            if (root.player) {
                                                root.player.searchVinylArt();
                                                root.showToastRequested(qsTr("Запущен поиск скана винила онлайн..."));
                                            }
                                        }
                                    }

                                    ExpressiveButton {
                                        variant: "tonal"
                                        iconName: "delete"
                                        text: qsTr("Сбросить скан")
                                        visible: !!(root.player && root.player.hasVinylLabel)
                                        onClicked: {
                                            if (root.player) {
                                                root.player.resetVinylArt();
                                                root.showToastRequested(qsTr("Скан винила сброшен"));
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.alpha(Theme.outlineVariant, 0.3)
                            }

                            // Очистка кэша и подсказка
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Локальные файлы винила:")
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: Theme.textSecondary
                                    }
                                    Text {
                                        text: qsTr("Плеер автоматически подхватывает файлы vinyl.png, label.png, disc.png или [имя_файла].vinyl.png, положенные в папку с аудиофайлом.")
                                        font.pixelSize: 11
                                        color: Theme.textTertiary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveButton {
                                    variant: "tonal"
                                    text: qsTr("Очистить кэш винила")
                                    onClicked: {
                                        if (root.vinylArtManager) {
                                            root.vinylArtManager.clearVinylCache();
                                        } else if (root.player) {
                                            root.player.clearVinylCache();
                                        }
                                        root.showToastRequested(qsTr("Кэш сканов винила очищен"));
                                    }
                                }
                            }
                        }
                    }
                }

                // ================== 2. КАТЕГОРИЯ: ЗВУК И ПЛЕЕР ==================
                ColumnLayout {
                    id: audioView
                    width: parent.width
                    spacing: 16
                    visible: root.currentCategory === 1
                    opacity: visible ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

                    // Карточка: Устройство вывода звука (Audio Output Device)
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: outputDeviceCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: outputDeviceCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 14

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Qt.rgba(0.20, 0.65, 1.0, 0.18)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: (player && player.currentAudioDeviceIcon) ? player.currentAudioDeviceIcon : "output_speaker"
                                        size: 18
                                        color: "#2196F3"
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Устройство вывода звука")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: Theme.fontHeader
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: (player && player.currentAudioDeviceName)
                                            ? qsTr("Текущий вывод: %1").arg(player.currentAudioDeviceName)
                                            : qsTr("Системное устройство по умолчанию")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveButton {
                                    variant: "tonal"
                                    text: qsTr("Выбрать...")
                                    iconName: (player && player.currentAudioDeviceIcon) ? player.currentAudioDeviceIcon : "output_speaker"
                                    onClicked: settingsOutputPicker.open()
                                }
                            }
                        }
                    }

                    // Карточка: Таймер сна (Sleep Timer)
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: sleepCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: sleepCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 14

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Qt.rgba(1.0, 0.60, 0.15, 0.18)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "restart_alt"
                                        size: 18
                                        color: "#FF9800"
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Таймер сна (Sleep Timer)")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: (player && player.isSleepTimerActive)
                                            ? qsTr("Таймер включён: воспроизведение остановится через %1").arg(player.sleepTimerFormatted)
                                            : qsTr("Автоматически остановит воспроизведение музыки через выбранное время")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: (player && player.isSleepTimerActive) ? Theme.primary : Theme.textSecondary
                                        font.bold: !!(player && player.isSleepTimerActive)
                                    }
                                }

                                ExpressiveButton {
                                    visible: !!(player && player.isSleepTimerActive)
                                    variant: "tonal"
                                    text: qsTr("Отключить")
                                    iconName: "close"
                                    onClicked: if (player) player.cancelSleepTimer()
                                }
                            }

                            // Пресеты времени
                            RowLayout {
                                spacing: 8
                                Repeater {
                                    model: [
                                        { text: qsTr("15 мин"), mins: 15 },
                                        { text: qsTr("30 мин"), mins: 30 },
                                        { text: qsTr("45 мин"), mins: 45 },
                                        { text: qsTr("60 мин"), mins: 60 }
                                    ]

                                    Chip {
                                        text: modelData.text
                                        checked: false
                                        onClicked: {
                                            if (player) {
                                                player.startSleepTimer(modelData.mins);
                                                root.showToastRequested(qsTr("Таймер сна установлен на %1").arg(modelData.text));
                                            }
                                        }
                                    }
                                }

                                Chip {
                                    text: qsTr("После трека")
                                    checked: !!(player && player.sleepTimerStopAfterTrack)
                                    onClicked: {
                                        if (player) {
                                            player.setSleepTimerStopAfterTrack(true);
                                            root.showToastRequested(qsTr("Воспроизведение остановится после окончания текущего трека"));
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Карточка: Пространственный звук (Spatial Audio)
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: spatialCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: spatialCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 14

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Qt.rgba(0.55, 0.35, 1.0, 0.18)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "auto_awesome"
                                        size: 18
                                        color: "#8B5CF6"
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Пространственный звук (Spatial Audio)")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: spatialManager ? spatialManager.modeDescription : qsTr("Эффект трёхмерной сцены и объёмного стереозвучания")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveSwitch {
                                    checked: !!(spatialManager && spatialManager.enabled)
                                    onToggled: {
                                        if (spatialManager) {
                                            spatialManager.setEnabled(checked);
                                            root.showToastRequested(checked
                                                ? qsTr("Пространственный звук включён: %1").arg(spatialManager.modeName)
                                                : qsTr("Пространственный звук отключён"));
                                        }
                                    }
                                }
                            }

                            // Выбор режима пространственного звучания
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                opacity: (spatialManager && spatialManager.enabled) ? 1.0 : 0.75
                                Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

                                RowLayout {
                                    spacing: 8
                                    Repeater {
                                        model: [
                                            { name: qsTr("Широкое стерео"), mode: 1 },
                                            { name: qsTr("Наушники 3D"), mode: 2 },
                                            { name: qsTr("Концертный зал"), mode: 3 }
                                        ]

                                        Chip {
                                            text: modelData.name
                                            checked: !!(spatialManager && spatialManager.enabled && spatialManager.mode === modelData.mode)
                                            onClicked: {
                                                if (spatialManager) {
                                                    spatialManager.setMode(modelData.mode);
                                                    if (!spatialManager.enabled) {
                                                        spatialManager.setEnabled(true);
                                                    }
                                                    root.showToastRequested(qsTr("Включён режим: %1").arg(modelData.name));
                                                }
                                            }
                                        }
                                    }
                                }

                                // Регулировка интенсивности
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    enabled: !!(spatialManager && spatialManager.enabled)

                                    Text {
                                        text: qsTr("Интенсивность объёма:")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }

                                    ExpressiveSlider {
                                        id: spatialIntensitySlider
                                        Layout.fillWidth: true
                                        from: 0.1
                                        to: 1.0
                                        stepSize: 0.05
                                        value: spatialManager ? spatialManager.intensity : 0.75
                                        onMoved: {
                                            if (spatialManager) {
                                                spatialManager.setIntensity(value);
                                            }
                                        }
                                    }

                                    Text {
                                        text: spatialManager ? Math.round(spatialManager.intensity * 100) + "%" : "75%"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: Theme.textPrimary
                                        Layout.preferredWidth: 42
                                        horizontalAlignment: Text.AlignRight
                                    }
                                }
                            }
                        }
                    }

                    // Карточка: Переходы и громкость
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: playbackCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: playbackCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 14

                            RowLayout {
                                spacing: 12
                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Qt.rgba(0.20, 0.55, 1.0, 0.18)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "equalizer"
                                        size: 18
                                        color: "#388BFF"
                                    }
                                }
                                ColumnLayout {
                                    spacing: 2
                                    Text {
                                        text: qsTr("Воспроизведение и переходы")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Настройки плавного микширования и динамического диапазона")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }
                                }
                            }

                            // Бесшовный переход (Gapless) и плавное микширование (Crossfade)
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: qsTr("Бесшовный переход и Crossfade (0–12 с)")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: player.crossfadeMs === 0
                                            ? qsTr("Gapless (0 с, без пауз)")
                                            : qsTr("Кроссфейд: %1 с (Equal-Power)").arg(player.crossfadeMs / 1000)
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: Theme.primary
                                    }
                                }

                                Text {
                                    text: qsTr("0 с: бесшовное воспроизведение (Gapless) без пауз между треками. 1–12 с: плавное наложение следующего трека по логарифмической кривой равной мощности.")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Repeater {
                                        model: [
                                            { text: qsTr("Gapless (0 с)"), val: 0 },
                                            { text: qsTr("2 с"), val: 2000 },
                                            { text: qsTr("4 с"), val: 4000 },
                                            { text: qsTr("6 с"), val: 6000 },
                                            { text: qsTr("8 с"), val: 8000 },
                                            { text: qsTr("12 с"), val: 12000 }
                                        ]
                                        Chip {
                                            text: modelData.text
                                            checked: player.crossfadeMs === modelData.val
                                            onClicked: player.crossfadeMs = modelData.val
                                        }
                                    }
                                }

                                ExpressiveSlider {
                                    id: crossfadeSlider
                                    Layout.fillWidth: true
                                    from: 0
                                    to: 12000
                                    stepSize: 1000
                                    value: player ? player.crossfadeMs : 0
                                    onMoved: if (player) player.crossfadeMs = Math.round(value / 1000) * 1000
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.divider
                            }

                            // Нормализация громкости (ReplayGain)
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Нормализация громкости (ReplayGain / EBU R128)")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Автоматически выравнивает громкость разнородных записей по стандарту EBU R128")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }
                                }

                                ExpressiveSwitch {
                                    Accessible.name: qsTr("Нормализация громкости")
                                    checked: player.replayGainEnabled
                                    onToggled: player.replayGainEnabled = checked
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.divider
                            }

                            // Пропуск тишины (Skip silence) в стиле BitChord
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Пропуск тишины (Skip silence)")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Автоматически отсекает немую паузу в начале треков (>300 мс) и тишину в конце перед переходом к следующей композиции")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveSwitch {
                                    Accessible.name: qsTr("Пропуск тишины")
                                    checked: player ? player.skipSilence : false
                                    onToggled: if (player) player.skipSilence = checked
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.divider
                            }

                            // Скорость воспроизведения (0.5×–2.0×) с сохранением тональности
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: qsTr("Скорость воспроизведения")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: Number(player ? player.playbackRate : 1.0).toFixed(2) + "×"
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: Theme.primary
                                    }
                                }

                                Text {
                                    text: qsTr("Регулировка темпа воспроизведения с сохранением тональности голоса и инструментов (Pitch preservation)")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                // Пресеты скорости
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Repeater {
                                        model: [
                                            { text: "0.5×", val: 0.5 },
                                            { text: "0.75×", val: 0.75 },
                                            { text: "1.0×", val: 1.0 },
                                            { text: "1.25×", val: 1.25 },
                                            { text: "1.5×", val: 1.5 },
                                            { text: "2.0×", val: 2.0 }
                                        ]

                                        Chip {
                                            text: modelData.text
                                            checked: player && Math.abs(player.playbackRate - modelData.val) < 0.02
                                            onClicked: if (player) player.playbackRate = modelData.val
                                        }
                                    }
                                }

                                ExpressiveSlider {
                                    id: speedSlider
                                    Layout.fillWidth: true
                                    from: 0.5
                                    to: 2.0
                                    stepSize: 0.05
                                    value: player ? player.playbackRate : 1.0
                                    onMoved: if (player) player.playbackRate = Math.round(value * 100) / 100
                                }
                            }
                        }
                    }
                }

                // ================== 3. КАТЕГОРИЯ: ТЕКСТЫ ПЕСЕН ==================
                ColumnLayout {
                    id: lyricsView
                    width: parent.width
                    spacing: 16
                    visible: root.currentCategory === 2
                    opacity: visible ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

                    Card {
                        Layout.fillWidth: true
                        implicitHeight: lyricsCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: lyricsCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 14

                            RowLayout {
                                spacing: 12
                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Qt.rgba(0.15, 0.70, 0.90, 0.18)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "lyrics"
                                        size: 18
                                        color: "#00BCD4"
                                    }
                                }
                                ColumnLayout {
                                    spacing: 2
                                    Text {
                                        text: qsTr("Синхронизированные тексты песен")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Онлайн-поиск, локальные .lrc файлы и караоке в реальном времени")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Пословное караоке (Apple Music style)")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Плавное свечение и прогрессивная заливка каждого слова песни. Отключите для максимальной производительности на слабых ПК.")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveSwitch {
                                    Accessible.name: qsTr("Пословное караоке")
                                    checked: AppearanceSettings.wordByWordKaraoke
                                    onToggled: AppearanceSettings.wordByWordKaraoke = checked
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.divider
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Онлайн-поиск текстов песен")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Каскадный опрос внешних баз данных с пословной и построчной синхронизацией")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveSwitch {
                                    Accessible.name: qsTr("Онлайн-поиск текстов песен")
                                    checked: lyricsManager.fetchOnline
                                    onToggled: lyricsManager.fetchOnline = checked
                                }
                            }

                            // Выбор провайдеров
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 16
                                Layout.rightMargin: 16
                                spacing: 10
                                visible: lyricsManager.fetchOnline

                                Text {
                                    text: qsTr("Активные провайдеры (каскадный приоритет):")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        Layout.fillWidth: true
                                        text: qsTr("lrc.red (Apple Music • пословное TTML)")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textPrimary
                                    }

                                    ExpressiveSwitch {
                                        checked: lyricsManager.providerLrcRed
                                        onToggled: lyricsManager.providerLrcRed = checked
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        Layout.fillWidth: true
                                        text: qsTr("LRCLIB (Синхронизированные строки .lrc)")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textPrimary
                                    }

                                    ExpressiveSwitch {
                                        checked: lyricsManager.providerLrclib
                                        onToggled: lyricsManager.providerLrclib = checked
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        Layout.fillWidth: true
                                        text: qsTr("KuGou (Международная и азиатская база)")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textPrimary
                                    }

                                    ExpressiveSwitch {
                                        checked: lyricsManager.providerKugou
                                        onToggled: lyricsManager.providerKugou = checked
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.divider
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Автогенерация караоке через Whisper")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Автоматически создавать караоке с пословной синхронизацией (.lrc), если оно не найдено в сети")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveSwitch {
                                    Accessible.name: qsTr("Автогенерация караоке через Whisper")
                                    checked: lyricsManager.autoGenerateLyrics
                                    onToggled: lyricsManager.autoGenerateLyrics = checked
                                }
                            }
                        }
                    }
                }

                // ================== 4. КАТЕГОРИЯ: СИСТЕМА И КЭШ ==================
                ColumnLayout {
                    id: systemView
                    width: parent.width
                    spacing: 16
                    visible: root.currentCategory === 3
                    opacity: visible ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

                    // Карточка: Поведение окна [X]
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: winBehaviorCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: winBehaviorCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 14

                            RowLayout {
                                spacing: 12
                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Qt.rgba(0.50, 0.55, 0.65, 0.18)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "close"
                                        size: 18
                                        color: "#90A4AE"
                                    }
                                }
                                ColumnLayout {
                                    spacing: 2
                                    Text {
                                        text: qsTr("Поведение кнопки закрытия окна [X]")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Настройка действия при нажатии крестика в заголовке окна Windows")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Сворачивать в системный трей")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Музыка продолжит играть в фоновом режиме, а окно свернётся в область уведомлений панели задач")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveSwitch {
                                    Accessible.name: qsTr("Сворачивать в трей при закрытии")
                                    checked: player ? player.closeToTray : true
                                    onToggled: if (player) player.closeToTray = checked
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Кнопки управления в панели задач Windows")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Стрелки перемотки, воспроизведение/пауза и индикатор прогресса в миниатюре превью на панели задач")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveSwitch {
                                    Accessible.name: qsTr("Кнопки управления в панели задач Windows")
                                    checked: taskbarManager ? taskbarManager.enabled : true
                                    onToggled: if (taskbarManager) taskbarManager.enabled = checked
                                }
                            }
                        }
                    }

                    // Карточка: Управление кэшем
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: cacheCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: cacheCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 14

                            RowLayout {
                                spacing: 12
                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Qt.rgba(0.15, 0.75, 0.45, 0.18)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "delete"
                                        size: 18
                                        color: "#2ECC71"
                                    }
                                }
                                ColumnLayout {
                                    spacing: 2
                                    Text {
                                        text: qsTr("Кэш обложек и данных")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Управление сохранёнными миниатюрами и временными файлами на диске")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Занятое место на диске: %1").arg(root.cacheSizeText)
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Очистка кэша освободит память. Обложки будут заново загружены при следующем открытии треков.")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveButton {
                                    variant: "tonal"
                                    iconName: "delete"
                                    text: qsTr("Очистить кэш")
                                    onClicked: {
                                        if (player) {
                                            player.clearCoverCache();
                                            root.refreshCacheSize();
                                            root.showToastRequested(qsTr("Кэш обложек успешно очищен"));
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Карточка: Библиотека папок
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: libCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: libCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 14

                            RowLayout {
                                spacing: 12
                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Qt.rgba(Theme.secondary.r, Theme.secondary.g, Theme.secondary.b, 0.20)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "folder"
                                        size: 18
                                        color: Theme.secondary
                                    }
                                }
                                ColumnLayout {
                                    spacing: 2
                                    Text {
                                        text: qsTr("Музыкальная библиотека")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Добавление папок для постоянного мониторинга и быстрое открытие треков")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }
                                }
                            }

                            RowLayout {
                                spacing: 8

                                ExpressiveButton {
                                    variant: "filled"
                                    iconName: "add"
                                    text: qsTr("Добавить папку")
                                    onClicked: folderDialog.open()
                                }

                                ExpressiveButton {
                                    variant: "tonal"
                                    iconName: "refresh"
                                    text: qsTr("Пересканировать")
                                    enabled: !scanner.isScanning && folderModel.count > 0
                                    onClicked: scanner.rescanAll()
                                }

                                ExpressiveButton {
                                    variant: "tonal"
                                    iconName: "audio_file"
                                    text: qsTr("Открыть аудиофайл...")
                                    onClicked: fileDialog.open()
                                }
                            }
                        }
                    }
                }

                                    // ================== КАТЕГОРИЯ 4: ИНТЕГРАЦИИ (DISCORD, LAST.FM, LISTENBRAINZ) ==================
                    ColumnLayout {
                        width: parent.width
                        spacing: 16
                        id: integrationsView
                        visible: root.currentCategory === 4
                        opacity: visible ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

                        // ИНФОРМАЦИЯ О SPOTIFY
                        Card {
                            Layout.fillWidth: true
                            implicitHeight: spotifyInfoRow.implicitHeight + 32
                            level: "high"

                            RowLayout {
                                id: spotifyInfoRow
                                anchors.fill: parent
                                anchors.margins: 16
                                spacing: 14

                                Rectangle {
                                    Layout.preferredWidth: 40
                                    Layout.preferredHeight: 40
                                    radius: 12
                                    color: Qt.rgba(29/255, 185/255, 84/255, 0.18)

                                    Icon {
                                        anchors.centerIn: parent
                                        name: "spotify"
                                        size: 22
                                        color: "#1DB954"
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3

                                    RowLayout {
                                        spacing: 8
                                        Text {
                                            text: qsTr("Spotify")
                                            font.pixelSize: Theme.fontSizeBody
                                            font.bold: true
                                            color: Theme.textPrimary
                                        }

                                        Rectangle {
                                            radius: 6
                                            color: SpotifyManager.isConnected
                                                ? Qt.rgba(29/255, 185/255, 84/255, 0.2)
                                                : Qt.rgba(1, 1, 1, 0.08)
                                            implicitWidth: spotStatusLabel.implicitWidth + 12
                                            implicitHeight: 22

                                            Text {
                                                id: spotStatusLabel
                                                anchors.centerIn: parent
                                                text: SpotifyManager.isConnected ? qsTr("Подключено") : qsTr("Не подключено")
                                                font.pixelSize: 11
                                                font.weight: Font.Medium
                                                color: SpotifyManager.isConnected ? "#1DB954" : Theme.textTertiary
                                            }
                                        }
                                    }

                                    Text {
                                        text: qsTr("Spotify вынесен в отдельный раздел в главном боковом меню. Поиск музыки, любимые треки, рекомендации и настройки аккаунта находятся во вкладке «Spotify».")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveButton {
                                    text: qsTr("Открыть раздел")
                                    iconName: "arrow_forward"
                                    variant: "tonal"
                                    onClicked: root.openSpotifyRequested()
                                }
                            }
                        }

                        // НАСТРОЙКИ ПРОКСИ ДЛЯ SPOTIFY И СЕТИ
                        SpotifyProxyCard {
                            onToastRequested: (msg) => root.showToastRequested(msg)
                        }

                        // КАРТОЧКА DISCORD RICH PRESENCE
                        Card {
                            Layout.fillWidth: true
                            implicitHeight: discordCol.implicitHeight + 32
                            level: "high"

                            ColumnLayout {
                                id: discordCol
                                anchors.fill: parent
                                anchors.margins: 16
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        Layout.preferredWidth: 36
                                        Layout.preferredHeight: 36
                                        radius: 10
                                        color: Qt.rgba(0.35, 0.40, 0.95, 0.18)

                                        Icon {
                                            anchors.centerIn: parent
                                            name: "devices"
                                            size: 20
                                            color: Qt.rgba(0.45, 0.52, 1.0, 1.0)
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Text {
                                            text: qsTr("Discord Rich Presence")
                                            font.pixelSize: Theme.fontSizeBody
                                            font.weight: Font.DemiBold
                                            color: Theme.textPrimary
                                        }

                                        Text {
                                            text: qsTr("Трансляция текущего трека, времени и плашки качества в статус профиля Discord")
                                            font.pixelSize: Theme.fontSizeCaption
                                            color: Theme.textSecondary
                                        }
                                    }

                                    ExpressiveSwitch {
                                        checked: root.integrationManager ? root.integrationManager.discordEnabled : false
                                        onToggled: {
                                            if (root.integrationManager) {
                                                root.integrationManager.discordEnabled = checked;
                                                root.showToastRequested(checked ? qsTr("Discord Rich Presence включён") : qsTr("Discord RPC выключен"));
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 1
                                    color: Theme.outlineVariant
                                    opacity: 0.5
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Text {
                                        text: qsTr("Статус подключения:")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: 8
                                        Layout.preferredHeight: 8
                                        radius: 4
                                        color: (root.integrationManager && root.integrationManager.discordConnected) ? "#4CAF50" : "#FF9800"
                                    }

                                    Text {
                                        text: root.integrationManager ? root.integrationManager.discordStatus : qsTr("Не подключено")
                                        font.pixelSize: Theme.fontSizeCaption
                                        font.weight: Font.Medium
                                        color: (root.integrationManager && root.integrationManager.discordConnected) ? "#4CAF50" : Theme.textPrimary
                                    }

                                    Item { Layout.fillWidth: true }

                                    ExpressiveButton {
                                        variant: "tonal"
                                        iconName: "refresh"
                                        text: qsTr("Переподключить")
                                        onClicked: {
                                            if (root.integrationManager) {
                                                root.integrationManager.reconnectDiscord();
                                                root.showToastRequested(qsTr("Поиск Discord..."));
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Text {
                                        Layout.fillWidth: true
                                        text: qsTr("Отображать аудиоформат (Lossless / Hi-Res / битрейт)")
                                        font.pixelSize: Theme.fontSizeBody
                                        color: Theme.textPrimary
                                    }

                                    ExpressiveSwitch {
                                        checked: root.integrationManager ? root.integrationManager.discordShowFormat : true
                                        onToggled: {
                                            if (root.integrationManager) {
                                                root.integrationManager.discordShowFormat = checked;
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // КАРТОЧКА СКРОББЛИНГА LAST.FM
                        Card {
                            Layout.fillWidth: true
                            implicitHeight: lastfmCol.implicitHeight + 32
                            level: "high"

                            ColumnLayout {
                                id: lastfmCol
                                anchors.fill: parent
                                anchors.margins: 16
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        Layout.preferredWidth: 36
                                        Layout.preferredHeight: 36
                                        radius: 10
                                        color: Qt.rgba(0.85, 0.15, 0.15, 0.18)

                                        Icon {
                                            anchors.centerIn: parent
                                            name: "bar_chart"
                                            size: 20
                                            color: Qt.rgba(0.95, 0.25, 0.25, 1.0)
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Text {
                                            text: qsTr("Скробблинг Last.fm")
                                            font.pixelSize: Theme.fontSizeBody
                                            font.weight: Font.DemiBold
                                            color: Theme.textPrimary
                                        }

                                        Text {
                                            text: qsTr("Автоматическая отправка истории прослушиваний по правилу 50% / 4 минут")
                                            font.pixelSize: Theme.fontSizeCaption
                                            color: Theme.textSecondary
                                        }
                                    }

                                    ExpressiveSwitch {
                                        checked: root.integrationManager ? root.integrationManager.lastfmEnabled : false
                                        onToggled: {
                                            if (root.integrationManager) {
                                                root.integrationManager.lastfmEnabled = checked;
                                                root.showToastRequested(checked ? qsTr("Скробблинг Last.fm включён") : qsTr("Last.fm выключен"));
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 1
                                    color: Theme.outlineVariant
                                    opacity: 0.5
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Text {
                                        text: qsTr("Статус:")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                    }

                                    Text {
                                        text: root.integrationManager ? root.integrationManager.lastfmStatus : qsTr("Не настроено")
                                        font.pixelSize: Theme.fontSizeCaption
                                        font.weight: Font.Medium
                                        color: Theme.textPrimary
                                    }

                                    Item { Layout.fillWidth: true }

                                    ExpressiveButton {
                                        variant: "tonal"
                                        iconName: "check"
                                        text: qsTr("Проверить связь")
                                        enabled: root.integrationManager && root.integrationManager.lastfmSessionKey !== ""
                                        onClicked: {
                                            if (root.integrationManager) {
                                                root.integrationManager.testLastfmConnection();
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    visible: root.integrationManager ? root.integrationManager.lastfmEnabled : false

                                    Text {
                                        text: qsTr("Параметры доступа (хранятся локально в реестре/QSettings):")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        TextField {
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("API Key")
                                            text: root.integrationManager ? root.integrationManager.lastfmApiKey : ""
                                            color: Theme.textPrimary
                                            placeholderTextColor: Theme.textTertiary
                                            font.pixelSize: Theme.fontSizeBody
                                            leftPadding: 12
                                            rightPadding: 12
                                            topPadding: 8
                                            bottomPadding: 8
                                            background: Rectangle {
                                                radius: Theme.radiusSmall
                                                color: Theme.surfaceContainerHighest
                                                border.color: parent.activeFocus ? Theme.primary : Theme.outlineVariant
                                                border.width: 1
                                            }
                                            onEditingFinished: {
                                                if (root.integrationManager) root.integrationManager.lastfmApiKey = text;
                                            }
                                        }

                                        TextField {
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Shared Secret")
                                            echoMode: TextInput.Password
                                            text: root.integrationManager ? root.integrationManager.lastfmSecret : ""
                                            color: Theme.textPrimary
                                            placeholderTextColor: Theme.textTertiary
                                            font.pixelSize: Theme.fontSizeBody
                                            leftPadding: 12
                                            rightPadding: 12
                                            topPadding: 8
                                            bottomPadding: 8
                                            background: Rectangle {
                                                radius: Theme.radiusSmall
                                                color: Theme.surfaceContainerHighest
                                                border.color: parent.activeFocus ? Theme.primary : Theme.outlineVariant
                                                border.width: 1
                                            }
                                            onEditingFinished: {
                                                if (root.integrationManager) root.integrationManager.lastfmSecret = text;
                                            }
                                        }

                                        TextField {
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Session Key (sk)")
                                            echoMode: TextInput.Password
                                            text: root.integrationManager ? root.integrationManager.lastfmSessionKey : ""
                                            color: Theme.textPrimary
                                            placeholderTextColor: Theme.textTertiary
                                            font.pixelSize: Theme.fontSizeBody
                                            leftPadding: 12
                                            rightPadding: 12
                                            topPadding: 8
                                            bottomPadding: 8
                                            background: Rectangle {
                                                radius: Theme.radiusSmall
                                                color: Theme.surfaceContainerHighest
                                                border.color: parent.activeFocus ? Theme.primary : Theme.outlineVariant
                                                border.width: 1
                                            }
                                            onEditingFinished: {
                                                if (root.integrationManager) root.integrationManager.lastfmSessionKey = text;
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // КАРТОЧКА СКРОББЛИНГА LISTENBRAINZ
                        Card {
                            Layout.fillWidth: true
                            implicitHeight: listenbrainzCol.implicitHeight + 32
                            level: "high"

                            ColumnLayout {
                                id: listenbrainzCol
                                anchors.fill: parent
                                anchors.margins: 16
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        Layout.preferredWidth: 36
                                        Layout.preferredHeight: 36
                                        radius: 10
                                        color: Qt.rgba(0.95, 0.55, 0.15, 0.18)

                                        Icon {
                                            anchors.centerIn: parent
                                            name: "auto_awesome"
                                            size: 20
                                            color: Qt.rgba(1.0, 0.65, 0.25, 1.0)
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Text {
                                            text: qsTr("Скробблинг ListenBrainz")
                                            font.pixelSize: Theme.fontSizeBody
                                            font.weight: Font.DemiBold
                                            color: Theme.textPrimary
                                        }

                                        Text {
                                            text: qsTr("Открытый сервис статистики прослушиваний от MetaBrainz / MusicBrainz")
                                            font.pixelSize: Theme.fontSizeCaption
                                            color: Theme.textSecondary
                                        }
                                    }

                                    ExpressiveSwitch {
                                        checked: root.integrationManager ? root.integrationManager.listenbrainzEnabled : false
                                        onToggled: {
                                            if (root.integrationManager) {
                                                root.integrationManager.listenbrainzEnabled = checked;
                                                root.showToastRequested(checked ? qsTr("Скробблинг ListenBrainz включён") : qsTr("ListenBrainz выключен"));
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 1
                                    color: Theme.outlineVariant
                                    opacity: 0.5
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Text {
                                        text: qsTr("Статус:")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                    }

                                    Text {
                                        text: root.integrationManager ? root.integrationManager.listenbrainzStatus : qsTr("Не настроено")
                                        font.pixelSize: Theme.fontSizeCaption
                                        font.weight: Font.Medium
                                        color: Theme.textPrimary
                                    }

                                    Item { Layout.fillWidth: true }

                                    ExpressiveButton {
                                        variant: "tonal"
                                        iconName: "check"
                                        text: qsTr("Проверить токен")
                                        enabled: root.integrationManager && root.integrationManager.listenbrainzToken !== ""
                                        onClicked: {
                                            if (root.integrationManager) {
                                                root.integrationManager.testListenbrainzConnection();
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    visible: root.integrationManager ? root.integrationManager.listenbrainzEnabled : false

                                    TextField {
                                        Layout.fillWidth: true
                                        placeholderText: qsTr("User Token (с сайта listenbrainz.org)")
                                        echoMode: TextInput.Password
                                        text: root.integrationManager ? root.integrationManager.listenbrainzToken : ""
                                        color: Theme.textPrimary
                                        placeholderTextColor: Theme.textTertiary
                                        font.pixelSize: Theme.fontSizeBody
                                        leftPadding: 12
                                        rightPadding: 12
                                        topPadding: 8
                                        bottomPadding: 8
                                        background: Rectangle {
                                            radius: Theme.radiusSmall
                                            color: Theme.surfaceContainerHighest
                                            border.color: parent.activeFocus ? Theme.primary : Theme.outlineVariant
                                            border.width: 1
                                        }
                                        onEditingFinished: {
                                            if (root.integrationManager) root.integrationManager.listenbrainzToken = text;
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ================== КАТЕГОРИЯ 5: ГОРЯЧИЕ КЛАВИШИ ==================
                    ColumnLayout {
                        width: parent.width
                        spacing: 16
                        id: shortcutsView
                        visible: root.currentCategory === 5
                        opacity: visible ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

                    // Карточка: Управление воспроизведением
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: playbackKeysCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: playbackKeysCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 14

                            RowLayout {
                                spacing: 12
                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Qt.rgba(0.20, 0.55, 1.0, 0.18)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "play_arrow"
                                        size: 18
                                        color: "#388BFF"
                                    }
                                }
                                ColumnLayout {
                                    spacing: 2
                                    Text {
                                        text: qsTr("Управление воспроизведением")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Быстрые мультимедийные комбинации клавиш клавиатуры")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }
                                }
                            }

                            Repeater {
                                model: [
                                    { action: qsTr("Воспроизведение / Пауза"), keys: ["Space", "Media Play/Pause"] },
                                    { action: qsTr("Следующий трек"), keys: ["Ctrl", "Right", "Media Next"] },
                                    { action: qsTr("Предыдущий трек"), keys: ["Ctrl", "Left", "Media Prev"] },
                                    { action: qsTr("Громкость (+2% / -2%)"), keys: ["Ctrl", "Up / Down"] },
                                    { action: qsTr("Случайный порядок (Shuffle)"), keys: ["Ctrl", "S"] },
                                    { action: qsTr("Режим повтора (Repeat)"), keys: ["Ctrl", "R"] },
                                    { action: qsTr("В избранное / Удалить из избранного"), keys: ["Ctrl", "F"] }
                                ]

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12

                                        Text {
                                            text: modelData.action
                                            font.pixelSize: Theme.fontBody
                                            color: Theme.textPrimary
                                            Layout.fillWidth: true
                                        }

                                        Row {
                                            spacing: 6
                                            Repeater {
                                                model: modelData.keys
                                                Rectangle {
                                                    implicitHeight: 24
                                                    implicitWidth: keyLabel.implicitWidth + 14
                                                    radius: 6
                                                    color: Theme.surfaceContainerHighest
                                                    border.width: 1
                                                    border.color: Theme.outlineVariant

                                                    Text {
                                                        id: keyLabel
                                                        anchors.centerIn: parent
                                                        text: modelData
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        font.bold: true
                                                        color: Theme.textPrimary
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: index < 6
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 1
                                        color: Theme.divider
                                    }
                                }
                            }
                        }
                    }

                    // Карточка: Режимы интерфейса и окна
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: modeKeysCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: modeKeysCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 14

                            RowLayout {
                                spacing: 12
                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: Theme.radiusSmall
                                    color: Qt.rgba(0.55, 0.40, 0.95, 0.18)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "expand"
                                        size: 18
                                        color: "#9D7BFF"
                                    }
                                }
                                ColumnLayout {
                                    spacing: 2
                                    Text {
                                        text: qsTr("Режимы интерфейса")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Быстрое переключение отображения и панелей плеера")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }
                                }
                            }

                            Repeater {
                                model: [
                                    { action: qsTr("Компактный мини-плеер поверх всех окон"), keys: ["Ctrl", "M"] },
                                    { action: qsTr("Фокус-режим караоке (крупный текст + обложка)"), keys: ["Ctrl", "K"] },
                                    { action: qsTr("Выдвижная очередь воспроизведения"), keys: ["Ctrl", "Q"] },
                                    { action: qsTr("Закрыть очередь / выход из фокус-режима"), keys: ["Escape"] }
                                ]

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12

                                        Text {
                                            text: modelData.action
                                            font.pixelSize: Theme.fontBody
                                            color: Theme.textPrimary
                                            Layout.fillWidth: true
                                        }

                                        Row {
                                            spacing: 6
                                            Repeater {
                                                model: modelData.keys
                                                Rectangle {
                                                    implicitHeight: 24
                                                    implicitWidth: keyLabel2.implicitWidth + 14
                                                    radius: 6
                                                    color: Theme.surfaceContainerHighest
                                                    border.width: 1
                                                    border.color: Theme.outlineVariant

                                                    Text {
                                                        id: keyLabel2
                                                        anchors.centerIn: parent
                                                        text: modelData
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        font.bold: true
                                                        color: Theme.textPrimary
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: index < 3
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 1
                                        color: Theme.divider
                                    }
                                }
                            }
                        }
                    }
                }

                // ================== 7. КАТЕГОРИЯ: ПАПКИ ==================
                ColumnLayout {
                    id: foldersView
                    width: parent.width
                    spacing: 16
                    visible: root.currentCategory === 6
                    opacity: visible ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

                    // Карточка добавления папки
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: foldersHeaderRow.implicitHeight + 32
                        level: "high"

                        RowLayout {
                            id: foldersHeaderRow
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 14

                            Rectangle {
                                Layout.preferredWidth: 40
                                Layout.preferredHeight: 40
                                radius: Theme.radiusMedium
                                color: Theme.pillFill
                                Icon {
                                    anchors.centerIn: parent
                                    name: "folder"
                                    size: 22
                                    color: Theme.primary
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    text: qsTr("Папки библиотеки")
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: 16
                                    font.bold: true
                                    color: Theme.textPrimary
                                }
                                Text {
                                    text: qsTr("Музыка из этих папок сканируется в библиотеку. Исходные файлы никогда не удаляются.")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }

                            ExpressiveButton {
                                variant: "filled"
                                iconName: "add"
                                text: qsTr("Добавить папку")
                                onClicked: root.folderDialog.open()
                            }
                        }
                    }

                    // Список добавленных папок
                    Repeater {
                        model: root.folderModel

                        delegate: Card {
                            Layout.fillWidth: true
                            implicitHeight: 74
                            level: "container"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 12
                                spacing: 12

                                Icon {
                                    name: "folder"
                                    size: 24
                                    color: Theme.primary
                                }

                                Item {
                                    Layout.fillWidth: true
                                    implicitHeight: setFolderTextCol.implicitHeight

                                    ColumnLayout {
                                        id: setFolderTextCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        spacing: 4

                                        Text {
                                            text: model.path
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontBody
                                            color: setFolderHover.containsMouse ? Theme.primary : Theme.textPrimary
                                            elide: Text.ElideMiddle
                                            maximumLineCount: 1
                                            Layout.fillWidth: true
                                            Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                                        }

                                        Text {
                                            text: (model.available ? qsTr("Доступна") : qsTr("Папка недоступна")) + " · " + Theme.tracks(model.trackCount)
                                            color: model.available ? Theme.textSecondary : Theme.primary
                                            font.pixelSize: Theme.fontCaption
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
                                            Layout.fillWidth: true
                                        }
                                    }

                                    MouseArea {
                                        id: setFolderHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: model.available ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: {
                                            if (!model.available || !model.path) return;
                                            let p = model.path.replace(/\\/g, "/");
                                            if (!p.startsWith("file:///")) p = "file:///" + p;
                                            Qt.openUrlExternally(p);
                                        }
                                    }
                                }

                                IconButton {
                                    iconName: "folder_open"
                                    iconSize: 20
                                    tooltipText: qsTr("Открыть папку в проводнике")
                                    enabled: model.available
                                    onClicked: {
                                        if (!model.path) return;
                                        var p = model.path.replace(/\\/g, "/");
                                        if (!p.startsWith("file:///")) p = "file:///" + p;
                                        Qt.openUrlExternally(p);
                                    }
                                }

                                IconButton {
                                    iconName: "refresh"
                                    iconSize: 20
                                    tooltipText: qsTr("Пересканировать эту папку")
                                    enabled: model.available && (!root.scanner || !root.scanner.scanning)
                                    onClicked: {
                                        if (root.scanner) {
                                            root.scanner.scanDirectory(model.path);
                                            root.showToastRequested(qsTr("Запущено сканирование папки..."));
                                        }
                                    }
                                }

                                IconButton {
                                    iconName: "delete"
                                    iconSize: 20
                                    tooltipText: qsTr("Удалить папку из библиотеки")
                                    onClicked: {
                                        if (root.folderModel) {
                                            root.folderModel.removeFolder(model.path);
                                            root.showToastRequested(qsTr("Папка удалена из библиотеки"));
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Если папок пока нет
                    Card {
                        visible: !root.folderModel || root.folderModel.count === 0
                        Layout.fillWidth: true
                        implicitHeight: 120
                        level: "container"

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 8

                            Icon {
                                Layout.alignment: Qt.AlignHCenter
                                name: "folder_open"
                                size: 36
                                color: Theme.textTertiary
                            }

                            Text {
                                text: qsTr("Нет добавленных папок. Нажмите «Добавить папку», чтобы просканировать музыку.")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                color: Theme.textSecondary
                                wrapMode: Text.WordWrap
                                horizontalAlignment: Text.AlignHCenter
                                Layout.fillWidth: true
                            }
                        }
                    }
                }
            }
        }
    }

    AudioOutputPicker {
        id: settingsOutputPicker
        player: root.player
        wasapiManager: root.wasapiManager
        x: Math.round((parent.width - width) / 2)
        y: Math.round((parent.height - height) / 2)
    }

    FileDialog {
        id: settingsVinylDialog
        title: qsTr("Выберите скан наклейки или диска")
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Файлы изображений (*.png *.jpg *.jpeg *.webp)"), qsTr("Все файлы (*.*)")]
        onAccepted: {
            if (root.player && selectedFile) {
                const ok = root.player.setCustomVinylArt(selectedFile);
                if (ok) {
                    root.showToastRequested(qsTr("Скан винила успешно сохранён и применён"));
                } else {
                    root.showToastRequested(qsTr("Не удалось загрузить выбранное изображение"));
                }
            }
        }
    }
}
