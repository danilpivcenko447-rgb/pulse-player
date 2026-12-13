import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
// Диалог выбора источника текстов песни в стиле Liquid Glass (Скриншот 1 и 2)
Popup {
    id: root
    property var lyricsManager: null
    property var player: null
    Connections {
        target: root.player
        function onCurrentFilePathChanged() {
            // При смене трека закрываем окно и сбрасываем поиск от предыдущего трека
            root.close();
            root.resetSearch();
        }
    }
    function resetSearch() {
        if (tabRow) {
            tabRow.currentTab = 0;
        }
        if (root.player && root.player.hasTrack) {
            artistInput.text = root.player.artist || "";
            titleInput.text = root.player.trackTitle || "";
        } else if (root.lyricsManager) {
            artistInput.text = root.lyricsManager.currentArtist || "";
            titleInput.text = root.lyricsManager.currentTitle || "";
        } else {
            artistInput.text = "";
            titleInput.text = "";
        }
        artistInput.cursorPosition = 0;
        titleInput.cursorPosition = 0;
    }
    onAboutToShow: {
        resetSearch();
    }
    modal: true
    focus: true
    anchors.centerIn: parent
    width: Math.min(parent.width - 32, 540)
    height: Math.min(parent.height - 48, 640)
    padding: 0
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    dim: true

    Overlay.modal: Rectangle {
        color: Qt.rgba(0, 0, 0, 0.65)
        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
    }

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.animNormal; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.95; to: 1.0; duration: Theme.animNormal; easing.type: Easing.OutCubic }
        }
    }
    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 1.0; to: 0.95; duration: Theme.animFast; easing.type: Easing.OutCubic }
        }
    }

    // Подложка диалога в едином стиле GlassSurface
    background: GlassSurface {
        radius: Theme.radiusLarge
        elevationShadow: true
    }
    contentItem: ColumnLayout {
        spacing: 0
        clip: true
        // 1. ЗАГОЛОВОК ДИАЛОГА (LIQUID GLASS HEADER)
        RowLayout {
            Layout.fillWidth: true
            Layout.margins: 18
            spacing: 12
            Rectangle {
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: 18
                color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.20)
                border.color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35)
                border.width: 1
                Icon {
                    anchors.centerIn: parent
                    name: "public"
                    size: 20
                    color: Theme.primary
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    text: qsTr("Источники текстов и караоке")
                    font.family: Theme.fontDisplay
                    font.pixelSize: 17
                    font.bold: true
                    color: Theme.textPrimary
                }
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    text: root.lyricsManager ? qsTr("Текущий: %1").arg(root.lyricsManager.sourceName || "LRCLIB") : ""
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    color: Theme.primary
                }
            }
            IconButton {
                iconName: "close"
                variant: "standard"
                implicitWidth: 32
                implicitHeight: 32
                onClicked: root.close()
            }
        }
        // 2. ПЕРЕКЛЮЧАТЕЛЬ ПРИОРИТЕТА КАРАОКЕ (LRC)
        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.bottomMargin: 10
            Layout.preferredHeight: 52
            radius: Theme.radiusMedium
            color: Theme.cardFill
            border.color: Theme.outlineVariant
            border.width: 1
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 10
                Icon {
                    name: "auto_awesome"
                    size: 20
                    color: Theme.primary
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        text: qsTr("Всегда предпочитать караоке (LRC)")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        font.bold: true
                        color: Theme.textPrimary
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        text: qsTr("Автопоиск караоке по всем доступным базам")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                    }
                }
                ExpressiveSwitch {
                    checked: root.lyricsManager ? root.lyricsManager.preferSyncedLyrics : true
                    onToggled: {
                        if (root.lyricsManager) {
                            root.lyricsManager.preferSyncedLyrics = checked;
                            if (checked && !root.lyricsManager.isSynced) {
                                root.lyricsManager.retrySearch();
                            }
                        }
                    }
                }
            }
        }
        // 3. ПОЛЯ РУЧНОГО ПОИСКА ПО БАЗАМ (Исполнитель и Название трека)
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.bottomMargin: 10
            spacing: 8
            // Поле «Исполнитель»
            Rectangle {
                Layout.fillWidth: true
                Layout.minimumWidth: 60
                Layout.preferredWidth: 4
                Layout.preferredHeight: 40
                radius: Theme.radiusMedium
                color: Theme.cardFill
                border.color: artistInput.activeFocus ? Theme.primary : Theme.outlineVariant
                border.width: 1
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 6
                    spacing: 6
                    Icon {
                        name: "person"
                        size: 16
                        color: Theme.textSecondary
                    }
                    TextInput {
                        id: artistInput
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: 0
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: Theme.textPrimary
                        clip: true
                        selectByMouse: true
                        text: ""
                        Text {
                            anchors.fill: parent
                            text: qsTr("Исполнитель...")
                            font: parent.font
                            color: Theme.textTertiary
                            visible: !artistInput.text && !artistInput.activeFocus
                        }
                        onAccepted: {
                            if (titleInput.text.trim().length > 0) {
                                searchActionBtn.clicked();
                            } else {
                                titleInput.forceActiveFocus();
                            }
                        }
                    }
                    IconButton {
                        visible: artistInput.text.length > 0
                        iconName: "close"
                        variant: "standard"
                        implicitWidth: 24
                        implicitHeight: 24
                        iconSize: 14
                        onClicked: {
                            artistInput.text = "";
                            artistInput.forceActiveFocus();
                        }
                    }
                }
            }
            // Поле «Название»
            Rectangle {
                Layout.fillWidth: true
                Layout.minimumWidth: 80
                Layout.preferredWidth: 5
                Layout.preferredHeight: 40
                radius: Theme.radiusMedium
                color: Theme.cardFill
                border.color: titleInput.activeFocus ? Theme.primary : Theme.outlineVariant
                border.width: 1
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 6
                    spacing: 6
                    Icon {
                        name: "music_note"
                        size: 16
                        color: Theme.textSecondary
                    }
                    TextInput {
                        id: titleInput
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: 0
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: Theme.textPrimary
                        clip: true
                        selectByMouse: true
                        text: ""
                        Text {
                            anchors.fill: parent
                            text: qsTr("Название трека...")
                            font: parent.font
                            color: Theme.textTertiary
                            visible: !titleInput.text && !titleInput.activeFocus
                        }
                        onAccepted: searchActionBtn.clicked()
                    }
                    IconButton {
                        visible: titleInput.text.length > 0
                        iconName: "close"
                        variant: "standard"
                        implicitWidth: 24
                        implicitHeight: 24
                        iconSize: 14
                        onClicked: {
                            titleInput.text = "";
                            titleInput.forceActiveFocus();
                        }
                    }
                }
            }
            // Кнопка поиска
            ExpressiveButton {
                id: searchActionBtn
                variant: "filled"
                implicitHeight: 40
                iconName: "search"
                text: qsTr("Найти")
                onClicked: {
                    var a = artistInput.text.trim();
                    var t = titleInput.text.trim();
                    if (!a && !t && root.player && root.player.hasTrack) {
                        a = (root.player.artist || "").trim();
                        t = (root.player.trackTitle || "").trim();
                        artistInput.text = a;
                        titleInput.text = t;
                    }
                    if (root.lyricsManager && (a || t)) {
                        tabRow.currentTab = 1;
                        root.lyricsManager.searchCustom(a, t, "all");
                    }
                }
            }
        }
        // Переключатель вкладок: «Провайдеры» и «Найденные версии»
        RowLayout {
            id: tabRow
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.bottomMargin: 8
            spacing: 8
            property int currentTab: 0
            Button {
                id: tabProvidersBtn
                Layout.fillWidth: true
                implicitHeight: 34
                text: qsTr("Источники (%1)").arg(root.lyricsManager ? root.lyricsManager.availableProviders.length : 15)
                checkable: true
                checked: tabRow.currentTab === 0
                font.family: Theme.fontFamily
                font.bold: true
                font.pixelSize: 12
                onClicked: tabRow.currentTab = 0
                contentItem: Text {
                    text: tabProvidersBtn.text
                    font: tabProvidersBtn.font
                    color: tabProvidersBtn.checked ? Theme.primary : Theme.textSecondary
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: 10
                    color: tabProvidersBtn.checked ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.18) : "transparent"
                    border.color: tabProvidersBtn.checked ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35) : Qt.rgba(1, 1, 1, 0.08)
                    border.width: 1
                }
            }
            Button {
                id: tabResultsBtn
                Layout.fillWidth: true
                implicitHeight: 34
                text: qsTr("Варианты песни (%1)").arg(root.lyricsManager ? root.lyricsManager.searchResults.length : 0)
                checkable: true
                checked: tabRow.currentTab === 1
                font.family: Theme.fontFamily
                font.bold: true
                font.pixelSize: 12
                onClicked: tabRow.currentTab = 1
                contentItem: Text {
                    text: tabResultsBtn.text
                    font: tabResultsBtn.font
                    color: tabResultsBtn.checked ? Theme.primary : Theme.textSecondary
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: 10
                    color: tabResultsBtn.checked ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.18) : "transparent"
                    border.color: tabResultsBtn.checked ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35) : Qt.rgba(1, 1, 1, 0.08)
                    border.width: 1
                }
            }
        }
        // 4. СПИСОК ПРОВАЙДЕРОВ / ВАРИАНТОВ В СТИЛЕ LIQUID GLASS
        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            Layout.bottomMargin: 14
            currentIndex: tabRow.currentTab
            // Вкладка 0: Список провайдеров
            ListView {
                id: providersList
                clip: true
                spacing: 8
                boundsBehavior: Flickable.StopAtBounds
                model: root.lyricsManager ? root.lyricsManager.availableProviders : []
                ScrollBar.vertical: ScrollBar { active: providersList.moving || hovered }
                delegate: Rectangle {
                    id: providerDelegate
                    width: providersList.width
                    height: 56
                    radius: 16
                    readonly property bool isCurrentSource: {
                        let pId = (modelData.id || "").toLowerCase();
                        if (pId === "instrumental") return !!(root.lyricsManager && root.lyricsManager.isInstrumental);
                        if (!root.lyricsManager || !root.lyricsManager.hasLyrics) return false;
                        let src = (root.lyricsManager.sourceName || "").toLowerCase();
                        let pName = (modelData.name || "").toLowerCase();
                        if (pId === "lrccx" && src.indexOf("lrc.cx") !== -1) return true;
                        if (pId === "netease" && src.indexOf("netease") !== -1) return true;
                        if (pId === "qqmusic" && src.indexOf("qqmusic") !== -1) return true;
                        if (pId === "lrcred" && (src.indexOf("lrc.red") !== -1 || src.indexOf("ttml") !== -1)) return true;
                        if (pId === "lrclib" && src.indexOf("lrclib") !== -1) return true;
                        if (pId === "kugou" && src.indexOf("kugou") !== -1) return true;
                        if (pId === "lyricsovh" && src.indexOf("lyrics.ovh") !== -1) return true;
                        if (pId === "tags" && (src.indexOf("тег") !== -1 || src.indexOf("tag") !== -1 || src.indexOf("uslt") !== -1 || src.indexOf("flac") !== -1)) return true;
                        if (pId === "local_file" && (src.indexOf("файл рядом") !== -1 || src.indexOf("локальный") !== -1 || src.indexOf(".lrc") !== -1)) return true;
                        if (pId === "whisper" && (src.indexOf("whisper") !== -1 || src.indexOf("нейросеть") !== -1 || src.indexOf("генерац") !== -1)) return true;
                        return src.indexOf(pId) !== -1 || src.indexOf(pName) !== -1;
                    }
                    color: mouseArea.pressed ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.22)
                         : (mouseArea.containsMouse ? Qt.rgba(1, 1, 1, Theme.isDark ? 0.09 : 0.50)
                         : (isCurrentSource ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.12)
                         : Qt.rgba(1, 1, 1, Theme.isDark ? 0.04 : 0.25)))
                    border.color: isCurrentSource ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.45)
                                : (mouseArea.containsMouse ? Qt.rgba(1, 1, 1, Theme.isDark ? 0.20 : 0.45) : Qt.rgba(1, 1, 1, Theme.isDark ? 0.08 : 0.18))
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    MouseArea {
                        id: mouseArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!root.lyricsManager) return;
                            var a = artistInput.text.trim();
                            var t = titleInput.text.trim();
                            if (!a && !t && root.player && root.player.hasTrack) {
                                a = (root.player.artist || "").trim();
                                t = (root.player.trackTitle || "").trim();
                                artistInput.text = a;
                                titleInput.text = t;
                            }
                            var pId = (modelData.id || "");
                            if (pId === "tags") {
                                root.lyricsManager.fetchFromProvider("tags");
                                root.close();
                            } else if (pId === "local_file") {
                                root.lyricsManager.fetchFromProvider("local_file");
                                root.close();
                            } else if (pId === "whisper") {
                                root.lyricsManager.fetchFromProvider("whisper");
                                root.close();
                            } else if (pId === "instrumental") {
                                root.lyricsManager.fetchFromProvider("instrumental");
                                root.close();
                            } else {
                                // Поиск именно по выбранному источнику (lrccx / netease / qqmusic / kugou / lrclib / lyricsovh)
                                tabRow.currentTab = 1;
                                root.lyricsManager.searchCustom(a, t, pId);
                            }
                        }
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 16
                        spacing: 14
                        Rectangle {
                            implicitWidth: 38
                            implicitHeight: 38
                            radius: 19
                            color: providerDelegate.isCurrentSource
                                ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.28)
                                : Qt.rgba(1, 1, 1, Theme.isDark ? 0.08 : 0.35)
                            border.color: providerDelegate.isCurrentSource ? Theme.primary : "transparent"
                            border.width: 1
                            Icon {
                                anchors.centerIn: parent
                                name: providerDelegate.isCurrentSource ? "check" : "search"
                                size: 18
                                color: providerDelegate.isCurrentSource ? Theme.primary : Theme.textPrimary
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                spacing: 8
                                Text {
                                    text: modelData.name || ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Rectangle {
                                    visible: !!modelData.badge
                                    Layout.preferredHeight: 18
                                    radius: 9
                                    Layout.preferredWidth: lrcBadgeText.implicitWidth + 10
                                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.20)
                                    Text {
                                        id: lrcBadgeText
                                        anchors.centerIn: parent
                                        text: modelData.badge || ""
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: Theme.primary
                                    }
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: providerDelegate.isCurrentSource ? qsTr("Текущий источник") : (modelData.description || qsTr("Нажмите, чтобы загрузить"))
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontCaption
                                color: providerDelegate.isCurrentSource ? Theme.primary : Theme.textSecondary
                                elide: Text.ElideRight
                            }
                        }
                        IconButton {
                            visible: (modelData.id === "local_file") && !!(root.lyricsManager && root.lyricsManager.hasLocalLrcFile)
                            iconName: "delete"
                            variant: "tonal"
                            implicitWidth: 32
                            implicitHeight: 32
                            tooltipText: qsTr("Удалить локальный .lrc файл")
                            onClicked: {
                                if (root.lyricsManager) {
                                    root.lyricsManager.deleteLocalLrcFile();
                                }
                            }
                        }

                        Icon {
                            name: "arrow_forward"
                            size: 16
                            color: Theme.textTertiary
                            visible: mouseArea.containsMouse && !providerDelegate.isCurrentSource && !(modelData.id === "local_file" && root.lyricsManager && root.lyricsManager.hasLocalLrcFile)
                        }
                    }
                }
            }
            // Вкладка 1: Список конкретных найденных версий трека с быстрым переключателем баз
            ColumnLayout {
                spacing: 8

                // Панель быстрого переключения между всеми 6 онлайн-базами прямо во вкладке результатов
                Flickable {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    contentWidth: filterChipsRow.implicitWidth
                    contentHeight: 30
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Row {
                        id: filterChipsRow
                        spacing: 6
                        Repeater {
                            model: [
                                { id: "all", label: qsTr("Все базы (6)") },
                                { id: "lrccx", label: "LRC.cx" },
                                { id: "netease", label: "NetEase" },
                                { id: "qqmusic", label: "QQMusic" },
                                { id: "kugou", label: "KuGou" },
                                { id: "lrclib", label: "LRCLIB" },
                                { id: "lyricsovh", label: "Lyrics.ovh" }
                            ]
                            delegate: Rectangle {
                                readonly property bool isActiveFilter: !!(root.lyricsManager && (root.lyricsManager.activeSearchProvider || "all") === modelData.id)
                                height: 28
                                width: chipLabel.implicitWidth + 20
                                radius: 14
                                color: isActiveFilter
                                    ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.24)
                                    : (chipMa.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.05))
                                border.width: 1
                                border.color: isActiveFilter
                                    ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.50)
                                    : Qt.rgba(1, 1, 1, 0.10)

                                Text {
                                    id: chipLabel
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.bold: parent.isActiveFilter
                                    color: parent.isActiveFilter ? Theme.primary : Theme.textSecondary
                                }

                                MouseArea {
                                    id: chipMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!root.lyricsManager) return;
                                        var a = artistInput.text.trim();
                                        var t = titleInput.text.trim();
                                        if (!a && !t && root.player && root.player.hasTrack) {
                                            a = (root.player.artist || "").trim();
                                            t = (root.player.trackTitle || "").trim();
                                            artistInput.text = a;
                                            titleInput.text = t;
                                        }
                                        if (a || t) {
                                            root.lyricsManager.searchCustom(a, t, modelData.id);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                ListView {
                    id: resultsList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 8
                    reuseItems: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.lyricsManager ? root.lyricsManager.searchResults : []
                    ScrollBar.vertical: ScrollBar { active: resultsList.moving || hovered }
                    delegate: Rectangle {
                        id: resultDelegate
                        width: resultsList.width
                        height: 58
                        radius: 16
                        color: resultMouse.pressed ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.22)
                             : (resultMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.05))
                        border.color: resultMouse.containsMouse ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35) : Qt.rgba(1, 1, 1, 0.10)
                        border.width: 1
                        MouseArea {
                            id: resultMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.lyricsManager) {
                                    root.lyricsManager.selectSearchResult(index);
                                }
                                root.close();
                            }
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 16
                            spacing: 12
                            Icon {
                                readonly property bool isReadySynced: !!(modelData && !modelData.needsFetch && (modelData.isSynced || (modelData.syncedLyrics && modelData.syncedLyrics.length > 0)))
                                name: (modelData && modelData.needsFetch) ? "cloud_download" : (isReadySynced ? "lyrics" : "menu_book")
                                size: 20
                                color: isReadySynced ? Theme.primary : Theme.textSecondary
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    text: (modelData && modelData.trackName) ? (modelData.trackName + " — " + (modelData.artistName || "")) : ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.bold: true
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                }
                                RowLayout {
                                    spacing: 6
                                    Layout.fillWidth: true
                                    Text {
                                        text: {
                                            var details = [];
                                            if (modelData && modelData.albumName) details.push(modelData.albumName);
                                            if (modelData && modelData.source) details.push(modelData.source);
                                            if (modelData && modelData.durationText) details.push(modelData.durationText);
                                            return details.join(" • ");
                                        }
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.textSecondary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        visible: modelData && modelData.diffText !== undefined && modelData.diffText !== ""
                                        text: (modelData && modelData.diffText) ? ("(" + modelData.diffText + ")") : ""
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: (modelData && modelData.diff <= 3) ? Theme.primary : Theme.textTertiary
                                    }
                                }
                            }
                            Rectangle {
                                readonly property bool isReadySynced: !!(modelData && !modelData.needsFetch && (modelData.isSynced || (modelData.syncedLyrics && modelData.syncedLyrics.length > 0)))
                                Layout.preferredHeight: 20
                                radius: 10
                                Layout.preferredWidth: resBadge.implicitWidth + 12
                                color: isReadySynced ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.22) : Qt.rgba(1, 1, 1, 0.10)
                                Text {
                                    id: resBadge
                                    anchors.centerIn: parent
                                    text: (modelData && modelData.needsFetch)
                                        ? qsTr("Проверить")
                                        : (parent.isReadySynced ? qsTr("LRC Караоке") : qsTr("Текст"))
                                    font.pixelSize: 10
                                    font.bold: true
                                    color: parent.isReadySynced ? Theme.primary : Theme.textSecondary
                                }
                            }
                        }
                    }
                    ColumnLayout {
                        anchors.centerIn: parent
                        width: Math.max(0, parent.width - 32)
                        spacing: 14
                        visible: !resultsList.count
                        BusyIndicator {
                            Layout.alignment: Qt.AlignHCenter
                            running: root.lyricsManager ? root.lyricsManager.isLoading : false
                            visible: running
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: (root.lyricsManager && root.lyricsManager.isLoading)
                                ? (root.lyricsManager.statusText || qsTr("Поиск по онлайн-базам текстов и караоке..."))
                                : qsTr("Варианты трека не найдены в выбранной базе")
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            color: Theme.textSecondary
                        }
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 8
                            visible: !(root.lyricsManager && root.lyricsManager.isLoading) && !resultsList.count

                            ExpressiveButton {
                                visible: !!(root.lyricsManager && root.lyricsManager.activeSearchProvider !== "all")
                                variant: "filled"
                                text: qsTr("Искать во всех 6 базах")
                                iconName: "search"
                                onClicked: {
                                    var a = artistInput.text.trim();
                                    var t = titleInput.text.trim();
                                    if (root.lyricsManager && (a || t)) {
                                        root.lyricsManager.searchCustom(a, t, "all");
                                    }
                                }
                            }

                            ExpressiveButton {
                                variant: "tonal"
                                text: qsTr("К источникам")
                                iconName: "arrow_back"
                                onClicked: tabRow.currentTab = 0
                            }
                        }
                    }
                }
            }
        }
    }
}
