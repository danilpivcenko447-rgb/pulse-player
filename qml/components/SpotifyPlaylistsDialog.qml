import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "."

// Диалог импорта и синхронизации плейлистов из Spotify в Pulse
Popup {
    id: root

    property var playlistManager: null
    signal showToastRequested(string message)

    property int activeTab: 0 // 0: По ссылке (без аккаунта), 1: Мой аккаунт Spotify

    modal: true
    focus: true
    anchors.centerIn: parent
    width: Math.min(parent ? parent.width - 32 : 760, 760)
    height: Math.min(parent ? parent.height - 48 : 680, 680)
    padding: 0
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    dim: true

    Overlay.modal: Rectangle {
        color: Qt.rgba(0, 0, 0, 0.65)
        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
    }

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.94; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.15 }
        }
    }

    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(150); easing.type: Easing.InCubic }
            NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: Theme.duration(150); easing.type: Easing.InCubic }
        }
    }

    background: Rectangle {
        radius: Theme.radiusLarge
        color: Theme.isDark ? Qt.rgba(22/255, 22/255, 26/255, 0.97) : Qt.rgba(252/255, 252/255, 255/255, 0.98)
        border.width: 1
        border.color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.14) : Qt.rgba(0, 0, 0, 0.12)

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Theme.alpha("#1DB954", 0.04)
        }
    }

    Connections {
        target: SpotifyManager

        function onLoginSuccess() {
            SpotifyManager.fetchPlaylists();
        }

        function onPlaylistImportFinished(localPlaylistId, matchedCount, totalCount, playlistName) {
            if (root.playlistManager) {
                root.playlistManager.refreshPlaylists();
            }
            root.showToastRequested(qsTr("Импортирован «%1»: найдено %2 из %3 треков").arg(playlistName).arg(matchedCount).arg(totalCount));
        }

        function onPlaylistImportFailed(error) {
            root.showToastRequested(qsTr("Ошибка импорта: %1").arg(error));
        }

        function onPlaylistUrlLoaded(info) {
            root.showToastRequested(qsTr("Плейлист «%1» загружен (%2 треков)").arg(info.name || "").arg(info.trackCount || 0));
        }

        function onPlaylistUrlError(error) {
            root.showToastRequested(qsTr("Ошибка: %1").arg(error));
        }

        function onDownloadFinished(totalDownloaded, playlistName) {
            if (root.playlistManager) {
                root.playlistManager.refreshPlaylists();
            }
            root.showToastRequested(qsTr("Все %1 недостающих треков успешно скачаны в плейлист!").arg(totalDownloaded));
        }
    }

    contentItem: ColumnLayout {
        spacing: 0

        // ================== ШАПКА ДИАЛОГА ==================
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 70
            color: "transparent"

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 16
                spacing: 12

                // Иконка Spotify в зелёном круге
                Rectangle {
                    Layout.preferredWidth: 40
                    Layout.preferredHeight: 40
                    radius: 20
                    color: Qt.rgba(29/255, 185/255, 84/255, 0.18)

                    Icon {
                        anchors.centerIn: parent
                        name: "spotify"
                        size: 24
                        color: "#1DB954"
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: qsTr("Плейлисты Spotify")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeTitle
                        font.bold: true
                        color: Theme.textPrimary
                    }

                    Text {
                        text: root.activeTab === 0
                            ? qsTr("Импорт любого публичного плейлиста по ссылке без аккаунта и Client ID")
                            : (SpotifyManager.isConnected
                                ? qsTr("Синхронизация ваших личных плейлистов из профиля")
                                : qsTr("Авторизация через Spotify Developer API"))
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeCaption
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                    }
                }

                // Кнопка обновления плейлистов (для вкладки аккаунта)
                IconButton {
                    visible: root.activeTab === 1 && SpotifyManager.isConnected
                    iconName: "refresh"
                    iconSize: 20
                    tooltipText: qsTr("Обновить список")
                    enabled: !SpotifyManager.isLoadingPlaylists
                    onClicked: SpotifyManager.fetchPlaylists()
                }

                // Кнопка закрытия
                IconButton {
                    iconName: "close"
                    iconSize: 20
                    tooltipText: qsTr("Закрыть")
                    onClicked: root.close()
                }
            }

            Rectangle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                height: 1
                color: Theme.outlineVariant
                opacity: 0.5
            }
        }

        // ================== ПЕРЕКЛЮЧАТЕЛЬ ВКЛАДОК ==================
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 44
            color: Theme.alpha(Theme.surfaceContainerHigh, 0.45)

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                spacing: 8

                // Вкладка 0: По ссылке (без аккаунта)
                Rectangle {
                    Layout.fillHeight: true
                    Layout.preferredWidth: 220
                    radius: Theme.radiusSmall
                    color: root.activeTab === 0
                        ? (Theme.isDark ? Qt.rgba(255, 255, 255, 0.12) : Qt.rgba(0, 0, 0, 0.08))
                        : "transparent"

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 8

                        Icon {
                            name: "public"
                            size: 18
                            color: root.activeTab === 0 ? "#1DB954" : Theme.textSecondary
                        }

                        Text {
                            text: qsTr("По ссылке (без аккаунта)")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeBody
                            font.bold: root.activeTab === 0
                            color: root.activeTab === 0 ? Theme.textPrimary : Theme.textSecondary
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activeTab = 0
                    }
                }

                // Вкладка 1: Мой аккаунт Spotify
                Rectangle {
                    Layout.fillHeight: true
                    Layout.preferredWidth: 190
                    radius: Theme.radiusSmall
                    color: root.activeTab === 1
                        ? (Theme.isDark ? Qt.rgba(255, 255, 255, 0.12) : Qt.rgba(0, 0, 0, 0.08))
                        : "transparent"

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 8

                        Icon {
                            name: "person"
                            size: 18
                            color: root.activeTab === 1 ? "#1DB954" : Theme.textSecondary
                        }

                        Text {
                            text: qsTr("Мой аккаунт Spotify")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeBody
                            font.bold: root.activeTab === 1
                            color: root.activeTab === 1 ? Theme.textPrimary : Theme.textSecondary
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activeTab = 1
                    }
                }

                Item { Layout.fillWidth: true }
            }

            Rectangle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                height: 1
                color: Theme.outlineVariant
                opacity: 0.3
            }
        }

        // ================== СОДЕРЖИМОЕ ВКЛАДОК ==================
        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: root.activeTab

            // =========================================================
            // ВКЛАДКА 0: ИМПОРТ ПО ССЫЛКЕ (БЕЗ АККАУНТА И CLIENT ID)
            // =========================================================
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 12

                // Блок ввода ссылки
                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 20
                    Layout.rightMargin: 20
                    Layout.topMargin: 14
                    implicitHeight: 96
                    radius: Theme.radiusMedium
                    color: Theme.surfaceContainer
                    border.width: 1
                    border.color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.10) : Qt.rgba(0, 0, 0, 0.08)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8

                        Text {
                            text: qsTr("Ссылка на плейлист Spotify:")
                            font.pixelSize: Theme.fontSizeCaption
                            font.bold: true
                            color: Theme.textSecondary
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            // Поле ввода ссылки
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 38
                                radius: Theme.radiusSmall
                                color: Theme.surfaceContainerHighest
                                border.width: 1
                                border.color: urlInput.activeFocus ? "#1DB954" : Theme.outlineVariant

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 8
                                    spacing: 6

                                    Icon {
                                        name: "public"
                                        size: 18
                                        color: Theme.textTertiary
                                    }

                                    TextInput {
                                        id: urlInput
                                        Layout.fillWidth: true
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeBody
                                        color: Theme.textPrimary
                                        selectByMouse: true
                                        clip: true

                                        Text {
                                            anchors.fill: parent
                                            text: qsTr("https://open.spotify.com/playlist/...")
                                            font.pixelSize: Theme.fontSizeBody
                                            color: Theme.textTertiary
                                            visible: !urlInput.text && !urlInput.activeFocus
                                            verticalAlignment: Text.AlignVCenter
                                        }

                                        Keys.onReturnPressed: {
                                            if (urlInput.text.trim().length > 0) {
                                                SpotifyManager.fetchPlaylistFromUrl(urlInput.text.trim());
                                            }
                                        }
                                    }

                                    // Кнопка очистки
                                    IconButton {
                                        visible: urlInput.text !== ""
                                        iconName: "close"
                                        iconSize: 16
                                        implicitWidth: 26
                                        implicitHeight: 26
                                        onClicked: {
                                            urlInput.text = "";
                                            SpotifyManager.clearUrlPreview();
                                        }
                                    }

                                    // Кнопка вставки из буфера
                                    ExpressiveButton {
                                        variant: "tonal"
                                        iconName: "save"
                                        text: qsTr("Вставить")
                                        implicitHeight: 28
                                        onClicked: {
                                            var clip = SpotifyManager.getClipboardText();
                                            if (clip && clip.trim().length > 0) {
                                                urlInput.text = clip.trim();
                                                SpotifyManager.fetchPlaylistFromUrl(urlInput.text);
                                            } else {
                                                root.showToastRequested(qsTr("Буфер обмена пуст"));
                                            }
                                        }
                                    }
                                }
                            }

                            // Кнопка "Найти"
                            ExpressiveButton {
                                variant: "filled"
                                iconName: "explore"
                                text: qsTr("Найти")
                                implicitHeight: 38
                                enabled: urlInput.text.trim().length > 0 && !SpotifyManager.isLoadingUrl
                                onClicked: {
                                    SpotifyManager.fetchPlaylistFromUrl(urlInput.text.trim());
                                }
                            }
                        }
                    }
                }

                // Центральная область
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.leftMargin: 20
                    Layout.rightMargin: 20
                    Layout.bottomMargin: 14

                    // 1. Загрузка данных ссылки
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 12
                        visible: SpotifyManager.isLoadingUrl

                        BusyIndicator {
                            Layout.alignment: Qt.AlignHCenter
                            running: SpotifyManager.isLoadingUrl
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                        }

                        Text {
                            text: qsTr("Считывание треков и метаданных из Spotify...")
                            font.pixelSize: Theme.fontSizeBody
                            color: Theme.textSecondary
                        }
                    }

                    // 2. Начальное состояние (еще не ввели ссылку)
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 14
                        visible: !SpotifyManager.isLoadingUrl && (!SpotifyManager.urlPlaylistInfo || !SpotifyManager.urlPlaylistInfo.id)
                        width: Math.min(parent.width - 40, 480)

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 64
                            Layout.preferredHeight: 64
                            radius: 32
                            color: Qt.rgba(29/255, 185/255, 84/255, 0.15)

                            Icon {
                                anchors.centerIn: parent
                                name: "queue_music"
                                size: 36
                                color: "#1DB954"
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Импорт любого плейлиста Spotify")
                            font.pixelSize: Theme.fontSizeTitle
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Скопируйте ссылку на любой плейлист Spotify (ваш, друга или чарт) и нажмите «Вставить».\nPulse автоматически загрузит треки и найдёт их в вашей медиатеке.")
                            font.pixelSize: Theme.fontSizeBody
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }

                    // 3. Плейлист успешно найден и загружен!
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 10
                        visible: !SpotifyManager.isLoadingUrl && SpotifyManager.urlPlaylistInfo && !!SpotifyManager.urlPlaylistInfo.id

                        // Карточка плейлиста
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 96
                            radius: Theme.radiusMedium
                            color: Theme.surfaceContainerHigh
                            border.width: 1
                            border.color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.12) : Qt.rgba(0, 0, 0, 0.10)

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 14

                                // Обложка плейлиста
                                Rectangle {
                                    Layout.preferredWidth: 72
                                    Layout.preferredHeight: 72
                                    radius: Theme.radiusSmall
                                    color: Theme.surfaceContainerHighest
                                    clip: true

                                    Image {
                                        anchors.fill: parent
                                        source: SpotifyManager.urlPlaylistInfo.coverUrl || ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        visible: !!SpotifyManager.urlPlaylistInfo.coverUrl
                                    }

                                    Icon {
                                        anchors.centerIn: parent
                                        name: "queue"
                                        size: 32
                                        color: Theme.textTertiary
                                        visible: !SpotifyManager.urlPlaylistInfo.coverUrl
                                    }
                                }

                                // Название, автор и счетчики
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3

                                    Text {
                                        Layout.fillWidth: true
                                        text: SpotifyManager.urlPlaylistInfo.name || qsTr("Spotify Плейлист")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeBody + 2
                                        font.bold: true
                                        color: Theme.textPrimary
                                        elide: Text.ElideRight
                                    }

                                    RowLayout {
                                        spacing: 8

                                        Text {
                                            text: Theme.countLabel(SpotifyManager.urlPlaylistInfo.trackCount || 0, qsTr("трек"), qsTr("трека"), qsTr("треков"))
                                            font.pixelSize: Theme.fontSizeCaption
                                            color: Theme.textSecondary
                                        }

                                        Text {
                                            text: "•"
                                            font.pixelSize: Theme.fontSizeCaption
                                            color: Theme.textTertiary
                                            visible: !!SpotifyManager.urlPlaylistInfo.owner
                                        }

                                        Text {
                                            text: SpotifyManager.urlPlaylistInfo.owner || ""
                                            font.pixelSize: Theme.fontSizeCaption
                                            color: Theme.textSecondary
                                            visible: !!SpotifyManager.urlPlaylistInfo.owner
                                            elide: Text.ElideRight
                                        }
                                    }

                                    // Статистика наличия файлов
                                    RowLayout {
                                        spacing: 8
                                        Text {
                                            text: qsTr("Найдено на ПК: %1").arg(SpotifyManager.matchedTracksCount)
                                            font.pixelSize: Theme.fontSizeCaption
                                            font.bold: true
                                            color: "#1DB954"
                                        }
                                        Text {
                                            text: "•"
                                            color: Theme.textTertiary
                                            visible: SpotifyManager.missingTracksCount > 0
                                        }
                                        Text {
                                            text: qsTr("Отсутствует: %1").arg(SpotifyManager.missingTracksCount)
                                            font.pixelSize: Theme.fontSizeCaption
                                            font.bold: true
                                            color: Theme.accentDim
                                            visible: SpotifyManager.missingTracksCount > 0
                                        }
                                    }
                                }

                                // Кнопки действий: Скачать недостающие / Импортировать
                                ColumnLayout {
                                    spacing: 6
                                    Layout.alignment: Qt.AlignVCenter

                                    // Кнопка авто-загрузки недостающих треков
                                    ExpressiveButton {
                                        Layout.preferredHeight: 38
                                        variant: "filled"
                                        iconName: "download"
                                        text: SpotifyManager.isDownloading
                                            ? qsTr("Скачивание...")
                                            : qsTr("📥 Скачать недостающие (%1)").arg(SpotifyManager.missingTracksCount)
                                        visible: SpotifyManager.missingTracksCount > 0
                                        enabled: !SpotifyManager.isDownloading && !SpotifyManager.isImporting
                                        onClicked: {
                                            SpotifyManager.startDownloadMissingTracks();
                                        }
                                    }

                                    // Кнопка импорта найденных треков
                                    ExpressiveButton {
                                        Layout.preferredHeight: 34
                                        variant: SpotifyManager.missingTracksCount > 0 ? "tonal" : "filled"
                                        iconName: "queue"
                                        text: SpotifyManager.isImporting ? qsTr("Импорт...") : qsTr("Импортировать найденные (%1)").arg(SpotifyManager.matchedTracksCount)
                                        enabled: !SpotifyManager.isImporting && !SpotifyManager.isDownloading
                                        onClicked: {
                                            SpotifyManager.importPlaylistByUrl(urlInput.text.trim(), SpotifyManager.urlPlaylistInfo.name);
                                        }
                                    }
                                }
                            }
                        }

                        // Заголовок списка треков
                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                text: qsTr("Список треков (%1):").arg(SpotifyManager.urlPlaylistInfo.trackCount || 0)
                                font.pixelSize: Theme.fontSizeCaption
                                font.bold: true
                                color: Theme.textSecondary
                            }

                            Item { Layout.fillWidth: true }
                        }

                        // Список треков
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Theme.radiusMedium
                            color: Theme.surfaceContainerLow
                            border.width: 1
                            border.color: Theme.outlineVariant
                            clip: true

                            ListView {
                                id: previewTracksList
                                anchors.fill: parent
                                anchors.margins: 4
                                model: SpotifyManager.urlPlaylistInfo.tracks || []
                                spacing: 2
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds

                                ScrollBar.vertical: ScrollBar {
                                    active: previewTracksList.moving || hovered
                                }

                                delegate: Rectangle {
                                    width: previewTracksList.width
                                    height: 36
                                    radius: 6
                                    color: trackHoverArea.containsMouse
                                        ? (Theme.isDark ? Qt.rgba(255, 255, 255, 0.08) : Qt.rgba(0, 0, 0, 0.05))
                                        : "transparent"

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        spacing: 10

                                        Text {
                                            text: "" + (index + 1)
                                            font.pixelSize: Theme.fontSizeCaption
                                            color: Theme.textTertiary
                                            Layout.preferredWidth: 24
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.title || ""
                                            font.pixelSize: Theme.fontSizeBody
                                            color: Theme.textPrimary
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            text: modelData.artist || ""
                                            font.pixelSize: Theme.fontSizeCaption
                                            color: Theme.textSecondary
                                            Layout.maximumWidth: 200
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: trackHoverArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                    }
                                }
                            }
                        }
                    }
                }

                // Нижняя панель фонового скачивания треков
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 58
                    visible: SpotifyManager.isDownloading
                    color: Theme.alpha(Theme.surfaceContainerHighest, 0.9)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            BusyIndicator {
                                running: SpotifyManager.isDownloading
                                Layout.preferredWidth: 20
                                Layout.preferredHeight: 20
                            }

                            Text {
                                Layout.fillWidth: true
                                text: SpotifyManager.downloadStatus
                                font.pixelSize: Theme.fontSizeCaption
                                font.bold: true
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                            }

                            Text {
                                text: Math.round(SpotifyManager.downloadProgress * 100) + "%"
                                font.pixelSize: Theme.fontSizeCaption
                                font.bold: true
                                color: "#1DB954"
                            }

                            ExpressiveButton {
                                variant: "tonal"
                                text: qsTr("Отмена")
                                implicitHeight: 28
                                onClicked: SpotifyManager.cancelDownload()
                            }
                        }

                        ProgressBar {
                            Layout.fillWidth: true
                            from: 0.0
                            to: 1.0
                            value: SpotifyManager.downloadProgress
                        }
                    }

                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 1
                        color: Theme.outlineVariant
                        opacity: 0.3
                    }
                }

                // Нижняя панель статуса импорта
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 48
                    visible: !SpotifyManager.isDownloading && (SpotifyManager.isImporting || SpotifyManager.importStatus !== "")
                    color: Theme.alpha(Theme.surfaceContainerHighest, 0.7)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        spacing: 12

                        BusyIndicator {
                            running: SpotifyManager.isImporting
                            visible: SpotifyManager.isImporting
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                        }

                        Text {
                            Layout.fillWidth: true
                            text: SpotifyManager.importStatus || SpotifyManager.statusMessage
                            font.pixelSize: Theme.fontSizeCaption
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                        }
                    }

                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 1
                        color: Theme.outlineVariant
                        opacity: 0.3
                    }
                }
            }

            // =========================================================
            // ВКЛАДКА 1: МОЙ АККАУНТ SPOTIFY
            // =========================================================
            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: SpotifyManager.isConnected ? 1 : 0

                // ----- СОСТОЯНИЕ 0: НЕ ПОДКЛЮЧЕНО -----
                Flickable {
                    id: unauthFlick
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: unauthCol.implicitHeight + 32
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    ScrollBar.vertical: ScrollBar { active: unauthFlick.moving || hovered }

                    ColumnLayout {
                        id: unauthCol
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: 20
                        spacing: 16
                        width: Math.min(parent.width - 64, 520)

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 64
                            Layout.preferredHeight: 64
                            radius: 32
                            color: Qt.rgba(29/255, 185/255, 84/255, 0.15)

                            Icon {
                                anchors.centerIn: parent
                                name: "spotify"
                                size: 38
                                color: "#1DB954"
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Подключение к Spotify")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeTitle
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Для синхронизации плейлистов требуется Client ID из личного кабинета Spotify Developer (создаётся бесплатно за 1 минуту).")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeBody
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        // Карточка-помощник с инструкцией
                        Card {
                            Layout.fillWidth: true
                            level: "container"

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 12

                                Text {
                                    text: qsTr("Как получить Client ID:")
                                    font.bold: true
                                    font.pixelSize: Theme.fontSizeCaption
                                    color: Theme.textPrimary
                                }

                                RowLayout {
                                    spacing: 8
                                    Text {
                                        text: "1."
                                        font.bold: true
                                        color: "#1DB954"
                                    }
                                    Text {
                                        text: qsTr("Нажмите кнопку и создайте приложение (App):")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                    }
                                    ExpressiveButton {
                                        variant: "tonal"
                                        iconName: "explore"
                                        text: qsTr("Открыть Spotify Dashboard")
                                        onClicked: Qt.openUrlExternally("https://developer.spotify.com/dashboard")
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        text: "2."
                                        font.bold: true
                                        color: "#1DB954"
                                    }
                                    Text {
                                        text: qsTr("В поле Redirect URIs обязательно укажите:")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                    }
                                }

                                // Плашка с Redirect URI и кнопкой копирования
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 38
                                    radius: Theme.radiusSmall
                                    color: Theme.surfaceContainerHighest
                                    border.width: 1
                                    border.color: Theme.outlineVariant

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 6
                                        spacing: 8

                                        Text {
                                            Layout.fillWidth: true
                                            text: SpotifyManager.redirectUri
                                            font.family: "Consolas, monospace"
                                            font.pixelSize: 12
                                            color: Theme.textPrimary
                                            elide: Text.ElideRight
                                        }

                                        ExpressiveButton {
                                            variant: "text"
                                            iconName: "save"
                                            text: qsTr("Скопировать")
                                            onClicked: {
                                                SpotifyManager.copyToClipboard(SpotifyManager.redirectUri);
                                                root.showToastRequested(qsTr("Redirect URI скопирован!"));
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    spacing: 8
                                    Text {
                                        text: "3."
                                        font.bold: true
                                        color: "#1DB954"
                                    }
                                    Text {
                                        text: qsTr("Скопируйте Client ID из настроек приложения и вставьте ниже:")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                    }
                                }

                                // Поле ввода Client ID
                                TextField {
                                    id: dialogClientIdField
                                    Layout.fillWidth: true
                                    text: SpotifyManager.clientId
                                    font.pixelSize: Theme.fontSizeCaption
                                    color: Theme.textPrimary
                                    placeholderText: qsTr("Вставьте Client ID (например, 23c683cba639...)")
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
                                    onTextChanged: {
                                        SpotifyManager.clientId = text.trim();
                                    }
                                }

                                RowLayout {
                                    spacing: 8
                                    Text {
                                        text: "4."
                                        font.bold: true
                                        color: "#FFB300"
                                    }
                                    Text {
                                        text: qsTr("В Spotify Dashboard откройте приложение → User Management и добавьте email аккаунта.")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }

                        // Статус авторизации
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            visible: SpotifyManager.isAuthenticating
                            spacing: 10

                            BusyIndicator {
                                running: SpotifyManager.isAuthenticating
                                Layout.preferredWidth: 24
                                Layout.preferredHeight: 24
                            }

                            Text {
                                text: SpotifyManager.statusMessage || qsTr("Ожидание подтверждения входа в браузере...")
                                font.pixelSize: Theme.fontSizeCaption
                                color: Theme.primary
                            }
                        }

                        // Кнопка входа
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 12

                            ExpressiveButton {
                                Layout.preferredWidth: 240
                                Layout.preferredHeight: 46
                                variant: "filled"
                                iconName: "spotify"
                                text: SpotifyManager.isAuthenticating ? qsTr("Открыть в браузере повторно") : qsTr("Войти через Spotify")
                                enabled: SpotifyManager.clientId.length > 5
                                onClicked: {
                                    if (SpotifyManager.clientId.trim().length < 10) {
                                        root.showToastRequested(qsTr("Сначала введите корректный Client ID из Spotify"));
                                        return;
                                    }
                                    SpotifyManager.startLogin();
                                }
                            }

                            ExpressiveButton {
                                variant: "tonal"
                                iconName: "close"
                                text: qsTr("Отмена")
                                visible: SpotifyManager.isAuthenticating
                                onClicked: SpotifyManager.cancelLogin()
                            }
                        }
                    }
                }

                // ----- СОСТОЯНИЕ 1: ПОДКЛЮЧЕНО -----
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 0

                        // Полоса профиля пользователя
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 52
                            color: Theme.alpha(Theme.surfaceContainerHigh, 0.5)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 20
                                anchors.rightMargin: 20
                                spacing: 12

                                // Аватарка
                                Rectangle {
                                    Layout.preferredWidth: 34
                                    Layout.preferredHeight: 34
                                    radius: 17
                                    color: Theme.surfaceContainerHighest
                                    clip: true

                                    Image {
                                        anchors.fill: parent
                                        source: SpotifyManager.userAvatar
                                        fillMode: Image.PreserveAspectCrop
                                        visible: SpotifyManager.userAvatar !== ""
                                    }

                                    Icon {
                                        anchors.centerIn: parent
                                        name: "person"
                                        size: 20
                                        color: Theme.textTertiary
                                        visible: SpotifyManager.userAvatar === ""
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    RowLayout {
                                        spacing: 8
                                        Text {
                                            text: SpotifyManager.userName || qsTr("Пользователь Spotify")
                                            font.bold: true
                                            font.pixelSize: Theme.fontSizeBody
                                            color: Theme.textPrimary
                                        }

                                        // Бейдж Premium
                                        Rectangle {
                                            radius: 4
                                            color: SpotifyManager.isPremium ? Qt.rgba(29/255, 185/255, 84/255, 0.2) : Qt.rgba(1, 1, 1, 0.1)
                                            implicitWidth: premiumText.implicitWidth + 10
                                            implicitHeight: 18

                                            Text {
                                                id: premiumText
                                                anchors.centerIn: parent
                                                text: SpotifyManager.isPremium ? "PREMIUM" : "FREE"
                                                font.pixelSize: 10
                                                font.bold: true
                                                color: SpotifyManager.isPremium ? "#1DB954" : Theme.textTertiary
                                            }
                                        }
                                    }

                                    Text {
                                        text: SpotifyManager.userEmail
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                        visible: SpotifyManager.userEmail !== ""
                                    }
                                }

                                Text {
                                    text: Theme.countLabel(SpotifyManager.playlists.length, qsTr("плейлист"), qsTr("плейлиста"), qsTr("плейлистов"))
                                    font.pixelSize: Theme.fontSizeCaption
                                    color: Theme.textTertiary
                                }
                            }

                            Rectangle {
                                anchors.bottom: parent.bottom
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 1
                                color: Theme.outlineVariant
                                opacity: 0.3
                            }
                        }

                        // Индикатор загрузки плейлистов
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: SpotifyManager.isLoadingPlaylists

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 12

                                BusyIndicator {
                                    Layout.alignment: Qt.AlignHCenter
                                    running: SpotifyManager.isLoadingPlaylists
                                }

                                Text {
                                    text: qsTr("Загрузка ваших плейлистов из Spotify...")
                                    font.pixelSize: Theme.fontSizeBody
                                    color: Theme.textSecondary
                                }
                            }
                        }

                        // Список плейлистов
                        ListView {
                            id: spotifyListView
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: !SpotifyManager.isLoadingPlaylists
                            clip: true
                            spacing: 8
                            model: SpotifyManager.playlists
                            boundsBehavior: Flickable.StopAtBounds

                            ScrollBar.vertical: ScrollBar {
                                active: spotifyListView.moving || hovered
                            }

                            // Пустое состояние
                            EmptyState {
                                anchors.centerIn: parent
                                visible: !SpotifyManager.isLoadingPlaylists && (!SpotifyManager.playlists || SpotifyManager.playlists.length === 0)
                                iconName: "queue_music"
                                title: qsTr("Плейлисты не найдены")
                                subtitle: qsTr("В вашем аккаунте Spotify пока нет созданных плейлистов или нажмите кнопку обновления выше.")
                            }

                            delegate: Card {
                                id: playlistCard
                                width: spotifyListView.width - 32
                                anchors.horizontalCenter: parent.horizontalCenter
                                implicitHeight: 74
                                level: "container"
                                interactive: true

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 14

                                    // Обложка плейлиста Spotify
                                    Rectangle {
                                        Layout.preferredWidth: 54
                                        Layout.preferredHeight: 54
                                        radius: Theme.radiusSmall
                                        color: Theme.surfaceContainerHighest
                                        clip: true

                                        Image {
                                            anchors.fill: parent
                                            source: modelData.coverUrl || ""
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            cache: true
                                            visible: !!modelData.coverUrl
                                        }

                                        Icon {
                                            anchors.centerIn: parent
                                            name: "queue"
                                            size: 26
                                            color: Theme.textTertiary
                                            visible: !modelData.coverUrl
                                        }
                                    }

                                    // Название и описание
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 3

                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.name || qsTr("Без названия")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontSizeBody
                                            font.bold: true
                                            color: Theme.textPrimary
                                            elide: Text.ElideRight
                                        }

                                        RowLayout {
                                            spacing: 8

                                            Text {
                                                text: Theme.countLabel(modelData.totalTracks || 0, qsTr("трек"), qsTr("трека"), qsTr("треков"))
                                                font.pixelSize: Theme.fontSizeCaption
                                                color: Theme.textSecondary
                                            }

                                            Text {
                                                text: "•"
                                                font.pixelSize: Theme.fontSizeCaption
                                                color: Theme.textTertiary
                                                visible: !!modelData.owner
                                            }

                                            Text {
                                                text: modelData.owner || ""
                                                font.pixelSize: Theme.fontSizeCaption
                                                color: Theme.textTertiary
                                                visible: !!modelData.owner
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    // Кнопка "Открыть в Spotify"
                                    IconButton {
                                        iconName: "explore"
                                        iconSize: 18
                                        tooltipText: qsTr("Открыть в Spotify")
                                        visible: !!modelData.externalUrl
                                        onClicked: SpotifyManager.openSpotifyUrl(modelData.externalUrl)
                                    }

                                    // Кнопка "Импортировать в Pulse"
                                    ExpressiveButton {
                                        variant: "tonal"
                                        iconName: "download"
                                        text: qsTr("Импорт")
                                        enabled: !SpotifyManager.isImporting
                                        onClicked: {
                                            SpotifyManager.importPlaylist(modelData.id, modelData.name);
                                        }
                                    }
                                }
                            }
                        }

                        // Нижняя панель со статусом импорта
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 52
                            visible: SpotifyManager.isImporting || SpotifyManager.importStatus !== ""
                            color: Theme.alpha(Theme.surfaceContainerHighest, 0.7)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 20
                                anchors.rightMargin: 20
                                spacing: 12

                                BusyIndicator {
                                    running: SpotifyManager.isImporting
                                    visible: SpotifyManager.isImporting
                                    Layout.preferredWidth: 20
                                    Layout.preferredHeight: 20
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: SpotifyManager.importStatus || SpotifyManager.statusMessage
                                    font.pixelSize: Theme.fontSizeCaption
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 1
                                color: Theme.outlineVariant
                                opacity: 0.3
                            }
                        }
                    }
                }
            }
        }
    }
}
