import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import Qt.labs.platform as Platform
import MusicPlayer
import "components"
import "pages"

ApplicationWindow {
    id: root

    width: 1060
    height: 700
    minimumWidth: isMiniPlayer ? 320 : 1024
    minimumHeight: isMiniPlayer ? 100 : 680
    flags: isMiniPlayer ? (Qt.Window | Qt.WindowStaysOnTopHint) : Qt.Window
    visible: true
    title: qsTr("Music Player")

    color: Theme.background

    // Загрузка акцидентного шрифта TT Espina
    FontLoader {
        id: espinaRegularLoader
        source: "qrc:/qt/qml/MusicPlayer/resources/fonts/TTEspina-Regular.ttf"
    }
    FontLoader {
        id: espinaDemiBoldLoader
        source: "qrc:/qt/qml/MusicPlayer/resources/fonts/TTEspina-DemiBold.ttf"
    }
    FontLoader {
        id: espinaBoldLoader
        source: "qrc:/qt/qml/MusicPlayer/resources/fonts/TTEspina-Bold.ttf"
    }

    property bool isMiniPlayer: false
    property int normalWidth: 1060
    property int normalHeight: 700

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
        // При закрытии окна останавливаем музыку, сохраняем сессию и полностью завершаем приложение
        player.stop();
        player.saveSession();
        Qt.quit();
    }

    // 0: Треки, 1: Альбомы, 2: Исполнители, 3: Папки
    property int currentSection: 0

    // Сворачиваемая боковая панель и карточка текущего трека (в стиле Spotify)
    property bool sidebarCollapsed: false
    property bool nowPlayingCollapsed: !player.hasTrack

    // Выбранный альбом для детального просмотра (-1 = сетка альбомов)
    property int selectedAlbumId: -1
    property var selectedAlbumData: null

    // Выбранный исполнитель для детального просмотра (-1 = список исполнителей)
    property int selectedArtistId: -1
    property var selectedArtistData: null

    AudioPlayer {
        id: player
    }

    // Автоматическая адаптация палитры Material 3 под обложку текущего трека
    Connections {
        target: player
        function onCoverArtUrlChanged() {
            if (player.hasCover && player.coverArtUrl !== "") {
                PaletteExtractor.extractFromUrl(player.coverArtUrl);
            } else {
                PaletteExtractor.resetToDefault();
            }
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
            if (!searchInput.activeFocus) {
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
        onActivated: player.setVolume(Math.min(1.0, player.volume + 0.05))
    }
    Shortcut {
        sequence: "Ctrl+Down"
        onActivated: player.setVolume(Math.max(0.0, player.volume - 0.05))
    }

    TrackListModel {
        id: trackModel
    }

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
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 180; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.93; to: 1.0; duration: 180; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 120; easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.96; duration: 120; easing.type: Easing.InCubic }
            }
        }

        background: Rectangle {
            implicitWidth: 260
            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.88)
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1
            radius: Theme.radiusMedium

            // Тонкий внутренний блик для эффекта полупрозрачного стекла
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusMedium - 1
                color: "transparent"
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(255, 255, 255, 0.45)
                border.width: 1
            }
        }

        delegate: MenuItem {
            id: menuItem
            implicitWidth: 260
            implicitHeight: 36

            contentItem: RowLayout {
                spacing: 10
                anchors.leftMargin: 10
                anchors.rightMargin: 12

                AppIcon {
                    name: (menuItem.icon && menuItem.icon.name) ? menuItem.icon.name : (menuItem.action && menuItem.action.icon ? menuItem.action.icon.name : "")
                    size: 16
                    iconColor: menuItem.highlighted ? Theme.accent : Theme.textSecondary
                    visible: name !== ""
                    Behavior on iconColor { ColorAnimation { duration: 120 } }
                }

                Text {
                    Layout.fillWidth: true
                    text: menuItem.text
                    font.pixelSize: Theme.fontBody
                    font.family: Theme.fontFamily
                    color: menuItem.highlighted ? Theme.accent : Theme.textPrimary
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight

                    Behavior on color { ColorAnimation { duration: 120 } }
                }
            }

            background: Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: Theme.radiusSmall
                color: menuItem.highlighted
                    ? (Theme.isDark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.08))
                    : "transparent"

                Behavior on color { ColorAnimation { duration: 120 } }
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
            text: qsTr("Режим «Только трек и караоке» (Ctrl+K)")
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
                    var props = player.getTrackProperties(trackContextMenu.targetTrack.filePath);
                    tagEditorDialog.filePath = trackContextMenu.targetTrack.filePath;
                    tagEditorDialog.editTitle = props.title || "";
                    tagEditorDialog.editArtist = props.artist || "";
                    tagEditorDialog.editAlbum = props.album || "";
                    tagEditorDialog.editYear = props.year > 0 ? ("" + props.year) : "";
                    tagEditorDialog.editGenre = props.genre || "";
                    tagEditorDialog.editTrackNumber = props.trackNumber > 0 ? ("" + props.trackNumber) : "";
                    tagEditorDialog.open();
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
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 200; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: 200; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 140; easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: 140; easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: 200 } }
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
                trayIcon.showMessage(qsTr("Теги сохранены"), qsTr("Метаданные файла успешно обновлены"), Platform.SystemTrayIcon.Information, 2000);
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
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 200; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: 200; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 140; easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: 140; easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: 200 } }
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

                Button {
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
        width: 480
        standardButtons: Dialog.Close

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 200; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: 200; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 140; easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: 140; easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: 200 } }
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

            Button {
                text: qsTr("Открыть папку с файлом в Проводнике")
                Layout.alignment: Qt.AlignRight
                onClicked: {
                    if (propertiesDialog.trackData && propertiesDialog.trackData.filePath) {
                        player.showInExplorer(propertiesDialog.trackData.filePath);
                    }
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
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 200; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: 200; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 140; easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: 140; easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }

        background: Rectangle {
            implicitWidth: 380
            implicitHeight: 160
            radius: Theme.radiusCard
            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.92)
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

                Button {
                    text: qsTr("Отмена")
                    onClicked: clearStatsConfirmDialog.close()
                    contentItem: Text {
                        text: qsTr("Отмена")
                        color: Theme.textSecondary
                        font.pixelSize: Theme.fontCaption
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        implicitWidth: 80
                        implicitHeight: 32
                        radius: Theme.radiusMedium
                        color: Theme.surfaceVariant
                    }
                }

                Button {
                    text: qsTr("Очистить")
                    onClicked: {
                        statsManager.clearHistory();
                        clearStatsConfirmDialog.close();
                    }
                    contentItem: Text {
                        text: qsTr("Очистить")
                        color: Theme.textOnAccent
                        font.pixelSize: Theme.fontCaption
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        implicitWidth: 86
                        implicitHeight: 32
                        radius: Theme.radiusMedium
                        color: "#F44336"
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
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 200; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.94; to: 1.0; duration: 200; easing.type: Easing.OutBack; easing.overshoot: 1.08 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 140; easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.95; duration: 140; easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.6)
            Behavior on opacity { NumberAnimation { duration: 200 } }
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
                Button {
                    text: eqManager.enabled ? qsTr("ВКЛ") : qsTr("ВЫКЛ")
                    onClicked: eqManager.enabled = !eqManager.enabled
                    contentItem: Text {
                        text: eqManager.enabled ? qsTr("ВКЛЮЧЁН") : qsTr("ВЫКЛЮЧЕН")
                        font.pixelSize: 11
                        font.bold: true
                        color: eqManager.enabled ? Theme.textOnAccent : Theme.textSecondary
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        implicitWidth: 92
                        implicitHeight: 30
                        radius: Theme.radiusSmall
                        color: eqManager.enabled ? Theme.accent : Theme.surfaceVariant
                        border.color: eqManager.enabled ? Theme.accent : Theme.borderLight
                        border.width: 1
                    }
                }

                // Кнопка закрытия окна (крестик)
                Rectangle {
                    width: 30
                    height: 30
                    radius: 15
                    color: closeEqMouse.containsMouse ? Theme.surfaceHover : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        font.pixelSize: 13
                        color: Theme.textSecondary
                    }

                    MouseArea {
                        id: closeEqMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: equalizerDialog.close()
                    }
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
                Behavior on opacity { NumberAnimation { duration: 150 } }

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: qsTr("Пресеты звучания:")
                        font.pixelSize: Theme.fontCaption
                        font.bold: true
                        color: Theme.textSecondary
                    }

                    Item { Layout.fillWidth: true }

                    // Кнопка сброса в Flat
                    Text {
                        text: qsTr("Сбросить всё (Flat)")
                        font.pixelSize: Theme.fontCaption
                        color: rstEqMouse.containsMouse ? Theme.accent : Theme.textTertiary
                        MouseArea {
                            id: rstEqMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                eqManager.resetToFlat();
                                eqManager.preamp = 0.0;
                            }
                        }
                    }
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
                            Behavior on scale { NumberAnimation { duration: 100 } }
                            Behavior on color { ColorAnimation { duration: 120 } }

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
                Behavior on opacity { NumberAnimation { duration: 150 } }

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
                                    Behavior on scale { NumberAnimation { duration: 100 } }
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
                Behavior on opacity { NumberAnimation { duration: 150 } }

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

            // Нижняя кнопка "Готово"
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4

                Item { Layout.fillWidth: true }

                Button {
                    text: qsTr("Готово")
                    onClicked: equalizerDialog.close()
                    contentItem: Text {
                        text: qsTr("Готово")
                        color: Theme.textOnAccent
                        font.pixelSize: Theme.fontBody
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        implicitWidth: 110
                        implicitHeight: 34
                        radius: Theme.radiusMedium
                        color: Theme.accent
                    }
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
                    Behavior on color { ColorAnimation { duration: 500 } }
                }
                GradientStop {
                    position: 0.55
                    color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.04)
                    Behavior on color { ColorAnimation { duration: 500 } }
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

            RowLayout {
                spacing: 8
                Layout.alignment: Qt.AlignVCenter

                Image {
                    id: appTitleIcon
                    source: "qrc:/qt/qml/MusicPlayer/resources/icon.png"
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    sourceSize.width: 56
                    sourceSize.height: 56
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    mipmap: true
                }

                Text {
                    id: topBarAppTitle
                    text: qsTr("Music Player")
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.fontTitle
                    font.bold: true
                    color: Theme.textPrimary
                    Layout.alignment: Qt.AlignVCenter
                }
            }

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

            // Поле живого поиска по библиотеке (по центру)
            Rectangle {
                Layout.preferredWidth: 440
                Layout.maximumWidth: 520
                implicitHeight: 38
                radius: Theme.radiusMedium
                color: Theme.surfaceVariant
                border.color: searchInput.activeFocus ? Theme.accent : Theme.borderLight
                border.width: 1

                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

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
                            if (text.trim().length > 0 && root.currentSection > 3 && root.currentSection !== 8) {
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
                            text: ""
                            font.pixelSize: 11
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

            // Правая симметричная заглушка равной ширины с заголовком
            Item {
                implicitWidth: topBarAppTitle.implicitWidth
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

                Button {
                    text: qsTr("Отмена")
                    implicitHeight: 24
                    onClicked: scanner.cancel()
                }
            }
        }

        // ================== ЦЕНТРАЛЬНАЯ ОБЛАСТЬ (НАВИГАЦИЯ + КОНТЕНТ) ==================
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 14

            // БОКОВАЯ ПАНЕЛЬ НАВИГАЦИИ (M3 Expressive)
            Rectangle {
                id: sidebarRect
                readonly property bool autoCompact: root.width < 900
                readonly property bool effectivelyCollapsed: root.sidebarCollapsed || autoCompact
                Layout.preferredWidth: root.focusTrackKaraokeMode ? 0 : (effectivelyCollapsed ? 68 : 200)
                visible: Layout.preferredWidth > 0
                clip: true
                Behavior on Layout.preferredWidth { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                Layout.fillHeight: true
                radius: Theme.radiusCard
                color: Theme.surfaceContainerLow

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
                            Layout.fillWidth: true
                            implicitHeight: 44
                            radius: Theme.radiusMedium
                            color: root.currentSection === modelData.index
                                ? Theme.primaryContainer
                                : (navMouse.containsMouse ? Theme.surfaceContainerHighest : "transparent")

                            scale: navMouse.pressed ? 0.96 : (navMouse.containsMouse ? 1.02 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                            ToolTip.visible: sidebarRect.effectivelyCollapsed && navMouse.containsMouse
                            ToolTip.delay: 300
                            ToolTip.timeout: 4000
                            ToolTip.text: modelData.name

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
                                    color: root.currentSection === modelData.index ? Theme.onPrimaryContainer : Theme.onSurface
                                }

                                Text {
                                    text: modelData.name
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontBody
                                    font.bold: root.currentSection === modelData.index
                                    color: root.currentSection === modelData.index
                                        ? Theme.onPrimaryContainer
                                        : Theme.onSurface
                                    Layout.fillWidth: true
                                    visible: !sidebarRect.effectivelyCollapsed
                                    opacity: sidebarRect.effectivelyCollapsed ? 0.0 : 1.0
                                    Behavior on opacity { NumberAnimation { duration: 150 } }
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
                        Behavior on opacity { NumberAnimation { duration: 150 } }

                        Text {
                            text: qsTr("%1 треков").arg(trackModel.count)
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textTertiary
                        }
                        Text {
                            text: qsTr("%1 альбомов").arg(albumModel.count)
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textTertiary
                        }
                    }
                }
            }

            // ОСНОВНАЯ ОБЛАСТЬ КОНТЕНТА (Разделы)
            Rectangle {
                id: mainContentArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Theme.radiusCard
                color: Theme.surfaceContainer
                clip: true

                // Страницы приложения с плавной сменой
                Item {
                    anchors.fill: parent

                    HomePage {
                        anchors.fill: parent
                        player: player
                        playlistManager: playlistManager
                        trackModel: trackModel
                        statsManager: statsManager
                        visible: opacity > 0.01
                        opacity: root.currentSection === 9 ? 1.0 : 0.0
                        enabled: root.currentSection === 9
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                        onOpenDailyPlaylist: root.currentSection = 7
                        onOpenTracks: root.currentSection = 0
                    }

                    TracksPage {
                        anchors.fill: parent
                        player: player
                        trackModel: trackModel
                        trackContextMenu: trackContextMenu
                        visible: opacity > 0.01
                        opacity: root.currentSection === 0 ? 1.0 : 0.0
                        enabled: root.currentSection === 0
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    }

                    FavoritesPage {
                        anchors.fill: parent
                        player: player
                        favoriteTrackModel: favoriteTrackModel
                        trackContextMenu: trackContextMenu
                        visible: opacity > 0.01
                        opacity: root.currentSection === 8 ? 1.0 : 0.0
                        enabled: root.currentSection === 8
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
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
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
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
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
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
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    }

                    FoldersPage {
                        anchors.fill: parent
                        folderModel: folderModel
                        folderDialog: folderDialog
                        visible: opacity > 0.01
                        opacity: root.currentSection === 3 ? 1.0 : 0.0
                        enabled: root.currentSection === 3
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    }

                    LyricsPage {
                        anchors.fill: parent
                        player: player
                        lyricsManager: lyricsManager
                        lrcFileDialog: lrcFileDialog
                        focusMode: root.focusTrackKaraokeMode
                        onExitFocusMode: root.toggleFocusTrackKaraoke()
                        visible: opacity > 0.01
                        opacity: root.currentSection === 4 ? 1.0 : 0.0
                        enabled: root.currentSection === 4
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    }

                    StatsPage {
                        anchors.fill: parent
                        statsManager: statsManager
                        clearStatsConfirmDialog: clearStatsConfirmDialog
                        visible: opacity > 0.01
                        opacity: root.currentSection === 5 ? 1.0 : 0.0
                        enabled: root.currentSection === 5
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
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
                        lyricsManager: lyricsManager
                        statsManager: statsManager
                        folderDialog: folderDialog
                        fileDialog: fileDialog
                        clearStatsConfirmDialog: clearStatsConfirmDialog
                        visible: opacity > 0.01
                        opacity: root.currentSection === 6 ? 1.0 : 0.0
                        enabled: root.currentSection === 6
                        Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    }
                }
            }
        }

        // ================== НИЖНЯЯ ПАНЕЛЬ ПЛЕЕРА ==================
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 80
            radius: Theme.radiusCard
            color: Theme.surface
            border.color: Theme.cardBorder
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.topMargin: 6
                anchors.bottomMargin: 8
                spacing: 4

                // Ползунок прогресса с временем
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        text: positionSlider.pressed ? player.formatTime(positionSlider.value) : player.positionText
                        font.pixelSize: Theme.fontCaption
                        color: positionSlider.pressed ? Theme.textPrimary : Theme.textSecondary
                        font.bold: positionSlider.pressed
                        Layout.preferredWidth: 38
                        horizontalAlignment: Text.AlignRight
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 24

                        // Таймер троттлинга перемотки для разгрузки декодера при непрерывном перетаскивании
                        Timer {
                            id: seekThrottleTimer
                            interval: 70
                            repeat: false
                            onTriggered: {
                                if (positionSlider.pressed) {
                                    player.setPosition(positionSlider.value);
                                }
                            }
                        }

                        // Всплывающая подсказка с временем при наведении на шкалу трека
                        Rectangle {
                            id: hoverTooltip
                            visible: positionSlider.hovered && !positionSlider.pressed && player.hasTrack && player.duration > 0
                            z: 20
                            width: hoverTimeText.implicitWidth + 12
                            height: 20
                            radius: 4
                            color: Theme.surfaceVariant
                            border.color: Theme.borderLight
                            border.width: 1
                            opacity: visible ? 1.0 : 0.0

                            Behavior on opacity { NumberAnimation { duration: 150 } }

                            x: {
                                var clampedX = Math.max(0, Math.min(positionSlider.availableWidth, hoverMouseArea.mouseX - positionSlider.leftPadding));
                                return Math.max(0, Math.min(parent.width - width, positionSlider.leftPadding + clampedX - width / 2));
                            }
                            y: -22

                            Text {
                                id: hoverTimeText
                                anchors.centerIn: parent
                                text: {
                                    if (player.duration <= 0 || positionSlider.availableWidth <= 0) return "";
                                    var ratio = Math.max(0, Math.min(1.0, (hoverMouseArea.mouseX - positionSlider.leftPadding) / positionSlider.availableWidth));
                                    return player.formatTime(ratio * player.duration);
                                }
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textPrimary
                            }
                        }

                        Slider {
                            id: positionSlider
                            anchors.fill: parent
                            from: 0
                            to: player.duration > 0 ? player.duration : 1
                            enabled: player.hasTrack && player.duration > 0

                            // Привязка позиции только когда пользователь НЕ перетаскивает ползунок вручную
                            Binding on value {
                                when: !positionSlider.pressed
                                value: player.position
                                restoreMode: Binding.RestoreBinding
                            }

                            // Плавный троттлинг запросов к декодеру при перетаскивании
                            onMoved: {
                                if (!seekThrottleTimer.running) {
                                    seekThrottleTimer.start();
                                }
                            }

                            // Мгновенная фиксация точной позиции при отпускании или клике
                            onPressedChanged: {
                                if (!pressed) {
                                    seekThrottleTimer.stop();
                                    player.setPosition(value);
                                }
                            }

                            // Область отслеживания координат курсора для предпросмотра времени
                            MouseArea {
                                id: hoverMouseArea
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.NoButton
                                cursorShape: Qt.PointingHandCursor
                            }

                            background: Rectangle {
                                id: trackBg
                                x: positionSlider.leftPadding
                                y: positionSlider.topPadding + positionSlider.availableHeight / 2 - height / 2
                                width: positionSlider.availableWidth
                                height: (positionSlider.hovered || positionSlider.pressed) ? 6 : 4
                                radius: height / 2
                                color: Theme.surfaceVariant

                                Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                // Полоса предпросмотра при наведении курсора
                                Rectangle {
                                    visible: positionSlider.hovered && !positionSlider.pressed && (hoverMouseArea.mouseX - positionSlider.leftPadding) > 0
                                    x: 0
                                    y: 0
                                    width: Math.min(trackBg.width, Math.max(0, hoverMouseArea.mouseX - positionSlider.leftPadding))
                                    height: parent.height
                                    radius: parent.radius
                                    color: Qt.rgba(1, 1, 1, 0.18)
                                }

                                // Полоса сыгранного времени
                                Rectangle {
                                    width: Math.min(parent.width, Math.max(0, positionSlider.visualPosition * parent.width))
                                    height: parent.height
                                    radius: parent.radius
                                    color: (positionSlider.hovered || positionSlider.pressed) ? Theme.accentHover : Theme.accent

                                    Behavior on width {
                                        enabled: !positionSlider.pressed && player.isPlaying
                                        NumberAnimation {
                                            duration: 200
                                            easing.type: Easing.Linear
                                        }
                                    }

                                    Behavior on color { ColorAnimation { duration: 150 } }
                                }
                            }

                            handle: Rectangle {
                                x: positionSlider.leftPadding + positionSlider.visualPosition * (positionSlider.availableWidth - width)
                                y: positionSlider.topPadding + positionSlider.availableHeight / 2 - height / 2
                                width: positionSlider.pressed ? 16 : (positionSlider.hovered ? 14 : 10)
                                height: width
                                radius: width / 2
                                color: (positionSlider.hovered || positionSlider.pressed) ? Theme.textOnAccent : Theme.accent
                                border.color: Theme.accent
                                border.width: positionSlider.pressed ? 2 : 0

                                Behavior on x {
                                    enabled: !positionSlider.pressed && player.isPlaying
                                    NumberAnimation {
                                        duration: 200
                                        easing.type: Easing.Linear
                                    }
                                }

                                Behavior on width { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }
                    }

                    Text {
                        text: player.durationText
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                        Layout.preferredWidth: 38
                    }
                }

                // Элементы управления
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    // Мини-инфо слева
                    RowLayout {
                        Layout.preferredWidth: 260
                        spacing: 8

                        Rectangle {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            radius: Theme.radiusSmall
                            color: Theme.surfaceVariant
                            clip: true

                            Image {
                                anchors.fill: parent
                                source: player.coverArtUrl
                                visible: player.hasCover
                                fillMode: Image.PreserveAspectCrop
                            }

                            Text {
                                anchors.centerIn: parent
                                text: ""
                                font.pixelSize: 14
                                visible: !player.hasCover
                                color: Theme.textTertiary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Text {
                                    text: player.hasTrack ? player.trackTitle : qsTr("Нет трека")
                                    font.pixelSize: Theme.fontCaption
                                    font.bold: true
                                    color: player.isPlaying ? Theme.accent : Theme.textPrimary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                // Анимированная кнопка-индикатор эквалайзера рядом с названием трека
                                Item {
                                    id: eqBtn
                                    visible: player.hasTrack
                                    implicitWidth: waveformItem.implicitWidth + 12
                                    implicitHeight: 22
                                    Layout.alignment: Qt.AlignVCenter

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: Theme.radiusSmall
                                        color: eqBtnMouse.pressed
                                            ? Theme.accentDim
                                            : (eqBtnMouse.containsMouse ? Theme.surfaceHover : "transparent")
                                        border.color: eqBtnMouse.containsMouse ? Theme.borderLight : "transparent"
                                        border.width: 1

                                        scale: eqBtnMouse.pressed ? 0.92 : (eqBtnMouse.containsMouse ? 1.05 : 1.0)
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
                                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                    }

                                    WaveformBars {
                                        id: waveformItem
                                        anchors.centerIn: parent
                                        playing: player.isPlaying
                                        barCount: 4
                                        barWidth: 2
                                        barSpacing: 2
                                        maxHeight: 12
                                        barColor: eqBtnMouse.containsMouse ? Theme.accent : (eqManager.enabled ? Theme.accent : Theme.textTertiary)
                                    }

                                    ToolTip {
                                        visible: eqBtnMouse.containsMouse
                                        delay: 350
                                        timeout: 4000
                                        padding: 6
                                        contentItem: Text {
                                            text: eqManager.enabled ? qsTr("Эквалайзер (ВКЛ)") : qsTr("Открыть эквалайзер")
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textPrimary
                                        }
                                        background: Rectangle {
                                            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.85)
                                            radius: Theme.radiusSmall
                                            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                            border.width: 1
                                        }
                                    }

                                    MouseArea {
                                        id: eqBtnMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: equalizerDialog.open()
                                    }
                                }
                            }

                            Text {
                                text: player.artist || ""
                                font.pixelSize: 10
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        // Кнопка Like
                        Button {
                            id: likeBtn
                            visible: player.hasTrack
                            implicitWidth: 28
                            implicitHeight: 28
                            scale: pressed ? 0.88 : (hovered ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                            onClicked: player.toggleLike()
                            contentItem: AppIcon {
                                name: player.currentTrackRating === 1 ? "favorite" : "favorite_border"
                                implicitWidth: 16
                                implicitHeight: 16
                                iconColor: player.currentTrackRating === 1 ? Theme.primary : Theme.textSecondary
                            }
                            background: Rectangle {
                                radius: 14
                                color: player.currentTrackRating === 1 ? Theme.accentDim : (likeBtn.hovered ? Theme.surfaceHover : "transparent")
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }

                        // Кнопка Dislike
                        Button {
                            id: dislikeBtn
                            visible: player.hasTrack
                            implicitWidth: 28
                            implicitHeight: 28
                            scale: pressed ? 0.88 : (hovered ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                            onClicked: player.toggleDislike()
                            contentItem: AppIcon {
                                name: "thumb_down"
                                implicitWidth: 16
                                implicitHeight: 16
                                iconColor: player.currentTrackRating === -1 ? "#E57373" : (dislikeBtn.hovered ? Theme.textPrimary : Theme.textTertiary)
                            }
                            background: Rectangle {
                                radius: 14
                                color: player.currentTrackRating === -1 ? "#33E57373" : (dislikeBtn.hovered ? Theme.surfaceHover : "transparent")
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Кнопка перемешивания (Shuffle)
                    Button {
                        id: shuffleBtn
                        implicitWidth: 34
                        implicitHeight: 34
                        scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                        onClicked: root.handleShuffleButtonClicked()

                        contentItem: AppIcon {
                            name: "shuffle"
                            implicitWidth: 18
                            implicitHeight: 18
                            iconColor: player.shuffle ? Theme.accent : (shuffleBtn.hovered ? Theme.accent : Theme.textTertiary)
                        }

                        background: Rectangle {
                            radius: 17
                            color: player.shuffle ? Theme.accentDim : (shuffleBtn.hovered ? Theme.surfaceHover : "transparent")
                            border.color: player.shuffle ? Theme.accent : "transparent"
                            Behavior on color { ColorAnimation { duration: 150 } }
                            Behavior on border.color { ColorAnimation { duration: 150 } }
                        }
                    }

                    // Кнопка Предыдущий трек
                    Button {
                        id: prevBtn
                        enabled: player.hasTrack
                        implicitWidth: 34
                        implicitHeight: 34
                        scale: pressed ? 0.90 : (hovered && enabled ? 1.08 : 1.0)
                        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                        onClicked: player.playPrevious()

                        contentItem: AppIcon {
                            name: "skip_previous"
                            implicitWidth: 20
                            implicitHeight: 20
                            iconColor: prevBtn.enabled ? (prevBtn.hovered ? Theme.accent : Theme.textPrimary) : Theme.textTertiary
                        }

                        background: Rectangle {
                            radius: 17
                            color: prevBtn.hovered && prevBtn.enabled ? Theme.surfaceHover : "transparent"
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                    }

                    // Кнопка Воспроизведение / Пауза
                    Button {
                        id: playPauseButton
                        enabled: player.hasTrack || trackModel.count > 0
                        implicitWidth: 44
                        implicitHeight: 44
                        scale: playPauseButton.pressed ? 0.90 : (playPauseButton.hovered ? 1.08 : 1.0)
                        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                        onClicked: {
                            if (!player.hasTrack && trackModel.count > 0) {
                                player.setQueue(trackModel.getAllTracksAsList(), 0);
                            } else {
                                player.togglePlayPause();
                            }
                        }

                        contentItem: AppIcon {
                            name: player.isPlaying ? "pause" : "play_arrow"
                            implicitWidth: 22
                            implicitHeight: 22
                            iconColor: (player.hasTrack || trackModel.count > 0) ? Theme.textOnAccent : Theme.textTertiary
                        }

                        background: Rectangle {
                            radius: 22
                            color: playPauseButton.hovered ? Theme.accentHover : Theme.accent
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                    }

                    // Кнопка Следующий трек
                    Button {
                        id: nextBtn
                        enabled: player.hasTrack
                        implicitWidth: 34
                        implicitHeight: 34
                        scale: pressed ? 0.90 : (hovered && enabled ? 1.08 : 1.0)
                        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                        onClicked: player.playNext()

                        contentItem: AppIcon {
                            name: "skip_next"
                            implicitWidth: 20
                            implicitHeight: 20
                            iconColor: nextBtn.enabled ? (nextBtn.hovered ? Theme.accent : Theme.textPrimary) : Theme.textTertiary
                        }

                        background: Rectangle {
                            radius: 17
                            color: nextBtn.hovered && nextBtn.enabled ? Theme.surfaceHover : "transparent"
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                    }

                    // Кнопка повтора (Repeat)
                    Button {
                        id: repeatBtn
                        implicitWidth: 34
                        implicitHeight: 34
                        scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                        onClicked: player.repeatMode = (player.repeatMode + 1) % 3

                        contentItem: AppIcon {
                            name: player.repeatMode === 1 ? "repeat_one" : "repeat"
                            implicitWidth: 18
                            implicitHeight: 18
                            iconColor: player.repeatMode > 0 ? Theme.accent : (repeatBtn.hovered ? Theme.accent : Theme.textTertiary)
                        }

                        background: Rectangle {
                            radius: 17
                            color: player.repeatMode > 0 ? Theme.accentDim : (repeatBtn.hovered ? Theme.surfaceHover : "transparent")
                            border.color: player.repeatMode > 0 ? Theme.accent : "transparent"
                            Behavior on color { ColorAnimation { duration: 150 } }
                            Behavior on border.color { ColorAnimation { duration: 150 } }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Управление громкостью и переключатели панелей
                    RowLayout {
                        Layout.preferredWidth: 320
                        spacing: 8

                        Button {
                            id: muteBtn
                            implicitWidth: 28
                            implicitHeight: 28
                            scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                            onClicked: player.volume = (player.volume === 0 ? 0.5 : 0)

                            contentItem: AppIcon {
                                name: player.volume === 0 ? "volume_off" : "volume_up"
                                implicitWidth: 18
                                implicitHeight: 18
                                iconColor: muteBtn.hovered ? Theme.accent : Theme.textSecondary
                            }

                            background: Rectangle {
                                radius: 14
                                color: muteBtn.hovered ? Theme.surfaceHover : "transparent"
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }

                        // Кнопка сворачивания/разворачивания карточки «Сейчас играет»
                        Button {
                            id: toggleNowPlayingBtn
                            implicitWidth: 28
                            implicitHeight: 28
                            scale: pressed ? 0.88 : (hovered ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                            ToolTip {
                                visible: toggleNowPlayingBtn.hovered
                                delay: 300
                                timeout: 4000
                                padding: 6
                                contentItem: Text {
                                    text: root.nowPlayingCollapsed ? qsTr("Показать карточку трека") : qsTr("Скрыть карточку трека")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textPrimary
                                }
                                background: Rectangle {
                                    color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.85)
                                    radius: Theme.radiusSmall
                                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                    border.width: 1
                                }
                            }
                            onClicked: root.nowPlayingCollapsed = !root.nowPlayingCollapsed
                            contentItem: AppIcon {
                                name: "album"
                                implicitWidth: 16
                                implicitHeight: 16
                                iconColor: !root.nowPlayingCollapsed ? Theme.accent : (toggleNowPlayingBtn.hovered ? Theme.textPrimary : Theme.textSecondary)
                            }
                            background: Rectangle {
                                radius: 14
                                color: !root.nowPlayingCollapsed ? Theme.accentDim : (toggleNowPlayingBtn.hovered ? Theme.surfaceHover : "transparent")
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }

                        // Кнопка панели «Очередь воспроизведения» (Queue Drawer)
                        Button {
                            id: queueDrawerBtn
                            implicitWidth: 28
                            implicitHeight: 28
                            scale: pressed ? 0.88 : (hovered ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                            ToolTip {
                                visible: queueDrawerBtn.hovered
                                delay: 300
                                timeout: 4000
                                padding: 6
                                contentItem: Text {
                                    text: qsTr("Очередь воспроизведения (Ctrl+Q)")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textPrimary
                                }
                                background: Rectangle {
                                    color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.85)
                                    radius: Theme.radiusSmall
                                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                    border.width: 1
                                }
                            }
                            onClicked: root.toggleQueueDrawer()
                            contentItem: AppIcon {
                                name: "queue"
                                implicitWidth: 16
                                implicitHeight: 16
                                iconColor: root.queueDrawerOpen ? Theme.accent : (queueDrawerBtn.hovered ? Theme.textPrimary : Theme.textSecondary)
                            }
                            background: Rectangle {
                                radius: 14
                                color: root.queueDrawerOpen ? Theme.accentDim : (queueDrawerBtn.hovered ? Theme.surfaceHover : "transparent")
                                border.color: root.queueDrawerOpen ? Theme.accent : "transparent"
                                Behavior on color { ColorAnimation { duration: 150 } }
                                Behavior on border.color { ColorAnimation { duration: 150 } }
                            }
                        }

                        // Кнопка режима фокуса «Трек + Караоке»
                        Button {
                            id: focusModeBtn
                            implicitWidth: 28
                            implicitHeight: 28
                            scale: pressed ? 0.88 : (hovered ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                            ToolTip {
                                visible: focusModeBtn.hovered
                                delay: 300
                                timeout: 4000
                                padding: 6
                                contentItem: Text {
                                    text: root.focusTrackKaraokeMode ? qsTr("Выйти из фокус-режима (Esc)") : qsTr("Режим «Только трек и караоке» (Ctrl+K)")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textPrimary
                                }
                                background: Rectangle {
                                    color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.85)
                                    radius: Theme.radiusSmall
                                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                    border.width: 1
                                }
                            }
                            onClicked: root.toggleFocusTrackKaraoke()
                            contentItem: AppIcon {
                                name: "auto_awesome"
                                implicitWidth: 16
                                implicitHeight: 16
                                iconColor: root.focusTrackKaraokeMode ? Theme.accent : (focusModeBtn.hovered ? Theme.textPrimary : Theme.textSecondary)
                            }
                            background: Rectangle {
                                radius: 14
                                color: root.focusTrackKaraokeMode ? Theme.accentDim : (focusModeBtn.hovered ? Theme.surfaceHover : "transparent")
                                border.color: root.focusTrackKaraokeMode ? Theme.accent : "transparent"
                                Behavior on color { ColorAnimation { duration: 150 } }
                                Behavior on border.color { ColorAnimation { duration: 150 } }
                            }
                        }

                        // Кнопка быстрого перехода к тексту в мини-плеере
                        Button {
                            id: miniLyricsBtn
                            implicitWidth: 28
                            implicitHeight: 28
                            scale: pressed ? 0.88 : (hovered ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                            onClicked: root.currentSection = (root.currentSection === 4 ? 0 : 4)
                            contentItem: AppIcon {
                                name: "lyrics"
                                implicitWidth: 16
                                implicitHeight: 16
                                iconColor: root.currentSection === 4 ? Theme.accent : (miniLyricsBtn.hovered ? Theme.textPrimary : Theme.textSecondary)
                            }
                            background: Rectangle {
                                radius: 14
                                color: root.currentSection === 4 ? Theme.accentDim : (miniLyricsBtn.hovered ? Theme.surfaceHover : "transparent")
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }

                        // Кнопка переключения в режим Компактного Мини-плеера
                        Button {
                            id: miniPlayerToggleBtn
                            implicitWidth: 28
                            implicitHeight: 28
                            scale: pressed ? 0.88 : (hovered ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                            onClicked: root.toggleMiniPlayer()
                            contentItem: AppIcon {
                                name: "expand"
                                implicitWidth: 16
                                implicitHeight: 16
                                iconColor: miniPlayerToggleBtn.hovered ? Theme.textPrimary : Theme.textSecondary
                            }
                            background: Rectangle {
                                radius: 14
                                color: miniPlayerToggleBtn.hovered ? Theme.surfaceHover : "transparent"
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }

                        Slider {
                            id: volumeSlider
                            Layout.fillWidth: true
                            from: 0.0
                            to: 1.0

                            Binding on value {
                                when: !volumeSlider.pressed
                                value: player.volume
                                restoreMode: Binding.RestoreBinding
                            }

                            onMoved: player.setVolume(value)

                            // Регулировка громкости колесиком мыши при наведении на шкалу
                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.NoButton
                                cursorShape: Qt.PointingHandCursor
                                onWheel: (wheel) => {
                                    var step = 0.05;
                                    var delta = wheel.angleDelta.y > 0 ? step : -step;
                                    var newVol = Math.max(0.0, Math.min(1.0, player.volume + delta));
                                    player.setVolume(newVol);
                                }
                            }

                            background: Rectangle {
                                x: volumeSlider.leftPadding
                                y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                                width: volumeSlider.availableWidth
                                height: (volumeSlider.hovered || volumeSlider.pressed) ? 6 : 4
                                radius: height / 2
                                color: Theme.surfaceVariant

                                Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                Rectangle {
                                    width: Math.min(parent.width, Math.max(0, volumeSlider.visualPosition * parent.width))
                                    height: parent.height
                                    radius: parent.radius
                                    color: (volumeSlider.hovered || volumeSlider.pressed) ? Theme.accentHover : Theme.accent

                                    Behavior on color { ColorAnimation { duration: 150 } }
                                }
                            }

                            handle: Rectangle {
                                x: volumeSlider.leftPadding + volumeSlider.visualPosition * (volumeSlider.availableWidth - width)
                                y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                                width: volumeSlider.pressed ? 14 : (volumeSlider.hovered ? 12 : 10)
                                height: width
                                radius: width / 2
                                color: (volumeSlider.hovered || volumeSlider.pressed) ? Theme.textOnAccent : Theme.accent
                                border.color: Theme.accent
                                border.width: volumeSlider.pressed ? 2 : 0

                                Behavior on width { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }

                        Text {
                            text: Math.round(player.volume * 100) + "%"
                            font.pixelSize: 10
                            color: Theme.textTertiary
                            Layout.preferredWidth: 26
                        }
                    }
                }
            }
        }
    }

    // ================== КОМПАКТНЫЙ МИНИ-ПЛЕЕР ==================
    Rectangle {
        id: miniPlayerView
        anchors.fill: parent
        visible: root.isMiniPlayer
        color: Theme.surface
        z: 100

        // Фоновый эмбиент-отблеск от цвета обложки
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0.0
                    color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
                }
                GradientStop {
                    position: 0.8
                    color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.03)
                }
                GradientStop {
                    position: 1.0
                    color: "transparent"
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                // Обложка трека
                Rectangle {
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 48
                    radius: Theme.radiusSmall
                    color: Theme.surfaceVariant
                    clip: true

                    Image {
                        id: miniCoverImg
                        anchors.fill: parent
                        source: player.coverArtUrl
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        mipmap: true
                        sourceSize.width: 96
                        sourceSize.height: 96
                        visible: player.hasCover && status === Image.Ready
                    }
                    Text {
                        anchors.centerIn: parent
                        text: ""
                        font.pixelSize: 22
                        visible: !player.hasCover || !miniCoverImg.visible
                    }
                }

                // Инфо о треке
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: player.hasTrack ? player.trackTitle : qsTr("Нет активного трека")
                        font.family: Theme.fontDisplay
                        font.pixelSize: 14
                        font.bold: true
                        color: Theme.textPrimary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: player.hasTrack ? player.artist : qsTr("Music Player")
                        font.pixelSize: 11
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }

                // Кнопка разворачивания обратно в полноразмерное окно
                Button {
                    text: ""
                    onClicked: root.toggleMiniPlayer()
                    contentItem: AppIcon {
                        name: "expand"
                        implicitWidth: 16
                        implicitHeight: 16
                        iconColor: parent.hovered ? Theme.accent : Theme.textSecondary
                    }
                    background: Rectangle {
                        implicitWidth: 30
                        implicitHeight: 30
                        radius: 15
                        color: parent.hovered ? Theme.surfaceHover : "transparent"
                    }
                }
            }

            // Управление и тонкий прогресс-бар
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Button {
                    text: ""
                    onClicked: player.playPrevious()
                    contentItem: AppIcon { name: "skip_previous"; implicitWidth: 16; implicitHeight: 16; iconColor: Theme.textPrimary }
                    background: Rectangle { implicitWidth: 28; implicitHeight: 28; radius: 14; color: parent.hovered ? Theme.surfaceHover : "transparent" }
                }

                Button {
                    text: player.isPlaying ? "" : ""
                    onClicked: player.togglePlayPause()
                    contentItem: AppIcon { name: player.isPlaying ? "pause" : "play_arrow"; implicitWidth: 16; implicitHeight: 16; iconColor: Theme.textOnAccent }
                    background: Rectangle { implicitWidth: 30; implicitHeight: 30; radius: 15; color: Theme.accent }
                }

                Button {
                    text: ""
                    onClicked: player.playNext()
                    contentItem: AppIcon { name: "skip_next"; implicitWidth: 16; implicitHeight: 16; iconColor: Theme.textPrimary }
                    background: Rectangle { implicitWidth: 28; implicitHeight: 28; radius: 14; color: parent.hovered ? Theme.surfaceHover : "transparent" }
                }

                ProgressBar {
                    Layout.fillWidth: true
                    from: 0
                    to: player.duration > 0 ? player.duration : 1
                    value: player.position
                    background: Rectangle {
                        implicitHeight: 4
                        radius: 2
                        color: Theme.sliderGroove
                    }
                    contentItem: Item {
                        implicitHeight: 4
                        Rectangle {
                            width: parent.parent.visualPosition * parent.parent.width
                            height: 4
                            radius: 2
                            color: Theme.accent
                        }
                    }
                }

                Text {
                    text: player.formatTime(player.position) + " / " + player.formatTime(player.duration)
                    font.pixelSize: 10
                    color: Theme.textTertiary
                }
            }
        }
    }

    // ================== ПЕРЕТАСКИВАНИЕ ФАЙЛОВ (DRAG & DROP) ==================
    DropArea {
        id: mainDropArea
        anchors.fill: parent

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
                player.handleDroppedUrls(urlsList);
                drop.acceptProposedAction();
            }
        }
    }

    // Всплывающий оверлей при перетаскивании файлов из Проводника
    Rectangle {
        anchors.fill: parent
        z: 9999
        visible: mainDropArea.containsDrag
        color: Qt.rgba(0, 0, 0, 0.82)
        border.color: Theme.accent
        border.width: 3
        radius: Theme.radiusCard

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 14

            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                width: 80
                height: 80
                radius: 40
                color: Theme.accentDim
                border.color: Theme.accent
                border.width: 2

                Text {
                    anchors.centerIn: parent
                    text: ""
                    font.pixelSize: 40
                }
            }

            Text {
                text: qsTr("Отпустите файлы или папки для воспроизведения")
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.fontTitle
                font.bold: true
                color: Theme.textPrimary
                Layout.alignment: Qt.AlignHCenter
            }

            Text {
                text: qsTr("Музыка сразу добавится в очередь и начнёт играть")
                font.pixelSize: Theme.fontBody
                color: Theme.accent
                Layout.alignment: Qt.AlignHCenter
            }

            Text {
                text: qsTr("Поддерживаются форматы: MP3, FLAC, WAV, M4A, OGG, AAC, WMA")
                font.pixelSize: Theme.fontCaption
                color: Theme.textSecondary
                Layout.alignment: Qt.AlignHCenter
            }
        }
    }

    // Выдвижная панель «Очередь воспроизведения» (Queue Drawer)
    QueueDrawer {
        id: queueDrawer
        isOpen: root.queueDrawerOpen
        onCloseRequested: root.queueDrawerOpen = false
    }
}
