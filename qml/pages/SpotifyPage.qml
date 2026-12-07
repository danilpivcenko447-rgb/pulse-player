import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    property var playlistManager: null

    signal showToastRequested(string message)
    signal tabChangedByUser(int tab)
    signal openNowPlayingRequested()

    property int activeTab: 0 // 0: Поиск и плейлисты, 1: Любимые, 2: Рекомендации, 3: Чарты, 4: Мой аккаунт
    property string searchFilter: "all" // "all", "tracks", "albums", "playlists"

    function hasOpenPopup() {
        if (root.isSelectArtistDialogOpen) return true;
        if (deleteSingleTrackDialog && deleteSingleTrackDialog.opened) return true;
        if (spotifyTrackMenu && spotifyTrackMenu.opened) return true;
        if (SpotifyManager.urlPlaylistInfo && !!SpotifyManager.urlPlaylistInfo.id) return true;
        return false;
    }

    function closeTopPopup() {
        if (root.isSelectArtistDialogOpen) {
            root.closeSelectArtistDialog();
            return true;
        }
        if (deleteSingleTrackDialog && deleteSingleTrackDialog.opened) {
            deleteSingleTrackDialog.close();
            return true;
        }
        if (spotifyTrackMenu && spotifyTrackMenu.opened) {
            spotifyTrackMenu.close();
            return true;
        }
        if (SpotifyManager.urlPlaylistInfo && !!SpotifyManager.urlPlaylistInfo.id) {
            SpotifyManager.clearUrlPreview();
            return true;
        }
        return false;
    }

    function getTrackArtists(track) {
        if (!track) return [];
        if (track.artists && Array.isArray(track.artists) && track.artists.length > 0) {
            return track.artists;
        }
        return root.splitArtists(track.artist || "");
    }

    function splitArtists(artistStr) {
        if (!artistStr) return [];
        var str = ("" + artistStr).trim();
        if (!str) return [];

        var placeholder = "___COMMA___";
        var protectedStr = str.replace(/Tyler,\s*The Creator/gi, "Tyler" + placeholder + " The Creator");

        var clean = protectedStr.replace(/\s+(feat\.?|ft\.?)\s+/gi, ", ")
                                .replace(/\s+&\s+/g, ", ")
                                .replace(/\s*\/\s*/g, ", ");
        var parts = clean.split(",");
        var result = [];
        var seen = {};
        for (var i = 0; i < parts.length; ++i) {
            var a = parts[i].replace(new RegExp(placeholder, "g"), ",").trim();
            if (a.length > 0 && !seen[a.toLowerCase()]) {
                seen[a.toLowerCase()] = true;
                result.push(a);
            }
        }
        return result;
    }

    function openArtistSearch(artistName) {
        if (!artistName) return;
        root.activeTab = 0;
        root.searchFilter = "all";
        searchInput.text = artistName;
        SpotifyManager.clearUrlPreview();
        SpotifyManager.searchSpotify(artistName);
    }

    // Открытие альбома из дискографии артиста прямо внутри вкладки Spotify
    function openDiscographyAlbum(albumTitle, artistName, coverUrl, deezerAlbumId) {
        if (!albumTitle) return;
        root.activeTab = 0;
        root.searchFilter = "all";
        searchInput.text = artistName ? (artistName + " - " + albumTitle) : albumTitle;
        SpotifyManager.openAlbumBySearch(albumTitle, artistName || "", coverUrl || "", Number(deezerAlbumId || 0));
    }



    Connections {
        target: SpotifyManager

        function onLoginSuccess() {
            SpotifyManager.fetchPlaylists();
            SpotifyManager.fetchRecommendations();
            SpotifyManager.fetchLikedSongs();
            root.showToastRequested(qsTr("Вы успешно вошли в аккаунт Spotify!"));
        }

        function onLoginFailed(error) {
            root.showToastRequested(qsTr("Ошибка входа: %1").arg(error));
        }

        function onPlaylistImportFinished(localPlaylistId, matchedCount, totalCount, playlistName) {
            if (root.playlistManager) {
                root.playlistManager.refreshPlaylists();
            }
            root.showToastRequested(qsTr("Импортирован «%1»: найдено %2 из %3 треков").arg(playlistName).arg(matchedCount).arg(totalCount));
        }

        function onPlaylistImportFailed(error) {
            root.showToastRequested(qsTr("Ошибка: %1").arg(error));
        }

        function onPlaylistUrlLoaded(info) {
            root.showToastRequested(qsTr("«%1» загружен (%2 треков)").arg(info.name || "").arg(info.trackCount || 0));
        }

        function onPlaylistUrlError(error) {
            root.showToastRequested(qsTr("Ошибка: %1").arg(error));
        }

        function onDownloadFinished(totalDownloaded, playlistName) {
            if (root.playlistManager) {
                root.playlistManager.refreshPlaylists();
            }
            root.showToastRequested(qsTr("Все %1 недостающих треков скачаны в плейлист!").arg(totalDownloaded));
        }
    }

    Component.onCompleted: {
        if (SpotifyManager.isConnected) {
            SpotifyManager.fetchRecommendations();
            SpotifyManager.fetchLikedSongs();
        }
    }

    onActiveTabChanged: {
        root.tabChangedByUser(root.activeTab);
        if (activeTab === 1 && SpotifyManager.isConnected && SpotifyManager.likedTracks.length === 0 && !SpotifyManager.isLoadingUrl) {
            SpotifyManager.fetchLikedSongs();
        } else if (activeTab === 2 && SpotifyManager.recommendedAlbums.length === 0 && !SpotifyManager.isLoadingRecommendations) {
            SpotifyManager.fetchRecommendations();
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.pagePadding
        anchors.rightMargin: Theme.pagePadding
        anchors.topMargin: 24
        anchors.bottomMargin: 0
        spacing: 12

        // ================== ШАПКА SPOTIFY (БЕЗ РАМКИ-ПЛАШКИ) ==================
        Item {
            Layout.fillWidth: true
            implicitHeight: 64

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 12

                // Зеленая иконка Spotify
                Rectangle {
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 38
                    radius: 19
                    color: Qt.rgba(29/255, 185/255, 84/255, 0.20)
                    border.width: 1
                    border.color: Qt.rgba(29/255, 185/255, 84/255, 0.40)

                    Icon {
                        anchors.centerIn: parent
                        name: "spotify"
                        size: 22
                        color: "#1DB954"
                    }
                }

                // Заголовок и статус подключения
                RowLayout {
                    spacing: 8
                    Layout.alignment: Qt.AlignVCenter

                    Text {
                        text: qsTr("Spotify")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeTitle
                        font.bold: true
                        color: Theme.textPrimary
                    }

                    Rectangle {
                        implicitWidth: connBadgeRow.implicitWidth + 14
                        implicitHeight: 22
                        radius: Theme.radiusPill
                        color: SpotifyManager.isConnected
                            ? Qt.rgba(29/255, 185/255, 84/255, 0.16)
                            : Qt.rgba(255, 255, 255, 0.08)
                        border.width: 1
                        border.color: SpotifyManager.isConnected
                            ? Qt.rgba(29/255, 185/255, 84/255, 0.35)
                            : Qt.rgba(255, 255, 255, 0.12)

                        RowLayout {
                            id: connBadgeRow
                            anchors.centerIn: parent
                            spacing: 5
                            Rectangle {
                                implicitWidth: 6
                                implicitHeight: 6
                                radius: 3
                                color: SpotifyManager.isConnected ? "#1DB954" : Theme.textTertiary
                            }
                            Text {
                                text: SpotifyManager.isConnected
                                    ? (SpotifyManager.userName.length > 0 ? SpotifyManager.userName : qsTr("Онлайн"))
                                    : qsTr("Гость")
                                font.pixelSize: 10
                                font.bold: true
                                color: SpotifyManager.isConnected ? "#1DB954" : Theme.textTertiary
                            }
                        }
                    }
                }

                // Разделитель, отталкивающий вкладки вправо
                Item { Layout.fillWidth: true }

                // Переключатель вкладок с плавной скользящей пилюлей (как в боковом меню)
                Item {
                    id: tabsContainer
                    implicitWidth: tabsRow.implicitWidth
                    implicitHeight: 34
                    Layout.preferredWidth: tabsRow.implicitWidth
                    Layout.preferredHeight: 34
                    Layout.alignment: Qt.AlignRight | Qt.AlignVCenter

                    function updatePill() {
                        var it = tabRepeater.itemAt(root.activeTab);
                        if (it && it.width > 0) {
                            slidingTabPill.targetX = it.x;
                            slidingTabPill.targetW = it.width;
                        }
                    }

                    Connections {
                        target: root
                        function onActiveTabChanged() {
                            tabsContainer.updatePill();
                        }
                    }

                    Component.onCompleted: Qt.callLater(tabsContainer.updatePill)

                    // Жидкостекольная скользящая пилюля активной вкладки (как в боковом меню)
                    Rectangle {
                        id: slidingTabPill
                        z: 0
                        height: 32
                        radius: Theme.radiusPill
                        y: 1

                        property real targetX: 0
                        property real targetW: 60

                        x: targetX
                        width: targetW

                        Behavior on x {
                            NumberAnimation {
                                duration: Theme.animNormal
                                easing.type: Easing.OutCubic
                            }
                        }
                        Behavior on width {
                            NumberAnimation {
                                duration: Theme.animNormal
                                easing.type: Easing.OutCubic
                            }
                        }

                        // Чистое нейтральное жидкое стекло с акцентным спотифайным оттенком
                        color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.14) : Qt.rgba(255, 255, 255, 0.65)
                        border.width: 1
                        border.color: Theme.isDark ? Qt.rgba(29, 185, 84, 0.50) : Qt.rgba(29, 185, 84, 0.70)

                        // Нежная зеленоватая внутренняя подсветка
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: Qt.rgba(29/255, 185/255, 84/255, 0.12)
                        }

                        // Тонкий внутренний ободок рассеянного света
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 1
                            radius: Math.max(0, parent.radius - 1)
                            color: "transparent"
                            border.width: 1
                            border.color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.18) : Qt.rgba(255, 255, 255, 0.45)
                        }

                        // Верхний стеклянный блик (Gloss) по плавному контуру капсулы
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 1
                            radius: Math.max(0, parent.radius - 1)
                            color: "transparent"
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Qt.rgba(255, 255, 255, Theme.isDark ? 0.32 : 0.60) }
                                GradientStop { position: 0.45; color: "transparent" }
                                GradientStop { position: 1.0; color: "transparent" }
                            }
                        }
                    }

                    Row {
                        id: tabsRow
                        spacing: 4
                        anchors.verticalCenter: parent.verticalCenter

                        Repeater {
                            id: tabRepeater
                            model: [
                                { name: qsTr("Поиск"), icon: "search", index: 0 },
                                { name: qsTr("Любимые"), icon: "favorite", index: 1 },
                                { name: qsTr("Рекомендации"), icon: "auto_awesome", index: 2 },
                                { name: qsTr("Чарты"), icon: "explore", index: 3 },
                                { name: qsTr("Мой аккаунт"), icon: "person", index: 4 }
                            ]

                            delegate: Item {
                                id: tabItem
                                width: tabContentRow.implicitWidth + 24
                                height: 34

                                onXChanged: {
                                    if (root.activeTab === modelData.index) tabsContainer.updatePill();
                                }
                                onWidthChanged: {
                                    if (root.activeTab === modelData.index) tabsContainer.updatePill();
                                }
                                Component.onCompleted: {
                                    if (root.activeTab === modelData.index) tabsContainer.updatePill();
                                }

                                scale: tabMouse.pressed ? 0.96 : (tabMouse.containsMouse && root.activeTab !== modelData.index ? 1.02 : 1.0)
                                Behavior on scale { NumberAnimation { duration: Theme.duration(120); easing.type: Easing.OutQuad } }

                                // Фон при наведении
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 1
                                    radius: Theme.radiusPill
                                    color: tabMouse.containsMouse && root.activeTab !== modelData.index
                                        ? Theme.alpha(Theme.surfaceContainerHighest, 0.55)
                                        : "transparent"
                                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                }

                                RowLayout {
                                    id: tabContentRow
                                    anchors.centerIn: parent
                                    spacing: 6

                                    Icon {
                                        name: modelData.icon
                                        size: 14
                                        color: root.activeTab === modelData.index ? "#1DB954" : Theme.textSecondary
                                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                    }

                                    Text {
                                        text: modelData.name
                                        font.pixelSize: Theme.fontSizeCaption
                                        font.bold: root.activeTab === modelData.index
                                        color: root.activeTab === modelData.index ? Theme.textPrimary : Theme.textSecondary
                                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                    }
                                }

                                MouseArea {
                                    id: tabMouse
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    hoverEnabled: true
                                    Accessible.role: Accessible.Button
                                    Accessible.name: modelData.name
                                    Accessible.onPressAction: {
                                        if (root.activeTab !== modelData.index) {
                                            root.activeTab = modelData.index;
                                        }
                                    }
                                    onClicked: {
                                        if (root.activeTab !== modelData.index) {
                                            root.activeTab = modelData.index;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ================== СОДЕРЖИМОЕ ВКЛАДОК ==================
        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: root.activeTab

            // =========================================================
            // ВКЛАДКА 0: ПОИСК ПО SPOTIFY И ИНСПЕКТОР ПЛЕЙЛИСТОВ
            // =========================================================
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 12

                // Единая умная строка поиска (по названию или по ссылке)
                GlassSurface {
                    Layout.fillWidth: true
                    implicitHeight: 64
                    surfaceColor: Theme.surfaceContainer
                    radius: Theme.radiusCard
                    visible: !(SpotifyManager.urlPlaylistInfo && !!SpotifyManager.urlPlaylistInfo.id)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        spacing: 10

                        // Поле ввода (единое стекло без непрозрачной рамки)
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42
                            radius: Theme.radiusMedium
                            color: Theme.liquidGlass ? Theme.glassButtonTint : Theme.surfaceContainerHighest
                            border.width: searchInput.activeFocus ? 1 : 0
                            border.color: searchInput.activeFocus ? Theme.spotifyGreen : "transparent"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 8

                                Icon {
                                    name: "search"
                                    size: 18
                                    color: searchInput.activeFocus ? "#1DB954" : Theme.textTertiary
                                }

                                TextInput {
                                    id: searchInput
                                    Layout.fillWidth: true
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeBody
                                    color: Theme.textPrimary
                                    selectByMouse: true
                                    clip: true

                                    Text {
                                        anchors.fill: parent
                                        text: qsTr("Искать трек, альбом, исполнителя или вставить ссылку Spotify...")
                                        font.pixelSize: Theme.fontSizeBody
                                        color: Theme.textTertiary
                                        visible: !searchInput.text && !searchInput.activeFocus
                                        verticalAlignment: Text.AlignVCenter
                                    }

                                    Timer {
                                        id: searchDebounceTimer
                                        interval: 420
                                        repeat: false
                                        onTriggered: {
                                            var q = searchInput.text.trim();
                                            if (q.length >= 2 && q.indexOf("http") !== 0 && q.indexOf("spotify:") !== 0) {
                                                SpotifyManager.clearUrlPreview();
                                                SpotifyManager.searchSpotify(q);
                                            }
                                        }
                                    }

                                    onTextEdited: {
                                        var q = searchInput.text.trim();
                                        if (q.length >= 2) {
                                            searchDebounceTimer.restart();
                                        } else if (q.length === 0) {
                                            searchDebounceTimer.stop();
                                            SpotifyManager.clearUrlPreview();
                                            SpotifyManager.searchSpotify("");
                                        }
                                    }

                                    Keys.onReturnPressed: {
                                        searchDebounceTimer.stop();
                                        if (searchInput.text.trim().length > 0) {
                                            var query = searchInput.text.trim();
                                            if (query.indexOf("http") === 0 || query.indexOf("spotify:") === 0) {
                                                SpotifyManager.fetchPlaylistFromUrl(query);
                                            } else {
                                                SpotifyManager.clearUrlPreview();
                                                SpotifyManager.searchSpotify(query);
                                            }
                                        }
                                    }
                                }

                                // Кнопка очистки
                                IconButton {
                                    visible: searchInput.text !== ""
                                    iconName: "close"
                                    iconSize: 16
                                    implicitWidth: 28
                                    implicitHeight: 28
                                    onClicked: {
                                        searchDebounceTimer.stop();
                                        searchInput.text = "";
                                        SpotifyManager.clearUrlPreview();
                                        SpotifyManager.searchSpotify("");
                                    }
                                }

                                // Кнопка быстрой вставки из буфера
                                ExpressiveButton {
                                    variant: "tonal"
                                    iconName: "save"
                                    text: qsTr("Вставить")
                                    implicitHeight: 30
                                    onClicked: {
                                        var clip = SpotifyManager.getClipboardText();
                                        if (clip && clip.trim().length > 0) {
                                            searchInput.text = clip.trim();
                                            if (searchInput.text.indexOf("http") === 0 || searchInput.text.indexOf("spotify:") === 0) {
                                                SpotifyManager.fetchPlaylistFromUrl(searchInput.text);
                                            } else {
                                                SpotifyManager.clearUrlPreview();
                                                SpotifyManager.searchSpotify(searchInput.text);
                                            }
                                        } else {
                                            root.showToastRequested(qsTr("Буфер обмена пуст"));
                                        }
                                    }
                                }
                            }
                        }

                        // Кнопка поиска
                        ExpressiveButton {
                            variant: "filled"
                            iconName: "search"
                            text: qsTr("Найти")
                            implicitHeight: 42
                            enabled: searchInput.text.trim().length > 0 && !SpotifyManager.isSearching && !SpotifyManager.isLoadingUrl
                            onClicked: {
                                searchDebounceTimer.stop();
                                var query = searchInput.text.trim();
                                if (query.indexOf("http") === 0 || query.indexOf("spotify:") === 0) {
                                    SpotifyManager.fetchPlaylistFromUrl(query);
                                } else {
                                    SpotifyManager.clearUrlPreview();
                                    SpotifyManager.searchSpotify(query);
                                }
                            }
                        }
                    }
                }

                // Индикатор фоновой загрузки (поиск или загрузка по ссылке)
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 120
                    visible: SpotifyManager.isSearching || SpotifyManager.isLoadingUrl

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 12

                        BusyIndicator {
                            Layout.alignment: Qt.AlignHCenter
                            running: SpotifyManager.isSearching || SpotifyManager.isLoadingUrl
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                        }

                        Text {
                            text: SpotifyManager.isSearching
                                ? qsTr("Поиск в Spotify...")
                                : qsTr("Считывание треков и обложки из Spotify...")
                            font.pixelSize: Theme.fontSizeBody
                            color: Theme.textSecondary
                        }
                    }
                }

                // Индикатор скачивания треков
                GlassSurface {
                    Layout.fillWidth: true
                    implicitHeight: 54
                    surfaceColor: Qt.rgba(29/255, 185/255, 84/255, 0.12)
                    radius: Theme.radiusCard
                    visible: SpotifyManager.isDownloading

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        spacing: 12

                        BusyIndicator {
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            running: SpotifyManager.isDownloading
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: SpotifyManager.downloadStatus
                                    font.pixelSize: Theme.fontSizeBody
                                    font.bold: true
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: Math.round(SpotifyManager.downloadProgress * 100) + "%"
                                    font.pixelSize: Theme.fontSizeCaption
                                    font.bold: true
                                    color: "#1DB954"
                                }
                            }

                            ProgressBar {
                                Layout.fillWidth: true
                                from: 0.0
                                to: 1.0
                                value: SpotifyManager.downloadProgress
                            }
                        }

                        ExpressiveButton {
                            variant: "tonal"
                            text: qsTr("Отмена")
                            implicitHeight: 30
                            onClicked: SpotifyManager.cancelDownload()
                        }
                    }
                }

                // Индикатор онлайн-подключения и извлечения потока
                GlassSurface {
                    Layout.fillWidth: true
                    implicitHeight: 46
                    surfaceColor: Qt.rgba(52/255, 152/255, 219/255, 0.16)
                    radius: Theme.radiusCard
                    visible: SpotifyManager.isResolvingStream

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        spacing: 12

                        BusyIndicator {
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            running: SpotifyManager.isResolvingStream
                        }

                        Text {
                            text: qsTr("Подключение онлайн-потока и подтягивание текста: %1...").arg(SpotifyManager.resolvingTrackTitle)
                            font.pixelSize: Theme.fontSizeCaption
                            font.bold: true
                            color: Theme.textPrimary
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                    }
                }

                // -------------------------------------------------------------
                // СЦЕНАРИЙ А: ОТКРЫТ ПЛЕЙЛИСТ ИЛИ АЛЬБОМ (Инспектор треков)
                // -------------------------------------------------------------
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    visible: !SpotifyManager.isLoadingUrl && SpotifyManager.urlPlaylistInfo && !!SpotifyManager.urlPlaylistInfo.id

                    // Заголовок открытого альбома / плейлиста (без рамки-плашки)
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 96

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 14

                            // Кнопка назад к результатам поиска
                            IconButton {
                                iconName: "arrow_back"
                                iconSize: 20
                                tooltipText: qsTr("Вернуться к поиску")
                                onClicked: SpotifyManager.clearUrlPreview()
                            }

                            // Обложка
                            Rectangle {
                                Layout.preferredWidth: 72
                                Layout.preferredHeight: 72
                                radius: Theme.radiusMedium
                                color: Theme.surfaceContainerHighest
                                clip: true

                                RoundedImage {
                                    anchors.fill: parent
                                    radius: Theme.radiusMedium
                                    source: (SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.coverUrl) || ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    name: "album"
                                    size: 32
                                    color: Theme.textTertiary
                                    visible: !SpotifyManager.urlPlaylistInfo || !SpotifyManager.urlPlaylistInfo.coverUrl
                                }
                            }

                            // Инфо
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3

                                Text {
                                    Layout.fillWidth: true
                                    text: (SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.name) || qsTr("Spotify Альбом / Плейлист")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeTitle
                                    font.bold: true
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                }

                                RowLayout {
                                    spacing: 8
                                    Text {
                                        text: Theme.countLabel((SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.trackCount) || 0, qsTr("трек"), qsTr("трека"), qsTr("треков"))
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                    }
                                    Text {
                                        text: "•"
                                        color: Theme.textTertiary
                                        visible: !!(SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.owner)
                                    }
                                    Text {
                                        text: (SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.owner) || ""
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                        elide: Text.ElideRight
                                    }
                                }

                                // Бейджи наличия на ПК
                                RowLayout {
                                    spacing: 8
                                    Rectangle {
                                        implicitWidth: pcMatchLbl.implicitWidth + 14
                                        implicitHeight: 20
                                        radius: Theme.radiusPill
                                        color: Qt.rgba(29/255, 185/255, 84/255, 0.16)
                                        RowLayout {
                                            id: pcMatchLbl
                                            anchors.centerIn: parent
                                            spacing: 4
                                            Icon { name: "check"; size: 11; color: "#1DB954" }
                                            Text {
                                                text: qsTr("Найдено на ПК: %1").arg(SpotifyManager.matchedTracksCount)
                                                font.pixelSize: 11
                                                font.bold: true
                                                color: "#1DB954"
                                            }
                                        }
                                    }

                                    Rectangle {
                                        implicitWidth: missingLbl.implicitWidth + 14
                                        implicitHeight: 20
                                        radius: Theme.radiusPill
                                        color: Qt.rgba(242/255, 140/255, 40/255, 0.16)
                                        visible: SpotifyManager.missingTracksCount > 0
                                        RowLayout {
                                            id: missingLbl
                                            anchors.centerIn: parent
                                            spacing: 4
                                            Icon { name: "download"; size: 11; color: "#F28C28" }
                                            Text {
                                                text: qsTr("Отсутствует: %1").arg(SpotifyManager.missingTracksCount)
                                                font.pixelSize: 11
                                                font.bold: true
                                                color: "#F28C28"
                                            }
                                        }
                                    }
                                }
                            }

                            // Кнопки действий
                            RowLayout {
                                spacing: 8
                                Layout.alignment: Qt.AlignVCenter

                                ExpressiveButton {
                                    Layout.preferredHeight: 38
                                    variant: "filled"
                                    iconName: "play_arrow"
                                    text: qsTr("Слушать")
                                    visible: true
                                    onClicked: SpotifyManager.playAllPlaylistTracks(root.player, false)
                                }

                                ExpressiveButton {
                                    Layout.preferredHeight: 38
                                    variant: SpotifyManager.matchedTracksCount > 0 ? "tonal" : "filled"
                                    iconName: "download"
                                    text: SpotifyManager.isDownloading
                                        ? qsTr("Скачивание...")
                                        : qsTr("Скачать недостающие (%1)").arg(SpotifyManager.missingTracksCount)
                                    visible: SpotifyManager.missingTracksCount > 0
                                    enabled: !SpotifyManager.isDownloading && !SpotifyManager.isImporting
                                    onClicked: SpotifyManager.startDownloadMissingTracks()
                                }

                                ExpressiveButton {
                                    Layout.preferredHeight: 38
                                    variant: "tonal"
                                    iconName: "queue"
                                    text: SpotifyManager.isImporting ? qsTr("Импорт...") : qsTr("В Pulse")
                                    enabled: !SpotifyManager.isImporting && !SpotifyManager.isDownloading
                                    onClicked: {
                                        var plId = (SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.id) || searchInput.text.trim();
                                        var plName = (SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.name) || "";
                                        SpotifyManager.importPlaylistByUrl(plId, plName);
                                    }
                                }
                            }
                        }
                    }

                    // Список треков альбома / плейлиста (без рамки-плашки, как во «Все треки»)
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 2

                            // Заголовок таблицы треков в стиле Spotify (#, НАЗВАНИЕ, АЛЬБОМ, ВРЕМЯ) - Скриншот 2
                            Rectangle {
                                Layout.fillWidth: true
                                height: 26
                                color: "transparent"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    Text {
                                        text: "#"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.textTertiary
                                        Layout.preferredWidth: 26
                                        horizontalAlignment: Text.AlignHCenter
                                    }

                                    Item { Layout.preferredWidth: 40 } // отступ под обложку

                                    Text {
                                        text: qsTr("НАЗВАНИЕ")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: Theme.textTertiary
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: qsTr("АЛЬБОМ")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: Theme.textTertiary
                                        Layout.preferredWidth: 190
                                        visible: parent.width > 720
                                    }

                                    Item { Layout.preferredWidth: 32 } // отступ под сердечко

                                    Icon {
                                        name: "history"
                                        size: 14
                                        color: Theme.textTertiary
                                        Layout.preferredWidth: 44
                                        Layout.alignment: Qt.AlignRight
                                    }

                                    Item { Layout.preferredWidth: 115 } // отступ под кнопки
                                }

                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: 1
                                    color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.08) : Qt.rgba(0, 0, 0, 0.06)
                                }
                            }

                            ListView {
                                id: inspectListView
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 2
                                cacheBuffer: 320
                                bottomMargin: Theme.bottomScrollMargin
                                model: (SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.tracks) || []
                                boundsBehavior: Flickable.StopAtBounds

                                ScrollBar.vertical: ScrollBar {
                                    width: 4
                                    policy: ScrollBar.AsNeeded
                                }

                                delegate: SpotifyTrackRow {
                                    width: inspectListView.width - 8
                                    trackData: modelData
                                    trackIndex: index
                                    sourceView: "playlist"
                                    player: root.player
                                    trackMenu: spotifyTrackMenu
                                    deleteDialog: deleteSingleTrackDialog
                                    onToastRequested: (msg) => root.showToastRequested(msg)
                                    onSearchRequested: (query, filter) => {
                                        root.activeTab = 0;
                                        root.searchFilter = filter;
                                        SpotifyManager.clearUrlPreview();
                                        searchInput.text = query;
                                        SpotifyManager.searchSpotify(query);
                                    }
                                }
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // СЦЕНАРИЙ Б: РЕЗУЛЬТАТЫ ПОИСКА (Треки, Альбомы, Плейлисты)
                // -------------------------------------------------------------
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    visible: !SpotifyManager.isSearching && !SpotifyManager.isLoadingUrl && (!SpotifyManager.urlPlaylistInfo || !SpotifyManager.urlPlaylistInfo.id) && (SpotifyManager.searchTracks.length > 0 || SpotifyManager.searchAlbums.length > 0 || SpotifyManager.searchPlaylists.length > 0)

                    // Фильтры результатов: Все / Треки / Альбомы / Плейлисты
                    RowLayout {
                        spacing: 8

                        Repeater {
                            model: [
                                { id: "all", name: qsTr("Все результаты") },
                                { id: "tracks", name: qsTr("Треки (%1)").arg(SpotifyManager.searchTracks.length) },
                                { id: "albums", name: qsTr("Альбомы (%1)").arg(SpotifyManager.searchAlbums.length) },
                                { id: "playlists", name: qsTr("Плейлисты (%1)").arg(SpotifyManager.searchPlaylists.length) }
                            ]

                            delegate: Rectangle {
                                implicitWidth: filterText.implicitWidth + 24
                                implicitHeight: 30
                                radius: Theme.radiusPill
                                color: root.searchFilter === modelData.id
                                    ? Qt.rgba(29/255, 185/255, 84/255, 0.20)
                                    : Theme.surfaceContainerHighest
                                border.width: 1
                                border.color: root.searchFilter === modelData.id ? "#1DB954" : "transparent"

                                Text {
                                    id: filterText
                                    anchors.centerIn: parent
                                    text: modelData.name
                                    font.pixelSize: Theme.fontSizeCaption
                                    font.bold: root.searchFilter === modelData.id
                                    color: root.searchFilter === modelData.id ? "#1DB954" : Theme.textSecondary
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.searchFilter = modelData.id
                                }
                            }
                        }
                    }

                    // Контейнер скролла результатов
                    ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: availableWidth
                        contentHeight: searchResultsCol.implicitHeight + Theme.bottomScrollMargin

                        ColumnLayout {
                            id: searchResultsCol
                            width: parent.width
                            spacing: 16

                            // 1. Блок треков в стиле нативной таблицы (Скриншот 2)
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                visible: (root.searchFilter === "all" || root.searchFilter === "tracks") && SpotifyManager.searchTracks.length > 0

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: qsTr("Треки")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeTitle
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: qsTr("Найдено: %1").arg(SpotifyManager.searchTracks.length)
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textTertiary
                                    }
                                }

                                // Шапка таблицы (Стиль как на Скриншоте 2)
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 10
                                    Layout.rightMargin: 12
                                    implicitHeight: 26
                                    spacing: 12

                                    Text {
                                        text: "#"
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: Theme.textTertiary
                                        Layout.preferredWidth: 26
                                        horizontalAlignment: Text.AlignHCenter
                                    }

                                    Item { Layout.preferredWidth: 40; Layout.preferredHeight: 1 }

                                    Text {
                                        text: qsTr("НАЗВАНИЕ")
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: Theme.textTertiary
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: qsTr("АЛЬБОМ")
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: Theme.textTertiary
                                        Layout.preferredWidth: 190
                                        visible: root.width > 720
                                    }

                                    Item { Layout.preferredWidth: 32; Layout.preferredHeight: 1 }

                                    Icon {
                                        name: "history"
                                        size: 14
                                        color: Theme.textTertiary
                                        Layout.preferredWidth: 44
                                        Layout.alignment: Qt.AlignRight
                                    }

                                    Item { Layout.preferredWidth: 140; Layout.preferredHeight: 1 }
                                }

                                Repeater {
                                    model: root.searchFilter === "all" ? SpotifyManager.searchTracks.slice(0, 6) : SpotifyManager.searchTracks

                                    delegate: SpotifyTrackRow {
                                        trackData: modelData
                                        trackIndex: index
                                        sourceView: "search"
                                        player: root.player
                                        trackMenu: spotifyTrackMenu
                                        deleteDialog: deleteSingleTrackDialog
                                        onToastRequested: (msg) => root.showToastRequested(msg)
                                        onSearchRequested: (query, filter) => {
                                            root.searchFilter = filter;
                                            searchInput.text = query;
                                            SpotifyManager.searchSpotify(query);
                                        }
                                    }
                                }
                            }

                            // 2. Блок альбомов
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                visible: (root.searchFilter === "all" || root.searchFilter === "albums") && SpotifyManager.searchAlbums.length > 0

                                Text {
                                    text: qsTr("Альбомы")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeTitle
                                    font.bold: true
                                    color: Theme.textPrimary
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Repeater {
                                        model: root.searchFilter === "all" ? SpotifyManager.searchAlbums.slice(0, 8) : SpotifyManager.searchAlbums

                                        delegate: GlassSurface {
                                            width: 170
                                            height: 220
                                            radius: Theme.radiusCard
                                            surfaceColor: albumHover.containsMouse ? Theme.surfaceContainerHigh : Theme.surfaceContainer

                                            scale: albumHover.containsMouse ? 1.02 : 1.0
                                            Behavior on scale { NumberAnimation { duration: Theme.duration(120); easing.type: Easing.OutQuad } }

                                            ColumnLayout {
                                                anchors.fill: parent
                                                anchors.margins: 10
                                                spacing: 6

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 150
                                                    radius: Theme.radiusMedium
                                                    color: Theme.surfaceContainerHighest
                                                    clip: true

                                                    RoundedImage {
                                                        anchors.fill: parent
                                                        radius: Theme.radiusMedium
                                                        source: modelData.coverUrl || ""
                                                        fillMode: Image.PreserveAspectCrop
                                                    }

                                                    Icon {
                                                        anchors.centerIn: parent
                                                        name: "album"
                                                        size: 40
                                                        color: Theme.textTertiary
                                                        visible: !modelData.coverUrl
                                                    }
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: modelData.name || ""
                                                    font.pixelSize: Theme.fontSizeBody
                                                    font.bold: true
                                                    color: Theme.textPrimary
                                                    elide: Text.ElideRight
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: (modelData.artist || "") + " • " + (modelData.totalTracks || 0) + " тр."
                                                    font.pixelSize: Theme.fontSizeCaption
                                                    color: Theme.textSecondary
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            MouseArea {
                                                id: albumHover
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    SpotifyManager.openAlbumById(modelData.id, modelData.name, modelData.coverUrl);
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 3. Блок плейлистов
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                visible: (root.searchFilter === "all" || root.searchFilter === "playlists") && SpotifyManager.searchPlaylists.length > 0

                                Text {
                                    text: qsTr("Плейлисты")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeTitle
                                    font.bold: true
                                    color: Theme.textPrimary
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Repeater {
                                        model: root.searchFilter === "all" ? SpotifyManager.searchPlaylists.slice(0, 8) : SpotifyManager.searchPlaylists

                                        delegate: GlassSurface {
                                            width: 170
                                            height: 220
                                            radius: Theme.radiusCard
                                            surfaceColor: plHover.containsMouse ? Theme.surfaceContainerHigh : Theme.surfaceContainer

                                            scale: plHover.containsMouse ? 1.02 : 1.0
                                            Behavior on scale { NumberAnimation { duration: Theme.duration(120); easing.type: Easing.OutQuad } }

                                            ColumnLayout {
                                                anchors.fill: parent
                                                anchors.margins: 10
                                                spacing: 6

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 150
                                                    radius: Theme.radiusMedium
                                                    color: Theme.surfaceContainerHighest
                                                    clip: true

                                                    RoundedImage {
                                                        anchors.fill: parent
                                                        radius: Theme.radiusMedium
                                                        source: modelData.coverUrl || ""
                                                        fillMode: Image.PreserveAspectCrop
                                                    }

                                                    Icon {
                                                        anchors.centerIn: parent
                                                        name: "queue"
                                                        size: 40
                                                        color: Theme.textTertiary
                                                        visible: !modelData.coverUrl
                                                    }
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: modelData.name || ""
                                                    font.pixelSize: Theme.fontSizeBody
                                                    font.bold: true
                                                    color: Theme.textPrimary
                                                    elide: Text.ElideRight
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: (modelData.owner ? modelData.owner + " • " : "") + (modelData.totalTracks || 0) + " тр."
                                                    font.pixelSize: Theme.fontSizeCaption
                                                    color: Theme.textSecondary
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            MouseArea {
                                                id: plHover
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    SpotifyManager.openUserPlaylistById(modelData.id, modelData.name, modelData.coverUrl);
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // СЦЕНАРИЙ В: ПУСТОЕ НАЧАЛЬНОЕ СОСТОЯНИЕ (Быстрый выбор и подсказки)
                // -------------------------------------------------------------
                Flickable {
                    id: emptySearchFlick
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: emptySearchCenter.height
                    bottomMargin: Theme.bottomScrollMargin
                    boundsBehavior: Flickable.StopAtBounds
                    visible: !SpotifyManager.isSearching && !SpotifyManager.isLoadingUrl && (!SpotifyManager.urlPlaylistInfo || !SpotifyManager.urlPlaylistInfo.id) && SpotifyManager.searchTracks.length === 0 && SpotifyManager.searchAlbums.length === 0 && SpotifyManager.searchPlaylists.length === 0

                    Item {
                        id: emptySearchCenter
                        width: emptySearchFlick.width
                        height: Math.max(emptySearchCol.implicitHeight + 16, emptySearchFlick.height - Theme.bottomScrollMargin)

                        ColumnLayout {
                            id: emptySearchCol
                            anchors.centerIn: parent
                            width: Math.min(parent.width - 32, 600)
                            spacing: emptySearchFlick.height < 420 ? 10 : 14

                            Rectangle {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: emptySearchFlick.height < 420 ? 48 : 64
                                Layout.preferredHeight: emptySearchFlick.height < 420 ? 48 : 64
                                radius: width / 2
                                color: Qt.rgba(29/255, 185/255, 84/255, 0.18)
                                border.width: 1
                                border.color: Qt.rgba(29/255, 185/255, 84/255, 0.35)

                                Icon {
                                    anchors.centerIn: parent
                                    name: "search"
                                    size: emptySearchFlick.height < 420 ? 24 : 32
                                    color: "#1DB954"
                                }
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                text: SpotifyManager.searchQuery.length > 0
                                    ? qsTr("По запросу «%1» ничего не найдено").arg(SpotifyManager.searchQuery)
                                    : qsTr("Поиск музыки по Spotify")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeTitle + 2
                                font.bold: true
                                color: Theme.textPrimary
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: {
                                    if (SpotifyManager.searchQuery.length > 0) {
                                        return qsTr("Проверьте правильность написания или выберите популярные запросы ниже:");
                                    }
                                    if (!SpotifyManager.isConnected) {
                                        return qsTr("Введите имя артиста, название альбома или вставьте ссылку на плейлист Spotify.\nДля поиска войдите в аккаунт во вкладке «Мой аккаунт» (или скопируйте ссылку).");
                                    }
                                    return qsTr("Введите имя артиста, название альбома или трека, либо вставьте ссылку.\nPulse найдёт музыку, воспроизведёт онлайн с подтягиванием текста и сохранит на ПК.");
                                }
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeBody
                                color: Theme.textSecondary
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }

                            // Быстрые жанры / запросы в 1 клик
                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 8

                                Repeater {
                                    model: [
                                        { name: "Daft Punk", q: "Daft Punk" },
                                        { name: "The Weeknd", q: "The Weeknd" },
                                        { name: "Phonk Drift", q: "Phonk" },
                                        { name: "Rock Classics", q: "Rock Classics" },
                                        { name: "Lo-Fi Beats", q: "Lo-Fi" }
                                    ]

                                    delegate: ExpressiveButton {
                                        variant: "tonal"
                                        text: modelData.name
                                        implicitHeight: 32
                                        onClicked: {
                                            searchInput.text = modelData.q;
                                            SpotifyManager.searchSpotify(modelData.q);
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 10
                                Layout.topMargin: 4

                                ExpressiveButton {
                                    variant: "filled"
                                    iconName: "auto_awesome"
                                    text: qsTr("Перейти в Рекомендации")
                                    onClicked: root.activeTab = 2
                                }

                                ExpressiveButton {
                                    variant: "tonal"
                                    iconName: "explore"
                                    text: qsTr("Открыть Чарты")
                                    onClicked: root.activeTab = 3
                                }
                            }
                        }
                    }
                }
            }

            // =========================================================
            // ВКЛАДКА 1: ЛЮБИМЫЕ ТРЕКИ SPOTIFY (LIKED SONGS)
            // =========================================================
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 12

                // Шапка любимых треков (без рамки-плашки)
                Item {
                    Layout.fillWidth: true
                    implicitHeight: 88

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        spacing: 16

                        // Большой градиентный бейдж сердца
                        Rectangle {
                            Layout.preferredWidth: 52
                            Layout.preferredHeight: 52
                            radius: 12
                            gradient: Gradient {
                                orientation: Gradient.Vertical
                                GradientStop { position: 0.0; color: "#4A00E0" }
                                GradientStop { position: 1.0; color: "#1DB954" }
                            }

                            Icon {
                                anchors.centerIn: parent
                                name: "favorite"
                                size: 28
                                color: "#FFFFFF"
                            }
                        }

                        // Текстовая информация
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            RowLayout {
                                spacing: 8
                                Text {
                                    text: qsTr("Любимые треки")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontHeader
                                    font.bold: true
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                                Rectangle {
                                    implicitWidth: likedCountBadge.implicitWidth + 12
                                    implicitHeight: 20
                                    radius: Theme.radiusPill
                                    color: Qt.rgba(29/255, 185/255, 84/255, 0.18)
                                    border.width: 1
                                    border.color: Qt.rgba(29/255, 185/255, 84/255, 0.40)
                                    Text {
                                        id: likedCountBadge
                                        anchors.centerIn: parent
                                        text: qsTr("%1 треков").arg(SpotifyManager.likedTracks.length)
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: "#1DB954"
                                    }
                                }
                            }

                            Text {
                                text: qsTr("Синхронизировано со Spotify • Доступно онлайн без скачивания")
                                font.pixelSize: Theme.fontSizeCaption
                                color: Theme.textTertiary
                                elide: Text.ElideRight
                            }
                        }

                        // Кнопки действий: Слушать всё, Перемешать, Обновить
                        RowLayout {
                            spacing: 8
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter

                            ExpressiveButton {
                                text: qsTr("Слушать всё")
                                iconName: "play_arrow"
                                enabled: SpotifyManager.likedTracks.length > 0
                                onClicked: {
                                    SpotifyManager.playAllLikedTracks(root.player, false);
                                }
                            }

                            ExpressiveButton {
                                text: qsTr("Перемешать")
                                iconName: "shuffle"
                                enabled: SpotifyManager.likedTracks.length > 0
                                onClicked: {
                                    SpotifyManager.playAllLikedTracks(root.player, true);
                                }
                            }

                            IconButton {
                                iconName: "refresh"
                                iconSize: 18
                                tooltipText: qsTr("Обновить из Spotify")
                                onClicked: {
                                    if (SpotifyManager.isConnected) {
                                        SpotifyManager.fetchLikedSongs();
                                        root.showToastRequested(qsTr("Обновление любимых треков..."));
                                    }
                                }
                            }
                        }
                    }
                }

                // Содержимое списка любимых треков
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // Состояние 1: Не подключен Spotify
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 14
                        visible: !SpotifyManager.isConnected

                        Icon {
                            Layout.alignment: Qt.AlignHCenter
                            name: "favorite_border"
                            size: 48
                            color: Theme.textTertiary
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.fillWidth: true
                            Layout.maximumWidth: 520
                            text: qsTr("Войдите в Spotify, чтобы увидеть ваши любимые треки")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textSecondary
                            wrapMode: Text.WordWrap
                            horizontalAlignment: Text.AlignHCenter
                        }

                        ExpressiveButton {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Войти через Spotify")
                            iconName: "person"
                            onClicked: root.activeTab = 4
                        }
                    }

                    // Состояние 2: Загрузка
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 12
                        visible: SpotifyManager.isConnected && SpotifyManager.isLoadingUrl && SpotifyManager.likedTracks.length === 0

                        BusyIndicator {
                            Layout.alignment: Qt.AlignHCenter
                            running: true
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                        }

                        Text {
                            text: qsTr("Загрузка ваших любимых треков из Spotify...")
                            font.pixelSize: Theme.fontSizeBody
                            color: Theme.textSecondary
                        }
                    }

                    // Состояние 3: Пусто
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 10
                        visible: SpotifyManager.isConnected && !SpotifyManager.isLoadingUrl && SpotifyManager.likedTracks.length === 0

                        Icon {
                            Layout.alignment: Qt.AlignHCenter
                            name: "favorite"
                            size: 44
                            color: Theme.textTertiary
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.fillWidth: true
                            Layout.maximumWidth: 520
                            text: qsTr("В любимых треках пока пусто")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textSecondary
                            wrapMode: Text.WordWrap
                            horizontalAlignment: Text.AlignHCenter
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.fillWidth: true
                            Layout.maximumWidth: 520
                            text: qsTr("Нажмите кнопку «Сердце» рядом с любым треком в поиске или альбоме, чтобы добавить его сюда.")
                            font.pixelSize: Theme.fontSizeCaption
                            color: Theme.textTertiary
                            wrapMode: Text.WordWrap
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }

                    // Состояние 4: Таблица треков
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 4
                        visible: SpotifyManager.likedTracks.length > 0

                        // Шапка таблицы треков
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 10
                            Layout.rightMargin: 12
                            implicitHeight: 26
                            spacing: 12

                            Text {
                                text: "#"
                                font.pixelSize: 11
                                font.bold: true
                                color: Theme.textTertiary
                                Layout.preferredWidth: 26
                                horizontalAlignment: Text.AlignHCenter
                            }

                            Item { Layout.preferredWidth: 40; Layout.preferredHeight: 1 }

                            Text {
                                text: qsTr("НАЗВАНИЕ")
                                font.pixelSize: 11
                                font.bold: true
                                color: Theme.textTertiary
                                Layout.fillWidth: true
                            }

                            Text {
                                text: qsTr("АЛЬБОМ")
                                font.pixelSize: 11
                                font.bold: true
                                color: Theme.textTertiary
                                Layout.preferredWidth: 190
                                visible: root.width > 720
                            }

                            Item { Layout.preferredWidth: 32; Layout.preferredHeight: 1 }

                            Icon {
                                name: "history"
                                size: 14
                                color: Theme.textTertiary
                                Layout.preferredWidth: 44
                                Layout.alignment: Qt.AlignRight
                            }

                            Item { Layout.preferredWidth: 140; Layout.preferredHeight: 1 }
                        }

                        ListView {
                            id: likedListView
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            spacing: 2
                            cacheBuffer: 320
                            bottomMargin: Theme.bottomScrollMargin
                            model: SpotifyManager.likedTracks

                                delegate: SpotifyTrackRow {
                                width: likedListView.width
                                trackData: (typeof modelData !== "undefined" && modelData !== null) ? modelData : (typeof model !== "undefined" ? model : null)
                                trackIndex: index
                                sourceView: "liked"
                                player: root.player
                                trackMenu: spotifyTrackMenu
                                deleteDialog: deleteSingleTrackDialog
                                onToastRequested: (msg) => root.showToastRequested(msg)
                                onSearchRequested: (query, filter) => {
                                    root.activeTab = 0;
                                    root.searchFilter = filter;
                                    searchInput.text = query;
                                    SpotifyManager.searchSpotify(query);
                                }
                            }

                            ScrollBar.vertical: ScrollBar {
                                active: likedListView.moving || likedListView.flicking
                            }
                        }
                    }
                }
            }

            // =========================================================
            // ВКЛАДКА 2: РЕКОМЕНДАЦИИ И СВЕЖИЕ РЕЛИЗЫ
            // =========================================================
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 14

                // Индикатор загрузки рекомендаций
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 180
                    visible: SpotifyManager.isLoadingRecommendations

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 12

                        BusyIndicator {
                            Layout.alignment: Qt.AlignHCenter
                            running: SpotifyManager.isLoadingRecommendations
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                        }

                        Text {
                            text: qsTr("Подборка рекомендаций и свежих релизов Spotify...")
                            font.pixelSize: Theme.fontSizeBody
                            color: Theme.textSecondary
                        }
                    }
                }

                ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: availableWidth
                    contentHeight: recCol.implicitHeight + Theme.bottomScrollMargin
                    visible: !SpotifyManager.isLoadingRecommendations

                    ColumnLayout {
                        id: recCol
                        width: parent.width
                        spacing: 20

                        // 1. Свежие альбомы и релизы
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Icon {
                                    name: "auto_awesome"
                                    size: 20
                                    color: "#1DB954"
                                }

                                Text {
                                    text: qsTr("Свежие релизы и горячие альбомы")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeTitle
                                    font.bold: true
                                    color: Theme.textPrimary
                                    Layout.fillWidth: true
                                }

                                ExpressiveButton {
                                    variant: "text"
                                    text: qsTr("Смотреть все →")
                                    implicitHeight: 28
                                    onClicked: {
                                        searchInput.text = "tag:new";
                                        root.activeTab = 0;
                                        SpotifyManager.searchSpotify("tag:new");
                                    }
                                }

                                ExpressiveButton {
                                    variant: "text"
                                    iconName: "refresh"
                                    text: qsTr("Обновить")
                                    implicitHeight: 28
                                    onClicked: SpotifyManager.fetchRecommendations()
                                }
                            }

                            // Состояние, если альбомы еще не загрузились
                            GlassSurface {
                                Layout.fillWidth: true
                                implicitHeight: 70
                                radius: Theme.radiusCard
                                surfaceColor: Theme.surfaceContainerLow
                                visible: SpotifyManager.recommendedAlbums.length === 0 && !SpotifyManager.isLoadingRecommendations

                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 12
                                    Text {
                                        text: qsTr("Свежие альбомы пока не подгрузились")
                                        font.pixelSize: Theme.fontSizeBody
                                        color: Theme.textSecondary
                                    }
                                    ExpressiveButton {
                                        variant: "tonal"
                                        iconName: "refresh"
                                        text: qsTr("Загрузить альбомы")
                                        implicitHeight: 32
                                        onClicked: SpotifyManager.fetchRecommendations()
                                    }
                                }
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 14
                                visible: SpotifyManager.recommendedAlbums.length > 0

                                Repeater {
                                    model: SpotifyManager.recommendedAlbums

                                    delegate: GlassSurface {
                                        width: 175
                                        height: 230
                                        radius: Theme.radiusCard
                                        surfaceColor: recAlbumHover.containsMouse ? Theme.surfaceContainerHigh : Theme.surfaceContainer

                                        scale: recAlbumHover.containsMouse ? 1.02 : 1.0
                                        Behavior on scale { NumberAnimation { duration: Theme.duration(120); easing.type: Easing.OutQuad } }

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 10
                                            spacing: 6

                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 155
                                                radius: Theme.radiusMedium
                                                color: Theme.surfaceContainerHighest
                                                clip: true

                                                RoundedImage {
                                                    anchors.fill: parent
                                                    radius: Theme.radiusMedium
                                                    source: modelData.coverUrl || ""
                                                    fillMode: Image.PreserveAspectCrop
                                                }

                                                Icon {
                                                    anchors.centerIn: parent
                                                    name: "album"
                                                    size: 40
                                                    color: Theme.textTertiary
                                                    visible: !modelData.coverUrl
                                                }

                                                // Круглая зеленая кнопка Play при наведении
                                                Rectangle {
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: 8
                                                    width: 38
                                                    height: 38
                                                    radius: 19
                                                    color: "#1DB954"
                                                    visible: recAlbumHover.containsMouse
                                                    opacity: recAlbumHover.containsMouse ? 1.0 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: 150 } }

                                                    Icon {
                                                        anchors.centerIn: parent
                                                        name: "play_arrow"
                                                        size: 22
                                                        color: "#000000"
                                                    }
                                                }
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.name || ""
                                                font.pixelSize: Theme.fontSizeBody
                                                font.bold: true
                                                color: Theme.textPrimary
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: (modelData.artist || "") + " • " + (modelData.totalTracks || 0) + " тр."
                                                font.pixelSize: Theme.fontSizeCaption
                                                color: Theme.textSecondary
                                                elide: Text.ElideRight
                                            }
                                        }

                                        MouseArea {
                                            id: recAlbumHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.activeTab = 0;
                                                SpotifyManager.openAlbumById(modelData.id, modelData.name, modelData.coverUrl);
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 2. Рекомендованные подборки и миксы
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Icon {
                                    name: "queue"
                                    size: 20
                                    color: "#1DB954"
                                }

                                Text {
                                    text: qsTr("Популярные подборки и миксы")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeTitle
                                    font.bold: true
                                    color: Theme.textPrimary
                                    Layout.fillWidth: true
                                }

                                ExpressiveButton {
                                    variant: "text"
                                    text: qsTr("Смотреть все →")
                                    implicitHeight: 28
                                    onClicked: {
                                        searchInput.text = "top hits mix";
                                        root.activeTab = 0;
                                        SpotifyManager.searchSpotify("top hits mix");
                                    }
                                }
                            }

                            // Состояние, если плейлисты еще не загрузились
                            GlassSurface {
                                Layout.fillWidth: true
                                implicitHeight: 70
                                radius: Theme.radiusCard
                                surfaceColor: Theme.surfaceContainerLow
                                visible: SpotifyManager.recommendedPlaylists.length === 0 && !SpotifyManager.isLoadingRecommendations

                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 12
                                    Text {
                                        text: qsTr("Подборки плейлистов пока не подгрузились")
                                        font.pixelSize: Theme.fontSizeBody
                                        color: Theme.textSecondary
                                    }
                                    ExpressiveButton {
                                        variant: "tonal"
                                        iconName: "refresh"
                                        text: qsTr("Загрузить подборки")
                                        implicitHeight: 32
                                        onClicked: SpotifyManager.fetchRecommendations()
                                    }
                                }
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 14
                                visible: SpotifyManager.recommendedPlaylists.length > 0

                                Repeater {
                                    model: SpotifyManager.recommendedPlaylists

                                    delegate: GlassSurface {
                                        width: 175
                                        height: 230
                                        radius: Theme.radiusCard
                                        surfaceColor: recPlHover.containsMouse ? Theme.surfaceContainerHigh : Theme.surfaceContainer

                                        scale: recPlHover.containsMouse ? 1.02 : 1.0
                                        Behavior on scale { NumberAnimation { duration: Theme.duration(120); easing.type: Easing.OutQuad } }

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 10
                                            spacing: 6

                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 155
                                                radius: Theme.radiusMedium
                                                color: Theme.surfaceContainerHighest
                                                clip: true

                                                RoundedImage {
                                                    anchors.fill: parent
                                                    radius: Theme.radiusMedium
                                                    source: modelData.coverUrl || ""
                                                    fillMode: Image.PreserveAspectCrop
                                                }

                                                Icon {
                                                    anchors.centerIn: parent
                                                    name: "queue"
                                                    size: 40
                                                    color: Theme.textTertiary
                                                    visible: !modelData.coverUrl
                                                }

                                                // Круглая зеленая кнопка Play при наведении
                                                Rectangle {
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: 8
                                                    width: 38
                                                    height: 38
                                                    radius: 19
                                                    color: "#1DB954"
                                                    visible: recPlHover.containsMouse
                                                    opacity: recPlHover.containsMouse ? 1.0 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: 150 } }

                                                    Icon {
                                                        anchors.centerIn: parent
                                                        name: "play_arrow"
                                                        size: 22
                                                        color: "#000000"
                                                    }
                                                }
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.name || ""
                                                font.pixelSize: Theme.fontSizeBody
                                                font.bold: true
                                                color: Theme.textPrimary
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: (modelData.owner ? modelData.owner + " • " : "") + (modelData.totalTracks || 0) + " тр."
                                                font.pixelSize: Theme.fontSizeCaption
                                                color: Theme.textSecondary
                                                elide: Text.ElideRight
                                            }
                                        }

                                        MouseArea {
                                            id: recPlHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.activeTab = 0;
                                                SpotifyManager.openUserPlaylistById(modelData.id, modelData.name, modelData.coverUrl);
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 3. Подборки по жанрам и настроению
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Text {
                                text: qsTr("Музыка под настроение")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeTitle
                                font.bold: true
                                color: Theme.textPrimary
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 10

                                Repeater {
                                    model: [
                                        { name: qsTr("Тренировка / Workout"), q: "Workout", icon: "auto_awesome" },
                                        { name: qsTr("Chill & Relax"), q: "Chill", icon: "tune" },
                                        { name: qsTr("Phonk & Drift"), q: "Phonk", icon: "equalizer" },
                                        { name: qsTr("Lo-Fi Focus"), q: "Lo-Fi Coding", icon: "music_note" },
                                        { name: qsTr("Легендарный Рок"), q: "Rock Hits", icon: "music_note_beamed" },
                                        { name: qsTr("Electronic & Dance"), q: "EDM Hits", icon: "output_buds" },
                                        { name: qsTr("Hip-Hop & Rap"), q: "Hip-Hop", icon: "bar_chart" },
                                        { name: qsTr("Ночная атмосфера"), q: "Night Drive", icon: "dark_mode" }
                                    ]

                                    delegate: ExpressiveButton {
                                        variant: "tonal"
                                        iconName: modelData.icon
                                        text: modelData.name
                                        implicitHeight: 36
                                        onClicked: {
                                            searchInput.text = modelData.q;
                                            root.activeTab = 0;
                                            SpotifyManager.searchSpotify(modelData.q);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // =========================================================
            // ВКЛАДКА 3: ЧАРТЫ И ТОП-ТРЕКИ SPOTIFY
            // =========================================================
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 14

                Text {
                    text: qsTr("Популярные плейлисты и мировые чарты")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeTitle
                    font.bold: true
                    color: Theme.textPrimary
                }

                Text {
                    text: qsTr("Нажмите на любой чарт, чтобы открыть его треки, послушать или скачать недостающие на ПК:")
                    font.pixelSize: Theme.fontSizeBody
                    color: Theme.textSecondary
                }

                GridView {
                    id: chartsGrid
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    readonly property int columnsCount: Math.max(1, Math.min(3, Math.floor(width / 360)))
                    cellWidth: Math.floor(width / columnsCount)
                    cellHeight: 110
                    clip: true
                    cacheBuffer: 320
                    bottomMargin: Theme.bottomScrollMargin

                    model: [
                        {
                            title: "Top 50 - Global",
                            desc: "Самые прослушиваемые треки в мире прямо сейчас",
                            url: "https://open.spotify.com/playlist/37i9dQZEVXbMDoHDwVN2tF",
                            color: "#1DB954"
                        },
                        {
                            title: "Today's Top Hits",
                            desc: "Главные мировые поп и урбан хиты",
                            url: "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M",
                            color: "#E13300"
                        },
                        {
                            title: "RapCaviar",
                            desc: "Свежий хип-хоп, трэп и рэп треки",
                            url: "https://open.spotify.com/playlist/37i9dQZF1DX0XUsuxWHRQd",
                            color: "#503750"
                        },
                        {
                            title: "Peaceful Piano / Lo-Fi",
                            desc: "Музыка для глубокого фокуса, отдыха и кода",
                            url: "https://open.spotify.com/playlist/37i9dQZF1DX4sWSpwq3LiO",
                            color: "#477D95"
                        },
                        {
                            title: "Rock Classics",
                            desc: "Легендарные рок-композиции всех времен",
                            url: "https://open.spotify.com/playlist/37i9dQZF1DWXRqgorJj26U",
                            color: "#7D4B32"
                        },
                        {
                            title: "Electronic / Dance Hits",
                            desc: "Энергичный хаус, EDM и танцевальные хиты",
                            url: "https://open.spotify.com/playlist/37i9dQZF1DX4dyzvuaRJ0n",
                            color: "#1E3264"
                        }
                    ]

                    delegate: GlassSurface {
                        width: chartsGrid.cellWidth - 12
                        height: chartsGrid.cellHeight - 12
                        radius: Theme.radiusCard
                        surfaceColor: Theme.surfaceContainer

                        scale: chartItemHover.containsMouse ? 1.02 : 1.0
                        Behavior on scale { NumberAnimation { duration: Theme.duration(120); easing.type: Easing.OutQuad } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            anchors.topMargin: 12
                            anchors.bottomMargin: 12
                            spacing: 14

                            Rectangle {
                                Layout.preferredWidth: 50
                                Layout.preferredHeight: 50
                                Layout.alignment: Qt.AlignVCenter
                                radius: 12
                                color: modelData.color

                                Icon {
                                    anchors.centerIn: parent
                                    name: "spotify"
                                    size: 26
                                    color: "#FFFFFF"
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 4

                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.title
                                    font.pixelSize: Theme.fontSizeBody
                                    font.bold: true
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.desc
                                    font.pixelSize: Theme.fontSizeCaption
                                    color: Theme.textSecondary
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        MouseArea {
                            id: chartItemHover
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: {
                                searchInput.text = modelData.url;
                                root.activeTab = 0;
                                SpotifyManager.fetchPlaylistFromUrl(modelData.url);
                            }
                        }
                    }
                }
            }

            // =========================================================
            // ВКЛАДКА 4: МОЙ АККАУНТ И ГАЙД ПОДКЛЮЧЕНИЯ
            // =========================================================
            ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: availableWidth
                contentHeight: accountCol.implicitHeight + Theme.bottomScrollMargin

                ColumnLayout {
                    id: accountCol
                    width: Math.min(parent.width - 32, 700)
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 16

                    // 1. Блок профиля (если подключен)
                    GlassSurface {
                        Layout.fillWidth: true
                        implicitHeight: 74
                        surfaceColor: Theme.surfaceContainer
                        radius: Theme.radiusCard
                        visible: SpotifyManager.isConnected

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            spacing: 12

                            Rectangle {
                                Layout.preferredWidth: 46
                                Layout.preferredHeight: 46
                                radius: 23
                                color: Qt.rgba(29/255, 185/255, 84/255, 0.20)
                                clip: true

                                Image {
                                    anchors.fill: parent
                                    source: SpotifyManager.userAvatar
                                    fillMode: Image.PreserveAspectCrop
                                    visible: !!SpotifyManager.userAvatar
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    name: "person"
                                    size: 24
                                    color: "#1DB954"
                                    visible: !SpotifyManager.userAvatar
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: SpotifyManager.userName || (SpotifyManager.userProfile && SpotifyManager.userProfile.displayName) || qsTr("Пользователь Spotify")
                                    font.pixelSize: Theme.fontSizeBody + 2
                                    font.bold: true
                                    color: Theme.textPrimary
                                }
                                Text {
                                    text: qsTr("Аккаунт подключен • %1 • Доступны ваши личные плейлисты").arg(SpotifyManager.isPremium ? qsTr("Premium") : qsTr("Free"))
                                    font.pixelSize: Theme.fontSizeCaption
                                    color: "#1DB954"
                                }
                            }

                            ExpressiveButton {
                                variant: "tonal"
                                iconName: "refresh"
                                text: qsTr("Обновить")
                                onClicked: SpotifyManager.fetchPlaylists()
                            }

                            ExpressiveButton {
                                variant: "tonal"
                                iconName: "close"
                                text: qsTr("Выйти")
                                onClicked: SpotifyManager.logout()
                            }
                        }
                    }

                    // Кнопка входа (если не подключен)
                    GlassSurface {
                        Layout.fillWidth: true
                        implicitHeight: 120
                        surfaceColor: Theme.surfaceContainer
                        radius: Theme.radiusCard
                        visible: !SpotifyManager.isConnected

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 10

                            Text {
                                text: qsTr("Войдите в Spotify через браузер (OAuth 2.0 PKCE)")
                                font.pixelSize: Theme.fontSizeTitle
                                font.bold: true
                                color: Theme.textPrimary
                                Layout.alignment: Qt.AlignHCenter
                            }

                            Text {
                                text: qsTr("Синхронизация ваших личных плейлистов, любимых треков и персонализированных рекомендаций.")
                                font.pixelSize: Theme.fontSizeCaption
                                color: Theme.textSecondary
                                Layout.alignment: Qt.AlignHCenter
                            }

                            ExpressiveButton {
                                Layout.alignment: Qt.AlignHCenter
                                variant: "filled"
                                iconName: "spotify"
                                text: SpotifyManager.isAuthenticating ? qsTr("Ожидание входа в браузере...") : qsTr("Войти через Spotify")
                                enabled: !SpotifyManager.isAuthenticating
                                onClicked: SpotifyManager.startLogin()
                            }
                        }
                    }

                    // Статус подключения / точная причина ошибки API (например, 403)
                    Rectangle {
                        Layout.fillWidth: true
                        visible: SpotifyManager.statusMessage.length > 0
                        radius: Theme.radiusSmall
                        color: SpotifyManager.statusMessage.indexOf("403") >= 0 || SpotifyManager.statusMessage.indexOf("Ошибка") >= 0
                            ? Qt.rgba(231/255, 76/255, 60/255, 0.14)
                            : Theme.surfaceContainerHigh
                        border.color: SpotifyManager.statusMessage.indexOf("403") >= 0 || SpotifyManager.statusMessage.indexOf("Ошибка") >= 0
                            ? Qt.rgba(231/255, 76/255, 60/255, 0.45)
                            : Theme.outlineVariant
                        border.width: 1
                        implicitHeight: statusBannerRow.implicitHeight + 20

                        RowLayout {
                            id: statusBannerRow
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 10

                            Icon {
                                name: "info"
                                size: 16
                                color: SpotifyManager.statusMessage.indexOf("403") >= 0 || SpotifyManager.statusMessage.indexOf("Ошибка") >= 0
                                    ? "#E74C3C"
                                    : "#1DB954"
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Text {
                                Layout.fillWidth: true
                                text: SpotifyManager.statusMessage
                                font.pixelSize: Theme.fontSizeCaption
                                color: Theme.textPrimary
                                wrapMode: Text.WordWrap
                                Layout.alignment: Qt.AlignVCenter
                            }
                        }
                    }

                    // Карточка быстрого доступа к "Любимым трекам"
                    GlassSurface {
                        Layout.fillWidth: true
                        implicitHeight: 64
                        surfaceColor: Theme.surfaceContainerHigh
                        radius: Theme.radiusCard
                        visible: SpotifyManager.isConnected

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            spacing: 14

                            Rectangle {
                                Layout.preferredWidth: 42
                                Layout.preferredHeight: 42
                                radius: Theme.radiusSmall
                                color: Qt.rgba(225/255, 51/255, 0/255, 0.20)

                                Icon {
                                    anchors.centerIn: parent
                                    name: "favorite"
                                    size: 22
                                    color: "#E13300"
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: qsTr("Любимые треки (Liked Songs)")
                                    font.pixelSize: Theme.fontSizeBody
                                    font.bold: true
                                    color: Theme.textPrimary
                                }
                                Text {
                                    text: qsTr("Открыть и скачать все понравившиеся треки из вашего аккаунта")
                                    font.pixelSize: Theme.fontSizeCaption
                                    color: Theme.textSecondary
                                }
                            }

                            ExpressiveButton {
                                variant: "filled"
                                iconName: "explore"
                                text: qsTr("Открыть коллекцию")
                                onClicked: {
                                    root.activeTab = 0;
                                    SpotifyManager.fetchLikedSongs();
                                }
                            }
                        }
                    }

                    // ПРОКСИ ДЛЯ ОБХОДА 403 В SPOTIFY API
                    SpotifyProxyCard {
                        onToastRequested: (msg) => root.showToastRequested(msg)
                    }

                    // 2. ИНСТРУКЦИЯ ПО НАСТРОЙКЕ СВОЕГО CLIENT ID (ДЛЯ ВХОДА БЕЗ ОШИБКИ 403)
                    Rectangle {
                        Layout.fillWidth: true
                        radius: Theme.cardRadius
                        color: Theme.cardFill
                        border.width: 0
                        implicitHeight: guideCol.implicitHeight + 32

                        ColumnLayout {
                            id: guideCol
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 14

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                Rectangle {
                                    Layout.preferredWidth: 32
                                    Layout.preferredHeight: 32
                                    radius: 16
                                    color: Qt.rgba(29/255, 185/255, 84/255, 0.20)
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "info"
                                        size: 18
                                        color: "#1DB954"
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Text {
                                        Layout.fillWidth: true
                                        text: qsTr("Настройка собственного Client ID")
                                        font.pixelSize: Theme.fontSizeBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: qsTr("Если вход в аккаунт выдаёт ошибку 403 Forbidden")
                                        font.pixelSize: Theme.fontSizeCaption
                                        color: Theme.textSecondary
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: qsTr("Zapret обходит блокировку только в браузере (open.spotify.com), но приложение обращается к Spotify Developer API (api.spotify.com). По правилам Spotify для работы API в режиме разработки нужна подписка Premium у владельца Client ID, а при блоке по IP — системный прокси или VPN.")
                                font.pixelSize: Theme.fontSizeCaption
                                color: Theme.textSecondary
                                wrapMode: Text.WordWrap
                            }

                            // Пошаговая инструкция для собственного подключения
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Layout.leftMargin: 6

                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("<b>Шаг 1.</b> Откройте <b>developer.spotify.com/dashboard</b> и войдите в свой аккаунт Spotify.")
                                    font.pixelSize: Theme.fontSizeCaption
                                    color: Theme.textPrimary
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("<b>Шаг 2.</b> Нажмите <b>«Create app»</b>, введите любое название (например, Pulse) и отметьте <b>Web API</b>.")
                                    font.pixelSize: Theme.fontSizeCaption
                                    color: Theme.textPrimary
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("<b>Шаг 3.</b> В поле <b>Redirect URIs</b> добавьте <b>http://127.0.0.1:8888/callback</b> и сохраните настройки.")
                                    font.pixelSize: Theme.fontSizeCaption
                                    color: Theme.textPrimary
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("<b>Шаг 4.</b> Откройте <b>Settings</b> приложения, скопируйте <b>Client ID</b> и вставьте его в поле ниже.")
                                    font.pixelSize: Theme.fontSizeCaption
                                    color: Theme.textPrimary
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("<b>Шаг 5.</b> Нажмите <b>«Сохранить»</b> и вернитесь к кнопке <b>«Войти через Spotify»</b> выше.")
                                    font.pixelSize: Theme.fontSizeCaption
                                    color: "#1DB954"
                                    font.bold: true
                                    wrapMode: Text.WordWrap
                                }
                            }

                            // Строка с Redirect URI для быстрого копирования
                            Rectangle {
                                Layout.fillWidth: true
                                radius: Theme.radiusSmall
                                color: Theme.surfaceContainerHighest
                                border.color: Theme.outlineVariant
                                border.width: 1
                                implicitHeight: 42

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 8
                                    spacing: 10

                                    Text {
                                        text: qsTr("Redirect URI:")
                                        font.pixelSize: Theme.fontSizeCaption
                                        font.bold: true
                                        color: Theme.textSecondary
                                    }

                                    Text {
                                        text: "http://127.0.0.1:8888/callback"
                                        font.pixelSize: Theme.fontSizeCaption
                                        font.family: "Consolas, monospace"
                                        color: Theme.textPrimary
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                    }

                                    ExpressiveButton {
                                        variant: "tonal"
                                        iconName: "save"
                                        text: qsTr("Копировать URI")
                                        implicitHeight: 30
                                        onClicked: {
                                            SpotifyManager.copyToClipboard("http://127.0.0.1:8888/callback");
                                            root.showToastRequested(qsTr("Redirect URI скопирован"));
                                        }
                                    }
                                }
                            }

                            // Редактируемое поле Client ID
                            Rectangle {
                                Layout.fillWidth: true
                                radius: Theme.radiusSmall
                                color: Theme.surfaceContainerHighest
                                border.color: clientIdField.activeFocus ? "#1DB954" : Theme.outlineVariant
                                border.width: 1
                                implicitHeight: 44

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 8
                                    spacing: 10

                                    Text {
                                        text: qsTr("Client ID:")
                                        font.pixelSize: Theme.fontSizeCaption
                                        font.bold: true
                                        color: Theme.textSecondary
                                    }

                                    TextField {
                                        id: clientIdField
                                        Layout.fillWidth: true
                                        text: SpotifyManager.clientId
                                        placeholderText: qsTr("Вставьте ваш Spotify Client ID")
                                        placeholderTextColor: Theme.textSecondary
                                        color: "#1DB954"
                                        font.pixelSize: Theme.fontSizeCaption
                                        font.family: "Consolas, monospace"
                                        selectByMouse: true
                                        background: Item {}
                                        onAccepted: saveClientIdBtn.clicked()
                                    }

                                    ExpressiveButton {
                                        id: saveClientIdBtn
                                        variant: "tonal"
                                        iconName: "check"
                                        text: qsTr("Сохранить")
                                        implicitHeight: 30
                                        onClicked: {
                                            var trimmed = clientIdField.text.trim();
                                            if (trimmed.length === 0) {
                                                root.showToastRequested(qsTr("Введите корректный Client ID"));
                                                return;
                                            }
                                            SpotifyManager.clientId = trimmed;
                                            root.showToastRequested(qsTr("Client ID сохранён"));
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                ExpressiveButton {
                                    variant: "text"
                                    text: qsTr("Сбросить по умолчанию")
                                    visible: SpotifyManager.clientId !== "4f17310add3e460884e40db5275fb92c"
                                    onClicked: {
                                        SpotifyManager.clientId = "4f17310add3e460884e40db5275fb92c";
                                        clientIdField.text = SpotifyManager.clientId;
                                        root.showToastRequested(qsTr("Client ID сброшен по умолчанию"));
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                ExpressiveButton {
                                    variant: "tonal"
                                    iconName: "explore"
                                    text: qsTr("Открыть Spotify Developer Dashboard")
                                    onClicked: Qt.openUrlExternally("https://developer.spotify.com/dashboard")
                                }
                            }
                        }
                    }

                    // 3. Список плейлистов пользователя (если подключен)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        visible: SpotifyManager.isConnected && SpotifyManager.playlists.length > 0

                        Text {
                            text: qsTr("Мои плейлисты Spotify (%1)").arg(SpotifyManager.playlists.length)
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeTitle
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        Repeater {
                            model: SpotifyManager.playlists

                            delegate: GlassSurface {
                                Layout.fillWidth: true
                                implicitHeight: 64
                                surfaceColor: Theme.surfaceContainer
                                radius: Theme.radiusCard

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    spacing: 12

                                    Rectangle {
                                        Layout.preferredWidth: 44
                                        Layout.preferredHeight: 44
                                        radius: Theme.radiusSmall
                                        color: Theme.surfaceContainerHighest
                                        clip: true

                                        RoundedImage {
                                            anchors.fill: parent
                                            radius: Theme.radiusSmall
                                            source: modelData.coverUrl || ""
                                            fillMode: Image.PreserveAspectCrop
                                        }

                                        Icon {
                                            anchors.centerIn: parent
                                            name: "queue"
                                            size: 20
                                            color: Theme.textTertiary
                                            visible: !modelData.coverUrl
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.name || ""
                                            font.pixelSize: Theme.fontSizeBody
                                            font.bold: true
                                            color: Theme.textPrimary
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            text: Theme.countLabel(modelData.trackCount || modelData.totalTracks || 0, qsTr("трек"), qsTr("трека"), qsTr("треков"))
                                            font.pixelSize: Theme.fontSizeCaption
                                            color: Theme.textSecondary
                                        }
                                    }

                                    ExpressiveButton {
                                        variant: "tonal"
                                        iconName: "queue"
                                        text: qsTr("Импорт в Pulse")
                                        onClicked: {
                                            SpotifyManager.importPlaylist(modelData.id, modelData.name || "");
                                        }
                                    }

                                    ExpressiveButton {
                                        variant: "filled"
                                        iconName: "explore"
                                        text: qsTr("Открыть и скачать")
                                        onClicked: {
                                            root.activeTab = 0;
                                            SpotifyManager.openUserPlaylistById(modelData.id, modelData.name || "", modelData.coverUrl || "");
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Диалог подтверждения удаления локального трека с ПК
    Dialog {
        id: deleteSingleTrackDialog
        property string targetArtist: ""
        property string targetTitle: ""

        anchors.centerIn: parent
        modal: true
        width: 420
        header: null
        footer: null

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
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
        }

        background: GlassSurface {
            radius: Theme.radiusLarge
            elevationShadow: true
        }

        contentItem: ColumnLayout {
            spacing: 16

            RowLayout {
                spacing: 12
                Rectangle {
                    Layout.preferredWidth: 42
                    Layout.preferredHeight: 42
                    radius: 21
                    color: Qt.rgba(255/255, 82/255, 82/255, 0.16)
                    Icon {
                        anchors.centerIn: parent
                        name: "delete"
                        size: 22
                        color: "#FF5252"
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: qsTr("Удалить скачанный трек?")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeTitle
                        font.bold: true
                        color: Theme.textPrimary
                    }
                    Text {
                        text: deleteSingleTrackDialog.targetArtist + " — " + deleteSingleTrackDialog.targetTitle
                        font.pixelSize: Theme.fontSizeCaption
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }

            Text {
                text: qsTr("Файл трека будет удалён с диска (перемещён в корзину Windows). Вы сможете скачать его снова в любое время.")
                font.pixelSize: Theme.fontSizeBody
                color: Theme.textPrimary
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 10

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Отмена")
                    onClicked: deleteSingleTrackDialog.close()
                }

                ExpressiveButton {
                    variant: "filled"
                    text: qsTr("Удалить с ПК")
                    onClicked: {
                        var artist = deleteSingleTrackDialog.targetArtist;
                        var title = deleteSingleTrackDialog.targetTitle;
                        var ok = SpotifyManager.deleteLocalTrack(artist, title);
                        if (ok) {
                            root.showToastRequested(qsTr("Трек перемещён в корзину"));
                        } else {
                            root.showToastRequested(qsTr("Трек удалён"));
                        }
                        deleteSingleTrackDialog.close();
                    }
                }
            }
        }
    }

    // Компонент пункта меню конкретного исполнителя
    Component {
        id: artistItemComponent
        MenuItem {
            property string artistName: ""
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/person.svg"
            onTriggered: {
                spotifyTrackMenu.close();
                root.openArtistSearch(artistName);
            }
        }
    }

    // Выпадающее контекстное меню действий с треком (Стиль как на Скриншоте 3)
    ExpressiveMenu {
        id: spotifyTrackMenu
        property var trackData: null
        property bool isLocal: false
        property bool isLiked: false
        property int trackIndex: -1
        property string sourceView: "playlist" // "playlist", "search", "liked"
        property var artistsList: []

        function updateArtistsSubMenu(arts) {
            while (artistSubMenu.count > 0) {
                artistSubMenu.removeItem(artistSubMenu.itemAt(0));
            }
            if (!arts || arts.length <= 1) return;
            for (var i = 0; i < arts.length; ++i) {
                var artName = arts[i];
                var mi = artistItemComponent.createObject(artistSubMenu, {
                    "text": artName,
                    "artistName": artName
                });
                if (mi) {
                    artistSubMenu.addItem(mi);
                }
            }
        }

        function openForTrack(track, local, liked, idx, view, sourceItem) {
            trackData = track;
            isLocal = local;
            isLiked = liked;
            trackIndex = idx;
            sourceView = view;
            artistsList = root.getTrackArtists(track);
            updateArtistsSubMenu(artistsList);
            if (sourceItem) {
                popup(sourceItem, -width + sourceItem.width, sourceItem.height + 4);
            } else {
                popup();
            }
        }

        MenuItem {
            text: qsTr("Воспроизвести сейчас")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/play_arrow.svg"
            onTriggered: {
                if (!spotifyTrackMenu.trackData) return;
                if (spotifyTrackMenu.sourceView === "search") {
                    SpotifyManager.playSearchResultTrack(spotifyTrackMenu.trackIndex, root.player);
                } else if (spotifyTrackMenu.sourceView === "liked") {
                    SpotifyManager.playLikedTrack(spotifyTrackMenu.trackIndex, root.player);
                } else {
                    SpotifyManager.playPlaylistTrack(spotifyTrackMenu.trackIndex, root.player);
                }
            }
        }

        MenuItem {
            text: qsTr("Воспроизвести следующим")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/skip_next.svg"
            onTriggered: {
                if (!spotifyTrackMenu.trackData) return;
                var t = spotifyTrackMenu.trackData;
                var item = {
                    "title": t.title || "",
                    "artist": t.artist || "",
                    "album": t.album || "",
                    "duration": t.durationMs || 0,
                    "durationMs": t.durationMs || 0,
                    "coverUri": t.coverUrl || "",
                    "isOnline": !spotifyTrackMenu.isLocal,
                    "filePath": spotifyTrackMenu.isLocal ? SpotifyManager.findLocalTrackPath(t.artist, t.title) : ("online:" + (t.artist || "") + " - " + (t.title || ""))
                };
                root.player.playNextInQueue(item);
                root.showToastRequested(qsTr("«%1» будет воспроизведён следующим").arg(t.title || ""));
            }
        }

        MenuItem {
            text: qsTr("Добавить в очередь")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/queue_music.svg"
            onTriggered: {
                if (!spotifyTrackMenu.trackData) return;
                var t = spotifyTrackMenu.trackData;
                var item = {
                    "title": t.title || "",
                    "artist": t.artist || "",
                    "album": t.album || "",
                    "duration": t.durationMs || 0,
                    "durationMs": t.durationMs || 0,
                    "coverUri": t.coverUrl || "",
                    "isOnline": !spotifyTrackMenu.isLocal,
                    "filePath": spotifyTrackMenu.isLocal ? SpotifyManager.findLocalTrackPath(t.artist, t.title) : ("online:" + (t.artist || "") + " - " + (t.title || ""))
                };
                root.player.addToQueue(item);
                root.showToastRequested(qsTr("«%1» добавлен в очередь").arg(t.title || ""));
            }
        }

        MenuItem {
            text: qsTr("Сейчас играет · Текст песни")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/lyrics.svg"
            onTriggered: {
                if (!spotifyTrackMenu.trackData) return;
                if (spotifyTrackMenu.sourceView === "search") {
                    SpotifyManager.playSearchResultTrack(spotifyTrackMenu.trackIndex, root.player);
                } else if (spotifyTrackMenu.sourceView === "liked") {
                    SpotifyManager.playLikedTrack(spotifyTrackMenu.trackIndex, root.player);
                } else {
                    SpotifyManager.playPlaylistTrack(spotifyTrackMenu.trackIndex, root.player);
                }
                root.openNowPlayingRequested();
            }
        }

        MenuSeparator {}

        MenuItem {
            text: spotifyTrackMenu.isLiked ? qsTr("Удалить из любимых треков") : qsTr("Добавить в любимые треки")
            icon.source: spotifyTrackMenu.isLiked ? "qrc:/qt/qml/MusicPlayer/resources/icons/favorite_border.svg" : "qrc:/qt/qml/MusicPlayer/resources/icons/favorite.svg"
            onTriggered: {
                if (!spotifyTrackMenu.trackData) return;
                var t = spotifyTrackMenu.trackData;
                SpotifyManager.toggleSpotifyTrackLiked(t.id || "", t.artist || "", t.title || "", t.album || "", t.coverUrl || "", t.durationMs || 0);
                spotifyTrackMenu.isLiked = !spotifyTrackMenu.isLiked;
                root.showToastRequested(spotifyTrackMenu.isLiked ? qsTr("Добавлено в любимые треки") : qsTr("Удалено из любимых"));
            }
        }

        // Пункт «Перейти к исполнителю»: если автор один — переход в 1 клик
        MenuItem {
            id: singleArtistMenuItem
            visible: !spotifyTrackMenu.artistsList || spotifyTrackMenu.artistsList.length <= 1
            text: {
                var arts = spotifyTrackMenu.artistsList;
                var singleName = (arts && arts.length === 1) ? arts[0] : (spotifyTrackMenu.trackData ? spotifyTrackMenu.trackData.artist : "");
                return singleName ? qsTr("Перейти к исполнителю: %1").arg(singleName) : qsTr("Перейти к исполнителю");
            }
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/person.svg"
            onTriggered: {
                if (!spotifyTrackMenu.trackData) return;
                var arts = spotifyTrackMenu.artistsList;
                var singleName = (arts && arts.length === 1) ? arts[0] : (spotifyTrackMenu.trackData.artist || "");
                root.openArtistSearch(singleName);
            }
        }

        // Если авторов несколько — каскадное подменю с выбором
        ExpressiveMenu {
            id: artistSubMenu
            title: qsTr("Перейти к исполнителю")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/person.svg"
            visible: spotifyTrackMenu.artistsList && spotifyTrackMenu.artistsList.length > 1
        }

        MenuItem {
            text: qsTr("Перейти к альбому")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/album.svg"
            onTriggered: {
                if (!spotifyTrackMenu.trackData) return;
                var t = spotifyTrackMenu.trackData;
                if (t.albumId) {
                    SpotifyManager.openAlbumById(t.albumId, t.album || "", t.coverUrl || "");
                } else if (t.album) {
                    root.activeTab = 0;
                    root.searchFilter = "albums";
                    searchInput.text = t.album;
                    SpotifyManager.searchSpotify(t.album);
                }
            }
        }

        MenuSeparator {}

        MenuItem {
            visible: !spotifyTrackMenu.isLocal
            text: qsTr("Скачать на ПК")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/download.svg"
            onTriggered: {
                if (!spotifyTrackMenu.trackData) return;
                var t = spotifyTrackMenu.trackData;
                var coverUrl = t.coverUrl || (SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.coverUrl) || "";
                var albumName = t.album || (SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.name) || "";
                SpotifyManager.downloadSingleTrack(t.artist || "", t.title || "", coverUrl, albumName);
                root.showToastRequested(qsTr("Запуск скачивания: %1 — %2").arg(t.artist).arg(t.title));
            }
        }

        MenuItem {
            visible: spotifyTrackMenu.isLocal
            text: qsTr("Удалить трек с ПК")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/delete.svg"
            onTriggered: {
                if (!spotifyTrackMenu.trackData) return;
                deleteSingleTrackDialog.targetArtist = spotifyTrackMenu.trackData.artist || "";
                deleteSingleTrackDialog.targetTitle = spotifyTrackMenu.trackData.title || "";
                deleteSingleTrackDialog.open();
            }
        }

        MenuItem {
            text: qsTr("Копировать «Исполнитель — Трек»")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/menu_book.svg"
            onTriggered: {
                if (!spotifyTrackMenu.trackData) return;
                var text = (spotifyTrackMenu.trackData.artist || "") + " — " + (spotifyTrackMenu.trackData.title || "");
                SpotifyManager.copyToClipboard(text);
                root.showToastRequested(qsTr("Скопировано: %1").arg(text));
            }
        }

        MenuItem {
            text: qsTr("Копировать ссылку Spotify")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/spotify.svg"
            onTriggered: {
                if (!spotifyTrackMenu.trackData) return;
                var t = spotifyTrackMenu.trackData;
                var link = t.uri || "";
                if (t.id && !t.id.startsWith("spotify:")) {
                    link = "https://open.spotify.com/track/" + t.id;
                } else if (link.startsWith("spotify:track:")) {
                    link = "https://open.spotify.com/track/" + link.replace("spotify:track:", "");
                } else {
                    link = "https://open.spotify.com/search/" + encodeURIComponent((t.artist || "") + " " + (t.title || ""));
                }
                SpotifyManager.copyToClipboard(link);
                root.showToastRequested(qsTr("Ссылка скопирована"));
            }
        }
    }
}
