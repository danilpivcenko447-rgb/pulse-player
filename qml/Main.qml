import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import Qt.labs.platform as Platform
import MusicPlayer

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

    // Горячая клавиша Ctrl+M для переключения режима компактного мини-плеера
    Shortcut {
        sequence: "Ctrl+M"
        onActivated: root.toggleMiniPlayer()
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
    property bool nowPlayingCollapsed: false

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

        function openForTrack(trackData, xPos, yPos) {
            targetTrack = trackData;
            popup(xPos, yPos);
        }

        background: Rectangle {
            implicitWidth: 230
            color: Theme.surface
            border.color: Theme.borderLight
            border.width: 1
            radius: Theme.radiusMedium
        }

        delegate: MenuItem {
            id: menuItem
            implicitWidth: 230
            implicitHeight: 34

            contentItem: Text {
                text: menuItem.text
                font.pixelSize: Theme.fontBody
                color: menuItem.highlighted ? Theme.accent : Theme.textPrimary
                verticalAlignment: Text.AlignVCenter
                leftPadding: 12
                rightPadding: 12
            }

            background: Rectangle {
                radius: Theme.radiusSmall
                color: menuItem.highlighted ? Theme.surfaceHover : "transparent"
            }
        }

        Action {
            text: qsTr("Воспроизвести сейчас")
            onTriggered: {
                if (trackContextMenu.targetTrack && trackContextMenu.targetTrack.filePath) {
                    player.playTrack(trackContextMenu.targetTrack.filePath);
                }
            }
        }

        Action {
            text: qsTr("Воспроизвести следующим")
            onTriggered: {
                if (trackContextMenu.targetTrack) {
                    player.playNextInQueue(trackContextMenu.targetTrack);
                }
            }
        }

        Action {
            text: qsTr("Добавить в очередь")
            onTriggered: {
                if (trackContextMenu.targetTrack) {
                    player.addToQueue(trackContextMenu.targetTrack);
                }
            }
        }

        MenuSeparator {
            contentItem: Rectangle {
                implicitHeight: 1
                color: Theme.divider
            }
        }

        Action {
            text: qsTr("Добавить в плейлист...")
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
                color: Theme.divider
            }
        }

        Action {
            text: qsTr("Показать в Проводнике")
            onTriggered: {
                if (trackContextMenu.targetTrack && trackContextMenu.targetTrack.filePath) {
                    player.showInExplorer(trackContextMenu.targetTrack.filePath);
                }
            }
        }

        Action {
            text: qsTr("Свойства файла...")
            onTriggered: {
                if (trackContextMenu.targetTrack && trackContextMenu.targetTrack.filePath) {
                    propertiesDialog.trackData = player.getTrackProperties(trackContextMenu.targetTrack.filePath);
                    propertiesDialog.open();
                }
            }
        }

        Action {
            text: qsTr("Редактировать теги...")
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

        background: Rectangle {
            color: Theme.surface
            border.color: Theme.borderLight
            border.width: 1
            radius: Theme.radiusLarge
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

        background: Rectangle {
            color: Theme.surface
            border.color: Theme.borderLight
            border.width: 1
            radius: Theme.radiusLarge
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

        background: Rectangle {
            color: Theme.surface
            border.color: Theme.borderLight
            border.width: 1
            radius: Theme.radiusLarge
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

        background: Rectangle {
            implicitWidth: 380
            implicitHeight: 160
            radius: Theme.radiusCard
            color: Theme.surface
            border.color: Theme.borderLight
            border.width: 1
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
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Очистить поиск (Esc)")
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

            // БОКОВАЯ ПАНЕЛЬ НАВИГАЦИИ (Sidebar в стиле Spotify)
            Rectangle {
                id: sidebarRect
                Layout.preferredWidth: root.sidebarCollapsed ? 64 : 185
                Behavior on Layout.preferredWidth { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                Layout.fillHeight: true
                radius: Theme.radiusCard
                color: Theme.surface
                border.color: Theme.cardBorder
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: root.sidebarCollapsed ? 6 : 10
                    spacing: 6

                    // Шапка боковой панели с кнопкой сворачивания
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: root.sidebarCollapsed ? 0 : 6
                        Layout.rightMargin: 0
                        Layout.topMargin: 2
                        Layout.bottomMargin: 2

                        Text {
                            text: qsTr("РАЗДЕЛЫ")
                            font.pixelSize: 10
                            font.bold: true
                            color: Theme.textTertiary
                            visible: !root.sidebarCollapsed
                            Layout.fillWidth: true
                        }

                        Button {
                            id: collapseSidebarBtn
                            implicitWidth: 28
                            implicitHeight: 28
                            Layout.alignment: root.sidebarCollapsed ? Qt.AlignHCenter : Qt.AlignRight
                            scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                            ToolTip.visible: hovered
                            ToolTip.text: root.sidebarCollapsed ? qsTr("Развернуть панель") : qsTr("Свернуть панель")
                            onClicked: root.sidebarCollapsed = !root.sidebarCollapsed

                            contentItem: AppIcon {
                                name: root.sidebarCollapsed ? "skip_next" : "skip_previous"
                                implicitWidth: 16
                                implicitHeight: 16
                                iconColor: collapseSidebarBtn.hovered ? Theme.accent : Theme.textTertiary
                            }

                            background: Rectangle {
                                radius: 14
                                color: collapseSidebarBtn.hovered ? Theme.surfaceHover : "transparent"
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }
                    }

                    Repeater {
                        model: [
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
                            implicitHeight: 40
                            radius: Theme.radiusMedium
                            color: root.currentSection === modelData.index
                                ? Theme.accentDim
                                : (navMouse.containsMouse ? Theme.surfaceHover : "transparent")

                            scale: navMouse.pressed ? 0.97 : (navMouse.containsMouse ? 1.02 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                            ToolTip.visible: root.sidebarCollapsed && navMouse.containsMouse
                            ToolTip.text: modelData.name

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    root.currentSection = modelData.index;
                                    // Сбрасываем выбранный альбом/исполнителя при переходе
                                    if (modelData.index === 1) {
                                        root.selectedAlbumId = -1;
                                    } else if (modelData.index === 2) {
                                        root.selectedArtistId = -1;
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: root.sidebarCollapsed ? 0 : 12
                                anchors.rightMargin: root.sidebarCollapsed ? 0 : 10
                                spacing: root.sidebarCollapsed ? 0 : 10

                                AppIcon {
                                    name: modelData.icon
                                    implicitWidth: 20
                                    implicitHeight: 20
                                    Layout.alignment: root.sidebarCollapsed ? Qt.AlignHCenter : Qt.AlignVCenter
                                    iconColor: root.currentSection === modelData.index ? Theme.accent : Theme.textPrimary
                                }

                                Text {
                                    text: modelData.name
                                    font.pixelSize: Theme.fontBody
                                    font.bold: root.currentSection === modelData.index
                                    color: root.currentSection === modelData.index
                                        ? Theme.accent
                                        : Theme.textPrimary
                                    Layout.fillWidth: true
                                    visible: !root.sidebarCollapsed
                                    opacity: root.sidebarCollapsed ? 0.0 : 1.0
                                    Behavior on opacity { NumberAnimation { duration: 150 } }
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
                        visible: !root.sidebarCollapsed
                        opacity: root.sidebarCollapsed ? 0.0 : 1.0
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

            // ЛЕВАЯ КАРТОЧКА: «СЕЙЧАС ИГРАЕТ» (выдвижная / сворачиваемая панель)
            Rectangle {
                id: nowPlayingCardRect
                Layout.preferredWidth: root.nowPlayingCollapsed ? 0 : 260
                visible: Layout.preferredWidth > 0
                clip: true
                Behavior on Layout.preferredWidth { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                Layout.fillHeight: true
                radius: Theme.radiusCard
                color: Theme.surface
                border.color: Theme.cardBorder
                border.width: root.nowPlayingCollapsed ? 0 : 1

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 12
                    width: parent.width - 32
                    opacity: root.nowPlayingCollapsed ? 0.0 : 1.0
                    Behavior on opacity { NumberAnimation { duration: 150 } }

                    // Контейнер обложки
                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 150
                        Layout.preferredHeight: 150
                        radius: Theme.radiusLarge
                        color: Theme.surfaceVariant
                        clip: true

                        AppIcon {
                            anchors.centerIn: parent
                            name: "music_note"
                            implicitWidth: 54
                            implicitHeight: 54
                            iconColor: player.hasTrack ? Theme.accent : Theme.textTertiary
                            visible: !player.hasCover
                        }

                        Image {
                            id: leftCardCover
                            anchors.fill: parent
                            visible: player.hasCover
                            source: player.coverArtUrl
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            cache: true
                        }
                    }

                    // Название трека
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideMiddle
                        text: player.hasTrack ? player.trackTitle : qsTr("Файл не выбран")
                        font.family: Theme.fontDisplay
                        font.pixelSize: 18
                        font.bold: true
                        color: player.hasTrack ? Theme.textPrimary : Theme.textTertiary
                    }

                    // Артист и альбом
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideMiddle
                        visible: player.hasTrack && (player.artist !== "" || player.album !== "")
                        text: {
                            if (player.artist !== "" && player.album !== "") {
                                return player.artist + "  •  " + player.album;
                            } else if (player.artist !== "") {
                                return player.artist;
                            } else {
                                return player.album;
                            }
                        }
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                    }

                    // Индикатор очереди воспроизведения
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        visible: player.queueCount > 0
                        text: qsTr("Очередь: %1 из %2").arg(player.queueIndex + 1).arg(player.queueCount)
                        font.pixelSize: 10
                        color: Theme.textTertiary
                    }

                    // Быстрый переход к тексту песни
                    Button {
                        id: openLyricsCardBtn
                        Layout.alignment: Qt.AlignHCenter
                        visible: player.hasTrack
                        text: qsTr("Текст песни")
                        onClicked: root.currentSection = 4
                        contentItem: Text {
                            text: openLyricsCardBtn.text
                            font.pixelSize: Theme.fontCaption
                            font.bold: true
                            color: root.currentSection === 4 ? Theme.accent : Theme.textPrimary
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            implicitWidth: 120
                            implicitHeight: 28
                            radius: Theme.radiusMedium
                            color: root.currentSection === 4 ? Theme.accentDim : (openLyricsCardBtn.hovered ? Theme.surfaceHover : Theme.surfaceVariant)
                            border.color: root.currentSection === 4 ? Theme.accent : Theme.borderLight
                        }
                    }
                }
            }

            // ОСНОВНАЯ ОБЛАСТЬ КОНТЕНТА (Разделы)
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Theme.radiusCard
                color: Theme.surface
                border.color: Theme.cardBorder
                border.width: 1
                clip: true

                // ================= РАЗДЕЛ 0: ТРЕКИ =================
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10
                    visible: root.currentSection === 0

                    // Карточка «Плейлист дня» на главной странице
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 96
                        radius: Theme.radiusLarge
                        color: Theme.surfaceVariant
                        border.color: dailyHeroMouse.containsMouse ? Theme.accent : Theme.borderLight
                        border.width: 1
                        clip: true

                        Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                        MouseArea {
                            id: dailyHeroMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.currentSection = 7
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 14

                            // Коллаж 2x2 из обложек треков
                            Rectangle {
                                Layout.preferredWidth: 72
                                Layout.preferredHeight: 72
                                radius: Theme.radiusMedium
                                color: Theme.surface
                                clip: true

                                Grid {
                                    anchors.fill: parent
                                    columns: 2
                                    rows: 2

                                    Repeater {
                                        model: 4
                                        delegate: Rectangle {
                                            width: 36
                                            height: 36
                                            color: Theme.cardBorder
                                            clip: true

                                            Image {
                                                anchors.fill: parent
                                                source: (index < playlistManager.dailyCovers.length) ? playlistManager.dailyCovers[index] : ""
                                                visible: source !== ""
                                                fillMode: Image.PreserveAspectCrop
                                            }

                                            AppIcon {
                                                anchors.centerIn: parent
                                                name: index === 0 ? "auto_awesome" : (index === 1 ? "music_note" : (index === 2 ? "devices" : "album"))
                                                implicitWidth: 16
                                                implicitHeight: 16
                                                visible: index >= playlistManager.dailyCovers.length || !playlistManager.dailyCovers[index]
                                                iconColor: Theme.textTertiary
                                            }
                                        }
                                    }
                                }
                            }

                            // Описание плейлиста дня
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                RowLayout {
                                    spacing: 6
                                    Rectangle {
                                        implicitHeight: 18
                                        implicitWidth: dailyTagText.implicitWidth + 10
                                        radius: 9
                                        color: Theme.accentDim

                                        Text {
                                            id: dailyTagText
                                            anchors.centerIn: parent
                                            text: qsTr("ПЕРСОНАЛЬНЫЙ МИКС")
                                            font.pixelSize: 9
                                            font.bold: true
                                            color: Theme.accent
                                        }
                                    }

                                    Text {
                                        text: "•  " + playlistManager.dailyDateFormatted
                                        font.pixelSize: 10
                                        color: Theme.textTertiary
                                    }
                                }

                                Text {
                                    text: qsTr("Плейлист дня")
                                    font.pixelSize: 17
                                    font.bold: true
                                    color: Theme.textPrimary
                                }

                                Text {
                                    text: qsTr("%1 треков • %2").arg(playlistManager.dailyTrackCount).arg(playlistManager.dailyDurationFormatted)
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }

                            // Кнопки быстрых действий
                            RowLayout {
                                spacing: 8

                                Button {
                                    text: qsTr("Слушать")
                                    onClicked: playlistManager.playDailyPlaylist(player)
                                    contentItem: Text {
                                        text: qsTr("Слушать")
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: Theme.textOnAccent
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 90
                                        implicitHeight: 32
                                        radius: Theme.radiusMedium
                                        color: Theme.accent
                                    }
                                }

                                Button {
                                    id: bannerShuffleBtn
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Перемешать и включить")
                                    onClicked: playlistManager.shuffleDailyPlaylist(player)
                                    scale: pressed ? 0.96 : (hovered ? 1.03 : 1.0)
                                    Behavior on scale { NumberAnimation { duration: 100 } }
                                    contentItem: RowLayout {
                                        spacing: 6
                                        AppIcon {
                                            name: "shuffle"
                                            implicitWidth: 16
                                            implicitHeight: 16
                                            iconColor: Theme.textPrimary
                                        }
                                        Text {
                                            text: qsTr("Перемешать")
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: Theme.textPrimary
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                    }
                                    background: Rectangle {
                                        implicitHeight: 32
                                        radius: Theme.radiusMedium
                                        color: bannerShuffleBtn.hovered ? Theme.surfaceHover : Theme.surfaceVariant
                                        border.color: Theme.borderLight
                                        border.width: 1
                                    }
                                }

                                Button {
                                    text: qsTr("Открыть")
                                    onClicked: root.currentSection = 7
                                    contentItem: Text {
                                        text: qsTr("Открыть")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textPrimary
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 74
                                        implicitHeight: 32
                                        radius: Theme.radiusMedium
                                        color: Theme.surface
                                        border.color: Theme.borderLight
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: qsTr("Все треки (%1)").arg(trackModel.count)
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textPrimary
                            Layout.fillWidth: true
                        }

                        Button {
                            id: shuffleAllBtn
                            visible: trackModel.count > 0
                            text: qsTr("Перемешать всё")
                            onClicked: {
                                player.shuffle = true;
                                player.setQueue(trackModel.getAllTracksAsList(), Math.floor(Math.random() * trackModel.count));
                            }
                            scale: pressed ? 0.96 : (hovered ? 1.03 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 100 } }

                            contentItem: RowLayout {
                                spacing: 6
                                AppIcon {
                                    name: "shuffle"
                                    implicitWidth: 16
                                    implicitHeight: 16
                                    iconColor: Theme.textOnAccent
                                }
                                Text {
                                    text: shuffleAllBtn.text
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    color: Theme.textOnAccent
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }

                            background: Rectangle {
                                implicitHeight: 32
                                radius: Theme.radiusMedium
                                color: shuffleAllBtn.pressed ? Theme.accentPressed : (shuffleAllBtn.hovered ? Theme.accentHover : Theme.accent)
                            }
                        }
                    }

                    ListView {
                        id: tracksListView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        model: trackModel
                        spacing: 4
                        clip: true
                        displayMarginBeginning: 200
                        displayMarginEnd: 200

                        ScrollBar.vertical: ScrollBar { active: true }

                        delegate: Rectangle {
                            id: trackRow
                            width: tracksListView.width - 8
                            height: 50
                            radius: Theme.radiusMedium
                            color: trackRowMouse.containsMouse
                                ? Theme.surfaceHover
                                : (player.currentFilePath === model.filePath && player.hasTrack ? Theme.surfaceVariant : "transparent")

                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                            MouseArea {
                                id: trackRowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onDoubleClicked: (mouse) => {
                                    if (mouse.button === Qt.LeftButton) {
                                        player.setQueue(trackModel.getAllTracksAsList(), index);
                                    }
                                }
                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.RightButton) {
                                        trackContextMenu.openForTrack(trackModel.get(index), mouse.x, mouse.y);
                                    } else {
                                        player.setQueue(trackModel.getAllTracksAsList(), index);
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 12
                                spacing: 12

                                // Миниатюра обложки
                                Rectangle {
                                    Layout.preferredWidth: 38
                                    Layout.preferredHeight: 38
                                    radius: Theme.radiusSmall
                                    color: Theme.surfaceVariant
                                    clip: true

                                    Image {
                                        id: trackThumbImg
                                        anchors.fill: parent
                                        source: model.coverUri || ""
                                        visible: status === Image.Ready
                                        fillMode: Image.PreserveAspectCrop
                                        smooth: true
                                        mipmap: true
                                        asynchronous: true
                                        cache: true
                                        sourceSize.width: 76
                                        sourceSize.height: 76
                                    }

                                    AppIcon {
                                        anchors.centerIn: parent
                                        visible: !trackThumbImg.visible
                                        name: "music_note"
                                        implicitWidth: 18
                                        implicitHeight: 18
                                        iconColor: Theme.textTertiary
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: model.title
                                        font.pixelSize: Theme.fontBody
                                        font.bold: player.currentFilePath === model.filePath && player.hasTrack
                                        color: player.currentFilePath === model.filePath && player.hasTrack
                                            ? Theme.accent
                                            : Theme.textPrimary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: model.artist !== "" ? (model.album !== "" ? (model.artist + "  •  " + model.album) : model.artist) : (model.album || "")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                Text {
                                    visible: model.rating !== undefined && model.rating !== 0
                                    text: model.rating === 1 ? qsTr("Нравится") : qsTr("Не нравится")
                                    font.pixelSize: 11
                                }

                                Text {
                                    text: model.durationText
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textTertiary
                                }
                            }
                        }
                    }
                }

                // ================= РАЗДЕЛ 1: АЛЬБОМЫ =================
                Item {
                    anchors.fill: parent
                    visible: root.currentSection === 1

                    // 1А: Сетка альбомов (Grid view)
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 12
                        visible: root.selectedAlbumId === -1

                        Text {
                            text: qsTr("Альбомы (%1)").arg(albumModel.count)
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        GridView {
                            id: albumsGrid
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            model: albumModel
                            cellWidth: Math.max(160, Math.floor(width / Math.max(1, Math.floor(width / 180))))
                            cellHeight: Math.floor(cellWidth * 1.32)
                            clip: true

                            ScrollBar.vertical: ScrollBar { active: true }

                            delegate: Rectangle {
                                width: albumsGrid.cellWidth - 12
                                height: albumsGrid.cellHeight - 10
                                radius: Theme.radiusCard
                                color: albumCardMouse.containsMouse ? Theme.surfaceHover : "transparent"
                                border.color: albumCardMouse.containsMouse ? Theme.borderLight : "transparent"
                                border.width: 1

                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                MouseArea {
                                    id: albumCardMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        root.selectedAlbumId = model.id;
                                        root.selectedAlbumData = albumModel.get(index);
                                        albumTrackModel.showAlbumTracks(model.id);
                                    }
                                }

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 8

                                    // Обложка альбома
                                    Rectangle {
                                        Layout.preferredWidth: 140
                                        Layout.preferredHeight: 140
                                        radius: Theme.radiusMedium
                                        color: Theme.surfaceVariant
                                        clip: true

                                        AppIcon {
                                            anchors.centerIn: parent
                                            name: "album"
                                            implicitWidth: 44
                                            implicitHeight: 44
                                            iconColor: Theme.textTertiary
                                            visible: model.coverUri === ""
                                        }

                                        Image {
                                            anchors.fill: parent
                                            source: model.coverUri
                                            visible: model.coverUri !== ""
                                            fillMode: Image.PreserveAspectCrop
                                            smooth: true
                                            asynchronous: true
                                            cache: true
                                            sourceSize.width: 280
                                            sourceSize.height: 280
                                        }
                                    }

                                    Text {
                                        text: model.title
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: model.artist || qsTr("Неизвестный исполнитель")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: (model.year > 0 ? (model.year + "  •  ") : "") + qsTr("%1 треков").arg(model.trackCount)
                                        font.pixelSize: 10
                                        color: Theme.textTertiary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }
                    }

                    // 1Б: Детальный просмотр альбома
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 12
                        visible: root.selectedAlbumId !== -1

                        // Кнопка «Назад»
                        Button {
                            text: qsTr("Назад к альбомам")
                            onClicked: root.selectedAlbumId = -1

                            contentItem: Text {
                                text: parent.text
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: Theme.accent
                            }
                            background: Rectangle { color: "transparent" }
                        }

                        // Шапка альбома
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 16

                            Rectangle {
                                Layout.preferredWidth: 120
                                Layout.preferredHeight: 120
                                radius: Theme.radiusLarge
                                color: Theme.surfaceVariant
                                clip: true

                                Text {
                                    anchors.centerIn: parent
                                    text: ""
                                    font.pixelSize: 48
                                    visible: !root.selectedAlbumData || !root.selectedAlbumData.coverUri
                                }

                                Image {
                                    anchors.fill: parent
                                    source: root.selectedAlbumData ? root.selectedAlbumData.coverUri : ""
                                    visible: root.selectedAlbumData && root.selectedAlbumData.coverUri !== ""
                                    fillMode: Image.PreserveAspectCrop
                                    smooth: true
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                Text {
                                    text: root.selectedAlbumData ? root.selectedAlbumData.title : ""
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: Theme.fontHeader
                                    font.bold: true
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: root.selectedAlbumData ? root.selectedAlbumData.artist : ""
                                    font.pixelSize: Theme.fontSubtitle
                                    color: Theme.textSecondary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: {
                                        if (!root.selectedAlbumData) return "";
                                        var yr = root.selectedAlbumData.year > 0 ? (root.selectedAlbumData.year + " год  •  ") : "";
                                        return yr + qsTr("%1 треков").arg(albumTrackModel.count);
                                    }
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textTertiary
                                }

                                RowLayout {
                                    spacing: 10
                                    Layout.topMargin: 6

                                    Button {
                                        id: playAlbumBtn
                                        text: qsTr("Играть альбом")
                                        onClicked: {
                                            player.shuffle = false;
                                            player.setQueue(albumTrackModel.getAllTracksAsList(), 0);
                                        }
                                        scale: pressed ? 0.96 : (hovered ? 1.03 : 1.0)
                                        Behavior on scale { NumberAnimation { duration: 100 } }
                                        contentItem: RowLayout {
                                            spacing: 6
                                            AppIcon {
                                                name: "play_arrow"
                                                implicitWidth: 18
                                                implicitHeight: 18
                                                iconColor: Theme.textOnAccent
                                            }
                                            Text {
                                                text: playAlbumBtn.text
                                                font.pixelSize: Theme.fontCaption
                                                font.bold: true
                                                color: Theme.textOnAccent
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                        }
                                        background: Rectangle {
                                            implicitHeight: 32
                                            radius: Theme.radiusMedium
                                            color: playAlbumBtn.pressed ? Theme.accentPressed : (playAlbumBtn.hovered ? Theme.accentHover : Theme.accent)
                                        }
                                    }

                                    Button {
                                        id: shuffleAlbumBtn
                                        text: qsTr("Перемешать")
                                        onClicked: {
                                            player.shuffle = true;
                                            player.setQueue(albumTrackModel.getAllTracksAsList(), Math.floor(Math.random() * albumTrackModel.count));
                                        }
                                        scale: pressed ? 0.96 : (hovered ? 1.03 : 1.0)
                                        Behavior on scale { NumberAnimation { duration: 100 } }
                                        contentItem: RowLayout {
                                            spacing: 6
                                            AppIcon {
                                                name: "shuffle"
                                                implicitWidth: 16
                                                implicitHeight: 16
                                                iconColor: Theme.textPrimary
                                            }
                                            Text {
                                                text: shuffleAlbumBtn.text
                                                font.pixelSize: Theme.fontCaption
                                                font.bold: true
                                                color: Theme.textPrimary
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                        }
                                        background: Rectangle {
                                            implicitHeight: 32
                                            radius: Theme.radiusMedium
                                            color: shuffleAlbumBtn.hovered ? Theme.surfaceHover : Theme.surfaceVariant
                                            border.color: Theme.borderLight
                                            border.width: 1
                                        }
                                    }
                                }
                            }
                        }

                        // Список треков альбома
                        ListView {
                            id: albumTracksListView
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            model: albumTrackModel
                            spacing: 2
                            clip: true

                            ScrollBar.vertical: ScrollBar { active: true }

                            delegate: Rectangle {
                                width: albumTracksListView.width - 8
                                height: 42
                                radius: Theme.radiusSmall
                                color: albumTrackRowMouse.containsMouse
                                    ? Theme.surfaceHover
                                    : (player.currentFilePath === model.filePath && player.hasTrack ? Theme.surfaceVariant : "transparent")

                                MouseArea {
                                    id: albumTrackRowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onDoubleClicked: (mouse) => {
                                        if (mouse.button === Qt.LeftButton) {
                                            player.setQueue(albumTrackModel.getAllTracksAsList(), index);
                                        }
                                    }
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.RightButton) {
                                            trackContextMenu.openForTrack(albumTrackModel.get(index), mouse.x, mouse.y);
                                        } else {
                                            player.setQueue(albumTrackModel.getAllTracksAsList(), index);
                                        }
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    Text {
                                        text: model.trackNumber > 0 ? String(model.trackNumber) : (index + 1)
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textTertiary
                                        Layout.preferredWidth: 24
                                    }

                                    Text {
                                        text: model.title
                                        font.pixelSize: Theme.fontBody
                                        font.bold: player.currentFilePath === model.filePath && player.hasTrack
                                        color: player.currentFilePath === model.filePath && player.hasTrack
                                            ? Theme.accent
                                            : Theme.textPrimary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: model.durationText
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textTertiary
                                    }
                                }
                            }
                        }
                    }
                }

                // ================= РАЗДЕЛ 2: ИСПОЛНИТЕЛИ =================
                Item {
                    anchors.fill: parent
                    visible: root.currentSection === 2

                    // 2А: Список исполнителей
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 12
                        visible: root.selectedArtistId === -1

                        Text {
                            text: qsTr("Исполнители (%1)").arg(artistModel.count)
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        GridView {
                            id: artistsGrid
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            model: artistModel
                            cellWidth: Math.max(160, Math.floor(width / Math.max(1, Math.floor(width / 180))))
                            cellHeight: Math.floor(cellWidth * 1.25)
                            clip: true

                            ScrollBar.vertical: ScrollBar { active: true }

                            delegate: Rectangle {
                                width: artistsGrid.cellWidth - 12
                                height: artistsGrid.cellHeight - 10
                                radius: Theme.radiusCard
                                color: artistCardMouse.containsMouse ? Theme.surfaceHover : "transparent"
                                border.color: artistCardMouse.containsMouse ? Theme.borderLight : "transparent"
                                border.width: 1

                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                MouseArea {
                                    id: artistCardMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        root.selectedArtistId = model.id;
                                        root.selectedArtistData = artistModel.get(index);
                                        artistTrackModel.showArtistTracks(model.id);
                                    }
                                }

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 8
                                    width: parent.width - 16

                                    // Круглая аватарка артиста
                                    Rectangle {
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.preferredWidth: 110
                                        Layout.preferredHeight: 110
                                        radius: 55
                                        color: Theme.surfaceVariant
                                        clip: true

                                        AppIcon {
                                            anchors.centerIn: parent
                                            name: "person"
                                            implicitWidth: 44
                                            implicitHeight: 44
                                            iconColor: Theme.textTertiary
                                            visible: model.coverUri === ""
                                        }

                                        Image {
                                            anchors.fill: parent
                                            source: model.coverUri
                                            visible: model.coverUri !== ""
                                            fillMode: Image.PreserveAspectCrop
                                            smooth: true
                                            cache: true
                                            sourceSize.width: 220
                                            sourceSize.height: 220
                                        }
                                    }

                                    Text {
                                        text: model.name
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: qsTr("%1 альбомов • %2 треков").arg(model.albumCount).arg(model.trackCount)
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textTertiary
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }
                    }

                    // 2Б: Детальная страница исполнителя
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 12
                        visible: root.selectedArtistId !== -1

                        Button {
                            text: qsTr("Назад к исполнителям")
                            onClicked: root.selectedArtistId = -1

                            contentItem: Text {
                                text: parent.text
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: Theme.accent
                            }
                            background: Rectangle { color: "transparent" }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 16

                            // Круглая аватарка
                            Rectangle {
                                Layout.preferredWidth: 100
                                Layout.preferredHeight: 100
                                radius: 50
                                color: Theme.surfaceVariant
                                clip: true

                                Text {
                                    anchors.centerIn: parent
                                    text: ""
                                    font.pixelSize: 42
                                    visible: !root.selectedArtistData || !root.selectedArtistData.coverUri
                                }

                                Image {
                                    anchors.fill: parent
                                    source: root.selectedArtistData ? root.selectedArtistData.coverUri : ""
                                    visible: root.selectedArtistData && root.selectedArtistData.coverUri !== ""
                                    fillMode: Image.PreserveAspectCrop
                                    smooth: true
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                Text {
                                    text: root.selectedArtistData ? root.selectedArtistData.name : ""
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: Theme.fontHeader
                                    font.bold: true
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: qsTr("Все треки исполнителя (%1)").arg(artistTrackModel.count)
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                }

                                RowLayout {
                                    spacing: 10
                                    Layout.topMargin: 4

                                    Button {
                                        id: playArtistBtn
                                        text: qsTr("Играть все треки")
                                        onClicked: {
                                            player.shuffle = false;
                                            player.setQueue(artistTrackModel.getAllTracksAsList(), 0);
                                        }
                                        scale: pressed ? 0.96 : (hovered ? 1.03 : 1.0)
                                        Behavior on scale { NumberAnimation { duration: 100 } }
                                        contentItem: RowLayout {
                                            spacing: 6
                                            AppIcon {
                                                name: "play_arrow"
                                                implicitWidth: 18
                                                implicitHeight: 18
                                                iconColor: Theme.textOnAccent
                                            }
                                            Text {
                                                text: playArtistBtn.text
                                                font.pixelSize: Theme.fontCaption
                                                font.bold: true
                                                color: Theme.textOnAccent
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                        }
                                        background: Rectangle {
                                            implicitHeight: 32
                                            radius: Theme.radiusMedium
                                            color: playArtistBtn.pressed ? Theme.accentPressed : (playArtistBtn.hovered ? Theme.accentHover : Theme.accent)
                                        }
                                    }

                                    Button {
                                        id: shuffleArtistBtn
                                        text: qsTr("Перемешать")
                                        onClicked: {
                                            player.shuffle = true;
                                            player.setQueue(artistTrackModel.getAllTracksAsList(), Math.floor(Math.random() * artistTrackModel.count));
                                        }
                                        scale: pressed ? 0.96 : (hovered ? 1.03 : 1.0)
                                        Behavior on scale { NumberAnimation { duration: 100 } }
                                        contentItem: RowLayout {
                                            spacing: 6
                                            AppIcon {
                                                name: "shuffle"
                                                implicitWidth: 16
                                                implicitHeight: 16
                                                iconColor: Theme.textPrimary
                                            }
                                            Text {
                                                text: shuffleArtistBtn.text
                                                font.pixelSize: Theme.fontCaption
                                                font.bold: true
                                                color: Theme.textPrimary
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                        }
                                        background: Rectangle {
                                            implicitHeight: 32
                                            radius: Theme.radiusMedium
                                            color: shuffleArtistBtn.hovered ? Theme.surfaceHover : Theme.surfaceVariant
                                            border.color: Theme.borderLight
                                            border.width: 1
                                        }
                                    }
                                }
                            }
                        }

                        ListView {
                            id: artistTracksListView
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            model: artistTrackModel
                            spacing: 2
                            clip: true

                            ScrollBar.vertical: ScrollBar { active: true }

                            delegate: Rectangle {
                                width: artistTracksListView.width - 8
                                height: 46
                                radius: Theme.radiusSmall
                                color: artistTrackRowMouse.containsMouse
                                    ? Theme.surfaceHover
                                    : (player.currentFilePath === model.filePath && player.hasTrack ? Theme.surfaceVariant : "transparent")

                                MouseArea {
                                    id: artistTrackRowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onDoubleClicked: (mouse) => {
                                        if (mouse.button === Qt.LeftButton) {
                                            player.setQueue(artistTrackModel.getAllTracksAsList(), index);
                                        }
                                    }
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.RightButton) {
                                            trackContextMenu.openForTrack(artistTrackModel.get(index), mouse.x, mouse.y);
                                        } else {
                                            player.setQueue(artistTrackModel.getAllTracksAsList(), index);
                                        }
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    Rectangle {
                                        Layout.preferredWidth: 32
                                        Layout.preferredHeight: 32
                                        radius: Theme.radiusSmall
                                        color: Theme.surfaceVariant
                                        clip: true

                                        Image {
                                            anchors.fill: parent
                                            source: model.coverUri
                                            visible: model.coverUri !== ""
                                            fillMode: Image.PreserveAspectCrop
                                            smooth: true
                                            asynchronous: true
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Text {
                                            text: model.title
                                            font.pixelSize: Theme.fontBody
                                            font.bold: player.currentFilePath === model.filePath && player.hasTrack
                                            color: player.currentFilePath === model.filePath && player.hasTrack
                                                ? Theme.accent
                                                : Theme.textPrimary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            text: model.album || ""
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textTertiary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    Text {
                                        text: model.durationText
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textTertiary
                                    }
                                }
                            }
                        }
                    }
                }

                // ================= РАЗДЕЛ 3: ПАПКИ =================
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 14
                    visible: root.currentSection === 3

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: qsTr("Папки библиотеки (%1)").arg(folderModel.count)
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textPrimary
                            Layout.fillWidth: true
                        }

                        Button {
                            text: qsTr("+ Добавить папку")
                            onClicked: folderDialog.open()
                            background: Rectangle {
                                implicitWidth: 140
                                implicitHeight: 32
                                radius: Theme.radiusMedium
                                color: Theme.accent
                            }
                        }
                    }

                    Text {
                        text: qsTr("Музыка из этих папок сканируется в фоновом потоке и добавляется в библиотеку. Исходные файлы на диске никогда не удаляются.")
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textTertiary
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                    }

                    ListView {
                        id: foldersListView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        model: folderModel
                        spacing: 6
                        clip: true

                        ScrollBar.vertical: ScrollBar { active: true }

                        delegate: Rectangle {
                            width: foldersListView.width - 8
                            height: 48
                            radius: Theme.radiusMedium
                            color: Theme.surfaceVariant
                            border.color: Theme.border
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 10

                                AppIcon {
                                    name: "folder"
                                    implicitWidth: 20
                                    implicitHeight: 20
                                    iconColor: Theme.accent
                                }

                                Text {
                                    text: model.path
                                    font.pixelSize: Theme.fontBody
                                    color: Theme.textPrimary
                                    elide: Text.ElideMiddle
                                    Layout.fillWidth: true
                                }

                                Button {
                                    text: qsTr("Удалить")
                                    onClicked: folderModel.removeFolder(model.id)
                                    contentItem: Text {
                                        text: parent.text
                                        color: "#FF6B6B"
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 70
                                        implicitHeight: 28
                                        radius: Theme.radiusSmall
                                        color: "#2C1818"
                                    }
                                }
                            }
                        }
                    }
                }

                // ================= РАЗДЕЛ 4: ТЕКСТ ПЕСНИ (КАРАОКЕ) =================
                ColumnLayout {
                    id: lyricsSection
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 10
                    visible: root.currentSection === 4

                    property bool showAlternatives: false

                    // Сбрасываем режим альтернатив при смене трека
                    Connections {
                        target: player
                        function onCurrentFilePathChanged() {
                            lyricsSection.showAlternatives = false;
                        }
                    }

                    // Шапка текста песни (Material 3 стиль)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        // Крупная скруглённая обложка в стиле PixelPlayer
                        Rectangle {
                            Layout.preferredWidth: 52
                            Layout.preferredHeight: 52
                            radius: Theme.radiusMedium
                            color: Theme.surfaceVariant
                            border.color: Theme.borderLight
                            clip: true

                            Image {
                                id: bottomCoverImg
                                anchors.fill: parent
                                source: player.coverArtUrl
                                visible: player.hasCover && status === Image.Ready
                                fillMode: Image.PreserveAspectCrop
                                smooth: true
                                mipmap: true
                                sourceSize.width: 104
                                sourceSize.height: 104
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: !player.hasCover || !bottomCoverImg.visible
                                text: ""
                                font.pixelSize: 22
                                color: Theme.textTertiary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            Layout.minimumWidth: 0
                            spacing: 2

                            Text {
                                text: player.hasTrack ? player.trackTitle : qsTr("Трек не выбран")
                                font.family: Theme.fontDisplay
                                font.pixelSize: Theme.fontSubtitle
                                font.bold: true
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            RowLayout {
                                spacing: 8
                                Layout.fillWidth: true

                                Text {
                                    text: player.hasTrack ? (player.artist + (player.album ? "  •  " + player.album : "")) : ""
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 0
                                }

                                // Бейдж источника текста
                                Rectangle {
                                    visible: lyricsManager.hasLyrics || lyricsManager.isInstrumental
                                    implicitHeight: 20
                                    implicitWidth: sourceBadgeText.implicitWidth + 14
                                    radius: 10
                                    color: Theme.accentDim
                                    border.color: Theme.accent

                                    Text {
                                        id: sourceBadgeText
                                        anchors.centerIn: parent
                                        text: lyricsManager.isInstrumental ? qsTr("Инструментал") : lyricsManager.sourceName
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: Theme.accent
                                    }
                                }
                            }

                            // Мелкая строка с информацией о сопоставленной записи
                            Text {
                                visible: (lyricsManager.hasLyrics || lyricsManager.isInstrumental) && lyricsManager.matchedTrackInfo !== ""
                                text: qsTr("Запись: %1").arg(lyricsManager.matchedTrackInfo)
                                font.pixelSize: 10
                                color: Theme.textTertiary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // Панель действий и синхронизации
                    // Тулбар управления текстом и синхронизацией (сгруппированное выкидное меню)
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 46
                        radius: Theme.radiusMedium
                        color: Theme.surfaceVariant
                        border.color: Theme.borderLight

                        // Выкидное меню действий с текстом
                        Menu {
                            id: lyricsMenu

                            background: Rectangle {
                                implicitWidth: 250
                                color: Theme.surface
                                border.color: Theme.borderLight
                                border.width: 1
                                radius: Theme.radiusMedium
                            }

                            delegate: MenuItem {
                                id: lyricsMenuItem
                                implicitWidth: 250
                                implicitHeight: 36

                                contentItem: Text {
                                    text: lyricsMenuItem.text
                                    font.pixelSize: Theme.fontBody
                                    color: lyricsMenuItem.highlighted ? Theme.accent : Theme.textPrimary
                                    verticalAlignment: Text.AlignVCenter
                                    leftPadding: 14
                                    rightPadding: 14
                                }

                                background: Rectangle {
                                    radius: Theme.radiusSmall
                                    color: lyricsMenuItem.highlighted ? Theme.surfaceHover : "transparent"
                                }
                            }

                            MenuItem {
                                text: qsTr("Сохранить в папку трека (.lrc)")
                                enabled: lyricsManager.hasLyrics && lyricsManager.canSaveBeside
                                onTriggered: lyricsManager.saveLrcBesideTrack()
                            }

                            MenuItem {
                                text: qsTr("Сохранить как... (.lrc)")
                                enabled: lyricsManager.hasLyrics
                                onTriggered: {
                                    saveLrcFileDialog.currentFolder = lyricsManager.suggestedFolderUrl;
                                    saveLrcFileDialog.currentFile = lyricsManager.suggestedFileUrl;
                                    saveLrcFileDialog.open();
                                }
                            }

                            MenuItem {
                                text: qsTr("Открыть внешний .lrc файл...")
                                onTriggered: lrcFileDialog.open()
                            }

                            MenuSeparator {
                                contentItem: Rectangle {
                                    implicitHeight: 1
                                    color: Theme.borderLight
                                }
                            }

                            MenuItem {
                                text: qsTr("Сбросить кэш и найти заново")
                                enabled: player.hasTrack
                                onTriggered: lyricsManager.deleteAndReSearch()
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            // 1: Тонкая настройка синхронизации [-0.5 с] [Сдвиг] [+0.5 с]
                            RowLayout {
                                spacing: 4
                                visible: lyricsManager.hasLyrics && !lyricsSection.showAlternatives

                                Button {
                                    id: shiftMinusBtn
                                    text: qsTr("-0.5 с")
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Сдвинуть текст на 0.5 секунды назад")
                                    onClicked: lyricsManager.adjustSyncOffset(-500)
                                    contentItem: Text {
                                        text: shiftMinusBtn.text
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: Theme.textPrimary
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 54
                                        implicitHeight: 28
                                        radius: 14
                                        color: shiftMinusBtn.hovered ? Theme.surfaceHover : Theme.surface
                                        border.color: Theme.borderLight
                                    }
                                }

                                Rectangle {
                                    implicitHeight: 28
                                    implicitWidth: syncLabel.implicitWidth + 16
                                    radius: 14
                                    color: lyricsManager.offsetMs !== 0 ? Theme.accentDim : Theme.surface
                                    border.color: lyricsManager.offsetMs !== 0 ? Theme.accent : Theme.borderLight

                                    Text {
                                        id: syncLabel
                                        anchors.centerIn: parent
                                        text: qsTr("Сдвиг: %1%2 с").arg(lyricsManager.offsetMs > 0 ? "+" : "").arg((lyricsManager.offsetMs / 1000.0).toFixed(1))
                                        font.pixelSize: 11
                                        font.bold: lyricsManager.offsetMs !== 0
                                        color: lyricsManager.offsetMs !== 0 ? Theme.accent : Theme.textSecondary
                                    }
                                }

                                Button {
                                    id: shiftPlusBtn
                                    text: qsTr("+0.5 с")
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Сдвинуть текст на 0.5 секунды вперёд")
                                    onClicked: lyricsManager.adjustSyncOffset(500)
                                    contentItem: Text {
                                        text: shiftPlusBtn.text
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: Theme.textPrimary
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 54
                                        implicitHeight: 28
                                        radius: 14
                                        color: shiftPlusBtn.hovered ? Theme.surfaceHover : Theme.surface
                                        border.color: Theme.borderLight
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }

                            // 2: Кнопка "Это не тот текст" в мягких янтарных тонах с центровкой
                            Button {
                                id: notThisLyricsBtn
                                visible: lyricsManager.hasLyrics && !lyricsSection.showAlternatives
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("Показать список других вариантов текста для выбора")
                                onClicked: {
                                    lyricsSection.showAlternatives = true;
                                    if (!lyricsManager.hasSearchResults) {
                                        lyricsManager.retrySearch();
                                    }
                                }
                                contentItem: RowLayout {
                                    spacing: 6
                                    AppIcon {
                                        name: "search"
                                        implicitWidth: 15
                                        implicitHeight: 15
                                        iconColor: "#FFB074"
                                    }
                                    Text {
                                        text: qsTr("Это не тот текст")
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: "#FFB074"
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                }
                                background: Rectangle {
                                    implicitHeight: 28
                                    radius: 14
                                    color: notThisLyricsBtn.hovered ? "#3D2B1C" : Theme.surface
                                    border.color: notThisLyricsBtn.hovered ? "#FFB074" : "#734A26"
                                    border.width: 1
                                }
                            }

                            // 3: Сгруппированное выкидное меню действий с текстом
                            Button {
                                id: lyricsOptionsBtn
                                visible: player.hasTrack
                                ToolTip.visible: hovered
                                ToolTip.text: qsTr("Опции и действия с файлами текста (.lrc)")
                                onClicked: lyricsMenu.popup(lyricsOptionsBtn, 0, lyricsOptionsBtn.height + 4)
                                contentItem: RowLayout {
                                    spacing: 6
                                    AppIcon {
                                        name: "lyrics"
                                        implicitWidth: 15
                                        implicitHeight: 15
                                        iconColor: Theme.textPrimary
                                    }
                                    Text {
                                        text: qsTr("Опции текста")
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: Theme.textPrimary
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    AppIcon {
                                        name: "expand"
                                        implicitWidth: 14
                                        implicitHeight: 14
                                        iconColor: Theme.textSecondary
                                    }
                                }
                                background: Rectangle {
                                    implicitHeight: 28
                                    radius: 14
                                    color: lyricsOptionsBtn.hovered ? Theme.surfaceHover : Theme.surface
                                    border.color: Theme.borderLight
                                    border.width: 1
                                }
                            }
                        }
                    }

                    // Плашка уведомления о результате сохранения текста (.lrc)
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        visible: lyricsManager.saveNotification !== ""
                        radius: Theme.radiusMedium
                        color: lyricsManager.saveNotificationIsError ? "#3D1A1A" : Theme.accentDim
                        border.color: lyricsManager.saveNotificationIsError ? "#FF6B6B" : Theme.accent

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8

                            Text {
                                text: lyricsManager.saveNotificationIsError ? "" : ""
                                font.pixelSize: 13
                                color: lyricsManager.saveNotificationIsError ? "#FF6B6B" : Theme.accent
                            }

                            Text {
                                text: lyricsManager.saveNotification
                                font.pixelSize: Theme.fontCaption
                                font.bold: true
                                color: lyricsManager.saveNotificationIsError ? "#FF6B6B" : Theme.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // Разделитель
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: Theme.border
                    }

                    // Область контента: Индикатор / Инструментал / Список вариантов / Караоке / Обычный текст / Нет текста
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        // 1. Индикатор загрузки
                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 12
                            visible: lyricsManager.isLoading

                            BusyIndicator {
                                Layout.alignment: Qt.AlignHCenter
                                running: lyricsManager.isLoading
                            }

                            Text {
                                text: lyricsManager.statusText
                                font.pixelSize: Theme.fontBody
                                color: Theme.accent
                                Layout.alignment: Qt.AlignHCenter
                            }
                        }

                        // 2. Инструментальный трек
                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 12
                            visible: !lyricsManager.isLoading && lyricsManager.isInstrumental

                            Text {
                                text: ""
                                font.pixelSize: 52
                                Layout.alignment: Qt.AlignHCenter
                            }

                            Text {
                                text: qsTr("Инструментальный трек")
                                font.pixelSize: Theme.fontSubtitle
                                font.bold: true
                                color: Theme.accent
                                Layout.alignment: Qt.AlignHCenter
                            }

                            Text {
                                text: qsTr("Для этой композиции слова не предусмотрены")
                                font.pixelSize: Theme.fontBody
                                color: Theme.textSecondary
                                Layout.alignment: Qt.AlignHCenter
                            }

                            Text {
                                visible: lyricsManager.matchedTrackInfo !== ""
                                text: qsTr("Запись: %1").arg(lyricsManager.matchedTrackInfo)
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textTertiary
                                Layout.alignment: Qt.AlignHCenter
                            }
                        }

                        // 3. Список альтернативных вариантов для ручного выбора ("Это не тот текст" или ручной поиск)
                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 8
                            visible: !lyricsManager.isLoading && (lyricsSection.showAlternatives || (!lyricsManager.hasLyrics && !lyricsManager.isInstrumental && lyricsManager.hasSearchResults))

                            RowLayout {
                                Layout.fillWidth: true

                                Text {
                                    text: qsTr("Найденные варианты текста:")
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    color: Theme.textPrimary
                                    Layout.fillWidth: true
                                }

                                Button {
                                    id: closeAltBtn
                                    visible: lyricsManager.hasLyrics
                                    text: qsTr("Назад к тексту")
                                    onClicked: lyricsSection.showAlternatives = false
                                    contentItem: Text {
                                        text: closeAltBtn.text
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                    background: Rectangle {
                                        implicitWidth: 120
                                        implicitHeight: 28
                                        radius: 14
                                        color: closeAltBtn.hovered ? Theme.surfaceHover : Theme.surfaceVariant
                                        border.color: Theme.borderLight
                                    }
                                }

                                Button {
                                    id: rejectAltBtn
                                    text: qsTr("Отклонить текущий")
                                    visible: lyricsManager.hasLyrics
                                    onClicked: lyricsManager.rejectCurrentLyrics()
                                    contentItem: Text {
                                        text: rejectAltBtn.text
                                        font.pixelSize: Theme.fontCaption
                                        color: "#FF6B6B"
                                    }
                                    background: Rectangle {
                                        implicitWidth: 130
                                        implicitHeight: 28
                                        radius: 14
                                        color: rejectAltBtn.hovered ? "#381818" : Theme.surfaceVariant
                                        border.color: "#5C2020"
                                    }
                                }
                            }

                            // Панель ручного уточняющего поиска прямо в списке вариантов
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                TextField {
                                    id: altArtistInput
                                    Layout.preferredWidth: 180
                                    placeholderText: qsTr("Исполнитель...")
                                    text: player.artist
                                    selectByMouse: true
                                }

                                TextField {
                                    id: altTitleInput
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("Название трека...")
                                    text: player.trackTitle
                                    selectByMouse: true
                                }

                                Button {
                                    id: altSearchBtn
                                    text: qsTr("Искать")
                                    onClicked: lyricsManager.searchCustom(altArtistInput.text, altTitleInput.text)
                                    contentItem: Text {
                                        text: altSearchBtn.text
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 80
                                        implicitHeight: 34
                                        radius: Theme.radiusMedium
                                        color: altSearchBtn.hovered ? Theme.accentHover : Theme.accent
                                    }
                                }
                            }

                            ListView {
                                id: alternativesListView
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                model: lyricsManager.searchResults
                                spacing: 8
                                ScrollBar.vertical: ScrollBar { active: true }

                                delegate: Rectangle {
                                    id: altItemRow
                                    width: alternativesListView.width - 12
                                    implicitHeight: 56
                                    radius: Theme.radiusMedium
                                    color: altItemMouse.containsMouse ? Theme.surfaceHover : Theme.surfaceVariant
                                    border.color: Theme.borderLight

                                    MouseArea {
                                        id: altItemMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: {
                                            lyricsManager.selectSearchResult(index);
                                            lyricsSection.showAlternatives = false;
                                        }
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 12

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2

                                            Text {
                                                text: modelData.trackName
                                                font.pixelSize: Theme.fontBody
                                                font.bold: true
                                                color: Theme.textPrimary
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }

                                            Text {
                                                text: modelData.artistName + (modelData.albumName ? "  •  " + modelData.albumName : "")
                                                font.pixelSize: Theme.fontCaption
                                                color: Theme.textSecondary
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }

                                        // Бейдж длительности с пометкой расхождения
                                        Rectangle {
                                            implicitHeight: 22
                                            implicitWidth: durTextLabel.implicitWidth + 12
                                            radius: 11
                                            color: modelData.isWithin5Sec ? Theme.surface : "#382018"
                                            border.color: modelData.isWithin5Sec ? Theme.borderLight : "#854020"

                                            Text {
                                                id: durTextLabel
                                                anchors.centerIn: parent
                                                text: modelData.durationText + (modelData.diffText !== "Точное совпадение" ? " (" + modelData.diffText + ")" : "")
                                                font.pixelSize: 10
                                                color: modelData.isWithin5Sec ? Theme.textSecondary : "#FFB074"
                                            }
                                        }

                                        // Бейдж типа текста
                                        Rectangle {
                                            implicitHeight: 22
                                            implicitWidth: syncTag.implicitWidth + 10
                                            radius: 11
                                            color: modelData.isSynced ? Theme.accentDim : Theme.surface
                                            border.color: modelData.isSynced ? Theme.accent : Theme.borderLight

                                            Text {
                                                id: syncTag
                                                anchors.centerIn: parent
                                                text: modelData.isInstrumental ? qsTr("Инструментал") : (modelData.isSynced ? qsTr("Синхронизирован") : qsTr("Обычный"))
                                                font.pixelSize: 10
                                                font.bold: modelData.isSynced
                                                color: modelData.isSynced ? Theme.accent : Theme.textTertiary
                                            }
                                        }

                                        Button {
                                            id: altSelectBtn
                                            text: qsTr("Выбрать")
                                            onClicked: {
                                                lyricsManager.selectSearchResult(index);
                                                lyricsSection.showAlternatives = false;
                                            }
                                            contentItem: Text {
                                                text: altSelectBtn.text
                                                font.pixelSize: Theme.fontCaption
                                                font.bold: true
                                                color: Theme.textPrimary
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 80
                                                implicitHeight: 30
                                                radius: 15
                                                color: altSelectBtn.hovered ? Theme.accentHover : Theme.accent
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 4. Текст не найден (и вариантов нет)
                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 12
                            visible: !lyricsManager.isLoading && !lyricsManager.hasLyrics && !lyricsManager.isInstrumental && !lyricsManager.hasSearchResults && !lyricsSection.showAlternatives

                            AppIcon {
                                name: "favorite_border"
                                implicitWidth: 48
                                implicitHeight: 48
                                iconColor: Theme.accent
                                Layout.alignment: Qt.AlignHCenter
                            }

                            Text {
                                text: qsTr("Текст не найден")
                                font.pixelSize: Theme.fontSubtitle
                                font.bold: true
                                color: Theme.textPrimary
                                Layout.alignment: Qt.AlignHCenter
                            }

                            // Строка диагностики причины
                            Rectangle {
                                Layout.alignment: Qt.AlignHCenter
                                implicitHeight: diagText.implicitHeight + 8
                                implicitWidth: Math.min(parent.width, diagText.implicitWidth + 20)
                                radius: 10
                                color: "#2B1A14"
                                border.color: "#6B3722"
                                visible: lyricsManager.failureReason !== "" || lyricsManager.statusText !== ""

                                Text {
                                    id: diagText
                                    anchors.centerIn: parent
                                    text: lyricsManager.failureReason !== "" ? lyricsManager.failureReason : lyricsManager.statusText
                                    font.pixelSize: Theme.fontCaption
                                    color: "#FFAB76"
                                    elide: Text.ElideMiddle
                                }
                            }

                            // Блок ручного поиска
                            Rectangle {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 460
                                implicitHeight: manualSearchCol.implicitHeight + 20
                                radius: Theme.radiusLarge
                                color: Theme.surfaceVariant
                                border.color: Theme.borderLight

                                ColumnLayout {
                                    id: manualSearchCol
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 8

                                    Text {
                                        text: qsTr("Уточнить поиск вручную на LRCLIB:")
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: Theme.textSecondary
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        TextField {
                                            id: customArtistInput
                                            Layout.preferredWidth: 160
                                            placeholderText: qsTr("Исполнитель")
                                            text: player.artist
                                            selectByMouse: true
                                        }

                                        TextField {
                                            id: customTitleInput
                                            Layout.fillWidth: true
                                            placeholderText: qsTr("Название трека")
                                            text: player.trackTitle
                                            selectByMouse: true
                                        }

                                        Button {
                                            id: manualSearchBtn
                                            text: qsTr("Искать")
                                            onClicked: lyricsManager.searchCustom(customArtistInput.text, customTitleInput.text)
                                            contentItem: Text {
                                                text: manualSearchBtn.text
                                                font.pixelSize: Theme.fontBody
                                                font.bold: true
                                                color: Theme.textPrimary
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 80
                                                implicitHeight: 34
                                                radius: Theme.radiusMedium
                                                color: manualSearchBtn.hovered ? Theme.accentHover : Theme.accent
                                            }
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 10

                                Button {
                                    id: retryBtn
                                    text: qsTr("Повторить поиск")
                                    onClicked: lyricsManager.retrySearch()
                                    contentItem: Text {
                                        text: retryBtn.text
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 150
                                        implicitHeight: 36
                                        radius: 18
                                        color: retryBtn.hovered ? Theme.accentHover : Theme.accent
                                    }
                                }

                                Button {
                                    id: pickLrcBtn
                                    text: qsTr("Выбрать .lrc файл")
                                    onClicked: lrcFileDialog.open()
                                    contentItem: Text {
                                        text: pickLrcBtn.text
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 160
                                        implicitHeight: 36
                                        radius: 18
                                        color: pickLrcBtn.hovered ? Theme.surfaceHover : Theme.surfaceVariant
                                        border.color: Theme.borderLight
                                    }
                                }
                            }
                        }

                        // 5. Синхронизированный текст (Караоке с плавной автопрокруткой и перемоткой по клику)
                        ListView {
                            id: lyricsListView
                            anchors.fill: parent
                            visible: !lyricsManager.isLoading && lyricsManager.hasLyrics && lyricsManager.isSynced && !lyricsSection.showAlternatives
                            clip: true
                            model: lyricsManager.lines
                            spacing: 14
                            boundsBehavior: Flickable.StopAtBounds

                            preferredHighlightBegin: height * 0.35
                            preferredHighlightEnd: height * 0.45
                            highlightRangeMode: ListView.ApplyRange
                            highlightMoveDuration: 350
                            currentIndex: lyricsManager.currentLineIndex

                            ScrollBar.vertical: ScrollBar { active: true }

                            Connections {
                                target: lyricsManager
                                function onCurrentLineIndexChanged() {
                                    if (lyricsManager.currentLineIndex >= 0 && lyricsListView.count > lyricsManager.currentLineIndex) {
                                        lyricsListView.currentIndex = lyricsManager.currentLineIndex;
                                    }
                                }
                            }

                            delegate: Item {
                                id: lyricLineDelegate
                                width: lyricsListView.width
                                height: Math.max(38, lineCard.implicitHeight + 8)

                                Rectangle {
                                    id: lineCard
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.min(parent.width - 24, 850)
                                    implicitHeight: lineText.implicitHeight + 14
                                    radius: Theme.radiusMedium
                                    color: lineMouse.containsMouse ? Theme.surfaceHover : "transparent"

                                    readonly property bool isCurrent: index === lyricsManager.currentLineIndex

                                    Text {
                                        id: lineText
                                        anchors.centerIn: parent
                                        width: parent.width - 24
                                        text: modelData.text !== "" ? modelData.text : ""
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WordWrap
                                        font.pixelSize: lineCard.isCurrent ? 20 : 15
                                        font.bold: lineCard.isCurrent
                                        color: lineCard.isCurrent
                                            ? Theme.accent
                                            : (lineMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                                        opacity: lineCard.isCurrent ? 1.0 : (lineMouse.containsMouse ? 0.85 : 0.45)

                                        scale: lineCard.isCurrent ? 1.04 : 1.0

                                        Behavior on font.pixelSize { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutQuad } }
                                        Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }
                                        Behavior on scale { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutQuad } }
                                    }

                                    MouseArea {
                                        id: lineMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (modelData.time !== undefined) {
                                                player.setPosition(modelData.time);
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 6. Обычный несинхронизированный текст (прокручиваемый)
                        Flickable {
                            anchors.fill: parent
                            visible: !lyricsManager.isLoading && lyricsManager.hasLyrics && !lyricsManager.isSynced && !lyricsSection.showAlternatives
                            contentWidth: width
                            contentHeight: plainLyricsText.implicitHeight + 40
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            ScrollBar.vertical: ScrollBar { active: true }

                            Text {
                                id: plainLyricsText
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.top: parent.top
                                anchors.topMargin: 20
                                width: parent.width - 60
                                text: lyricsManager.plainLyrics
                                horizontalAlignment: Text.AlignHCenter
                                font.pixelSize: 15
                                lineHeight: 1.4
                                color: Theme.textSecondary
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }

                // ================= РАЗДЕЛ 5: СТАТИСТИКА =================
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 12
                    visible: root.currentSection === 5

                    // Верхняя панель: Заголовок + Вкладки периодов + Кнопка очистки
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: qsTr("Статистика")
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            Layout.minimumWidth: 60
                        }

                        // Переключатель периодов: 7 дней, 30 дней, Всё время
                        Rectangle {
                            implicitHeight: 32
                            implicitWidth: 230
                            radius: Theme.radiusMedium
                            color: Theme.surfaceVariant
                            border.color: Theme.borderLight
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 2
                                spacing: 2

                                Repeater {
                                    model: [
                                        { text: qsTr("7 дней"), period: 7 },
                                        { text: qsTr("30 дней"), period: 30 },
                                        { text: qsTr("Всё время"), period: 0 }
                                    ]

                                    delegate: Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: Theme.radiusSmall
                                        color: statsManager.period === modelData.period ? Theme.accent : (periodMouse.containsMouse ? Theme.surfaceHover : "transparent")

                                        Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData.text
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: statsManager.period === modelData.period
                                            color: statsManager.period === modelData.period ? Theme.textOnAccent : Theme.textPrimary
                                        }

                                        MouseArea {
                                            id: periodMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: statsManager.setPeriod(modelData.period)
                                        }
                                    }
                                }
                            }
                        }

                        // Кнопка сброса истории
                        Button {
                            implicitHeight: 32
                            onClicked: clearStatsConfirmDialog.open()
                            contentItem: Text {
                                text: qsTr("Сбросить")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: Rectangle {
                                radius: Theme.radiusMedium
                                color: Theme.surfaceVariant
                                border.color: Theme.borderLight
                            }
                        }
                    }

                    // Скроллируемая область статистики
                    Flickable {
                        id: statsFlickable
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: statsContentCol.implicitHeight + 20
                        boundsBehavior: Flickable.StopAtBounds

                        ScrollBar.vertical: ScrollBar {
                            active: true
                        }

                        ColumnLayout {
                            id: statsContentCol
                            width: statsFlickable.width - (statsFlickable.ScrollBar.vertical.visible ? 14 : 0)
                            spacing: 16

                            // 1. Сводные карточки (адаптивная сетка: 4 в ряд при широком окне, 2x2 при компактном)
                            GridLayout {
                                Layout.fillWidth: true
                                columns: statsContentCol.width > 620 ? 4 : 2
                                columnSpacing: 10
                                rowSpacing: 10

                                // Карточка 1: Прослушано
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.preferredHeight: 88
                                    radius: Theme.radiusCard
                                    color: Theme.surfaceVariant
                                    border.color: Theme.borderLight
                                    border.width: 1

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 2

                                        Text {
                                            text: qsTr("ПРОСЛУШАНО")
                                            font.pixelSize: 10
                                            font.bold: true
                                            color: Theme.textTertiary
                                        }
                                        Text {
                                            text: qsTr("%1 треков").arg(statsManager.completedPlays)
                                            font.pixelSize: 18
                                            font.bold: true
                                            color: Theme.accent
                                        }
                                        Text {
                                            text: qsTr("Время: %1 • Пропусков: %2").arg(statsManager.totalTimeFormatted).arg(statsManager.skippedPlays)
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                // Карточка 2: Серия дней (Streak)
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.preferredHeight: 88
                                    radius: Theme.radiusCard
                                    color: Theme.surfaceVariant
                                    border.color: Theme.borderLight
                                    border.width: 1

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 2

                                        Text {
                                            text: qsTr("СЕРИЯ ДНЕЙ")
                                            font.pixelSize: 10
                                            font.bold: true
                                            color: Theme.textTertiary
                                        }
                                        Text {
                                            text: statsManager.streakDays > 0 ? qsTr("%1 %2").arg(statsManager.streakDays).arg(statsManager.streakDays === 1 ? "день" : (statsManager.streakDays < 5 ? "дня" : "дней")) : qsTr("0 дней")
                                            font.pixelSize: 18
                                            font.bold: true
                                            color: statsManager.streakDays > 0 ? "#FF9800" : Theme.textSecondary
                                        }
                                        Text {
                                            text: statsManager.streakDays > 0 ? qsTr("Слушайте каждый день!") : qsTr("Послушайте трек сегодня!")
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                // Карточка 3: Любимое время
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.preferredHeight: 88
                                    radius: Theme.radiusCard
                                    color: Theme.surfaceVariant
                                    border.color: Theme.borderLight
                                    border.width: 1

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 2

                                        Text {
                                            text: qsTr("ЛЮБИМОЕ ВРЕМЯ")
                                            font.pixelSize: 10
                                            font.bold: true
                                            color: Theme.textTertiary
                                        }
                                        Text {
                                            text: statsManager.favoriteTimeOfDay === "Утро" ? qsTr("Утро")
                                                : (statsManager.favoriteTimeOfDay === "День" ? qsTr("День")
                                                : (statsManager.favoriteTimeOfDay === "Вечер" ? qsTr("Вечер")
                                                : (statsManager.favoriteTimeOfDay === "Ночь" ? qsTr("Ночь") : "—")))
                                            font.pixelSize: 18
                                            font.bold: true
                                            color: Theme.textPrimary
                                        }
                                        Text {
                                            text: qsTr("Пик вашей активности")
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                // Карточка 4: Забытая музыка
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.preferredHeight: 88
                                    radius: Theme.radiusCard
                                    color: Theme.surfaceVariant
                                    border.color: Theme.borderLight
                                    border.width: 1

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 2

                                        Text {
                                            text: qsTr("ЗАБЫТАЯ МУЗЫКА")
                                            font.pixelSize: 10
                                            font.bold: true
                                            color: Theme.textTertiary
                                        }
                                        Text {
                                            text: qsTr("%1 треков").arg(statsManager.unplayedCount)
                                            font.pixelSize: 18
                                            font.bold: true
                                            color: Theme.accent
                                        }
                                        Text {
                                            text: qsTr("Ни разу не слушались")
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                            }

                            // 2. Столбчатый график времени прослушивания по дням
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 210
                                radius: Theme.radiusCard
                                color: Theme.surfaceVariant
                                border.color: Theme.borderLight
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 16
                                    spacing: 10

                                    Text {
                                        text: qsTr("Время прослушивания по дням")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        RowLayout {
                                            anchors.fill: parent
                                            spacing: statsManager.dailyListening.length > 14 ? 3 : 8

                                            Repeater {
                                                model: statsManager.dailyListening

                                                delegate: Item {
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true

                                                    readonly property real maxMins: {
                                                        var m = 1;
                                                        for (var i = 0; i < statsManager.dailyListening.length; ++i) {
                                                            var val = statsManager.dailyListening[i].durationMinutes;
                                                            if (val > m) m = val;
                                                        }
                                                        return m;
                                                    }
                                                    readonly property real normHeight: Math.max(4, (modelData.durationMinutes / maxMins) * (parent.height - 24))

                                                    ColumnLayout {
                                                        anchors.fill: parent
                                                        spacing: 4

                                                        Item { Layout.fillHeight: true }

                                                        Rectangle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: normHeight
                                                            radius: 3
                                                            color: barMouse.containsMouse ? Qt.lighter(Theme.accent, 1.2) : (modelData.durationMinutes > 0 ? Theme.accent : Theme.cardBorder)

                                                            Behavior on height { NumberAnimation { duration: Theme.animNormal } }
                                                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                                            MouseArea {
                                                                id: barMouse
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                ToolTip.visible: containsMouse
                                                                ToolTip.text: modelData.date + "\n" + qsTr("%1 мин (%2 треков)").arg(modelData.durationMinutes).arg(modelData.count)
                                                            }
                                                        }

                                                        Text {
                                                            Layout.fillWidth: true
                                                            text: modelData.dayLabel
                                                            font.pixelSize: statsManager.dailyListening.length > 14 ? 8 : 10
                                                            color: Theme.textTertiary
                                                            horizontalAlignment: Text.AlignHCenter
                                                            elide: Text.ElideRight
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 3. Тепловая карта активности (день недели x час)
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 220
                                radius: Theme.radiusCard
                                color: Theme.surfaceVariant
                                border.color: Theme.borderLight
                                border.width: 1

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 16
                                    spacing: 10

                                    Text {
                                        text: qsTr("Тепловая карта активности (день недели × час)")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 3

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 3

                                            Item { Layout.preferredWidth: 26; implicitHeight: 12 }

                                            Repeater {
                                                model: 24
                                                delegate: Text {
                                                    Layout.fillWidth: true
                                                    text: (index % 3 === 0) ? (index + "h") : ""
                                                    font.pixelSize: 8
                                                    color: Theme.textTertiary
                                                    horizontalAlignment: Text.AlignHCenter
                                                }
                                            }
                                        }

                                        Repeater {
                                            model: [
                                                { name: qsTr("Пн"), dayIdx: 0 },
                                                { name: qsTr("Вт"), dayIdx: 1 },
                                                { name: qsTr("Ср"), dayIdx: 2 },
                                                { name: qsTr("Чт"), dayIdx: 3 },
                                                { name: qsTr("Пт"), dayIdx: 4 },
                                                { name: qsTr("Сб"), dayIdx: 5 },
                                                { name: qsTr("Вс"), dayIdx: 6 }
                                            ]

                                            delegate: RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 3

                                                Text {
                                                    Layout.preferredWidth: 26
                                                    text: modelData.name
                                                    font.pixelSize: 10
                                                    color: Theme.textSecondary
                                                }

                                                Repeater {
                                                    model: 24
                                                    delegate: Rectangle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: 14
                                                        radius: 2

                                                        readonly property int cellIndex: modelData.dayIdx * 24 + index
                                                        readonly property var cellData: (cellIndex >= 0 && cellIndex < statsManager.heatmapData.length) ? statsManager.heatmapData[cellIndex] : null
                                                        readonly property real intensity: cellData ? cellData.intensity : 0.0

                                                        color: cellMouse.containsMouse ? Qt.lighter(Theme.accent, 1.3)
                                                            : (intensity > 0 ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.15 + intensity * 0.85) : Theme.cardBorder)

                                                        Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                                        MouseArea {
                                                            id: cellMouse
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            ToolTip.visible: containsMouse && cellData !== null
                                                            ToolTip.text: cellData ? (cellData.dayName + ", " + cellData.hourLabel + "\n" + qsTr("%1 мин (%2 треков)").arg(cellData.durationMinutes).arg(cellData.count)) : ""
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 4. Доли жанров
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: genreCol.implicitHeight + 32
                                radius: Theme.radiusCard
                                color: Theme.surfaceVariant
                                border.color: Theme.borderLight
                                border.width: 1

                                ColumnLayout {
                                    id: genreCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 16
                                    spacing: 10

                                    Text {
                                        text: qsTr("Доли жанров")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    Text {
                                        visible: statsManager.genreShares.length === 0
                                        text: qsTr("Нет данных о жанрах за выбранный период")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textTertiary
                                    }

                                    Repeater {
                                        model: statsManager.genreShares

                                        delegate: ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 4

                                            RowLayout {
                                                Layout.fillWidth: true

                                                Text {
                                                    text: modelData.genre
                                                    font.pixelSize: Theme.fontCaption
                                                    font.bold: true
                                                    color: Theme.textPrimary
                                                    Layout.fillWidth: true
                                                }
                                                Text {
                                                    text: Math.round(modelData.percentage) + "% (" + modelData.count + ")"
                                                    font.pixelSize: Theme.fontCaption
                                                    color: Theme.textSecondary
                                                }
                                            }

                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 6
                                                radius: 3
                                                color: Theme.cardBorder

                                                Rectangle {
                                                    width: parent.width * (modelData.percentage / 100.0)
                                                    height: parent.height
                                                    radius: 3
                                                    color: Theme.accent

                                                    Behavior on width { NumberAnimation { duration: Theme.animNormal } }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 5. Топ-10: Треки, Исполнители, Альбомы
                            Rectangle {
                                id: topSectionCard
                                Layout.fillWidth: true
                                implicitHeight: topSectionsCol.implicitHeight + 32
                                radius: Theme.radiusCard
                                color: Theme.surfaceVariant
                                border.color: Theme.borderLight
                                border.width: 1

                                property int currentTopTab: 0

                                ColumnLayout {
                                    id: topSectionsCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 16
                                    spacing: 12

                                    RowLayout {
                                        Layout.fillWidth: true

                                        Text {
                                            text: qsTr("Топ-10")
                                            font.pixelSize: Theme.fontBody
                                            font.bold: true
                                            color: Theme.textPrimary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 60
                                        }

                                        Rectangle {
                                            implicitHeight: 30
                                            implicitWidth: 220
                                            radius: Theme.radiusSmall
                                            color: Theme.surface
                                            border.color: Theme.borderLight

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.margins: 2
                                                spacing: 2

                                                Repeater {
                                                    model: [qsTr("Треки"), qsTr("Артисты"), qsTr("Альбомы")]

                                                    delegate: Rectangle {
                                                        Layout.fillWidth: true
                                                        Layout.fillHeight: true
                                                        radius: Theme.radiusSmall
                                                        color: topSectionCard.currentTopTab === index ? Theme.accent : "transparent"

                                                        Text {
                                                            anchors.centerIn: parent
                                                            text: modelData
                                                            font.pixelSize: Theme.fontCaption
                                                            font.bold: topSectionCard.currentTopTab === index
                                                            color: topSectionCard.currentTopTab === index ? Theme.textOnAccent : Theme.textSecondary
                                                        }

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            onClicked: topSectionCard.currentTopTab = index
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Топ-10 Треков
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        visible: topSectionCard.currentTopTab === 0

                                        Text {
                                            visible: statsManager.topTracks.length === 0
                                            text: qsTr("Пока нет прослушиваний за этот период")
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textTertiary
                                        }

                                        Repeater {
                                            model: statsManager.topTracks

                                            delegate: Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 46
                                                radius: Theme.radiusMedium
                                                color: topRowMouse.containsMouse ? Theme.surfaceHover : "transparent"

                                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                                MouseArea {
                                                    id: topRowMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8
                                                    anchors.rightMargin: 12
                                                    spacing: 10

                                                    Text {
                                                        text: "#" + (index + 1)
                                                        font.pixelSize: Theme.fontCaption
                                                        font.bold: true
                                                        color: index === 0 ? "#FFD700" : (index === 1 ? "#C0C0C0" : (index === 2 ? "#CD7F32" : Theme.textTertiary))
                                                        Layout.preferredWidth: 24
                                                    }

                                                    Rectangle {
                                                        Layout.preferredWidth: 32
                                                        Layout.preferredHeight: 32
                                                        radius: Theme.radiusSmall
                                                        color: Theme.cardBorder
                                                        clip: true

                                                        Image {
                                                            anchors.fill: parent
                                                            source: modelData.coverUri || ""
                                                            visible: !!modelData.coverUri
                                                            fillMode: Image.PreserveAspectCrop
                                                        }
                                                        Text {
                                                            anchors.centerIn: parent
                                                            text: ""
                                                            font.pixelSize: 12
                                                            visible: !modelData.coverUri
                                                        }
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 1

                                                        Text {
                                                            text: modelData.title
                                                            font.pixelSize: Theme.fontBody
                                                            font.bold: true
                                                            color: Theme.textPrimary
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                        Text {
                                                            text: modelData.artist
                                                            font.pixelSize: Theme.fontCaption
                                                            color: Theme.textSecondary
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                    }

                                                    Text {
                                                        text: qsTr("%1 прослушиваний • %2 мин").arg(modelData.playCount).arg(modelData.totalMinutes)
                                                        font.pixelSize: Theme.fontCaption
                                                        color: Theme.textSecondary
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Топ-10 Артистов
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        visible: topSectionCard.currentTopTab === 1

                                        Text {
                                            visible: statsManager.topArtists.length === 0
                                            text: qsTr("Пока нет прослушиваний за этот период")
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textTertiary
                                        }

                                        Repeater {
                                            model: statsManager.topArtists

                                            delegate: Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 46
                                                radius: Theme.radiusMedium
                                                color: topArtMouse.containsMouse ? Theme.surfaceHover : "transparent"

                                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                                MouseArea {
                                                    id: topArtMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8
                                                    anchors.rightMargin: 12
                                                    spacing: 10

                                                    Text {
                                                        text: "#" + (index + 1)
                                                        font.pixelSize: Theme.fontCaption
                                                        font.bold: true
                                                        color: index === 0 ? "#FFD700" : (index === 1 ? "#C0C0C0" : (index === 2 ? "#CD7F32" : Theme.textTertiary))
                                                        Layout.preferredWidth: 24
                                                    }

                                                    Rectangle {
                                                        Layout.preferredWidth: 32
                                                        Layout.preferredHeight: 32
                                                        radius: 16
                                                        color: Theme.cardBorder
                                                        clip: true

                                                        Image {
                                                            anchors.fill: parent
                                                            source: modelData.coverUri || ""
                                                            visible: !!modelData.coverUri
                                                            fillMode: Image.PreserveAspectCrop
                                                        }
                                                        Text {
                                                            anchors.centerIn: parent
                                                            text: ""
                                                            font.pixelSize: 12
                                                            visible: !modelData.coverUri
                                                        }
                                                    }

                                                    Text {
                                                        text: modelData.name
                                                        font.pixelSize: Theme.fontBody
                                                        font.bold: true
                                                        color: Theme.textPrimary
                                                        elide: Text.ElideRight
                                                        Layout.fillWidth: true
                                                    }

                                                    Text {
                                                        text: qsTr("%1 прослушиваний • %2 мин").arg(modelData.playCount).arg(modelData.totalMinutes)
                                                        font.pixelSize: Theme.fontCaption
                                                        color: Theme.textSecondary
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Топ-10 Альбомов
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        visible: topSectionCard.currentTopTab === 2

                                        Text {
                                            visible: statsManager.topAlbums.length === 0
                                            text: qsTr("Пока нет прослушиваний за этот период")
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textTertiary
                                        }

                                        Repeater {
                                            model: statsManager.topAlbums

                                            delegate: Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 46
                                                radius: Theme.radiusMedium
                                                color: topAlbMouse.containsMouse ? Theme.surfaceHover : "transparent"

                                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                                MouseArea {
                                                    id: topAlbMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8
                                                    anchors.rightMargin: 12
                                                    spacing: 10

                                                    Text {
                                                        text: "#" + (index + 1)
                                                        font.pixelSize: Theme.fontCaption
                                                        font.bold: true
                                                        color: index === 0 ? "#FFD700" : (index === 1 ? "#C0C0C0" : (index === 2 ? "#CD7F32" : Theme.textTertiary))
                                                        Layout.preferredWidth: 24
                                                    }

                                                    Rectangle {
                                                        Layout.preferredWidth: 32
                                                        Layout.preferredHeight: 32
                                                        radius: Theme.radiusSmall
                                                        color: Theme.cardBorder
                                                        clip: true

                                                        Image {
                                                            anchors.fill: parent
                                                            source: modelData.coverUri || ""
                                                            visible: !!modelData.coverUri
                                                            fillMode: Image.PreserveAspectCrop
                                                        }
                                                        Text {
                                                            anchors.centerIn: parent
                                                            text: ""
                                                            font.pixelSize: 12
                                                            visible: !modelData.coverUri
                                                        }
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 1

                                                        Text {
                                                            text: modelData.title
                                                            font.pixelSize: Theme.fontBody
                                                            font.bold: true
                                                            color: Theme.textPrimary
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                        Text {
                                                            text: modelData.artist
                                                            font.pixelSize: Theme.fontCaption
                                                            color: Theme.textSecondary
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                    }

                                                    Text {
                                                        text: qsTr("%1 прослушиваний • %2 мин").arg(modelData.playCount).arg(modelData.totalMinutes)
                                                        font.pixelSize: Theme.fontCaption
                                                        color: Theme.textSecondary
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

                // ================= РАЗДЕЛ 6: НАСТРОЙКИ =================
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 12
                    visible: root.currentSection === 6

                    Text {
                        text: qsTr("Настройки")
                        font.pixelSize: Theme.fontSubtitle
                        font.bold: true
                        color: Theme.textPrimary
                    }

                    Flickable {
                        id: settingsFlickable
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: settingsContentCol.implicitHeight + 24
                        boundsBehavior: Flickable.StopAtBounds

                        ScrollBar.vertical: ScrollBar {
                            id: settingsScrollBar
                            active: true
                        }

                        ColumnLayout {
                            id: settingsContentCol
                            width: settingsFlickable.width - (settingsScrollBar.visible ? 16 : 0)
                            spacing: 16

                            // Карточка: Тема оформления и палитра Material 3
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: appearanceSettingsCol.implicitHeight + 28
                                radius: Theme.radiusLarge
                                color: Theme.surfaceVariant
                                border.color: Theme.borderLight

                                ColumnLayout {
                                    id: appearanceSettingsCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 14
                                    spacing: 14

                                    Text {
                                        text: qsTr("Тема оформления (Material 3 Dynamic)")
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    Text {
                                        text: qsTr("Выберите режим темы (тёмная, светлая или системная). При включённой динамической адаптации цвета плеера гармонично подстраиваются под обложку текущего трека.")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }

                                    // Выбор режима: Dark, Light, System
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        Repeater {
                                            model: [
                                                { mode: "dark", label: qsTr("Тёмная") },
                                                { mode: "light", label: qsTr("Светлая") },
                                                { mode: "system", label: qsTr("Системная") }
                                            ]

                                            Button {
                                                id: themeBtn
                                                text: modelData.label
                                                checkable: true
                                                checked: Theme.themeMode === modelData.mode
                                                Layout.preferredHeight: 36
                                                Layout.fillWidth: true
                                                onClicked: Theme.themeMode = modelData.mode

                                                contentItem: Text {
                                                    text: themeBtn.text
                                                    font.pixelSize: Theme.fontBody
                                                    font.bold: themeBtn.checked
                                                    color: themeBtn.checked ? Theme.onPrimary : Theme.textPrimary
                                                    horizontalAlignment: Text.AlignHCenter
                                                    verticalAlignment: Text.AlignVCenter
                                                }

                                                background: Rectangle {
                                                    radius: Theme.radiusMedium
                                                    color: themeBtn.checked ? Theme.primary : (themeBtn.hovered ? Theme.surfaceHover : Theme.surface)
                                                    border.color: themeBtn.checked ? Theme.primary : Theme.cardBorder
                                                    border.width: 1

                                                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                                }
                                            }
                                        }
                                    }

                                    // Переключатель: Динамические цвета из обложки альбома
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2

                                            Text {
                                                text: qsTr("Динамические цвета из альбома")
                                                font.pixelSize: Theme.fontBody
                                                font.bold: true
                                                color: Theme.textPrimary
                                            }

                                            Text {
                                                text: qsTr("Извлекать доминантный оттенок из обложки и перекрашивать интерфейс")
                                                font.pixelSize: Theme.fontCaption
                                                color: Theme.textSecondary
                                            }
                                        }

                                        Switch {
                                            id: dynamicColorsSwitch
                                            checked: Theme.dynamicColors
                                            onToggled: Theme.dynamicColors = checked
                                        }
                                    }

                                    // Индикатор текущей палитры токенов Material 3
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Text {
                                            text: qsTr("Палитра:")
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
                                                border.color: Theme.cardBorder
                                                border.width: 1
                                                ToolTip.visible: swatchMouse.containsMouse
                                                ToolTip.text: modelData.label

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

                            // Карточка: Управление библиотекой и папки
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: librarySettingsCol.implicitHeight + 28
                                radius: Theme.radiusLarge
                                color: Theme.surfaceVariant
                                border.color: Theme.borderLight

                                ColumnLayout {
                                    id: librarySettingsCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 14
                                    spacing: 12

                                    Text {
                                        text: qsTr("Музыкальная библиотека и файлы")
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    Text {
                                        text: qsTr("Добавляйте папки для постоянного сканирования или открывайте отдельные треки с диска.")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        Button {
                                            id: settingsAddFolderBtn
                                            text: qsTr("+ Добавить папку")
                                            onClicked: folderDialog.open()
                                            contentItem: Text {
                                                text: settingsAddFolderBtn.text
                                                font.pixelSize: Theme.fontCaption
                                                font.bold: true
                                                color: Theme.textPrimary
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 140
                                                implicitHeight: 34
                                                radius: Theme.radiusMedium
                                                color: settingsAddFolderBtn.hovered ? Theme.accentHover : Theme.accent
                                            }
                                        }

                                        Button {
                                            id: settingsRescanBtn
                                            enabled: !scanner.isScanning && folderModel.count > 0
                                            text: qsTr("Пересканировать библиотеку")
                                            onClicked: scanner.rescanAll()
                                            contentItem: Text {
                                                text: settingsRescanBtn.text
                                                font.pixelSize: Theme.fontCaption
                                                font.bold: true
                                                color: Theme.textPrimary
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 190
                                                implicitHeight: 34
                                                radius: Theme.radiusMedium
                                                color: settingsRescanBtn.hovered ? Theme.surfaceHover : Theme.surface
                                                border.color: Theme.borderLight
                                            }
                                        }

                                        Button {
                                            id: settingsOpenFileBtn
                                            text: qsTr("Открыть аудиофайл...")
                                            onClicked: fileDialog.open()
                                            contentItem: Text {
                                                text: settingsOpenFileBtn.text
                                                font.pixelSize: Theme.fontCaption
                                                color: Theme.textPrimary
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 170
                                                implicitHeight: 34
                                                radius: Theme.radiusMedium
                                                color: settingsOpenFileBtn.hovered ? Theme.surfaceHover : Theme.surface
                                                border.color: Theme.borderLight
                                            }
                                        }
                                    }
                                }
                            }

                            // Карточка: Настройки звука и Crossfade
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: audioSettingsCol.implicitHeight + 28
                        radius: Theme.radiusLarge
                        color: Theme.surfaceVariant
                        border.color: Theme.borderLight

                        ColumnLayout {
                            id: audioSettingsCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 14
                            spacing: 12

                            Text {
                                text: qsTr("Воспроизведение и звук")
                                font.pixelSize: 16
                                font.bold: true
                                color: Theme.textPrimary
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: qsTr("Плавный переход между треками (Crossfade)")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: player.crossfadeMs === 0
                                            ? qsTr("Выкл (мягко 180 мс)")
                                            : qsTr("Активен: %1 сек").arg(player.crossfadeMs / 1000)
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: Theme.accent
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Repeater {
                                        model: [
                                            { text: qsTr("Выкл"), val: 0 },
                                            { text: qsTr("1 сек"), val: 1000 },
                                            { text: qsTr("2 сек"), val: 2000 },
                                            { text: qsTr("3 сек"), val: 3000 },
                                            { text: qsTr("4 сек"), val: 4000 }
                                        ]

                                        delegate: Rectangle {
                                            width: 64
                                            height: 30
                                            radius: Theme.radiusSmall
                                            color: player.crossfadeMs === modelData.val ? Theme.accent : (cfMouse.containsMouse ? Theme.surfaceHover : Theme.surface)
                                            border.color: player.crossfadeMs === modelData.val ? Theme.accent : Theme.borderLight
                                            border.width: 1

                                            MouseArea {
                                                id: cfMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: player.crossfadeMs = modelData.val
                                            }

                                            Text {
                                                anchors.centerIn: parent
                                                text: modelData.text
                                                font.pixelSize: 11
                                                font.bold: player.crossfadeMs === modelData.val
                                                color: player.crossfadeMs === modelData.val ? Theme.textOnAccent : Theme.textSecondary
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Карточка: Эквалайзер с пресетами и регуляторами полос частот
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: eqCol.implicitHeight + 28
                        radius: Theme.radiusLarge
                        color: Theme.surfaceVariant
                        border.color: Theme.borderLight

                        ColumnLayout {
                            id: eqCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 14
                            spacing: 12

                            // Заголовок и переключатель Вкл/Выкл
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Эквалайзер и предусиление")
                                        font.pixelSize: 16
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    Text {
                                        text: eqManager.enabled
                                            ? qsTr("Активен: %1 • Предусиление %2 дБ").arg(eqManager.currentPreset).arg(eqManager.preamp >= 0 ? "+" + eqManager.preamp.toFixed(1) : eqManager.preamp.toFixed(1))
                                            : qsTr("Эквалайзер выключен (звук без изменений)")
                                        font.pixelSize: Theme.fontCaption
                                        color: eqManager.enabled ? Theme.accent : Theme.textTertiary
                                    }
                                }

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
                                        implicitWidth: 95
                                        implicitHeight: 30
                                        radius: Theme.radiusSmall
                                        color: eqManager.enabled ? Theme.accent : Theme.surface
                                        border.color: eqManager.enabled ? Theme.accent : Theme.borderLight
                                        border.width: 1
                                    }
                                }

                                Button {
                                    text: qsTr("Сброс")
                                    visible: eqManager.enabled
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Сбросить все полосы в 0 дБ")
                                    onClicked: eqManager.resetToFlat()
                                    contentItem: Text {
                                        text: qsTr("Сброс")
                                        font.pixelSize: 11
                                        color: Theme.textSecondary
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 60
                                        implicitHeight: 30
                                        radius: Theme.radiusSmall
                                        color: parent.hovered ? Theme.surfaceHover : Theme.surface
                                        border.color: Theme.borderLight
                                        border.width: 1
                                    }
                                }
                            }

                            // Панель пресетов
                            RowLayout {
                                Layout.fillWidth: true
                                visible: eqManager.enabled
                                spacing: 6

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: eqManager.presets

                                        delegate: Rectangle {
                                            width: presetText.implicitWidth + 16
                                            height: 26
                                            radius: 13
                                            color: eqManager.currentPreset === modelData ? Theme.accent : (pMouse.containsMouse ? Theme.surfaceHover : Theme.surface)
                                            border.color: eqManager.currentPreset === modelData ? Theme.accent : Theme.borderLight
                                            border.width: 1

                                            MouseArea {
                                                id: pMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: eqManager.setPreset(modelData)
                                            }

                                            Text {
                                                id: presetText
                                                anchors.centerIn: parent
                                                text: modelData
                                                font.pixelSize: 11
                                                font.bold: eqManager.currentPreset === modelData
                                                color: eqManager.currentPreset === modelData ? Theme.textOnAccent : Theme.textSecondary
                                            }
                                        }
                                    }
                                }
                            }

                            // Полосы частот
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 150
                                visible: eqManager.enabled
                                spacing: 14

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
                                            from: -12.0
                                            to: 12.0
                                            stepSize: 0.5
                                            value: modelData.gain
                                            onMoved: eqManager.setBandGain(index, value)

                                            background: Rectangle {
                                                x: bandSlider.leftPadding + bandSlider.availableWidth / 2 - width / 2
                                                y: bandSlider.topPadding
                                                width: 4
                                                height: bandSlider.availableHeight
                                                radius: 2
                                                color: Theme.sliderGroove
                                            }

                                            handle: Rectangle {
                                                x: bandSlider.leftPadding + bandSlider.availableWidth / 2 - width / 2
                                                y: bandSlider.topPadding + (1.0 - bandSlider.visualPosition) * (bandSlider.availableHeight - height)
                                                width: 14
                                                height: 14
                                                radius: 7
                                                color: bandSlider.hovered ? Theme.textOnAccent : Theme.accent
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
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: lyricsSettingsCol.implicitHeight + 28
                        radius: Theme.radiusLarge
                        color: Theme.surfaceVariant
                        border.color: Theme.borderLight

                        ColumnLayout {
                            id: lyricsSettingsCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 14
                            spacing: 12

                            Text {
                                text: qsTr("Тексты песен")
                                font.pixelSize: 16
                                font.bold: true
                                color: Theme.textPrimary
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    Text {
                                        text: qsTr("Загружать тексты из интернета")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    Text {
                                        text: qsTr("При загрузке отправляются исполнитель, название, альбом и длительность трека на сервис lrclib.net.")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                Switch {
                                    checked: lyricsManager.fetchOnline
                                    onToggled: lyricsManager.fetchOnline = checked
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.borderLight
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: qsTr("Порядок источников текста")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    Text {
                                        text: qsTr("1. Локальный .lrc файл рядом с аудиофайлом\n2. Встроенные теги аудиофайла\n3. Кэш приложения\n4. Онлайн-база текстов (если включена)")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textTertiary
                                        lineHeight: 1.3
                                    }
                                }
                            }
                        }
                    }

                    // Карточка: Управление статистикой
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: statsSettingsCol.implicitHeight + 28
                        radius: Theme.radiusLarge
                        color: Theme.surfaceVariant
                        border.color: Theme.borderLight

                        ColumnLayout {
                            id: statsSettingsCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 14
                            spacing: 12

                            Text {
                                text: qsTr("История и статистика")
                                font.pixelSize: 16
                                font.bold: true
                                color: Theme.textPrimary
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    Text {
                                        text: qsTr("Очистить историю прослушиваний")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    Text {
                                        text: qsTr("Сбрасывает все счётчики прослушиваний, графики и тепловую карту. Оценки треков (лайки) сохраняются.")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }

                                Button {
                                    id: clearHistoryBtn
                                    text: qsTr("Очистить...")
                                    onClicked: clearStatsConfirmDialog.open()
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Сбросить историю прослушиваний")
                                    scale: pressed ? 0.96 : (hovered ? 1.02 : 1.0)
                                    Behavior on scale { NumberAnimation { duration: 100 } }
                                    contentItem: Text {
                                        text: clearHistoryBtn.text
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: "#FF6B6B"
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 100
                                        implicitHeight: 32
                                        radius: Theme.radiusMedium
                                        color: clearHistoryBtn.hovered ? "#381818" : Theme.surfaceVariant
                                        border.color: clearHistoryBtn.hovered ? "#FF6B6B" : Theme.borderLight
                                        border.width: 1
                                    }
                                }
                            }
                        }
                    }

                        }
                    }
                }

                // ================= РАЗДЕЛ 7: ПЛЕЙЛИСТ ДНЯ =================
                ColumnLayout {
                    id: dailyPlaylistSection
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 12
                    visible: root.currentSection === 7

                    property string statusMessage: ""

                    Timer {
                        id: statusTimer
                        interval: 3500
                        onTriggered: dailyPlaylistSection.statusMessage = ""
                    }

                    // Верхняя hero-панель плейлиста дня
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: dailyHeroCol.implicitHeight + 28
                        radius: Theme.radiusLarge
                        color: Theme.surfaceVariant
                        border.color: Theme.borderLight
                        border.width: 1

                        ColumnLayout {
                            id: dailyHeroCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 14
                            spacing: 12

                            // Верхний ряд: обложка-коллаж и информация
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 14

                                // Коллаж 2x2
                                Rectangle {
                                    Layout.preferredWidth: 64
                                    Layout.preferredHeight: 64
                                    radius: Theme.radiusMedium
                                    color: Theme.surface
                                    clip: true

                                    Grid {
                                        anchors.fill: parent
                                        columns: 2
                                        rows: 2

                                        Repeater {
                                            model: 4
                                            delegate: Rectangle {
                                                width: 32
                                                height: 32
                                                color: Theme.cardBorder
                                                clip: true

                                                Image {
                                                    anchors.fill: parent
                                                    source: (index < playlistManager.dailyCovers.length) ? playlistManager.dailyCovers[index] : ""
                                                    visible: source !== ""
                                                    fillMode: Image.PreserveAspectCrop
                                                }

                                                Text {
                                                    anchors.centerIn: parent
                                                    text: index === 0 ? "" : (index === 1 ? "" : (index === 2 ? "" : ""))
                                                    font.pixelSize: 12
                                                    visible: index >= playlistManager.dailyCovers.length || !playlistManager.dailyCovers[index]
                                                    color: Theme.textTertiary
                                                }
                                            }
                                        }
                                    }
                                }

                                // Информация о плейлисте
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3

                                    RowLayout {
                                        spacing: 8
                                        Rectangle {
                                            implicitHeight: 20
                                            implicitWidth: dailyTagText2.implicitWidth + 12
                                            radius: 10
                                            color: Theme.accentDim

                                            Text {
                                                id: dailyTagText2
                                                anchors.centerIn: parent
                                                text: qsTr("ПЕРСОНАЛЬНЫЙ МИКС")
                                                font.pixelSize: 10
                                                font.bold: true
                                                color: Theme.accent
                                            }
                                        }

                                        Text {
                                            text: "•  " + playlistManager.dailyDateFormatted
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textTertiary
                                        }
                                    }

                                    Text {
                                        text: qsTr("Плейлист дня")
                                        font.pixelSize: 20
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    Text {
                                        text: qsTr("%1 треков • %2 • Собрано по вашим предпочтениям").arg(playlistManager.dailyTrackCount).arg(playlistManager.dailyDurationFormatted)
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }
                            }

                            // Панель действий: кнопки с обозначениями перемешивания, центровкой текста и выкидным меню
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                // Выкидное меню дополнительных действий с плейлистом
                                Menu {
                                    id: dailyPlaylistMenu

                                    background: Rectangle {
                                        implicitWidth: 260
                                        color: Theme.surface
                                        border.color: Theme.borderLight
                                        border.width: 1
                                        radius: Theme.radiusMedium
                                    }

                                    delegate: MenuItem {
                                        id: dailyMenuItem
                                        implicitWidth: 260
                                        implicitHeight: 36

                                        contentItem: Text {
                                            text: dailyMenuItem.text
                                            font.pixelSize: Theme.fontBody
                                            color: dailyMenuItem.highlighted ? Theme.accent : Theme.textPrimary
                                            verticalAlignment: Text.AlignVCenter
                                            leftPadding: 14
                                            rightPadding: 14
                                        }

                                        background: Rectangle {
                                            radius: Theme.radiusSmall
                                            color: dailyMenuItem.highlighted ? Theme.surfaceHover : "transparent"
                                        }
                                    }

                                    MenuItem {
                                        text: qsTr("Сохранить копию в плейлисты")
                                        onTriggered: {
                                            if (playlistManager.saveDailyPlaylistCopy()) {
                                                dailyPlaylistSection.statusMessage = qsTr("Копия сохранена в ваши плейлисты!");
                                                statusTimer.restart();
                                            }
                                        }
                                    }

                                    MenuItem {
                                        text: qsTr("Экспортировать в файл .m3u8")
                                        onTriggered: {
                                            exportPlaylistDialog.playlistIdToExport = 1;
                                            exportPlaylistDialog.suggestedFileName = "Playlist_of_the_Day.m3u8";
                                            exportPlaylistDialog.open();
                                        }
                                    }

                                    MenuItem {
                                        text: qsTr("Импортировать плейлист (.m3u8 / .m3u)...")
                                        onTriggered: importPlaylistDialog.open()
                                    }
                                }

                                // 1: Основная кнопка "Слушать всё"
                                Button {
                                    id: playDailyAllBtn
                                    onClicked: playlistManager.playDailyPlaylist(player)
                                    scale: pressed ? 0.96 : (hovered ? 1.03 : 1.0)
                                    Behavior on scale { NumberAnimation { duration: 100 } }
                                    contentItem: RowLayout {
                                        spacing: 6
                                        AppIcon {
                                            name: "play_arrow"
                                            implicitWidth: 18
                                            implicitHeight: 18
                                            iconColor: Theme.textOnAccent
                                        }
                                        Text {
                                            text: qsTr("Слушать всё")
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: Theme.textOnAccent
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                    }
                                    background: Rectangle {
                                        implicitHeight: 32
                                        radius: Theme.radiusMedium
                                        color: playDailyAllBtn.pressed ? Theme.accentPressed : (playDailyAllBtn.hovered ? Theme.accentHover : Theme.accent)
                                    }
                                }

                                // 2: Кнопка "Перемешать" с явным обозначением и иконкой
                                Button {
                                    id: shuffleDailyBtn
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Перемешать и включить плейлист")
                                    onClicked: playlistManager.shuffleDailyPlaylist(player)
                                    scale: pressed ? 0.96 : (hovered ? 1.03 : 1.0)
                                    Behavior on scale { NumberAnimation { duration: 100 } }
                                    contentItem: RowLayout {
                                        spacing: 6
                                        AppIcon {
                                            name: "shuffle"
                                            implicitWidth: 16
                                            implicitHeight: 16
                                            iconColor: Theme.textPrimary
                                        }
                                        Text {
                                            text: qsTr("Перемешать")
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: Theme.textPrimary
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                    }
                                    background: Rectangle {
                                        implicitHeight: 32
                                        radius: Theme.radiusMedium
                                        color: shuffleDailyBtn.hovered ? Theme.surfaceHover : Theme.surfaceVariant
                                        border.color: Theme.borderLight
                                        border.width: 1
                                    }
                                }

                                // 3: Кнопка "Новый микс" (обновление рекомендаций)
                                Button {
                                    id: refreshDailyBtn
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Сгенерировать новый набор треков на сегодня")
                                    onClicked: {
                                        playlistManager.refreshDailyPlaylist(true);
                                        dailyPlaylistSection.statusMessage = qsTr("Плейлист дня обновлён новым миксом!");
                                        statusTimer.restart();
                                    }
                                    scale: pressed ? 0.96 : (hovered ? 1.03 : 1.0)
                                    Behavior on scale { NumberAnimation { duration: 100 } }
                                    contentItem: RowLayout {
                                        spacing: 6
                                        AppIcon {
                                            name: "refresh"
                                            implicitWidth: 16
                                            implicitHeight: 16
                                            iconColor: Theme.textPrimary
                                        }
                                        Text {
                                            text: qsTr("Новый микс")
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: Theme.textPrimary
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                    }
                                    background: Rectangle {
                                        implicitHeight: 32
                                        radius: Theme.radiusMedium
                                        color: refreshDailyBtn.hovered ? Theme.surfaceHover : Theme.surfaceVariant
                                        border.color: Theme.borderLight
                                        border.width: 1
                                    }
                                }

                                // 4: Сгруппированное выкидное меню (Сохранить копию, Экспорт, Импорт)
                                Button {
                                    id: dailyMoreBtn
                                    ToolTip.visible: hovered
                                    ToolTip.text: qsTr("Дополнительные действия с плейлистом")
                                    onClicked: dailyPlaylistMenu.popup(dailyMoreBtn, 0, dailyMoreBtn.height + 4)
                                    scale: pressed ? 0.96 : (hovered ? 1.03 : 1.0)
                                    Behavior on scale { NumberAnimation { duration: 100 } }
                                    contentItem: RowLayout {
                                        spacing: 4
                                        Text {
                                            text: qsTr("Ещё")
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: Theme.textSecondary
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                        AppIcon {
                                            name: "expand"
                                            implicitWidth: 14
                                            implicitHeight: 14
                                            iconColor: Theme.textSecondary
                                        }
                                    }
                                    background: Rectangle {
                                        implicitHeight: 32
                                        radius: Theme.radiusMedium
                                        color: dailyMoreBtn.hovered ? Theme.surfaceHover : Theme.surfaceVariant
                                        border.color: Theme.borderLight
                                        border.width: 1
                                    }
                                }

                                Item { Layout.fillWidth: true }
                            }
                        }
                    }

                    // Плашка уведомления об успешном действии (например, сохранении копии)
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: dailyPlaylistSection.statusMessage !== "" ? 34 : 0
                        visible: dailyPlaylistSection.statusMessage !== ""
                        radius: Theme.radiusMedium
                        color: Theme.accentDim
                        border.color: Theme.accent
                        border.width: 1
                        clip: true

                        Behavior on implicitHeight { NumberAnimation { duration: Theme.animFast } }

                        Text {
                            anchors.centerIn: parent
                            text: dailyPlaylistSection.statusMessage
                            font.pixelSize: Theme.fontCaption
                            font.bold: true
                            color: Theme.accent
                        }
                    }

                    // Список треков плейлиста дня
                    ListView {
                        id: dailyListView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        model: playlistManager.dailyTracks
                        spacing: 4
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ScrollBar.vertical: ScrollBar { active: true }

                        delegate: Rectangle {
                            id: dailyTrackRow
                            width: dailyListView.width - 8
                            height: 52
                            radius: Theme.radiusMedium
                            color: (player.hasTrack && player.currentFilePath === modelData.filePath)
                                ? Theme.accentDim
                                : (dailyRowMouse.containsMouse ? Theme.surfaceHover : "transparent")

                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                            MouseArea {
                                id: dailyRowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.RightButton) {
                                        trackContextMenu.openForTrack(modelData, mouse.x, mouse.y);
                                    } else {
                                        playlistManager.playTrackAt(index, player);
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 14
                                spacing: 12

                                // Номер позиции в плейлисте
                                Text {
                                    text: "#" + (index + 1)
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: (player.hasTrack && player.currentFilePath === modelData.filePath) ? Theme.accent : Theme.textTertiary
                                    Layout.preferredWidth: 26
                                }

                                // Обложка трека
                                Rectangle {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    radius: Theme.radiusSmall
                                    color: Theme.surfaceVariant
                                    clip: true

                                    Image {
                                        anchors.fill: parent
                                        source: modelData.coverUri || ""
                                        fillMode: Image.PreserveAspectCrop
                                        visible: !!modelData.coverUri
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        text: ""
                                        font.pixelSize: 15
                                        color: Theme.textTertiary
                                        visible: !modelData.coverUri
                                    }
                                }

                                // Название и артист
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: modelData.title || qsTr("Неизвестный трек")
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        color: (player.hasTrack && player.currentFilePath === modelData.filePath)
                                            ? Theme.accent
                                            : Theme.textPrimary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: (modelData.artist || qsTr("Неизвестный исполнитель")) +
                                              (modelData.album ? "  •  " + modelData.album : "")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                // Бейдж причины отбора
                                Rectangle {
                                    implicitHeight: 22
                                    implicitWidth: reasonBadgeText.implicitWidth + 16
                                    radius: 11
                                    color: {
                                        if (modelData.reason === "Любимое") return Theme.accentDim;
                                        if (modelData.reason === "Давно не слушали") return "#33FF9800";
                                        if (modelData.reason === "Новое по вкусам") return "#334CAF50";
                                        return Theme.surfaceVariant;
                                    }

                                    Text {
                                        id: reasonBadgeText
                                        anchors.centerIn: parent
                                        text: {
                                            if (modelData.reason === "Любимое") return modelData.reason;
                                            if (modelData.reason === "Давно не слушали") return " " + modelData.reason;
                                            if (modelData.reason === "Новое по вкусам") return " " + modelData.reason;
                                            return modelData.reason;
                                        }
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: {
                                            if (modelData.reason === "Любимое") return Theme.accent;
                                            if (modelData.reason === "Давно не слушали") return "#FFA726";
                                            if (modelData.reason === "Новое по вкусам") return "#66BB6A";
                                            return Theme.textTertiary;
                                        }
                                    }
                                }

                                // Оценка (лайк/дизлайк) если есть
                                Text {
                                    text: modelData.rating === 1 ? qsTr("Нравится") : (modelData.rating === -1 ? qsTr("Не нравится") : "")
                                    font.pixelSize: 12
                                    visible: modelData.rating !== 0
                                }

                                // Длительность
                                Text {
                                    text: modelData.durationText || ""
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textTertiary
                                    Layout.preferredWidth: 38
                                    horizontalAlignment: Text.AlignRight
                                }
                            }
                        }
                    }
                }

                // ================= РАЗДЕЛ 8: ИЗБРАННОЕ =================
                ColumnLayout {
                    id: favoritesSection
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 12
                    visible: root.currentSection === 8

                    // Шапка раздела Избранное
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                text: qsTr("Избранные треки")
                                font.pixelSize: Theme.fontSubtitle
                                font.bold: true
                                color: Theme.textPrimary
                            }

                            Text {
                                text: favoriteTrackModel.count > 0
                                    ? qsTr("%1 любимых треков").arg(favoriteTrackModel.count)
                                    : qsTr("Нет избранных треков")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                            }
                        }

                        // Кнопки воспроизведения избранного
                        Button {
                            id: playFavoritesBtn
                            visible: favoriteTrackModel.count > 0
                            text: qsTr("Слушать всё")
                            onClicked: {
                                var list = favoriteTrackModel.getAllTracksAsList();
                                if (list.length > 0) {
                                    player.clearQueue();
                                    for (var i = 0; i < list.length; ++i) {
                                        player.addToQueue(list[i]);
                                    }
                                    player.playTrack(list[0].filePath);
                                }
                            }
                            scale: pressed ? 0.96 : (hovered ? 1.03 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 100 } }
                            contentItem: RowLayout {
                                spacing: 6
                                AppIcon {
                                    name: "play_arrow"
                                    implicitWidth: 18
                                    implicitHeight: 18
                                    iconColor: Theme.textOnAccent
                                }
                                Text {
                                    text: playFavoritesBtn.text
                                    font.pixelSize: Theme.fontCaption
                                    font.bold: true
                                    color: Theme.textOnAccent
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                            background: Rectangle {
                                implicitHeight: 32
                                radius: Theme.radiusMedium
                                color: playFavoritesBtn.pressed ? Theme.accentPressed : (playFavoritesBtn.hovered ? Theme.accentHover : Theme.accent)
                            }
                        }

                        Button {
                            id: shuffleFavoritesBtn
                            visible: favoriteTrackModel.count > 0
                            text: qsTr("Перемешать")
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Перемешать и включить избранное")
                            onClicked: {
                                var list = favoriteTrackModel.getAllTracksAsList();
                                if (list.length > 0) {
                                    for (var i = list.length - 1; i > 0; i--) {
                                        var j = Math.floor(Math.random() * (i + 1));
                                        var temp = list[i];
                                        list[i] = list[j];
                                        list[j] = temp;
                                    }
                                    player.clearQueue();
                                    for (var k = 0; k < list.length; ++k) {
                                        player.addToQueue(list[k]);
                                    }
                                    player.playTrack(list[0].filePath);
                                }
                            }
                            scale: pressed ? 0.96 : (hovered ? 1.03 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 100 } }
                            contentItem: RowLayout {
                                spacing: 6
                                AppIcon {
                                    name: "shuffle"
                                    implicitWidth: 16
                                    implicitHeight: 16
                                    iconColor: Theme.textPrimary
                                }
                                Text {
                                    text: shuffleFavoritesBtn.text
                                    font.pixelSize: Theme.fontCaption
                                    font.bold: true
                                    color: Theme.textPrimary
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                            background: Rectangle {
                                implicitHeight: 32
                                radius: Theme.radiusMedium
                                color: shuffleFavoritesBtn.hovered ? Theme.surfaceHover : Theme.surfaceVariant
                                border.color: Theme.borderLight
                                border.width: 1
                            }
                        }
                    }

                    // Список избранных треков или плейсхолдер
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        // Пустое состояние
                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 12
                            visible: favoriteTrackModel.count === 0

                            AppIcon {
                                name: "favorite_border"
                                implicitWidth: 48
                                implicitHeight: 48
                                iconColor: Theme.accent
                                Layout.alignment: Qt.AlignHCenter
                            }

                            Text {
                                text: qsTr("Список избранного пуст")
                                font.pixelSize: Theme.fontSubtitle
                                font.bold: true
                                color: Theme.textPrimary
                                Layout.alignment: Qt.AlignHCenter
                            }

                            Text {
                                text: qsTr("Нажимайте на сердечко у любых треков, чтобы добавлять их сюда")
                                font.pixelSize: Theme.fontBody
                                color: Theme.textSecondary
                                Layout.alignment: Qt.AlignHCenter
                            }
                        }

                        // Список треков
                        ListView {
                            id: favoriteListView
                            anchors.fill: parent
                            visible: favoriteTrackModel.count > 0
                            model: favoriteTrackModel
                            spacing: 4
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            ScrollBar.vertical: ScrollBar { active: true }

                            delegate: Rectangle {
                                width: favoriteListView.width - 8
                                height: 52
                                radius: Theme.radiusMedium
                                color: (player.hasTrack && player.currentFilePath === model.filePath)
                                    ? Theme.accentDim
                                    : (favRowMouse.containsMouse ? Theme.surfaceHover : "transparent")

                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                MouseArea {
                                    id: favRowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.RightButton) {
                                            trackContextMenu.openForTrack(favoriteTrackModel.get(index), mouse.x, mouse.y);
                                        } else {
                                            player.playTrack(model.filePath);
                                        }
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    Rectangle {
                                        Layout.preferredWidth: 36
                                        Layout.preferredHeight: 36
                                        radius: Theme.radiusSmall
                                        color: Theme.surfaceVariant
                                        clip: true

                                        Image {
                                            anchors.fill: parent
                                            source: model.coverUri || ""
                                            fillMode: Image.PreserveAspectCrop
                                            visible: !!model.coverUri
                                        }

                                        Text {
                                            anchors.centerIn: parent
                                            text: ""
                                            font.pixelSize: 15
                                            color: Theme.textTertiary
                                            visible: !model.coverUri
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Text {
                                            text: model.title
                                            font.pixelSize: Theme.fontBody
                                            font.bold: player.currentFilePath === model.filePath && player.hasTrack
                                            color: player.currentFilePath === model.filePath && player.hasTrack
                                                ? Theme.accent
                                                : Theme.textPrimary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            text: model.artist !== "" ? (model.album !== "" ? (model.artist + "  •  " + model.album) : model.artist) : (model.album || "")
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }

                                    Button {
                                        id: removeFavBtn
                                        implicitWidth: 30
                                        implicitHeight: 30
                                        ToolTip.visible: hovered
                                        ToolTip.text: qsTr("Удалить из избранного")
                                        onClicked: favoriteTrackModel.setTrackRating(model.id, 0)
                                        scale: pressed ? 0.90 : (hovered ? 1.10 : 1.0)
                                        Behavior on scale { NumberAnimation { duration: 100 } }
                                        contentItem: AppIcon {
                                            name: "favorite"
                                            implicitWidth: 18
                                            implicitHeight: 18
                                            iconColor: removeFavBtn.hovered ? "#FF6B6B" : Theme.accent
                                        }
                                        background: Rectangle {
                                            radius: 15
                                            color: removeFavBtn.hovered ? Theme.surfaceHover : "transparent"
                                        }
                                    }

                                    Text {
                                        text: model.durationText
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textTertiary
                                    }
                                }
                            }
                        }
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

                            Text {
                                text: player.hasTrack ? player.trackTitle : qsTr("Нет трека")
                                font.pixelSize: Theme.fontCaption
                                font.bold: true
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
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
                            ToolTip.visible: hovered
                            ToolTip.text: player.currentTrackRating === 1 ? qsTr("Вам нравится этот трек") : qsTr("Нравится")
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
                            ToolTip.visible: hovered
                            ToolTip.text: player.currentTrackRating === -1 ? qsTr("Вам не нравится этот трек") : qsTr("Не нравится")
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
                        ToolTip.visible: hovered
                        ToolTip.text: player.shuffle ? qsTr("Перемешивание: включено") : qsTr("Перемешивание: выключено")
                        onClicked: player.toggleShuffle()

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
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Предыдущий трек")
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
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Следующий трек")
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
                        ToolTip.visible: hovered
                        ToolTip.text: player.repeatMode === 1 ? qsTr("Повтор: трек") : (player.repeatMode === 2 ? qsTr("Повтор: все") : qsTr("Повтор: выключен"))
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
                        Layout.preferredWidth: 245
                        spacing: 8

                        Button {
                            id: muteBtn
                            implicitWidth: 28
                            implicitHeight: 28
                            scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                            onClicked: player.volume = (player.volume === 0 ? 0.5 : 0)
                            ToolTip.visible: hovered
                            ToolTip.text: player.volume === 0 ? qsTr("Включить звук") : qsTr("Выключить звук")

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
                            ToolTip.visible: hovered
                            ToolTip.text: root.nowPlayingCollapsed ? qsTr("Показать карточку трека") : qsTr("Скрыть карточку трека")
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

                        // Кнопка быстрого перехода к тексту в мини-плеере
                        Button {
                            id: miniLyricsBtn
                            implicitWidth: 28
                            implicitHeight: 28
                            scale: pressed ? 0.88 : (hovered ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Текст песни")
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
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Компактный мини-плеер (Ctrl+M)")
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
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Развернуть в обычный размер (Ctrl+M)")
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
}
