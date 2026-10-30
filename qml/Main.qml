import QtQuick
import QtQuick.Controls
import QtQuick.Controls.impl
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQuick.Effects
import Qt.labs.platform as Platform
import MusicPlayer
import "components"
import "pages"

ApplicationWindow {
    id: root

    width: 1240
    height: 800
    minimumWidth: isMiniPlayer ? 320 : 800
    minimumHeight: isMiniPlayer ? 100 : 600
    flags: isMiniPlayer ? (Qt.Window | Qt.WindowStaysOnTopHint) : Qt.Window
    visible: true
    title: qsTr("Music Player")

    color: Theme.background

    palette.window: Theme.surface
    palette.windowText: Theme.textPrimary
    palette.base: Theme.surfaceContainerHigh
    palette.text: Theme.textPrimary
    palette.button: Theme.surfaceContainerHigh
    palette.buttonText: Theme.textPrimary
    palette.highlight: Theme.primaryContainer
    palette.highlightedText: Theme.primaryContainerText
    palette.light: Theme.surfaceContainerHighest
    palette.mid: Theme.outlineVariant
    palette.dark: Theme.surfaceContainerLow

    AmbientBackdrop {
        id: appBackdrop
        anchors.fill: parent
        z: -2
        Component.onCompleted: Theme.backdropItem = appBackdrop
    }

    property bool isMiniPlayer: false
    property int normalWidth: 1240
    property int normalHeight: 800

    // Режим фокуса: только активный трек с обложкой и караоке рядом
    property bool focusTrackKaraokeMode: false
    property int savedSectionBeforeFocus: 0

    // Панель очереди воспроизведения (Queue Drawer)
    property bool queueDrawerOpen: false

    function toggleQueueDrawer() {
        queueDrawerOpen = !queueDrawerOpen;
    }

    function handleShuffleButtonClicked() {
        if (player.queueCount === 0) {
            if (trackModel.count > 0) {
                player.shuffle = true;
                player.setQueue(trackModel.getAllTracksAsList(), Math.floor(Math.random() * trackModel.count));
                player.play();
            }
            return;
        }

        if (!player.isPlaying) {
            player.shuffle = true;
            player.reshuffleQueue();
            player.playQueueIndex(0);
            player.play();
        } else {
            player.toggleShuffle();
        }
    }

    function toggleMiniPlayer() {
        if (!isMiniPlayer) {
            normalWidth = root.width;
            normalHeight = root.height;
            isMiniPlayer = true;
            root.width = 380;
            root.height = 135;
        } else {
            isMiniPlayer = false;
            root.width = normalWidth;
            root.height = normalHeight;
        }
    }

    function openTagEditorForTrack(filePath) {
        if (!filePath) return;
        var props = player.getTrackProperties(filePath);
        tagEditorDialog.filePath = filePath;
        tagEditorDialog.editTitle = props.title || "";
        tagEditorDialog.editArtist = props.artist || "";
        tagEditorDialog.editAlbum = props.album || "";
        tagEditorDialog.editYear = props.year > 0 ? ("" + props.year) : "";
        tagEditorDialog.editGenre = props.genre || "";
        tagEditorDialog.editTrackNumber = props.trackNumber > 0 ? ("" + props.trackNumber) : "";
        tagEditorDialog.open();
    }

    function toggleFocusTrackKaraoke() {
        if (!focusTrackKaraokeMode) {
            savedSectionBeforeFocus = currentSection;
            focusTrackKaraokeMode = true;
            currentSection = 4;
        } else {
            focusTrackKaraokeMode = false;
            currentSection = savedSectionBeforeFocus !== undefined ? savedSectionBeforeFocus : 0;
        }
    }

    // Горячая клавиша Ctrl+M для переключения режима компактного мини-плеера
    Shortcut {
        sequence: "Ctrl+M"
        onActivated: root.toggleMiniPlayer()
    }

    // Горячая клавиша Ctrl+K для режима фокуса «Трек + Караоке»
    Shortcut {
        sequence: "Ctrl+K"
        onActivated: root.toggleFocusTrackKaraoke()
    }

    // Горячая клавиша Ctrl+Q для открытия/закрытия очереди воспроизведения
    Shortcut {
        sequence: "Ctrl+Q"
        onActivated: root.toggleQueueDrawer()
    }

    // Выход из режима фокуса или закрытие панели очереди по Escape
    Shortcut {
        sequence: "Escape"
        enabled: root.focusTrackKaraokeMode || root.queueDrawerOpen
        onActivated: {
            if (root.queueDrawerOpen) {
                root.queueDrawerOpen = false;
            } else if (root.focusTrackKaraokeMode) {
                root.toggleFocusTrackKaraoke();
            }
        }
    }

    onClosing: (close) => {
        if (player.closeToTray) {
            close.accepted = false;
            root.hide();
        } else {
            // Сохраняем сессию с текущей позицией и статусом воспроизведения перед выходом
            player.saveSession();
            Qt.quit();
        }
    }

    // 0: Треки, 1: Альбомы, 2: Исполнители, 3: Папки
    property int currentSection: 0

    // Сворачиваемая боковая панель и карточка текущего трека (в стиле Spotify)
    property bool sidebarCollapsed: false
    property bool nowPlayingCollapsed: !player.hasTrack
    property bool nowPlayingOpen: false

    // Выбранный альбом для детального просмотра (-1 = сетка альбомов)
    property int selectedAlbumId: -1
    property var selectedAlbumData: null

    // Выбранный исполнитель для детального просмотра (-1 = список исполнителей)
    property int selectedArtistId: -1
    property var selectedArtistData: null

    AudioPlayer {
        id: player
    }

    IntegrationManager {
        id: integrationManager
        player: player
    }

    // Обработка событий аудиоплеера
    Connections {
        target: player
        function onCoverArtUrlChanged() {
            if (player.hasCover && player.coverArtUrl !== "") {
                PaletteExtractor.extractFromUrl(player.coverArtUrl);
            } else {
                PaletteExtractor.resetToDefault();
            }
        }
        function onTrackPlaybackError(filePath, errorString) {
            showToast(qsTr("Ошибка воспроизведения: %1").arg(errorString));
        }
    }

    // ================== ИКОНКА В СИСТЕМНОМ ТРЕЕ WINDOWS ==================
    Platform.SystemTrayIcon {
        id: trayIcon
        visible: true
        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icon.png"
        tooltip: player.hasTrack ? (player.trackTitle + " — " + player.artist) : qsTr("Music Player")

        menu: Platform.Menu {
            Platform.MenuItem {
                text: root.visible ? qsTr("Свернуть в трей") : qsTr("Открыть окно плеера")
                onTriggered: {
                    if (root.visible) {
                        root.hide();
                    } else {
                        root.show();
                        root.raise();
                        root.requestActivate();
                    }
                }
            }

            Platform.MenuItem {
                text: root.isMiniPlayer ? qsTr("Обычный размер окна") : qsTr("Компактный мини-плеер")
                onTriggered: root.toggleMiniPlayer()
            }

            Platform.MenuSeparator {}

            Platform.MenuItem {
                text: player.isPlaying ? qsTr("Пауза") : qsTr("Воспроизведение")
                onTriggered: player.togglePlayPause()
            }

            Platform.MenuItem {
                text: qsTr("Следующий трек")
                enabled: player.hasTrack
                onTriggered: player.playNext()
            }

            Platform.MenuItem {
                text: qsTr("Предыдущий трек")
                enabled: player.hasTrack
                onTriggered: player.playPrevious()
            }

            Platform.MenuSeparator {}

            Platform.MenuItem {
                text: qsTr("Выход")
                onTriggered: {
                    player.stop();
                    player.saveSession();
                    Qt.quit();
                }
            }
        }

        onActivated: (reason) => {
            if (reason === Platform.SystemTrayIcon.Trigger || reason === Platform.SystemTrayIcon.DoubleClick) {
                if (root.visible) {
                    root.hide();
                } else {
                    root.show();
                    root.raise();
                    root.requestActivate();
                }
            }
        }
    }

    // ================== МУЛЬТИМЕДИЙНЫЕ КЛАВИШИ КЛАВИАТУРЫ ==================
    Shortcut {
        sequence: "Media Play"
        onActivated: player.play()
    }
    Shortcut {
        sequence: "Media Pause"
        onActivated: player.pause()
    }
    Shortcut {
        sequence: "Media Toggle Play Pause"
        onActivated: player.togglePlayPause()
    }
    Shortcut {
        sequence: "Media Next"
        onActivated: player.playNext()
    }
    Shortcut {
        sequence: "Media Previous"
        onActivated: player.playPrevious()
    }
    Shortcut {
        sequence: "Space"
        onActivated: {
            if (!searchInput.activeFocus && !(root.activeFocusItem && (root.activeFocusItem instanceof TextInput || root.activeFocusItem instanceof TextEdit))) {
                player.togglePlayPause();
            }
        }
    }
    Shortcut {
        sequence: "Ctrl+Right"
        onActivated: player.playNext()
    }
    Shortcut {
        sequence: "Ctrl+Left"
        onActivated: player.playPrevious()
    }
    Shortcut {
        sequence: "Ctrl+Up"
        onActivated: player.setVolume(Math.min(1.0, Math.round((player.volume + 0.02) * 50) / 50))
    }
    Shortcut {
        sequence: "Ctrl+Down"
        onActivated: player.setVolume(Math.max(0.0, Math.round((player.volume - 0.02) * 50) / 50))
    }
    Shortcut {
        sequence: "Ctrl+L"
        onActivated: root.nowPlayingOpen = !root.nowPlayingOpen
    }

    TrackListModel {
        id: trackModel
    }

    TrackListModel { id: libraryTotals }
    AlbumListModel { id: albumTotals }

    TrackListModel {
        id: albumTrackModel
    }

    TrackListModel {
        id: artistTrackModel
    }

    TrackListModel {
        id: favoriteTrackModel
        Component.onCompleted: showFavoriteTracks()
    }

    AlbumListModel {
        id: albumModel
    }

    ArtistListModel {
        id: artistModel
    }

    FolderModel {
        id: folderModel
    }

    LibraryScanner {
        id: scanner
        onIsScanningChanged: {
            if (!isScanning) {
                artistImageManager.fetchPhotosForAllArtists();
            }
        }
    }

    LyricsManager {
        id: lyricsManager
    }

    StatsManager {
        id: statsManager
    }

    PlaylistManager {
        id: playlistManager
    }

    ArtistImageManager {
        id: artistImageManager
        onArtistPhotoUpdated: (artistId, coverUri) => {
            if (root.selectedArtistId === artistId && root.selectedArtistData) {
                var d = Object.assign({}, root.selectedArtistData);
                d.coverUri = coverUri;
                d.hasPhoto = true;
                root.selectedArtistData = d;
            }
        }
    }

    EqualizerManager {
        id: eqManager
        onPreampFactorChanged: (factor) => player.setPreampFactor(factor)
        Component.onCompleted: player.setPreampFactor(eqManager.effectivePreampFactor())
    }

    SpatialAudioManager {
        id: spatialManager
    }

    WhisperGenerator {
        id: whisperGenerator
    }

    Connections {
        target: player
        function onCurrentFilePathChanged() {
            if (player.hasTrack) {
                lyricsManager.loadLyricsForTrack(
                    player.currentFilePath,
                    player.artist,
                    player.trackTitle,
                    player.album,
                    player.duration
                );
            } else {
                lyricsManager.clear();
            }
        }
        function onHasTrackChanged() {
            if (player.hasTrack && player.currentFilePath !== "") {
                lyricsManager.loadLyricsForTrack(
                    player.currentFilePath,
                    player.artist,
                    player.trackTitle,
                    player.album,
                    player.duration
                );
                // При старте первого воспроизведения плавно раскрываем панель «Сейчас играет»
                if (root.nowPlayingCollapsed) {
                    root.nowPlayingCollapsed = false;
                }
            } else if (!player.hasTrack) {
                lyricsManager.clear();
            }
        }
        function onPositionChanged(pos) {
            lyricsManager.updatePosition(pos);
        }
    }

    // Диалог выбора .lrc файла вручную
    FileDialog {
        id: lrcFileDialog
        title: qsTr("Выберите файл текста (.lrc)")
        nameFilters: [
            qsTr("Файлы текстов (*.lrc *.txt)"),
            qsTr("Все файлы (*.*)")
        ]
        fileMode: FileDialog.OpenFile
        onAccepted: lyricsManager.loadLrcFromFile(selectedFile)
    }

    // Диалог сохранения .lrc файла в произвольное место
    FileDialog {
        id: saveLrcFileDialog
        title: qsTr("Сохранить файл текста (.lrc)")
        nameFilters: [
            qsTr("Файлы текстов песен (*.lrc)"),
            qsTr("Все файлы (*.*)")
        ]
        fileMode: FileDialog.SaveFile
        defaultSuffix: "lrc"
        currentFolder: lyricsManager.suggestedFolderUrl
        currentFile: lyricsManager.suggestedFileUrl
        onAccepted: lyricsManager.saveLrcToFile(selectedFile)
    }

    // Диалог экспорта плейлиста в файл .m3u8
    FileDialog {
        id: exportPlaylistDialog
        title: qsTr("Экспорт плейлиста в .m3u8")
        nameFilters: [
            qsTr("Файлы плейлистов (*.m3u8 *.m3u)"),
            qsTr("Все файлы (*.*)")
        ]
        fileMode: FileDialog.SaveFile
        defaultSuffix: "m3u8"
        property int playlistIdToExport: 1
        onAccepted: {
            if (playlistManager.exportPlaylistToM3u(playlistIdToExport, selectedFile)) {
                dailyPlaylistSection.statusMessage = qsTr("Плейлист успешно экспортирован в .m3u8!");
                statusTimer.restart();
            }
        }
    }

    // Диалог импорта плейлиста из файла .m3u8
    FileDialog {
        id: importPlaylistDialog
        title: qsTr("Импорт плейлиста из .m3u8 / .m3u")
        nameFilters: [
            qsTr("Файлы плейлистов (*.m3u8 *.m3u)"),
            qsTr("Все файлы (*.*)")
        ]
        fileMode: FileDialog.OpenFile
        onAccepted: {
            var newId = playlistManager.importPlaylistFromM3u(selectedFile);
            if (newId > 0) {
                dailyPlaylistSection.statusMessage = qsTr("Плейлист успешно импортирован!");
                statusTimer.restart();
            }
        }
    }

    Component.onCompleted: {
        if (folderModel.count > 0) {
            scanner.rescanAll();
        }
        artistImageManager.fetchPhotosForAllArtists();
    }

    Component.onDestruction: {
        player.saveSession();
    }

    // Системный диалог выбора отдельного файла
    FileDialog {
        id: fileDialog
        title: qsTr("Выберите аудиофайл")
        nameFilters: [
            qsTr("Аудиофайлы (*.mp3 *.flac *.wav *.ogg *.m4a)"),
            qsTr("MP3 файлы (*.mp3)"),
            qsTr("FLAC файлы (*.flac)"),
            qsTr("WAV файлы (*.wav)"),
            qsTr("OGG файлы (*.ogg)"),
            qsTr("M4A файлы (*.m4a)"),
            qsTr("Все файлы (*.*)")
        ]
        fileMode: FileDialog.OpenFile
        onAccepted: player.openFile(selectedFile)
    }

    // Системный диалог выбора папки для библиотеки
    FolderDialog {
        id: folderDialog
        title: qsTr("Выберите папку с музыкой для добавления в библиотеку")
        onAccepted: {
            scanner.addFolder(selectedFolder);
        }
    }

    // ================== ГЛОБАЛЬНОЕ КОНТЕКСТНОЕ МЕНЮ ТРЕКА (ПКМ) ==================
    Menu {
        id: trackContextMenu
        property var targetTrack: null
        transformOrigin: Item.TopLeft

        function openForTrack(trackData, arg1, arg2, arg3) {
            targetTrack = trackData;
            var overlayItem = Overlay.overlay || root.contentItem;
            // Если передан sourceItem и относительные координаты (x, y)
            if (arg1 && typeof arg1 === "object" && typeof arg2 === "number" && typeof arg3 === "number") {
                var pt = arg1.mapToItem(overlayItem, arg2, arg3);
                popup(overlayItem, pt.x, pt.y);
            } else if (typeof arg1 === "number" && typeof arg2 === "number") {
                popup(overlayItem, arg1, arg2);
            } else {
                popup();
            }
        }

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(180); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.93; to: 1.0; duration: Theme.duration(180); easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(120); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.96; duration: Theme.duration(120); easing.type: Easing.InCubic }
            }
        }

        background: Rectangle {
            implicitWidth: 280
            color: Qt.rgba(Theme.surfaceContainerHighest.r, Theme.surfaceContainerHighest.g, Theme.surfaceContainerHighest.b, 0.92)
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1
            radius: Theme.radiusLarge

            // Тонкий внутренний блик для эффекта полупрозрачного стекла
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusLarge - 1
                color: "transparent"
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(255, 255, 255, 0.45)
                border.width: 1
            }
        }

        delegate: MenuItem {
            id: menuItem
            implicitWidth: 280
            implicitHeight: 38

            contentItem: RowLayout {
                spacing: 10
                anchors.leftMargin: 10
                anchors.rightMargin: 12

                AppIcon {
                    name: (menuItem.icon && menuItem.icon.name) ? menuItem.icon.name : (menuItem.action && menuItem.action.icon ? menuItem.action.icon.name : "")
                    size: 16
                    iconColor: menuItem.highlighted ? Theme.accent : Theme.textSecondary
                    visible: name !== ""
                    Behavior on iconColor { ColorAnimation { duration: Theme.duration(120) } }
                }

                Text {
                    Layout.fillWidth: true
                    text: menuItem.text
                    font.pixelSize: Theme.fontBody
                    font.family: Theme.fontFamily
                    color: menuItem.highlighted ? Theme.accent : Theme.textPrimary
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight

                    Behavior on color { ColorAnimation { duration: Theme.duration(120) } }
                }
            }

            background: Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: Theme.radiusSmall
                color: menuItem.highlighted
                    ? (Theme.isDark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.08))
                    : "transparent"

                Behavior on color { ColorAnimation { duration: Theme.duration(120) } }
            }
        }

        Action {
            text: qsTr("Воспроизвести сейчас")
            icon.name: "play_arrow"
            onTriggered: {
                if (trackContextMenu.targetTrack && trackContextMenu.targetTrack.filePath) {
                    player.playTrack(trackContextMenu.targetTrack.filePath);
                }
            }
        }

        Action {
            text: qsTr("Воспроизвести следующим")
            icon.name: "skip_next"
            onTriggered: {
                if (trackContextMenu.targetTrack) {
                    player.playNextInQueue(trackContextMenu.targetTrack);
                }
            }
        }

        Action {
            text: qsTr("Добавить в очередь")
            icon.name: "queue"
            onTriggered: {
                if (trackContextMenu.targetTrack) {
                    player.addToQueue(trackContextMenu.targetTrack);
                }
            }
        }

        Action {
            text: qsTr("Трек и караоке · Ctrl+K")
            icon.name: "lyrics"
            onTriggered: {
                if (trackContextMenu.targetTrack && trackContextMenu.targetTrack.filePath) {
                    player.playTrack(trackContextMenu.targetTrack.filePath);
                }
                if (!root.focusTrackKaraokeMode) {
                    root.toggleFocusTrackKaraoke();
                }
            }
        }

        MenuSeparator {
            contentItem: Rectangle {
                implicitHeight: 1
                color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
            }
        }

        Action {
            text: qsTr("Добавить в плейлист...")
            icon.name: "add"
            onTriggered: {
                if (trackContextMenu.targetTrack) {
                    addToPlaylistDialog.trackToAdd = trackContextMenu.targetTrack;
                    addToPlaylistDialog.open();
                }
            }
        }

        MenuSeparator {
            contentItem: Rectangle {
                implicitHeight: 1
                color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
            }
        }

        Action {
            text: qsTr("Показать в Проводнике")
            icon.name: "folder"
            onTriggered: {
                if (trackContextMenu.targetTrack && trackContextMenu.targetTrack.filePath) {
                    player.showInExplorer(trackContextMenu.targetTrack.filePath);
                }
            }
        }

        Action {
            text: qsTr("Свойства файла...")
            icon.name: "audio_file"
            onTriggered: {
                if (trackContextMenu.targetTrack && trackContextMenu.targetTrack.filePath) {
                    propertiesDialog.trackData = player.getTrackProperties(trackContextMenu.targetTrack.filePath);
                    propertiesDialog.open();
                }
            }
        }

        Action {
            text: qsTr("Редактировать теги...")
            icon.name: "edit"
            onTriggered: {
                if (trackContextMenu.targetTrack && trackContextMenu.targetTrack.filePath) {
                    root.openTagEditorForTrack(trackContextMenu.targetTrack.filePath);
                }
            }
        }
    }

    // Диалог редактирования тегов через TagLib
    Dialog {
        id: tagEditorDialog
        property string filePath: ""
        property string editTitle: ""
        property string editArtist: ""
        property string editAlbum: ""
        property string editYear: ""
        property string editGenre: ""
        property string editTrackNumber: ""

        title: qsTr("Редактирование аудиотегов")
        anchors.centerIn: parent
        modal: true
        width: 440
        standardButtons: Dialog.Save | Dialog.Cancel

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(140); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: Theme.duration(140); easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: Rectangle {
            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.92)
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1
            radius: Theme.radiusLarge

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusLarge - 1
                color: "transparent"
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(255, 255, 255, 0.35)
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 10

            Text {
                text: qsTr("Файл: %1").arg(tagEditorDialog.filePath.split("/").pop().split("\\").pop())
                font.pixelSize: Theme.fontCaption
                color: Theme.textSecondary
                elide: Text.ElideMiddle
                Layout.fillWidth: true
            }

            GridLayout {
                columns: 2
                columnSpacing: 12
                rowSpacing: 8
                Layout.fillWidth: true

                Text { text: qsTr("Название:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagTitleInput
                    text: tagEditorDialog.editTitle
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                    background: Rectangle { color: Theme.surfaceVariant; radius: 4; border.color: tagTitleInput.activeFocus ? Theme.accent : Theme.borderLight }
                }

                Text { text: qsTr("Исполнитель:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagArtistInput
                    text: tagEditorDialog.editArtist
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                    background: Rectangle { color: Theme.surfaceVariant; radius: 4; border.color: tagArtistInput.activeFocus ? Theme.accent : Theme.borderLight }
                }

                Text { text: qsTr("Альбом:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagAlbumInput
                    text: tagEditorDialog.editAlbum
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                    background: Rectangle { color: Theme.surfaceVariant; radius: 4; border.color: tagAlbumInput.activeFocus ? Theme.accent : Theme.borderLight }
                }

                Text { text: qsTr("Год:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagYearInput
                    validator: IntValidator { bottom: 0; top: 9999 }
                    Accessible.name: qsTr("Год выпуска")
                    text: tagEditorDialog.editYear
                    color: Theme.textPrimary
                    Layout.preferredWidth: 100
                    background: Rectangle { color: Theme.surfaceVariant; radius: 4; border.color: tagYearInput.activeFocus ? Theme.accent : Theme.borderLight }
                }

                Text { text: qsTr("Жанр:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagGenreInput
                    text: tagEditorDialog.editGenre
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                    background: Rectangle { color: Theme.surfaceVariant; radius: 4; border.color: tagGenreInput.activeFocus ? Theme.accent : Theme.borderLight }
                }

                Text { text: qsTr("Номер трека:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagTrackNumInput
                    validator: IntValidator { bottom: 0; top: 9999 }
                    Accessible.name: qsTr("Номер трека")
                    text: tagEditorDialog.editTrackNumber
                    color: Theme.textPrimary
                    Layout.preferredWidth: 100
                    background: Rectangle { color: Theme.surfaceVariant; radius: 4; border.color: tagTrackNumInput.activeFocus ? Theme.accent : Theme.borderLight }
                }
            }
        }

        onAccepted: {
            var y = parseInt(tagYearInput.text) || 0;
            var num = parseInt(tagTrackNumInput.text) || 0;
            var ok = player.updateTrackTags(
                tagEditorDialog.filePath,
                tagTitleInput.text,
                tagArtistInput.text,
                tagAlbumInput.text,
                y,
                tagGenreInput.text,
                num
            );
            if (ok) {
                showToast(qsTr("Теги сохранены в аудиофайл"));
            } else {
                showToast(qsTr("Не удалось записать теги. Проверьте доступ к файлу и его формат."));
            }
        }
    }

    // Диалог добавления трека в плейлист
    Dialog {
        id: addToPlaylistDialog
        property var trackToAdd: null
        title: qsTr("Добавить в плейлист")
        anchors.centerIn: parent
        modal: true
        width: 360
        standardButtons: Dialog.Close

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(140); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: Theme.duration(140); easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: Rectangle {
            color: Theme.isDark ? "#202024" : Theme.surface
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1
            radius: Theme.radiusLarge

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusLarge - 1
                color: "transparent"
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(255, 255, 255, 0.35)
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 12

            Text {
                text: addToPlaylistDialog.trackToAdd ? (addToPlaylistDialog.trackToAdd.title || "") : ""
                font.pixelSize: Theme.fontBody
                font.bold: true
                color: Theme.textPrimary
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            // Быстрое создание нового плейлиста
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: newPlaylistInput
                    placeholderText: qsTr("Имя нового плейлиста...")
                    Layout.fillWidth: true
                    color: Theme.textPrimary
                    background: Rectangle {
                        color: Theme.surfaceVariant
                        radius: Theme.radiusSmall
                        border.color: newPlaylistInput.activeFocus ? Theme.accent : Theme.borderLight
                    }
                }

                ExpressiveButton {
                    variant: "filled"
                    text: qsTr("Создать")
                    enabled: newPlaylistInput.text.trim().length > 0
                    onClicked: {
                        var newId = playlistManager.createPlaylist(newPlaylistInput.text.trim());
                        if (newId > 0 && addToPlaylistDialog.trackToAdd && addToPlaylistDialog.trackToAdd.id > 0) {
                            playlistManager.addTrackToPlaylist(newId, addToPlaylistDialog.trackToAdd.id);
                        }
                        newPlaylistInput.text = "";
                        addToPlaylistDialog.close();
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.divider
            }

            Text {
                text: qsTr("Существующие плейлисты:")
                font.pixelSize: Theme.fontCaption
                color: Theme.textSecondary
            }

            ListView {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(200, Math.max(40, count * 36))
                clip: true
                model: playlistManager.allPlaylists

                delegate: Rectangle {
                    width: parent ? parent.width : 300
                    height: 34
                    radius: Theme.radiusSmall
                    color: plItemMouse.containsMouse ? Theme.surfaceHover : "transparent"

                    MouseArea {
                        id: plItemMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (addToPlaylistDialog.trackToAdd && addToPlaylistDialog.trackToAdd.id > 0) {
                                playlistManager.addTrackToPlaylist(modelData.id, addToPlaylistDialog.trackToAdd.id);
                            }
                            addToPlaylistDialog.close();
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8

                        Text {
                            text: (modelData.name || "")
                            font.pixelSize: Theme.fontBody
                            color: Theme.textPrimary
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }

                        Text {
                            text: qsTr("%1 тр.").arg(modelData.trackCount || 0)
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textTertiary
                        }
                    }
                }
            }
        }
    }

    // Диалог детальных свойств аудиофайла
    Dialog {
        id: propertiesDialog
        property var trackData: null
        title: qsTr("Свойства аудиофайла")
        anchors.centerIn: parent
        modal: true
        width: Math.min(580, root.width - 32)
        padding: 20

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(140); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: Theme.duration(140); easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.65)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: Rectangle {
            color: Theme.isDark ? "#202024" : Theme.surface
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1
            radius: Theme.radiusLarge

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusLarge - 1
                color: "transparent"
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(255, 255, 255, 0.35)
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                spacing: 12
                Layout.fillWidth: true

                Rectangle {
                    width: 50
                    height: 50
                    radius: Theme.radiusMedium
                    color: Theme.surfaceVariant
                    border.color: Theme.borderLight
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: propertiesDialog.trackData ? (propertiesDialog.trackData.format || "MP3") : qsTr("Аудио")
                        font.pixelSize: 14
                        font.bold: true
                        color: Theme.accent
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: propertiesDialog.trackData ? (propertiesDialog.trackData.title || "") : ""
                        font.pixelSize: Theme.fontSubtitle
                        font.bold: true
                        color: Theme.textPrimary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: propertiesDialog.trackData ? (propertiesDialog.trackData.artist || qsTr("Неизвестный исполнитель")) : ""
                        font.pixelSize: Theme.fontBody
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.divider
            }

            GridLayout {
                columns: 2
                columnSpacing: 16
                rowSpacing: 6
                Layout.fillWidth: true

                Text { text: qsTr("Альбом:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                Text { text: propertiesDialog.trackData ? (propertiesDialog.trackData.album || "—") : "—"; color: Theme.textPrimary; font.pixelSize: Theme.fontCaption; elide: Text.ElideRight; Layout.fillWidth: true }

                Text { text: qsTr("Длительность:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                Text { text: propertiesDialog.trackData ? (propertiesDialog.trackData.durationText || "—") : "—"; color: Theme.textPrimary; font.pixelSize: Theme.fontCaption }

                Text { text: qsTr("Формат / Битрейт:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                Text { text: propertiesDialog.trackData ? (propertiesDialog.trackData.format + "  •  " + propertiesDialog.trackData.bitrate) : "—"; color: Theme.textPrimary; font.pixelSize: Theme.fontCaption }

                Text { text: qsTr("Частота / Каналы:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                Text { text: propertiesDialog.trackData ? (propertiesDialog.trackData.sampleRate + "  •  " + propertiesDialog.trackData.channels) : "—"; color: Theme.textPrimary; font.pixelSize: Theme.fontCaption }

                Text { text: qsTr("Размер файла:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                Text { text: propertiesDialog.trackData ? (propertiesDialog.trackData.fileSizeText || "—") : "—"; color: Theme.textPrimary; font.pixelSize: Theme.fontCaption }

                Text { text: qsTr("Изменён:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                Text { text: propertiesDialog.trackData ? (propertiesDialog.trackData.lastModified || "—") : "—"; color: Theme.textPrimary; font.pixelSize: Theme.fontCaption }

                Text { text: qsTr("Путь к файлу:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                TextEdit {
                    text: propertiesDialog.trackData ? (propertiesDialog.trackData.filePath || "") : ""
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontCaption
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.WrapAnywhere
                    Layout.fillWidth: true
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.divider
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                ExpressiveButton {
                    variant: "tonal"
                    iconName: "edit"
                    text: qsTr("Редактировать теги...")
                    onClicked: {
                        if (propertiesDialog.trackData && propertiesDialog.trackData.filePath) {
                            var pPath = propertiesDialog.trackData.filePath;
                            propertiesDialog.close();
                            root.openTagEditorForTrack(pPath);
                        }
                    }
                }

                ExpressiveButton {
                    variant: "tonal"
                    iconName: "folder_open"
                    text: qsTr("Открыть в Проводнике")
                    onClicked: {
                        if (propertiesDialog.trackData && propertiesDialog.trackData.filePath) {
                            player.showInExplorer(propertiesDialog.trackData.filePath);
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                ExpressiveButton {
                    variant: "filled"
                    text: qsTr("Закрыть")
                    onClicked: propertiesDialog.close()
                }
            }
        }
    }

    // Диалог подтверждения очистки истории прослушиваний
    Dialog {
        id: clearStatsConfirmDialog
        anchors.centerIn: parent
        modal: true
        dim: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(140); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: Theme.duration(140); easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: Rectangle {
            implicitWidth: 380
            implicitHeight: 160
            radius: Theme.radiusCard
            color: Theme.isDark ? "#202024" : Theme.surface
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusCard - 1
                color: "transparent"
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(255, 255, 255, 0.35)
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 16

            Text {
                text: qsTr("Очистить историю?")
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.fontHeader
                font.bold: true
                color: Theme.textPrimary
            }

            Text {
                text: qsTr("Вы действительно хотите удалить все записи о прослушиваниях треков?\nОценки «Нравится/Не нравится» сохранятся.")
                font.pixelSize: Theme.fontBody
                color: Theme.textSecondary
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 10

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Отмена")
                    onClicked: clearStatsConfirmDialog.close()
                }

                ExpressiveButton {
                    variant: "filled"
                    text: qsTr("Очистить")
                    onClicked: {
                        statsManager.clearHistory();
                        clearStatsConfirmDialog.close();
                    }
                }
            }
        }
    }

    // Диалоговое окно эквалайзера с пресетами и регуляторами частот
    Dialog {
        id: equalizerDialog
        anchors.centerIn: parent
        modal: true
        dim: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        width: 580

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.94; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.08 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(140); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.95; duration: Theme.duration(140); easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.6)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: Rectangle {
            radius: Theme.radiusCard
            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.96)
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1

            // Двойной контур в стиле Fluent / Material 3
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusCard - 1
                color: "transparent"
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(255, 255, 255, 0.35)
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 16

            // Верхняя плашка: Иконка + Заголовок + Переключатель Вкл/Выкл + Кнопка закрытия
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    width: 36
                    height: 36
                    radius: Theme.radiusMedium
                    color: eqManager.enabled ? Theme.accentDim : Theme.surfaceVariant
                    border.color: eqManager.enabled ? Theme.accent : Theme.borderLight
                    border.width: 1

                    AppIcon {
                        anchors.centerIn: parent
                        name: "bar_chart"
                        size: 20
                        iconColor: eqManager.enabled ? Theme.accent : Theme.textSecondary
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: qsTr("Эквалайзер")
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontTitle
                        font.bold: true
                        color: Theme.textPrimary
                    }

                    Text {
                        text: eqManager.enabled
                            ? qsTr("Активен: %1 • Предусиление: %2 дБ").arg(eqManager.currentPreset).arg(eqManager.preamp >= 0 ? "+" + eqManager.preamp.toFixed(1) : eqManager.preamp.toFixed(1))
                            : qsTr("Выключен (звук воспроизводится без изменений)")
                        font.pixelSize: Theme.fontCaption
                        color: eqManager.enabled ? Theme.accent : Theme.textTertiary
                    }
                }

                // Переключатель ВКЛ / ВЫКЛ
                Switch {
                    id: eqSwitch
                    checked: eqManager.enabled
                    onToggled: eqManager.enabled = checked
                }

                // Кнопка закрытия окна
                IconButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    iconSize: 18
                    iconName: "close"
                    onClicked: equalizerDialog.close()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.divider
            }

            // Быстрые пресеты звучания
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                opacity: eqManager.enabled ? 1.0 : 0.4
                enabled: eqManager.enabled
                Behavior on opacity { NumberAnimation { duration: Theme.duration(150) } }

                Text {
                    text: qsTr("Пресеты звучания:")
                    font.pixelSize: Theme.fontCaption
                    font.bold: true
                    color: Theme.textSecondary
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: eqManager.presets

                        delegate: Rectangle {
                            id: presetChip
                            width: chipText.implicitWidth + 18
                            height: 28
                            radius: 14
                            color: eqManager.currentPreset === modelData
                                ? Theme.accent
                                : (chipMouse.containsMouse ? Theme.surfaceHover : Theme.surfaceVariant)
                            border.color: eqManager.currentPreset === modelData ? Theme.accent : Theme.borderLight
                            border.width: 1

                            scale: chipMouse.pressed ? 0.95 : (chipMouse.containsMouse ? 1.02 : 1.0)
                            Behavior on scale { NumberAnimation { duration: Theme.duration(100) } }
                            Behavior on color { ColorAnimation { duration: Theme.duration(120) } }

                            MouseArea {
                                id: chipMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: eqManager.setPreset(modelData)
                            }

                            Text {
                                id: chipText
                                anchors.centerIn: parent
                                text: modelData
                                font.pixelSize: 11
                                font.bold: eqManager.currentPreset === modelData
                                color: eqManager.currentPreset === modelData ? Theme.textOnAccent : Theme.textPrimary
                            }
                        }
                    }
                }
            }

            // Полосы частот эквалайзера (5 полос)
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 185
                radius: Theme.radiusMedium
                color: Theme.surfaceVariant
                border.color: Theme.borderLight
                border.width: 1
                opacity: eqManager.enabled ? 1.0 : 0.4
                enabled: eqManager.enabled
                Behavior on opacity { NumberAnimation { duration: Theme.duration(150) } }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 12

                    Repeater {
                        model: eqManager.bands

                        delegate: ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 4

                            // Значение дБ
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: (modelData.gain > 0 ? "+" : "") + Number(modelData.gain).toFixed(1) + " dB"
                                font.pixelSize: 10
                                font.bold: true
                                color: modelData.gain !== 0 ? Theme.accent : Theme.textTertiary
                            }

                            // Вертикальный слайдер
                            Slider {
                                id: bandSlider
                                Layout.alignment: Qt.AlignHCenter
                                Layout.fillHeight: true
                                orientation: Qt.Vertical
                                from: 12.0
                                to: -12.0
                                stepSize: 0.5
                                value: modelData.gain
                                onMoved: eqManager.setBandGain(index, value)

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.NoButton
                                    onWheel: (wheel) => {
                                        var step = 0.5;
                                        var delta = (wheel.angleDelta.y > 0) ? step : -step;
                                        var newGain = Math.max(-12.0, Math.min(12.0, modelData.gain + delta));
                                        eqManager.setBandGain(index, newGain);
                                    }
                                }

                                background: Rectangle {
                                    x: bandSlider.leftPadding + bandSlider.availableWidth / 2 - width / 2
                                    y: bandSlider.topPadding
                                    width: 4
                                    height: bandSlider.availableHeight
                                    radius: 2
                                    color: Theme.sliderGroove

                                    // Отметка нулевого уровня
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 10
                                        height: 1
                                        color: Theme.textTertiary
                                        opacity: 0.5
                                    }
                                }

                                handle: Rectangle {
                                    x: bandSlider.leftPadding + bandSlider.availableWidth / 2 - width / 2
                                    y: bandSlider.topPadding + bandSlider.visualPosition * (bandSlider.availableHeight - height)
                                    width: 16
                                    height: 16
                                    radius: 8
                                    color: bandSlider.hovered ? Theme.textOnAccent : Theme.accent
                                    border.color: Theme.isDark ? Qt.rgba(0,0,0,0.3) : Qt.rgba(1,1,1,0.5)
                                    border.width: 1
                                    scale: bandSlider.pressed ? 1.15 : (bandSlider.hovered ? 1.08 : 1.0)
                                    Behavior on scale { NumberAnimation { duration: Theme.duration(100) } }
                                }
                            }

                            // Частота
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.freq
                                font.pixelSize: 11
                                font.bold: true
                                color: Theme.textPrimary
                            }

                            // Название диапазона
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.label
                                font.pixelSize: 9
                                color: Theme.textTertiary
                            }
                        }
                    }
                }
            }

            // Ползунок предусиления (Preamp)
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                opacity: eqManager.enabled ? 1.0 : 0.4
                enabled: eqManager.enabled
                Behavior on opacity { NumberAnimation { duration: Theme.duration(150) } }

                Text {
                    text: qsTr("Предусиление (Preamp):")
                    font.pixelSize: Theme.fontCaption
                    color: Theme.textSecondary
                }

                Slider {
                    id: preampSlider
                    Layout.fillWidth: true
                    from: -6.0
                    to: 6.0
                    stepSize: 0.5
                    value: eqManager.preamp
                    onMoved: eqManager.preamp = value

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.NoButton
                        onWheel: (wheel) => {
                            var step = 0.5;
                            var delta = (wheel.angleDelta.y > 0) ? step : -step;
                            var newPreamp = Math.max(-6.0, Math.min(6.0, eqManager.preamp + delta));
                            eqManager.preamp = newPreamp;
                        }
                    }

                    background: Rectangle {
                        x: preampSlider.leftPadding
                        y: preampSlider.topPadding + preampSlider.availableHeight / 2 - height / 2
                        width: preampSlider.availableWidth
                        height: 4
                        radius: 2
                        color: Theme.sliderGroove

                        Rectangle {
                            width: preampSlider.visualPosition * parent.width
                            height: parent.height
                            radius: 2
                            color: Theme.accent
                        }
                    }

                    handle: Rectangle {
                        x: preampSlider.leftPadding + preampSlider.visualPosition * (preampSlider.availableWidth - width)
                        y: preampSlider.topPadding + preampSlider.availableHeight / 2 - height / 2
                        width: 14
                        height: 14
                        radius: 7
                        color: preampSlider.hovered ? Theme.textOnAccent : Theme.accent
                    }
                }

                Text {
                    text: (eqManager.preamp >= 0 ? "+" : "") + eqManager.preamp.toFixed(1) + " dB"
                    font.pixelSize: Theme.fontCaption
                    font.bold: true
                    color: eqManager.preamp !== 0 ? Theme.accent : Theme.textTertiary
                    Layout.preferredWidth: 48
                    horizontalAlignment: Text.AlignRight
                }
            }

            // Нижняя панель действий
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4

                ExpressiveButton {
                    variant: "tonal"
                    iconName: "restart_alt"
                    text: qsTr("Сбросить всё (Flat)")
                    onClicked: {
                        eqManager.resetToFlat();
                        eqManager.preamp = 0.0;
                    }
                }

                Item { Layout.fillWidth: true }

                ExpressiveButton {
                    variant: "filled"
                    iconName: "check"
                    text: qsTr("Готово")
                    onClicked: equalizerDialog.close()
                }
            }
        }
    }

    // Мягкий эмбиент-градиент от цвета обложки (PixelPlayer ambient backdrop glow)
    Rectangle {
        anchors.fill: parent
        color: "transparent"
        z: -1

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: parent.height * 0.7
            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                    Behavior on color { ColorAnimation { duration: Theme.duration(500) } }
                }
                GradientStop {
                    position: 0.55
                    color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.04)
                    Behavior on color { ColorAnimation { duration: Theme.duration(500) } }
                }
                GradientStop {
                    position: 1.0
                    color: "transparent"
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 12
        visible: !root.isMiniPlayer

        // ================== ВЕРХНЯЯ ПАНЕЛЬ ==================
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            // Глобальный хоткей Ctrl+F для быстрого перехода к поиску
            Shortcut {
                sequences: [StandardKey.Find, "Ctrl+F"]
                onActivated: {
                    searchInput.forceActiveFocus();
                    searchInput.selectAll();
                }
            }

            // Пружинный разделитель слева для центрирования строки поиска
            Item {
                Layout.fillWidth: true
            }

            // Поле живого поиска по библиотеке (по центру) в стиле Frosted Glass
            Rectangle {
                Layout.preferredWidth: 440
                Layout.maximumWidth: 520
                implicitHeight: 38
                radius: Theme.radiusPill
                color: Theme.liquidGlass ? Theme.alpha(Theme.surfaceContainerHigh, 0.72) : Theme.surfaceVariant
                border.color: searchInput.activeFocus ? Theme.primary : Theme.glassBorder
                border.width: 1

                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                // Верхний оптический блик по краю поиска
                Rectangle {
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.topMargin: 1
                    width: parent.width * 0.75
                    height: 1
                    radius: 0.5
                    color: Qt.rgba(1, 1, 1, Theme.isDark ? 0.16 : 0.40)
                    visible: Theme.liquidGlass
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 10
                    spacing: 8

                    AppIcon {
                        name: "search"
                        implicitWidth: 16
                        implicitHeight: 16
                        iconColor: Theme.textTertiary
                    }

                    TextInput {
                        id: searchInput
                        Accessible.name: qsTr("Поиск по музыкальной библиотеке")
                        Layout.fillWidth: true
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontBody
                        clip: true
                        selectByMouse: true

                        Text {
                            anchors.fill: parent
                            text: qsTr("Поиск треков, альбомов, артистов...")
                            color: Theme.textTertiary
                            font.pixelSize: Theme.fontBody
                            visible: !searchInput.text && !searchInput.activeFocus
                            verticalAlignment: Text.AlignVCenter
                        }

                        Keys.onEscapePressed: {
                            if (text !== "") {
                                text = "";
                            } else {
                                focus = false;
                            }
                        }

                        onTextChanged: {
                            trackModel.filterText = text;
                            albumModel.filterText = text;
                            artistModel.filterText = text;
                            favoriteTrackModel.filterText = text;
                            if (text.trim().length > 0) {
                                root.currentSection = 0;
                            }
                        }
                    }

                    // Индикатор количества найденных совпадений
                    Rectangle {
                        visible: searchInput.text !== ""
                        implicitHeight: 18
                        implicitWidth: resultCountText.implicitWidth + 10
                        radius: 9
                        color: Theme.accentDim
                        border.color: Theme.accent
                        border.width: 1

                        Text {
                            id: resultCountText
                            anchors.centerIn: parent
                            text: trackModel.count
                            font.pixelSize: 10
                            font.bold: true
                            color: Theme.accent
                        }
                    }

                    // Кнопка очистки поиска
                    Button {
                        visible: searchInput.text !== ""
                        Accessible.name: qsTr("Очистить поиск")
                        implicitWidth: 22
                        implicitHeight: 22
                        onClicked: {
                            searchInput.text = "";
                            searchInput.forceActiveFocus();
                        }
                        background: Rectangle {
                            color: "transparent"
                        }
                        contentItem: Text {
                            text: "×"
                            font.pixelSize: 18
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }

            // Пружинный разделитель справа для центрирования строки поиска
            Item {
                Layout.fillWidth: true
            }
        }

        // Индикатор прогресса сканирования библиотеки
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: scanner.isScanning ? 36 : 0
            visible: scanner.isScanning
            radius: Theme.radiusMedium
            color: Theme.surfaceVariant
            border.color: Theme.borderLight
            clip: true

            Behavior on implicitHeight {
                NumberAnimation { duration: Theme.animNormal }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 12

                ProgressBar {
                    Layout.fillWidth: true
                    from: 0.0
                    to: 1.0
                    value: scanner.progress
                }

                Text {
                    text: scanner.statusText
                    color: Theme.accent
                    font.pixelSize: Theme.fontCaption
                    font.bold: true
                }

                Text {
                    text: scanner.currentFile
                    color: Theme.textTertiary
                    font.pixelSize: Theme.fontCaption
                    elide: Text.ElideMiddle
                    Layout.preferredWidth: 180
                }

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Отмена")
                    implicitHeight: 26
                    onClicked: scanner.cancel()
                }
            }
        }

        // ================== ЦЕНТРАЛЬНАЯ ОБЛАСТЬ (НАВИГАЦИЯ + КОНТЕНТ) ==================
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // БОКОВАЯ ПАНЕЛЬ НАВИГАЦИИ (M3 Expressive / Liquid Glass)
            GlassSurface {
                id: sidebarRect
                readonly property bool autoCompact: root.width < 900
                readonly property bool effectivelyCollapsed: root.sidebarCollapsed || autoCompact
                readonly property real targetWidth: root.focusTrackKaraokeMode ? 0 : (effectivelyCollapsed ? 68 : 200)

                Layout.preferredWidth: targetWidth
                Layout.fillHeight: true
                Layout.rightMargin: root.focusTrackKaraokeMode ? 0 : 14
                opacity: root.focusTrackKaraokeMode ? 0.0 : 1.0
                visible: opacity > 0.001 || Layout.preferredWidth > 0
                clip: true

                Behavior on Layout.preferredWidth { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                Behavior on Layout.rightMargin { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                elevationShadow: true
                dynamicTint: (player && player.hasTrack) ? Theme.primary : "transparent"
                radius: Theme.radiusCard
                surfaceColor: Theme.surfaceContainerLow

                Item {
                    id: sidebarContentWrapper
                    // Фиксированная ширина внутреннего содержимого исключает сдавливание текста и дерганье при сворачивании
                    width: sidebarRect.effectivelyCollapsed ? 68 : 200
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    clip: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: sidebarRect.effectivelyCollapsed ? 6 : 10
                        spacing: 4

                    // Шапка боковой панели с кнопкой сворачивания
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: sidebarRect.effectivelyCollapsed ? 0 : 8
                        Layout.rightMargin: 0
                        Layout.topMargin: 4
                        Layout.bottomMargin: 4

                        Text {
                            text: qsTr("МЕНЮ")
                            font.pixelSize: 10
                            font.bold: true
                            color: Theme.textTertiary
                            visible: !sidebarRect.effectivelyCollapsed
                            Layout.fillWidth: true
                        }

                        IconButton {
                            implicitWidth: 32
                            implicitHeight: 32
                            iconSize: 18
                            iconName: sidebarRect.effectivelyCollapsed ? "skip_next" : "skip_previous"
                            tooltipText: sidebarRect.effectivelyCollapsed ? qsTr("Развернуть меню") : qsTr("Свернуть меню")
                            Layout.alignment: sidebarRect.effectivelyCollapsed ? Qt.AlignHCenter : Qt.AlignRight
                            onClicked: root.sidebarCollapsed = !root.sidebarCollapsed
                        }
                    }

                    Repeater {
                        model: [
                            { name: qsTr("Главная"), icon: "home", index: 9 },
                            { name: qsTr("Треки"), icon: "music_note", index: 0 },
                            { name: qsTr("Избранное"), icon: "favorite", index: 8 },
                            { name: qsTr("Плейлист дня"), icon: "auto_awesome", index: 7 },
                            { name: qsTr("Альбомы"), icon: "album", index: 1 },
                            { name: qsTr("Исполнители"), icon: "person", index: 2 },
                            { name: qsTr("Папки"), icon: "folder", index: 3 },
                            { name: qsTr("Текст песни"), icon: "lyrics", index: 4 },
                            { name: qsTr("Статистика"), icon: "bar_chart", index: 5 },
                            { name: qsTr("Настройки"), icon: "settings", index: 6 }
                        ]

                        delegate: Rectangle {
                            id: navItem
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: modelData.name
                            Accessible.checkable: true
                            Accessible.checked: root.currentSection === modelData.index
                            Accessible.onPressAction: navigate()
                            Keys.onReturnPressed: navigate()
                            Keys.onSpacePressed: navigate()
                            function navigate() {
                                root.currentSection = modelData.index;
                                if (modelData.index === 1) albumsPage.resetSelection();
                                if (modelData.index === 2) artistsPage.resetSelection();
                            }
                            border.width: activeFocus ? 2 : 0
                            border.color: Theme.primary
                            Layout.fillWidth: true
                            implicitHeight: 44
                            radius: Theme.radiusPill
                            color: root.currentSection === modelData.index
                                ? Theme.primaryContainer
                                : (navMouse.containsMouse ? Theme.alpha(Theme.surfaceContainerHighest, 0.65) : "transparent")

                            scale: navMouse.pressed ? 0.97 : (navMouse.containsMouse && root.currentSection !== modelData.index ? 1.01 : 1.0)
                            Behavior on scale { NumberAnimation { duration: Theme.duration(120); easing.type: Easing.OutQuad } }
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                            // Верхний оптический блик выбранного таба (Apple Music / BitChord floating pill)
                            Rectangle {
                                anchors.top: parent.top
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.topMargin: 1
                                width: parent.width * 0.72
                                height: 1
                                radius: 0.5
                                color: Qt.rgba(1, 1, 1, Theme.isDark ? 0.22 : 0.45)
                                visible: root.currentSection === modelData.index
                            }

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.currentSection = modelData.index;
                                    if (modelData.index === 1 && albumsPage) {
                                        albumsPage.resetSelection();
                                    } else if (modelData.index === 2 && artistsPage) {
                                        artistsPage.resetSelection();
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: sidebarRect.effectivelyCollapsed ? 0 : 12
                                anchors.rightMargin: sidebarRect.effectivelyCollapsed ? 0 : 12
                                spacing: sidebarRect.effectivelyCollapsed ? 0 : 12

                                Icon {
                                    name: modelData.icon
                                    size: 20
                                    Layout.alignment: sidebarRect.effectivelyCollapsed ? Qt.AlignHCenter : Qt.AlignVCenter
                                    color: root.currentSection === modelData.index ? Theme.primaryContainerText : (navMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                                }

                                Text {
                                    text: modelData.name
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontBody
                                    font.bold: root.currentSection === modelData.index
                                    color: root.currentSection === modelData.index
                                        ? Theme.primaryContainerText
                                        : (navMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                                    Layout.fillWidth: true
                                    visible: !sidebarRect.effectivelyCollapsed
                                    opacity: sidebarRect.effectivelyCollapsed ? 0.0 : 1.0
                                    Behavior on opacity { NumberAnimation { duration: Theme.duration(150) } }
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // Краткая статистика внизу боковой панели
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        spacing: 2
                        visible: !sidebarRect.effectivelyCollapsed
                        opacity: sidebarRect.effectivelyCollapsed ? 0.0 : 1.0
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(150) } }

                        Text {
                            text: Theme.tracks(libraryTotals.count)
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textTertiary
                        }
                        Text {
                            text: Theme.albums(albumTotals.count)
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textTertiary
                        }
                    }
                }
            }
            }

            // ОСНОВНАЯ ОБЛАСТЬ КОНТЕНТА (Разделы)
            GlassSurface {
                id: mainContentArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Theme.radiusCard
                surfaceColor: Theme.surfaceContainer
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
                border.width: 1
                clip: true

                // Страницы приложения с плавной сменой
                Item {
                    anchors.fill: parent
                    clip: true

                    HomePage {
                        anchors.fill: parent
                        player: player
                        playlistManager: playlistManager
                        trackModel: trackModel
                        statsManager: statsManager
                        visible: opacity > 0.01
                        opacity: root.currentSection === 9 ? 1.0 : 0.0
                        enabled: root.currentSection === 9
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(250); easing.type: Easing.OutCubic } }
                        onOpenDailyPlaylist: root.currentSection = 7
                        onOpenTracks: root.currentSection = 0
                        onOpenFavorites: root.currentSection = 8
                    }

                    TracksPage {
                        id: tracksPage
                        anchors.fill: parent
                        player: player
                        trackModel: trackModel
                        trackContextMenu: trackContextMenu
                        onClearSearch: searchInput.text = ""
                        onAddFolder: folderDialog.open()
                        onOpenFiles: fileDialog.open()
                        visible: opacity > 0.01
                        opacity: root.currentSection === 0 ? 1.0 : 0.0
                        enabled: root.currentSection === 0
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(250); easing.type: Easing.OutCubic } }
                    }

                    FavoritesPage {
                        anchors.fill: parent
                        player: player
                        favoriteTrackModel: favoriteTrackModel
                        trackContextMenu: trackContextMenu
                        visible: opacity > 0.01
                        opacity: root.currentSection === 8 ? 1.0 : 0.0
                        enabled: root.currentSection === 8
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(250); easing.type: Easing.OutCubic } }
                    }

                    DailyPlaylistPage {
                        anchors.fill: parent
                        player: player
                        playlistManager: playlistManager
                        trackContextMenu: trackContextMenu
                        exportPlaylistDialog: exportPlaylistDialog
                        importPlaylistDialog: importPlaylistDialog
                        visible: opacity > 0.01
                        opacity: root.currentSection === 7 ? 1.0 : 0.0
                        enabled: root.currentSection === 7
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(250); easing.type: Easing.OutCubic } }
                    }

                    AlbumsPage {
                        id: albumsPage
                        anchors.fill: parent
                        player: player
                        albumModel: albumModel
                        albumTrackModel: albumTrackModel
                        trackContextMenu: trackContextMenu
                        visible: opacity > 0.01
                        opacity: root.currentSection === 1 ? 1.0 : 0.0
                        enabled: root.currentSection === 1
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(250); easing.type: Easing.OutCubic } }
                    }

                    ArtistsPage {
                        id: artistsPage
                        anchors.fill: parent
                        player: player
                        artistModel: artistModel
                        artistTrackModel: artistTrackModel
                        artistImageManager: artistImageManager
                        trackContextMenu: trackContextMenu
                        visible: opacity > 0.01
                        opacity: root.currentSection === 2 ? 1.0 : 0.0
                        enabled: root.currentSection === 2
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(250); easing.type: Easing.OutCubic } }
                    }

                    FoldersPage {
                        scanner: scanner
                        anchors.fill: parent
                        folderModel: folderModel
                        folderDialog: folderDialog
                        visible: opacity > 0.01
                        opacity: root.currentSection === 3 ? 1.0 : 0.0
                        enabled: root.currentSection === 3
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(250); easing.type: Easing.OutCubic } }
                    }

                    LyricsPage {
                        anchors.fill: parent
                        player: player
                        lyricsManager: lyricsManager
                        lrcFileDialog: lrcFileDialog
                        whisperGenerator: whisperGenerator
                        focusMode: root.focusTrackKaraokeMode
                        onExitFocusMode: root.toggleFocusTrackKaraoke()
                        onToggleFocusRequested: root.toggleFocusTrackKaraoke()
                        visible: opacity > 0.01
                        opacity: root.currentSection === 4 ? 1.0 : 0.0
                        enabled: root.currentSection === 4
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(250); easing.type: Easing.OutCubic } }
                    }

                    StatsPage {
                        anchors.fill: parent
                        player: player
                        statsManager: statsManager
                        clearStatsConfirmDialog: clearStatsConfirmDialog
                        visible: opacity > 0.01
                        opacity: root.currentSection === 5 ? 1.0 : 0.0
                        enabled: root.currentSection === 5
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(250); easing.type: Easing.OutCubic } }
                        onOpenArtist: (id, data) => {
                            root.currentSection = 2;
                            artistsPage.selectedArtistId = id;
                            artistsPage.selectedArtistData = data;
                            artistTrackModel.showArtistTracks(id);
                        }
                        onOpenAlbum: (id, data) => {
                            root.currentSection = 1;
                            albumsPage.selectedAlbumId = id;
                            albumsPage.selectedAlbumData = data;
                            albumTrackModel.showAlbumTracks(id);
                        }
                    }

                    SettingsPage {
                        anchors.fill: parent
                        player: player
                        scanner: scanner
                        folderModel: folderModel
                        eqManager: eqManager
                        spatialManager: spatialManager
                        integrationManager: integrationManager
                        lyricsManager: lyricsManager
                        statsManager: statsManager
                        folderDialog: folderDialog
                        fileDialog: fileDialog
                        clearStatsConfirmDialog: clearStatsConfirmDialog
                        onShowToastRequested: (msg) => root.showToast(msg)
                        visible: opacity > 0.01
                        opacity: root.currentSection === 6 ? 1.0 : 0.0
                        enabled: root.currentSection === 6
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(250); easing.type: Easing.OutCubic } }
                    }
                }
            }
        }

        // ================== НИЖНЯЯ ПАНЕЛЬ ПЛЕЕРА (MATERIAL 3) ==================
        BottomPlayerBar {
            id: bottomPlayer
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.bottomMargin: 12
            implicitHeight: 104
            player: player
            eqManager: eqManager
            spatialManager: spatialManager
            queueDrawerOpen: root.queueDrawerOpen
            focusMode: root.focusTrackKaraokeMode
            lyricsActive: root.currentSection === 4
            isAlwaysOnTop: (root.flags & Qt.WindowStaysOnTopHint) !== 0
            onOpenNowPlaying: root.nowPlayingOpen = true
            onToggleQueueDrawer: root.toggleQueueDrawer()
            onOpenLyrics: {
                root.nowPlayingOpen = false;
                root.currentSection = 4;
            }
            onExitFocusMode: root.toggleFocusTrackKaraoke()
            onOpenEqualizer: equalizerDialog.open()
            onToggleMiniPlayer: root.toggleMiniPlayer()
            onToggleAlwaysOnTop: {
                if ((root.flags & Qt.WindowStaysOnTopHint) !== 0) {
                    root.flags = root.flags & ~Qt.WindowStaysOnTopHint;
                } else {
                    root.flags = root.flags | Qt.WindowStaysOnTopHint;
                }
            }
            onOpenTrackProperties: {
                if (player.hasTrack) {
                    propertiesDialog.trackData = player.getTrackProperties(player.currentFilePath);
                    propertiesDialog.open();
                }
            }
            onOpenTagEditor: {
                if (player.hasTrack) {
                    root.openTagEditorForTrack(player.currentFilePath);
                }
            }
        }
    }

    // ================== КОМПАКТНЫЙ МИНИ-ПЛЕЕР (LIQUID GLASS / BIT CHORD DOCK) ==================
    GlassSurface {
        id: miniPlayerView
        anchors.fill: parent
        visible: root.isMiniPlayer
        surfaceColor: Theme.surfaceContainerLow
        dynamicTint: (player && player.hasTrack) ? Theme.primary : "transparent"
        elevationShadow: true
        radius: 0
        z: 100

        // Перетаскивание окна мини-плеера мышью за любую область фона
        DragHandler {
            target: null
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            onActiveChanged: {
                if (active) {
                    root.startSystemMove();
                }
            }
        }

        // Фоновый эмбиент-отблеск от цвета текущей обложки
        Rectangle {
            anchors.fill: parent
            z: -1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0.0
                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, Theme.isDark ? 0.22 : 0.15)
                }
                GradientStop {
                    position: 0.70
                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.03)
                }
                GradientStop {
                    position: 1.0
                    color: "transparent"
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 6

            // Верхний ряд: Обложка + Инфо о треке + Кнопка разворачивания
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                // Обложка трека с неоновым свечением
                Item {
                    Layout.preferredWidth: 46
                    Layout.preferredHeight: 46

                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width + 6
                        height: parent.height + 6
                        radius: Theme.radiusSmall + 2
                        color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35)
                        visible: player.isPlaying && player.hasCover
                        opacity: visible ? 0.85 : 0.0
                        Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusSmall
                        color: Theme.surfaceContainerHigh
                        clip: true

                        Image {
                            id: miniCoverImg
                            anchors.fill: parent
                            source: player.coverArtUrl
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            mipmap: true
                            sourceSize.width: 92
                            sourceSize.height: 92
                            visible: player.hasCover && status === Image.Ready
                        }

                        Icon {
                            anchors.centerIn: parent
                            name: "music_note"
                            size: 22
                            color: Theme.textTertiary
                            visible: !player.hasCover || !miniCoverImg.visible
                        }
                    }
                }

                // Инфо о треке
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: player.hasTrack ? player.trackTitle : qsTr("Нет активного трека")
                        font.family: Theme.fontDisplay
                        font.pixelSize: 13
                        font.bold: true
                        color: Theme.textPrimary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: player.hasTrack ? (player.artist || qsTr("Неизвестный исполнитель")) : qsTr("Music Player")
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }

                // Кнопка разворачивания обратно в полноразмерное окно
                IconButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    iconSize: 18
                    iconName: "expand"
                    tooltipText: qsTr("Развернуть в полное окно")
                    onClicked: root.toggleMiniPlayer()
                }
            }

            // Нижний ряд: Управление воспроизведением и тонкий слайдер прогресса
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                IconButton {
                    implicitWidth: 30
                    implicitHeight: 30
                    iconSize: 18
                    iconName: "skip_previous"
                    enabled: player.hasTrack
                    tooltipText: qsTr("Предыдущий трек")
                    onClicked: player.playPrevious()
                }

                // Центральная круглая кнопка Play/Pause с мягким масштабированием
                Button {
                    id: miniPlayBtn
                    Accessible.name: player.isPlaying ? qsTr("Пауза") : qsTr("Воспроизвести")
                    enabled: player.hasTrack || player.queueCount > 0
                    implicitWidth: 32
                    implicitHeight: 32
                    padding: 0
                    scale: pressed ? 0.92 : (hovered ? 1.06 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    onClicked: player.togglePlayPause()

                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            name: player.isPlaying ? "pause" : "play_arrow"
                            size: 18
                            color: Theme.primaryText
                        }
                    }

                    background: Rectangle {
                        radius: 16
                        color: miniPlayBtn.hovered ? Qt.lighter(Theme.primary, 1.08) : Theme.primary
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }

                        Rectangle {
                            anchors.top: parent.top
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.topMargin: 1
                            width: parent.width * 0.70
                            height: 1
                            radius: 0.5
                            color: Qt.rgba(1, 1, 1, 0.40)
                        }
                    }
                }

                IconButton {
                    implicitWidth: 30
                    implicitHeight: 30
                    iconSize: 18
                    iconName: "skip_next"
                    enabled: player.hasTrack
                    tooltipText: qsTr("Следующий трек")
                    onClicked: player.playNext()
                }

                // Интерактивный прогресс трека
                Slider {
                    id: miniProgressSlider
                    Layout.fillWidth: true
                    from: 0
                    to: player.duration > 0 ? player.duration : 1
                    enabled: player.hasTrack && player.duration > 0
                    value: player.position

                    onMoved: {
                        if (player) {
                            player.setPosition(value);
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.NoButton
                        onWheel: (wheel) => {
                            if (!player || player.duration <= 0) return;
                            const step = 5000;
                            const delta = wheel.angleDelta.y > 0 ? step : -step;
                            const newPos = Math.max(0, Math.min(player.duration, player.position + delta));
                            player.setPosition(newPos);
                        }
                    }

                    background: Rectangle {
                        anchors.centerIn: parent
                        width: parent.availableWidth
                        height: (miniProgressSlider.hovered || miniProgressSlider.pressed) ? 6 : 4
                        radius: height / 2
                        color: Theme.sliderGroove
                        Behavior on height { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                        Rectangle {
                            width: Math.min(parent.width, Math.max(0, miniProgressSlider.visualPosition * parent.width))
                            height: parent.height
                            radius: parent.radius
                            color: Theme.primary
                        }
                    }

                    handle: Rectangle {
                        x: miniProgressSlider.leftPadding + miniProgressSlider.visualPosition * (miniProgressSlider.availableWidth - width)
                        y: miniProgressSlider.topPadding + miniProgressSlider.availableHeight / 2 - height / 2
                        width: miniProgressSlider.pressed ? 10 : (miniProgressSlider.hovered ? 8 : 0)
                        height: width
                        radius: width / 2
                        color: Theme.primary
                        visible: width > 0
                    }
                }

                Text {
                    text: player.positionText
                    font.pixelSize: 10
                    font.family: Theme.fontFamily
                    color: Theme.textSecondary
                }
            }
        }
    }

    // ================== ПЕРЕТАСКИВАНИЕ ФАЙЛОВ (DRAG & DROP) ==================
    DropArea {
        id: mainDropArea
        anchors.fill: parent
        z: 9998

        onEntered: (drag) => {
            if (drag.hasUrls) {
                drag.acceptProposedAction();
            }
        }

        onDropped: (drop) => {
            if (drop.hasUrls) {
                var urlsList = [];
                for (var i = 0; i < drop.urls.length; ++i) {
                    urlsList.push(drop.urls[i]);
                }
                var appendOnly = (drop.y > root.height * 0.65);
                var count = player.handleDroppedUrls(urlsList, appendOnly);
                if (count > 0) {
                    if (appendOnly) {
                        showToast(qsTr("Добавлено в очередь: %1 треков").arg(count));
                    } else {
                        showToast(qsTr("Воспроизведение: %1 треков").arg(count));
                    }
                }
                drop.acceptProposedAction();
            }
        }
    }

    // Всплывающий оверлей при перетаскивании файлов из Проводника
    Rectangle {
        anchors.fill: parent
        z: 9999
        visible: mainDropArea.containsDrag
        color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.90)

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            // Верхняя зона: Воспроизвести сейчас
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Theme.radiusLarge
                color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.16)
                border.color: Theme.primary
                border.width: 2

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 10

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        width: 60
                        height: 60
                        radius: 30
                        color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.25)

                        Icon {
                            anchors.centerIn: parent
                            name: "play_arrow"
                            size: 32
                            color: Theme.primary
                        }
                    }

                    Text {
                        text: qsTr("Сбросьте сюда, чтобы включить музыку сейчас")
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontTitle
                        font.bold: true
                        color: Theme.textPrimary
                        Layout.alignment: Qt.AlignHCenter
                    }

                    Text {
                        text: qsTr("Заменит очередь и начнёт играть с первого трека")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                        Layout.alignment: Qt.AlignHCenter
                    }
                }
            }

            // Нижняя зона: Добавить в очередь
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 90
                radius: Theme.radiusLarge
                color: Qt.rgba(Theme.secondary.r, Theme.secondary.g, Theme.secondary.b, 0.14)
                border.color: Theme.secondary
                border.width: 2

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 14

                    Rectangle {
                        width: 44
                        height: 44
                        radius: 22
                        color: Qt.rgba(Theme.secondary.r, Theme.secondary.g, Theme.secondary.b, 0.25)

                        Icon {
                            anchors.centerIn: parent
                            name: "playlist_add"
                            size: 24
                            color: Theme.secondary
                        }
                    }

                    ColumnLayout {
                        spacing: 2
                        Text {
                            text: qsTr("Сбросьте сюда для добавления в конец очереди")
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textPrimary
                        }
                        Text {
                            text: qsTr("Треки добавятся в очередь без прерывания текущей песни")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                        }
                    }
                }
            }
        }
    }

    // Всплывающее уведомление (Toast)
    Toast {
        id: globalToast
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 92
        z: 10001
    }

    function showToast(msg) {
        globalToast.show(msg);
    }

    // Полноэкранный экран «Сейчас играет» (Now Playing View в стиле PixelPlayer)
    NowPlayingView {
        id: nowPlayingOverlay
        anchors.fill: parent
        z: 90
        player: player
        lyricsManager: lyricsManager
        spatialManager: spatialManager
        isOpen: root.nowPlayingOpen
        queueOpen: root.queueDrawerOpen
        onCloseRequested: root.nowPlayingOpen = false
        onOpenLyricsRequested: {
            root.nowPlayingOpen = false;
            root.currentSection = 4;
        }
        onOpenQueueRequested: {
            root.toggleQueueDrawer();
        }
        onOpenTrackPropertiesRequested: {
            if (player.hasTrack) {
                propertiesDialog.trackData = player.getTrackProperties(player.currentFilePath);
                propertiesDialog.open();
            }
        }
        onOpenTagEditorRequested: (path) => {
            root.openTagEditorForTrack(path);
        }
        onOpenEqualizerRequested: {
            equalizerDialog.open();
        }
    }

    // Выдвижная панель «Очередь воспроизведения» (Queue Drawer)
    QueueDrawer {
        id: queueDrawer
        z: 100
        isOpen: root.queueDrawerOpen
        onCloseRequested: root.queueDrawerOpen = false
    }
}
