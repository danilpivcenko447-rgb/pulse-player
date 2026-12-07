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
    signal openEqualizerRequested()
    signal openSignalPathRequested()
    signal openBatchTagRequested()
    signal openAbxComparatorRequested()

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

            ExpressiveButton {
                variant: UpdateChecker.updateAvailable ? "filled" : "tonal"
                iconName: UpdateChecker.updateAvailable ? "download" : "refresh"
                text: UpdateChecker.isChecking
                    ? qsTr("Проверка...")
                    : (UpdateChecker.updateAvailable
                        ? qsTr("Обновить (%1)").arg(UpdateChecker.latestVersion)
                        : qsTr("Проверить обновление"))
                enabled: !UpdateChecker.isChecking
                tooltipText: UpdateChecker.statusText
                onClicked: {
                    if (UpdateChecker.updateAvailable) {
                        UpdateChecker.openDownloadOrRelease();
                    } else {
                        UpdateChecker.checkForUpdates();
                    }
                }
            }
        }

        // ================== ВЕРХНЯЯ ПАНЕЛЬ ВКЛАДОК КАТЕГОРИЙ (со скользящей капсулой GlassFilterBar) ==================
        GlassFilterBar {
            Layout.fillWidth: true
            Layout.maximumWidth: implicitWidth
            currentIndex: root.currentCategory
            model: [
                { key: "0", text: qsTr("Оформление"), icon: "dark_mode" },
                { key: "1", text: qsTr("Звук и плеер"), icon: "equalizer" },
                { key: "2", text: qsTr("Тексты"), icon: "lyrics" },
                { key: "3", text: qsTr("Система и кэш"), icon: "settings" },
                { key: "4", text: qsTr("Интеграции"), icon: "devices" },
                { key: "5", text: qsTr("Горячие клавиши"), icon: "drag_indicator" },
                { key: "6", text: qsTr("Папки"), icon: "folder" }
            ]
            onItemSelected: (index) => root.currentCategory = index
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

                            // Режимы темы (скользящая стеклянная капсула)
                            GlassFilterBar {
                                currentKey: Theme.themeMode
                                model: [
                                    { key: "dark", text: qsTr("Тёмная"), icon: "dark_mode" },
                                    { key: "light", text: qsTr("Светлая"), icon: "light_mode" },
                                    { key: "system", text: qsTr("Системная"), icon: "devices" }
                                ]
                                onItemSelected: (index, key) => Theme.themeMode = key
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

                            // Привязка пресета EQ/AutoEQ и переключатель профилей на каждое устройство (как в Poweramp)
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                visible: !!root.eqManager

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Профиль эквалайзера устройства")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    Text {
                                        text: {
                                            if (!root.eqManager) return "";
                                            if (!root.eqManager.enabled && !root.eqManager.hasAutoEq && !root.eqManager.crossfeedEnabled && !root.eqManager.loudnessEnabled && !root.eqManager.nightModeEnabled && !root.eqManager.warmthEnabled && !root.eqManager.subHarmonicEnabled) {
                                                return qsTr("Отключён (чистый сигнал)");
                                            }
                                            var parts = [];
                                            if (root.eqManager.enabled) parts.push(root.eqManager.currentPreset);
                                            if (root.eqManager.hasAutoEq) parts.push("AutoEQ: " + root.eqManager.autoEqName);
                                            if (root.eqManager.crossfeedEnabled) parts.push("Crossfeed");
                                            if (root.eqManager.loudnessEnabled) parts.push(qsTr("Тонкомпенсация"));
                                            if (root.eqManager.nightModeEnabled) parts.push(qsTr("Ночной режим"));
                                            if (root.eqManager.warmthEnabled) parts.push(qsTr("Ламповое тепло"));
                                            if (root.eqManager.subHarmonicEnabled) parts.push(qsTr("Суб-гармоники"));
                                            return parts.join(" · ");
                                        }
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: (root.eqManager && root.eqManager.enabled) ? Theme.primary : Theme.textSecondary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveButton {
                                    variant: "tonal"
                                    iconName: "bar_chart"
                                    text: qsTr("ABX-тест")
                                    tooltipText: qsTr("Слепое аудиофильское сравнение A/B/X")
                                    onClicked: root.openAbxComparatorRequested()
                                }

                                ExpressiveButton {
                                    variant: "tonal"
                                    iconName: "equalizer"
                                    text: qsTr("Настроить EQ")
                                    onClicked: root.openEqualizerRequested()
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12
                                visible: !!(root.eqManager || root.wasapiManager)

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Запоминать профиль для каждого устройства")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    Text {
                                        text: qsTr("Отдельно сохраняет режим WASAPI, размер буфера, пресет EQ, AutoEQ и Crossfeed для колонок, наушников и ЦАП")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveSwitch {
                                    Accessible.name: qsTr("Запоминать профиль для каждого устройства")
                                    checked: !!(root.eqManager ? root.eqManager.deviceProfilesEnabled : (root.wasapiManager && root.wasapiManager.deviceProfilesEnabled))
                                    onToggled: {
                                        if (root.eqManager) root.eqManager.deviceProfilesEnabled = checked;
                                        if (root.wasapiManager) root.wasapiManager.deviceProfilesEnabled = checked;
                                        root.showToastRequested(checked
                                            ? qsTr("Авто-профили аудиоустройств включены")
                                            : qsTr("Используется общий профиль для всех устройств"));
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.divider
                            }

                            // Частота дискретизации (ресемплер)
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                visible: !!root.wasapiManager

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 1
                                    color: Theme.divider
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: qsTr("Частота дискретизации")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: root.wasapiManager ? root.wasapiManager.targetSampleRateText : qsTr("Следовать треку")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: (root.wasapiManager && root.wasapiManager.targetSampleRate !== 0) ? Theme.primary : Theme.textSecondary
                                    }
                                }

                                Text {
                                    text: qsTr("«Следовать треку» выводит нативную частоту файла; «Авто» подбирает поддерживаемую ЦАП при несовместимости; фиксированная частота включает полифазный ресемплер.")
                                    font.family: Theme.fontFamily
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
                                            { label: qsTr("Следовать треку"), rate: 0 },
                                            { label: qsTr("Авто"), rate: -1 },
                                            { label: qsTr("44.1 кГц"), rate: 44100 },
                                            { label: qsTr("48 кГц"), rate: 48000 },
                                            { label: qsTr("88.2 кГц"), rate: 88200 },
                                            { label: qsTr("96 кГц"), rate: 96000 },
                                            { label: qsTr("192 кГц"), rate: 192000 },
                                            { label: qsTr("384 кГц"), rate: 384000 }
                                        ]

                                        Chip {
                                            text: modelData.label
                                            checked: !!(root.wasapiManager && root.wasapiManager.targetSampleRate === modelData.rate)
                                            onClicked: {
                                                if (root.wasapiManager) {
                                                    root.wasapiManager.setTargetSampleRate(modelData.rate);
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Формат сэмплов и TPDF-дизеринг (для WASAPI Exclusive)
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                visible: !!(root.wasapiManager && root.wasapiManager.exclusiveEnabled)

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 1
                                    color: Theme.divider
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: qsTr("Формат сэмплов (разрядность)")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: root.wasapiManager ? root.wasapiManager.targetSampleFormatText : qsTr("Авто")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: (root.wasapiManager && root.wasapiManager.targetSampleFormat !== 0) ? Theme.primary : Theme.textSecondary
                                    }
                                }

                                Text {
                                    text: qsTr("Приоритетный формат аппаратного вывода WASAPI Exclusive. Если ЦАП не поддерживает выбранный режим, автоматически подбирается ближайший совместимый.")
                                    font.family: Theme.fontFamily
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
                                            { label: qsTr("Авто"), fmt: 0 },
                                            { label: qsTr("16 бит"), fmt: 1 },
                                            { label: qsTr("24 бит"), fmt: 2 },
                                            { label: qsTr("32 бит"), fmt: 3 },
                                            { label: "Float32", fmt: 4 }
                                        ]

                                        Chip {
                                            text: modelData.label
                                            checked: !!(root.wasapiManager && root.wasapiManager.targetSampleFormat === modelData.fmt)
                                            onClicked: {
                                                if (root.wasapiManager) {
                                                    root.wasapiManager.setTargetSampleFormat(modelData.fmt);
                                                }
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 4
                                    spacing: 12

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Text {
                                            text: qsTr("TPDF-дизеринг и Shibata Noise Shaping")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontBody
                                            font.bold: true
                                            color: Theme.textPrimary
                                        }
                                        Text {
                                            text: qsTr("Устраняет ступенчатые искажения квантования в 24 бит и смещает шум в ультразвук (Shibata) при 16-бит выводе")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    ExpressiveSwitch {
                                        Accessible.name: qsTr("TPDF-дизеринг")
                                        checked: !!(root.wasapiManager && root.wasapiManager.ditherEnabled)
                                        onToggled: if (root.wasapiManager) root.wasapiManager.setDitherEnabled(checked)
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.divider
                                visible: !!root.wasapiManager
                            }

                            // Инспектор аудиотракта и аппаратных возможностей (в едином стиле Pulse)
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: pathInspectorCol.implicitHeight + 24
                                radius: Theme.radiusMedium
                                visible: !!root.wasapiManager
                                color: Theme.surfaceContainerLow

                                ColumnLayout {
                                    id: pathInspectorCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 12
                                    spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Text {
                                            text: qsTr("Диагностика аудиотракта")
                                            font.family: Theme.fontDisplay
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: Theme.primary
                                            Layout.fillWidth: true
                                        }

                                        ExpressiveButton {
                                            variant: "tonal"
                                            implicitHeight: 28
                                            cornerRadius: 9
                                            iconName: "equalizer"
                                            iconSize: 14
                                            text: qsTr("Поток аудио")
                                            onClicked: root.openSignalPathRequested()
                                        }

                                        IconButton {
                                            iconName: "refresh"
                                            iconSize: 15
                                            implicitWidth: 28
                                            implicitHeight: 28
                                            variant: "tonal"
                                            tooltipText: qsTr("Обновить параметры устройства")
                                            onClicked: {
                                                if (root.wasapiManager) {
                                                    root.wasapiManager.refreshDeviceInfo();
                                                    root.showToastRequested(qsTr("Параметры аудиоустройства обновлены"));
                                                }
                                            }
                                        }
                                    }

                                    // 1. Источник
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            text: qsTr("Источник:")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                            Layout.preferredWidth: 104
                                        }
                                        Text {
                                            text: (root.player && root.player.hasTrack && root.player.currentFormatInfo)
                                                ? root.player.currentFormatInfo
                                                : qsTr("Воспроизведите трек для определения потока")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: !!(root.player && root.player.hasTrack)
                                            color: (root.player && root.player.hasTrack) ? Theme.textPrimary : Theme.textSecondary
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    // 2. Обработка DSP
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            text: qsTr("Обработка:")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                            Layout.preferredWidth: 104
                                        }
                                        Text {
                                            text: {
                                                var parts = [];
                                                if (root.eqManager && (root.eqManager.enabled || root.eqManager.loudnessEnabled || root.eqManager.nightModeEnabled || root.eqManager.warmthEnabled || root.eqManager.subHarmonicEnabled)) {
                                                    if (root.eqManager.enabled) parts.push(qsTr("EQ (%1)").arg(root.eqManager.currentPreset));
                                                    if (root.eqManager.hasAutoEq) parts.push(qsTr("AutoEQ"));
                                                    if (root.eqManager.crossfeedEnabled) parts.push(qsTr("Crossfeed"));
                                                    if (root.eqManager.loudnessEnabled) parts.push(qsTr("Тонкомпенсация"));
                                                    if (root.eqManager.nightModeEnabled) parts.push(qsTr("Ночной режим"));
                                                    if (root.eqManager.warmthEnabled) parts.push(qsTr("Лампа"));
                                                    if (root.eqManager.subHarmonicEnabled) parts.push(qsTr("Суб-гармоники"));
                                                    if (root.eqManager.limiterEnabled) parts.push(qsTr("True-Peak лимитер"));
                                                } else {
                                                    parts.push(qsTr("Без EQ (чистый сигнал)"));
                                                }
                                                if (root.player && root.player.memoryPlayEnabled) {
                                                    parts.push(root.player.isMemoryLoaded
                                                        ? qsTr("Memory Play (%1 МБ)").arg(root.player.memoryBufferMb.toFixed(1))
                                                        : qsTr("Memory Play"));
                                                }
                                                if (root.player && root.player.replayGainEnabled && root.player.hasReplayGain) {
                                                    parts.push(qsTr("ReplayGain %1 dB").arg(root.player.replayGainDb.toFixed(1)));
                                                }
                                                if (root.wasapiManager && root.wasapiManager.resamplerStatusText) {
                                                    parts.push(root.wasapiManager.resamplerStatusText);
                                                }
                                                return parts.join(" · ");
                                            }
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textPrimary
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    // 3. Аудиовыход
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            text: qsTr("Аудиовыход:")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                            Layout.preferredWidth: 104
                                        }
                                        Text {
                                            text: root.wasapiManager ? root.wasapiManager.activeOutputFormatText : ""
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: (root.wasapiManager && root.wasapiManager.exclusiveFallback)
                                                ? "#FF9800"
                                                : ((root.wasapiManager && root.wasapiManager.exclusiveEnabled) ? Theme.primary : Theme.textPrimary)
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    // Поддерживаемые частоты ЦАП (Exclusive)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        visible: !!(root.wasapiManager && root.wasapiManager.supportedSampleRates && root.wasapiManager.supportedSampleRates.length > 0)

                                        Text {
                                            text: qsTr("Поддерживаемые частоты Exclusive (PCM 16/24-бит):")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                        }

                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            Repeater {
                                                model: root.wasapiManager ? root.wasapiManager.supportedSampleRates : []
                                                delegate: Rectangle {
                                                    implicitWidth: rateLabel.implicitWidth + 16
                                                    implicitHeight: 24
                                                    radius: Theme.radiusSmall
                                                    color: Theme.alpha(Theme.primary, Theme.isDark ? 0.14 : 0.10)
                                                    border.width: 1
                                                    border.color: Theme.alpha(Theme.primary, 0.28)

                                                    Text {
                                                        id: rateLabel
                                                        anchors.centerIn: parent
                                                        text: modelData
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        font.bold: true
                                                        color: Theme.primary
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Предупреждение про системные эффекты Windows в режиме Shared
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        visible: !!(root.wasapiManager && !root.wasapiManager.exclusiveEnabled)

                                        Icon {
                                            name: "info"
                                            size: 14
                                            color: Theme.textSecondary
                                            Layout.alignment: Qt.AlignTop
                                            Layout.topMargin: 2
                                        }

                                        Text {
                                            text: qsTr("Глобальные звуковые эффекты Windows (Dolby Atmos, Windows Sonic и т.п.) и системный микшер обычно пересчитывают поток в стандартный формат (%1).").arg(root.wasapiManager && root.wasapiManager.sharedMixerFormatText ? root.wasapiManager.sharedMixerFormatText : "48 кГц")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.textSecondary
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }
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

                                // Без кроссфейда внутри одного альбома (как в Poweramp)
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 6
                                    spacing: 12
                                    visible: !!(player && player.crossfadeMs > 0)

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Text {
                                            text: qsTr("Без кроссфейда внутри одного альбома")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontBody
                                            font.bold: true
                                            color: Theme.textPrimary
                                        }
                                        Text {
                                            text: qsTr("Если следующий трек из того же альбома, сохраняет бесшовный переход (Gapless 0 с), не накладывая композиции друг на друга")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    ExpressiveSwitch {
                                        Accessible.name: qsTr("Без кроссфейда внутри одного альбома")
                                        checked: !!(player && player.skipCrossfadeSameAlbum)
                                        onToggled: if (player) player.skipCrossfadeSameAlbum = checked
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.divider
                            }

                            // Настраиваемая плавность фейдов при Play/Pause и переключении треков
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: qsTr("Плавность Play / Pause")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: player ? (player.pauseFadeMs === 0 ? qsTr("Мгновенно (0 мс)") : qsTr("%1 мс").arg(player.pauseFadeMs)) : "220 мс"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: Theme.primary
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Repeater {
                                        model: [0, 120, 220, 350, 500]
                                        Chip {
                                            text: modelData === 0 ? qsTr("0 мс") : qsTr("%1 мс").arg(modelData)
                                            checked: !!(player && player.pauseFadeMs === modelData)
                                            onClicked: if (player) player.pauseFadeMs = modelData
                                        }
                                    }
                                }

                                ExpressiveSlider {
                                    Layout.fillWidth: true
                                    from: 0
                                    to: 800
                                    stepSize: 20
                                    value: player ? player.pauseFadeMs : 220
                                    onMoved: if (player) player.pauseFadeMs = Math.round(value / 20) * 20
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 4
                                    Text {
                                        text: qsTr("Плавность ручного переключения треков")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: player ? (player.switchFadeMs === 0 ? qsTr("Мгновенно (0 мс)") : qsTr("%1 мс").arg(player.switchFadeMs)) : "160 мс"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: Theme.primary
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Repeater {
                                        model: [0, 100, 160, 280, 450]
                                        Chip {
                                            text: modelData === 0 ? qsTr("0 мс") : qsTr("%1 мс").arg(modelData)
                                            checked: !!(player && player.switchFadeMs === modelData)
                                            onClicked: if (player) player.switchFadeMs = modelData
                                        }
                                    }
                                }

                                ExpressiveSlider {
                                    Layout.fillWidth: true
                                    from: 0
                                    to: 800
                                    stepSize: 20
                                    value: player ? player.switchFadeMs : 160
                                    onMoved: if (player) player.switchFadeMs = Math.round(value / 20) * 20
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.divider
                            }

                            // Нормализация громкости (ReplayGain: Track / Album + Fallback Preamp)
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 10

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
                                            text: qsTr("Выравнивает громкость по тегам Track/Album и задаёт Preamp для треков без тегов")
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                            wrapMode: Text.WordWrap
                                            Layout.fillWidth: true
                                        }
                                    }

                                    ExpressiveSwitch {
                                        Accessible.name: qsTr("Нормализация громкости")
                                        checked: player.replayGainEnabled
                                        onToggled: player.replayGainEnabled = checked
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    visible: player.replayGainEnabled

                                    Chip {
                                        text: qsTr("По треку (Track)")
                                        checked: player.replayGainMode === 0
                                        onClicked: player.setReplayGainMode(0)
                                    }

                                    Chip {
                                        text: qsTr("По альбому (Album)")
                                        checked: player.replayGainMode === 1
                                        onClicked: player.setReplayGainMode(1)
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    visible: player.replayGainEnabled

                                    Text {
                                        text: qsTr("Preamp без тегов:")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }

                                    ExpressiveSlider {
                                        Layout.fillWidth: true
                                        from: -12.0
                                        to: 6.0
                                        stepSize: 0.5
                                        value: player.replayGainFallbackPreampDb
                                        onMoved: player.setReplayGainFallbackPreampDb(Math.round(value * 2) / 2)
                                    }

                                    Text {
                                        text: (player.replayGainFallbackPreampDb > 0 ? "+" : "") + player.replayGainFallbackPreampDb.toFixed(1) + " dB"
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        font.family: Theme.fontMono
                                        color: Theme.primary
                                        Layout.preferredWidth: 56
                                        horizontalAlignment: Text.AlignRight
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.divider
                            }

                            // Memory Play (Предзагрузка аудиофайла в RAM)
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    RowLayout {
                                        spacing: 8
                                        Text {
                                            text: qsTr("Memory Play (Буферизация трека в RAM)")
                                            font.pixelSize: Theme.fontBody
                                            font.bold: true
                                            color: Theme.textPrimary
                                        }
                                        Text {
                                            visible: player.memoryPlayEnabled && player.isMemoryLoaded
                                            text: qsTr("• %1 МБ в ОЗУ").arg(player.memoryBufferMb.toFixed(1))
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: Theme.primary
                                        }
                                    }
                                    Text {
                                        text: qsTr("Загружает весь трек (FLAC/DSD/WAV до 512 МБ) в оперативную память при старте, исключая задержки диска при воспроизведении")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                ExpressiveSwitch {
                                    Accessible.name: qsTr("Memory Play")
                                    checked: player.memoryPlayEnabled
                                    onToggled: {
                                        player.setMemoryPlayEnabled(checked);
                                        root.showToastRequested(checked
                                            ? qsTr("Memory Play включён — со следующего трека загрузка пойдёт в RAM")
                                            : qsTr("Memory Play отключён"));
                                    }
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
                                        text: qsTr("LRC.cx, NetEase Music и QQMusic (быстрое облачное караоке .lrc)")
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

                    // Карточка: Обновления с GitHub
                    Card {
                        Layout.fillWidth: true
                        implicitHeight: updateCardCol.implicitHeight + 32
                        level: "high"

                        ColumnLayout {
                            id: updateCardCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 16
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: Theme.alpha(Theme.primary, 0.16)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: UpdateChecker.updateAvailable ? "download" : "public"
                                        size: 18
                                        color: Theme.primary
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Text {
                                        text: qsTr("Обновления Pulse (GitHub)")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: UpdateChecker.statusText
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontCaption
                                        color: UpdateChecker.updateAvailable ? Theme.primary : Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                    }
                                }

                                ExpressiveButton {
                                    variant: "tonal"
                                    iconName: "refresh"
                                    text: UpdateChecker.isChecking ? qsTr("Проверка...") : qsTr("Проверить обновление")
                                    enabled: !UpdateChecker.isChecking
                                    onClicked: UpdateChecker.checkForUpdates()
                                }

                                ExpressiveButton {
                                    visible: UpdateChecker.updateAvailable
                                    variant: "filled"
                                    iconName: "download"
                                    text: qsTr("Скачать %1").arg(UpdateChecker.latestVersion)
                                    onClicked: UpdateChecker.openDownloadOrRelease()
                                }
                            }

                            Text {
                                visible: UpdateChecker.updateAvailable && UpdateChecker.releaseNotes.length > 0
                                Layout.fillWidth: true
                                text: UpdateChecker.releaseNotes
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                wrapMode: Text.WordWrap
                                maximumLineCount: 4
                                elide: Text.ElideRight
                            }
                        }
                    }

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
                                variant: "tonal"
                                iconName: "edit"
                                text: qsTr("Пакетные теги")
                                tooltipText: qsTr("Массовое редактирование тегов (RegExp) и переименование папок/файлов")
                                onClicked: root.openBatchTagRequested()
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
        eqManager: root.eqManager
        onOpenSignalPathRequested: root.openSignalPathRequested()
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
