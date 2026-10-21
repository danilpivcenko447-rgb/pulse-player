import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import MusicPlayer

ApplicationWindow {
    id: root

    width: 1060
    height: 700
    minimumWidth: 840
    minimumHeight: 560
    visible: true
    title: qsTr("Music Player")

    color: Theme.background

    // 0: Треки, 1: Альбомы, 2: Исполнители, 3: Папки
    property int currentSection: 0

    // Выбранный альбом для детального просмотра (-1 = сетка альбомов)
    property int selectedAlbumId: -1
    property var selectedAlbumData: null

    // Выбранный исполнитель для детального просмотра (-1 = список исполнителей)
    property int selectedArtistId: -1
    property var selectedArtistData: null

    AudioPlayer {
        id: player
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

    Component.onCompleted: {
        if (folderModel.count > 0) {
            scanner.rescanAll();
        }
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

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 12

        // ================== ВЕРХНЯЯ ПАНЕЛЬ ==================
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Text {
                text: qsTr("Music Player")
                font.pixelSize: Theme.fontTitle
                font.bold: true
                color: Theme.textPrimary
            }

            // Поле живого поиска по библиотеке
            Rectangle {
                Layout.fillWidth: true
                Layout.maximumWidth: 380
                implicitHeight: 38
                radius: Theme.radiusMedium
                color: Theme.surfaceVariant
                border.color: searchInput.activeFocus ? Theme.accent : Theme.borderLight
                border.width: 1

                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    spacing: 8

                    Text {
                        text: "🔍"
                        font.pixelSize: 13
                        color: Theme.textTertiary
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

                        onTextChanged: {
                            trackModel.filterText = text;
                            albumModel.filterText = text;
                            artistModel.filterText = text;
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
                            text: "✕"
                            font.pixelSize: 11
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Кнопка обновления сканера
            Button {
                id: rescanBtn
                enabled: !scanner.isScanning && folderModel.count > 0
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Пересканировать папки библиотеки")
                onClicked: scanner.rescanAll()

                contentItem: Text {
                    text: "🔄"
                    font.pixelSize: 15
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }

                background: Rectangle {
                    implicitWidth: 36
                    implicitHeight: 36
                    radius: Theme.radiusMedium
                    color: rescanBtn.hovered ? Theme.surfaceHover : Theme.surface
                    border.color: Theme.border
                }
            }

            // Кнопка быстрого добавления папки
            Button {
                id: addFolderBtn
                text: qsTr("+ Папка")
                onClicked: folderDialog.open()

                contentItem: Text {
                    text: addFolderBtn.text
                    font.pixelSize: Theme.fontBody
                    font.bold: true
                    color: Theme.textPrimary
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }

                background: Rectangle {
                    implicitWidth: 92
                    implicitHeight: 36
                    radius: Theme.radiusMedium
                    color: addFolderBtn.pressed
                        ? Theme.accentPressed
                        : (addFolderBtn.hovered ? Theme.accentHover : Theme.accent)

                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                }
            }

            // Кнопка открытия отдельного файла
            Button {
                id: openFileBtn
                text: qsTr("Открыть файл")
                onClicked: fileDialog.open()

                contentItem: Text {
                    text: openFileBtn.text
                    font.pixelSize: Theme.fontBody
                    font.bold: true
                    color: Theme.textPrimary
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }

                background: Rectangle {
                    implicitWidth: 120
                    implicitHeight: 36
                    radius: Theme.radiusMedium
                    color: openFileBtn.hovered ? Theme.surfaceHover : Theme.surfaceVariant
                    border.color: Theme.borderLight

                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                }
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

            // БОКОВАЯ ПАНЕЛЬ НАВИГАЦИИ (Sidebar)
            Rectangle {
                Layout.preferredWidth: 160
                Layout.fillHeight: true
                radius: Theme.radiusCard
                color: Theme.surface
                border.color: Theme.cardBorder
                border.width: 1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6

                    Text {
                        text: qsTr("РАЗДЕЛЫ")
                        font.pixelSize: 10
                        font.bold: true
                        color: Theme.textTertiary
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        Layout.topMargin: 4
                        Layout.bottomMargin: 4
                    }

                    Repeater {
                        model: [
                            { name: qsTr("Треки"), icon: "🎵", index: 0 },
                            { name: qsTr("Альбомы"), icon: "💿", index: 1 },
                            { name: qsTr("Исполнители"), icon: "👤", index: 2 },
                            { name: qsTr("Папки"), icon: "📁", index: 3 }
                        ]

                        delegate: Rectangle {
                            id: navItem
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: Theme.radiusMedium
                            color: root.currentSection === modelData.index
                                ? Theme.accentDim
                                : (navMouse.containsMouse ? Theme.surfaceHover : "transparent")

                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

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
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 10

                                Text {
                                    text: modelData.icon
                                    font.pixelSize: 15
                                }

                                Text {
                                    text: modelData.name
                                    font.pixelSize: Theme.fontBody
                                    font.bold: root.currentSection === modelData.index
                                    color: root.currentSection === modelData.index
                                        ? Theme.accent
                                        : Theme.textPrimary
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // Краткая статистика внизу боковой панели
                    ColumnLayout {
                        Layout.fillWidth: true
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        spacing: 2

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

            // ЛЕВАЯ КАРТОЧКА: «СЕЙЧАС ИГРАЕТ»
            Rectangle {
                Layout.preferredWidth: 260
                Layout.fillHeight: true
                radius: Theme.radiusCard
                color: Theme.surface
                border.color: Theme.cardBorder
                border.width: 1

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 12
                    width: parent.width - 32

                    // Контейнер обложки
                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        width: 150
                        height: 150
                        radius: Theme.radiusLarge
                        color: Theme.surfaceVariant
                        clip: true

                        Text {
                            anchors.centerIn: parent
                            text: "♪"
                            font.pixelSize: 60
                            color: player.hasTrack ? Theme.accent : Theme.textTertiary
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
                        font.pixelSize: 16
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

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: qsTr("Все треки (%1)").arg(trackModel.count)
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textPrimary
                            Layout.fillWidth: true
                        }

                        Button {
                            id: shuffleAllBtn
                            visible: trackModel.count > 0
                            text: qsTr("🔀 Перемешать всё")
                            onClicked: {
                                player.shuffle = true;
                                player.setQueue(trackModel.getAllTracksAsList(), Math.floor(Math.random() * trackModel.count));
                            }

                            contentItem: Text {
                                text: shuffleAllBtn.text
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: Theme.textPrimary
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: Rectangle {
                                implicitWidth: 140
                                implicitHeight: 32
                                radius: Theme.radiusMedium
                                color: shuffleAllBtn.hovered ? Theme.accentHover : Theme.accent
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
                                // Двойной клик запускает воспроизведение с формированием очереди из текущего списка
                                onDoubleClicked: {
                                    player.setQueue(trackModel.getAllTracksAsList(), index);
                                }
                                onClicked: {
                                    player.setQueue(trackModel.getAllTracksAsList(), index);
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 12
                                spacing: 12

                                // Миниатюра обложки
                                Rectangle {
                                    width: 38
                                    height: 38
                                    radius: Theme.radiusSmall
                                    color: Theme.surfaceVariant
                                    clip: true

                                    Text {
                                        anchors.centerIn: parent
                                        visible: model.coverUri === ""
                                        text: "♪"
                                        font.pixelSize: 16
                                        color: Theme.textTertiary
                                    }

                                    Image {
                                        anchors.fill: parent
                                        source: model.coverUri
                                        visible: model.coverUri !== ""
                                        fillMode: Image.PreserveAspectCrop
                                        smooth: true
                                        asynchronous: true
                                        cache: true
                                        sourceSize.width: 76
                                        sourceSize.height: 76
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
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        GridView {
                            id: albumsGrid
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            model: albumModel
                            cellWidth: 168
                            cellHeight: 220
                            clip: true

                            ScrollBar.vertical: ScrollBar { active: true }

                            delegate: Rectangle {
                                width: 156
                                height: 210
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

                                        Text {
                                            anchors.centerIn: parent
                                            text: "💿"
                                            font.pixelSize: 42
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
                            text: qsTr("← Назад к альбомам")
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
                                width: 120
                                height: 120
                                radius: Theme.radiusLarge
                                color: Theme.surfaceVariant
                                clip: true

                                Text {
                                    anchors.centerIn: parent
                                    text: "💿"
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
                                        text: qsTr("▶ Играть альбом")
                                        onClicked: {
                                            player.shuffle = false;
                                            player.setQueue(albumTrackModel.getAllTracksAsList(), 0);
                                        }
                                        background: Rectangle {
                                            implicitWidth: 130
                                            implicitHeight: 32
                                            radius: Theme.radiusMedium
                                            color: Theme.accent
                                        }
                                    }

                                    Button {
                                        text: qsTr("🔀 Перемешать")
                                        onClicked: {
                                            player.shuffle = true;
                                            player.setQueue(albumTrackModel.getAllTracksAsList(), Math.floor(Math.random() * albumTrackModel.count));
                                        }
                                        background: Rectangle {
                                            implicitWidth: 120
                                            implicitHeight: 32
                                            radius: Theme.radiusMedium
                                            color: Theme.surfaceVariant
                                            border.color: Theme.borderLight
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
                                    onDoubleClicked: {
                                        player.setQueue(albumTrackModel.getAllTracksAsList(), index);
                                    }
                                    onClicked: {
                                        player.setQueue(albumTrackModel.getAllTracksAsList(), index);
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
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        GridView {
                            id: artistsGrid
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            model: artistModel
                            cellWidth: 168
                            cellHeight: 200
                            clip: true

                            ScrollBar.vertical: ScrollBar { active: true }

                            delegate: Rectangle {
                                width: 156
                                height: 190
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
                                        width: 110
                                        height: 110
                                        radius: 55
                                        color: Theme.surfaceVariant
                                        clip: true

                                        Text {
                                            anchors.centerIn: parent
                                            text: "👤"
                                            font.pixelSize: 42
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
                            text: qsTr("← Назад к исполнителям")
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
                                width: 100
                                height: 100
                                radius: 50
                                color: Theme.surfaceVariant
                                clip: true

                                Text {
                                    anchors.centerIn: parent
                                    text: "👤"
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
                                        text: qsTr("▶ Играть все треки")
                                        onClicked: {
                                            player.shuffle = false;
                                            player.setQueue(artistTrackModel.getAllTracksAsList(), 0);
                                        }
                                        background: Rectangle {
                                            implicitWidth: 140
                                            implicitHeight: 32
                                            radius: Theme.radiusMedium
                                            color: Theme.accent
                                        }
                                    }

                                    Button {
                                        text: qsTr("🔀 Перемешать")
                                        onClicked: {
                                            player.shuffle = true;
                                            player.setQueue(artistTrackModel.getAllTracksAsList(), Math.floor(Math.random() * artistTrackModel.count));
                                        }
                                        background: Rectangle {
                                            implicitWidth: 120
                                            implicitHeight: 32
                                            radius: Theme.radiusMedium
                                            color: Theme.surfaceVariant
                                            border.color: Theme.borderLight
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
                                    onDoubleClicked: {
                                        player.setQueue(artistTrackModel.getAllTracksAsList(), index);
                                    }
                                    onClicked: {
                                        player.setQueue(artistTrackModel.getAllTracksAsList(), index);
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    Rectangle {
                                        width: 32
                                        height: 32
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

                                Text {
                                    text: "📁"
                                    font.pixelSize: 18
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
                        text: player.positionText
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                        Layout.preferredWidth: 38
                        horizontalAlignment: Text.AlignRight
                    }

                    Slider {
                        id: positionSlider
                        Layout.fillWidth: true
                        from: 0
                        to: player.duration > 0 ? player.duration : 1
                        value: player.position
                        enabled: player.hasTrack && player.duration > 0
                        onMoved: player.setPosition(value)

                        background: Rectangle {
                            x: positionSlider.leftPadding
                            y: positionSlider.topPadding + positionSlider.availableHeight / 2 - height / 2
                            width: positionSlider.availableWidth
                            height: 4
                            radius: 2
                            color: Theme.surfaceVariant

                            Rectangle {
                                width: positionSlider.visualPosition * parent.width
                                height: parent.height
                                radius: 2
                                color: Theme.accent
                            }
                        }

                        handle: Rectangle {
                            x: positionSlider.leftPadding + positionSlider.visualPosition * (positionSlider.availableWidth - width)
                            y: positionSlider.topPadding + positionSlider.availableHeight / 2 - height / 2
                            width: positionSlider.pressed ? 14 : (positionSlider.hovered ? 12 : 10)
                            height: width
                            radius: width / 2
                            color: positionSlider.hovered ? "#FFFFFF" : Theme.accent
                            border.color: "#FFFFFF"
                            border.width: positionSlider.pressed ? 2 : 0

                            Behavior on width { NumberAnimation { duration: Theme.animFast } }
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
                        Layout.preferredWidth: 220
                        spacing: 8

                        Rectangle {
                            width: 32
                            height: 32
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
                                text: "♪"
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
                    }

                    Item { Layout.fillWidth: true }

                    // Кнопка перемешивания (Shuffle)
                    Button {
                        id: shuffleBtn
                        ToolTip.visible: hovered
                        ToolTip.text: player.shuffle ? qsTr("Перемешивание: включено") : qsTr("Перемешивание: выключено")
                        onClicked: player.toggleShuffle()

                        contentItem: Text {
                            text: "🔀"
                            font.pixelSize: 14
                            color: player.shuffle ? Theme.accent : (shuffleBtn.hovered ? "#FFFFFF" : Theme.textTertiary)
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            implicitWidth: 34
                            implicitHeight: 34
                            radius: 17
                            color: player.shuffle ? Theme.accentDim : (shuffleBtn.hovered ? Theme.surfaceHover : "transparent")
                            border.color: player.shuffle ? Theme.accent : "transparent"
                        }
                    }

                    // Кнопка Предыдущий трек
                    Button {
                        id: prevBtn
                        enabled: player.hasTrack
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Предыдущий трек")
                        onClicked: player.playPrevious()

                        contentItem: Text {
                            text: "⏮"
                            font.pixelSize: 15
                            color: prevBtn.enabled ? (prevBtn.hovered ? "#FFFFFF" : Theme.textPrimary) : Theme.textTertiary
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            implicitWidth: 34
                            implicitHeight: 34
                            radius: 17
                            color: prevBtn.hovered && prevBtn.enabled ? Theme.surfaceHover : "transparent"
                        }
                    }

                    // Кнопка Воспроизведение / Пауза
                    Button {
                        id: playPauseButton
                        enabled: player.hasTrack || trackModel.count > 0
                        onClicked: {
                            if (!player.hasTrack && trackModel.count > 0) {
                                player.setQueue(trackModel.getAllTracksAsList(), 0);
                            } else {
                                player.togglePlayPause();
                            }
                        }

                        contentItem: Text {
                            text: player.isPlaying ? "❚❚" : "▶"
                            font.pixelSize: 16
                            color: (player.hasTrack || trackModel.count > 0) ? "#FFFFFF" : Theme.textTertiary
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            implicitWidth: 44
                            implicitHeight: 44
                            radius: 22
                            color: playPauseButton.hovered ? Theme.accentHover : Theme.accent
                            scale: playPauseButton.pressed ? 0.94 : (playPauseButton.hovered ? 1.05 : 1.0)

                            Behavior on scale { NumberAnimation { duration: Theme.animFast } }
                        }
                    }

                    // Кнопка Следующий трек
                    Button {
                        id: nextBtn
                        enabled: player.hasTrack
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Следующий трек")
                        onClicked: player.playNext()

                        contentItem: Text {
                            text: "⏭"
                            font.pixelSize: 15
                            color: nextBtn.enabled ? (nextBtn.hovered ? "#FFFFFF" : Theme.textPrimary) : Theme.textTertiary
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            implicitWidth: 34
                            implicitHeight: 34
                            radius: 17
                            color: nextBtn.hovered && nextBtn.enabled ? Theme.surfaceHover : "transparent"
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Управление громкостью
                    RowLayout {
                        Layout.preferredWidth: 160
                        spacing: 8

                        Text {
                            text: player.volume === 0 ? "🔇" : (player.volume < 0.5 ? "🔉" : "🔊")
                            font.pixelSize: 13
                        }

                        Slider {
                            id: volumeSlider
                            Layout.fillWidth: true
                            from: 0.0
                            to: 1.0
                            value: player.volume
                            onMoved: player.setVolume(value)

                            background: Rectangle {
                                x: volumeSlider.leftPadding
                                y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                                width: volumeSlider.availableWidth
                                height: 4
                                radius: 2
                                color: Theme.surfaceVariant

                                Rectangle {
                                    width: volumeSlider.visualPosition * parent.width
                                    height: parent.height
                                    radius: 2
                                    color: Theme.accent
                                }
                            }

                            handle: Rectangle {
                                x: volumeSlider.leftPadding + volumeSlider.visualPosition * (volumeSlider.availableWidth - width)
                                y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                                width: 10
                                height: 10
                                radius: 5
                                color: volumeSlider.hovered ? "#FFFFFF" : Theme.accent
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
}
