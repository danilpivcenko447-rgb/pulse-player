import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQuick.Effects
import MusicPlayer

ApplicationWindow {
    id: root

    width: 960
    height: 640
    minimumWidth: 760
    minimumHeight: 520
    visible: true
    title: qsTr("Music Player")

    color: "#121212"
    property color accentColor: "#8A70D6"
    property int currentTrackIndex: -1

    function playTrackAtIndex(idx) {
        if (idx < 0 || idx >= trackModel.count) return;
        currentTrackIndex = idx;
        var item = trackModel.get(idx);
        if (item && item.filePath) {
            player.playTrack(item.filePath);
        }
    }

    function playNextTrack() {
        if (trackModel.count === 0) return;
        if (player.shuffle) {
            if (trackModel.count === 1) {
                playTrackAtIndex(0);
                return;
            }
            var nextIdx = currentTrackIndex;
            while (nextIdx === currentTrackIndex) {
                nextIdx = Math.floor(Math.random() * trackModel.count);
            }
            playTrackAtIndex(nextIdx);
        } else {
            var nextIdx = (currentTrackIndex + 1) % trackModel.count;
            playTrackAtIndex(nextIdx);
        }
    }

    function playPreviousTrack() {
        if (trackModel.count === 0) return;
        if (player.position > 3000) {
            player.setPosition(0);
            return;
        }
        var prevIdx = currentTrackIndex - 1;
        if (prevIdx < 0) prevIdx = trackModel.count - 1;
        playTrackAtIndex(prevIdx);
    }

    function shuffleAll() {
        if (trackModel.count === 0) return;
        player.shuffle = true;
        var randomIdx = Math.floor(Math.random() * trackModel.count);
        playTrackAtIndex(randomIdx);
    }

    AudioPlayer {
        id: player
    }

    Connections {
        target: player
        function onTrackFinished() {
            playNextTrack();
        }
    }

    Component.onCompleted: {
        // При старте приложения выполняем фоновую сверку и извлечение недостающих обложек
        if (folderModel.count > 0) {
            scanner.rescanAll();
        }
    }

    TrackListModel {
        id: trackModel
    }

    FolderModel {
        id: folderModel
    }

    LibraryScanner {
        id: scanner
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
            scanner.addFolder(selectedFolder)
        }
    }

    // Диалог управления добавленными папками
    Dialog {
        id: foldersManageDialog
        title: qsTr("Папки библиотеки")
        anchors.centerIn: parent
        width: 480
        height: 360
        modal: true
        standardButtons: Dialog.Close

        background: Rectangle {
            color: "#1E1E1E"
            radius: 12
            border.color: "#333333"
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: qsTr("Отслеживаемые каталоги:")
                    color: "#DDDDDD"
                    font.bold: true
                    Layout.fillWidth: true
                }

                Button {
                    text: qsTr("+ Добавить")
                    onClicked: {
                        foldersManageDialog.close()
                        folderDialog.open()
                    }
                }
            }

            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                model: folderModel
                clip: true
                spacing: 6

                delegate: Rectangle {
                    width: parent ? parent.width : 0
                    height: 44
                    color: "#262626"
                    radius: 8

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 8

                        Text {
                            text: "📁"
                            font.pixelSize: 16
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                text: model.displayName
                                color: "#FFFFFF"
                                font.bold: true
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: model.path
                                color: "#888888"
                                font.pixelSize: 10
                                elide: Text.ElideMiddle
                                Layout.fillWidth: true
                            }
                        }

                        Button {
                            text: "🗑️"
                            flat: true
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Удалить папку из библиотеки")
                            onClicked: scanner.removeFolder(model.id)
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: folderModel.count === 0
                    text: qsTr("Папки ещё не добавлены")
                    color: "#777777"
                }
            }
        }
    }

    background: Rectangle {
        color: "#121212"
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 14

        // Верхняя панель управления
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Text {
                text: qsTr("Music Player")
                font.pixelSize: 20
                font.bold: true
                color: "#FFFFFF"
                Layout.fillWidth: true
            }

            // Кнопка управления папками
            Button {
                text: qsTr("Папки (%1)").arg(folderModel.count)
                onClicked: foldersManageDialog.open()

                background: Rectangle {
                    implicitWidth: 100
                    implicitHeight: 36
                    radius: 8
                    color: "#222222"
                    border.color: "#333333"
                }
            }

            // Кнопка пересканирования всех папок
            Button {
                text: "🔄"
                enabled: !scanner.isScanning && folderModel.count > 0
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Пересканировать папки")
                onClicked: scanner.rescanAll()

                background: Rectangle {
                    implicitWidth: 36
                    implicitHeight: 36
                    radius: 8
                    color: "#222222"
                    border.color: "#333333"
                }
            }

            // Кнопка добавления папки
            Button {
                id: addFolderButton
                text: qsTr("+ Папка")
                onClicked: folderDialog.open()

                contentItem: Text {
                    text: addFolderButton.text
                    font.pixelSize: 13
                    font.bold: true
                    color: "#FFFFFF"
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }

                background: Rectangle {
                    implicitWidth: 90
                    implicitHeight: 36
                    radius: 8
                    color: addFolderButton.pressed
                        ? Qt.darker(root.accentColor, 1.2)
                        : (addFolderButton.hovered ? Qt.lighter(root.accentColor, 1.1) : root.accentColor)

                    Behavior on color { ColorAnimation { duration: 120 } }
                }
            }

            // Кнопка открытия отдельного файла
            Button {
                id: openButton
                text: qsTr("Открыть файл")
                onClicked: fileDialog.open()

                contentItem: Text {
                    text: openButton.text
                    font.pixelSize: 13
                    font.bold: true
                    color: "#FFFFFF"
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }

                background: Rectangle {
                    implicitWidth: 120
                    implicitHeight: 36
                    radius: 8
                    color: "#262626"
                    border.color: "#3A3A3A"

                    Behavior on color { ColorAnimation { duration: 120 } }
                }
            }
        }

        // Индикатор прогресса сканирования папок
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: scanner.isScanning ? 38 : 0
            visible: scanner.isScanning
            radius: 8
            color: "#1F1F28"
            border.color: "#333344"
            clip: true

            Behavior on implicitHeight {
                NumberAnimation { duration: 200 }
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
                    color: root.accentColor
                    font.pixelSize: 12
                    font.bold: true
                }

                Text {
                    text: scanner.currentFile
                    color: "#888888"
                    font.pixelSize: 11
                    elide: Text.ElideMiddle
                    Layout.preferredWidth: 180
                }

                Button {
                    text: qsTr("Отмена")
                    implicitHeight: 26
                    onClicked: scanner.cancel()
                }
            }
        }

        // Центральная область: текущий трек + виртуализированный список библиотеки
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 16

            // Левая карточка: текущий трек
            Rectangle {
                Layout.preferredWidth: 320
                Layout.fillHeight: true
                radius: 16
                color: "#181818"
                border.color: "#282828"
                border.width: 1

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 14
                    width: parent.width - 40

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        width: 140
                        height: 140
                        radius: 14
                        color: "#242424"
                        clip: true

                        Text {
                            anchors.centerIn: parent
                            text: "♪"
                            font.pixelSize: 56
                            color: player.hasTrack ? root.accentColor : "#555555"
                            visible: !player.hasCover
                        }

                        Image {
                            id: currentCoverImage
                            anchors.fill: parent
                            visible: player.hasCover
                            source: player.coverArtUrl
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            cache: true
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideMiddle
                        text: player.hasTrack ? player.trackTitle : qsTr("Файл не выбран")
                        font.pixelSize: 18
                        font.bold: true
                        color: player.hasTrack ? "#F0F0F0" : "#777777"
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideMiddle
                        visible: player.hasTrack && (player.artist !== "" || player.album !== "")
                        text: {
                            if (player.artist !== "" && player.album !== "") {
                                return player.artist + "  •  " + player.album
                            } else if (player.artist !== "") {
                                return player.artist
                            } else {
                                return player.album
                            }
                        }
                        font.pixelSize: 13
                        color: "#A0A0A0"
                    }

                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        visible: !player.hasTrack || (player.artist === "" && player.album === "")
                        text: player.hasTrack
                            ? (player.isPlaying ? qsTr("Воспроизведение") : qsTr("Пауза"))
                            : qsTr("Выберите файл или папку с музыкой")
                        font.pixelSize: 12
                        color: "#666666"
                    }
                }
            }

            // Правая панель: библиотека треков из SQLite
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 16
                color: "#181818"
                border.color: "#282828"
                border.width: 1
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: qsTr("Треки библиотеки (%1)").arg(trackModel.count)
                            font.pixelSize: 14
                            font.bold: true
                            color: "#CCCCCC"
                            Layout.fillWidth: true
                        }

                        Button {
                            id: shuffleAllHeaderButton
                            visible: trackModel.count > 0
                            text: qsTr("🔀 Перемешать")
                            onClicked: shuffleAll()

                            contentItem: Text {
                                text: shuffleAllHeaderButton.text
                                font.pixelSize: 12
                                font.bold: true
                                color: "#FFFFFF"
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: Rectangle {
                                implicitWidth: 115
                                implicitHeight: 30
                                radius: 8
                                color: shuffleAllHeaderButton.pressed
                                    ? Qt.darker(root.accentColor, 1.25)
                                    : (shuffleAllHeaderButton.hovered ? Qt.lighter(root.accentColor, 1.15) : Qt.darker(root.accentColor, 1.1))
                            }
                        }
                    }

                    // Сообщение, если база пустая
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: trackModel.count === 0

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 8

                            Text {
                                text: "🎵"
                                font.pixelSize: 42
                                Layout.alignment: Qt.AlignHCenter
                            }
                            Text {
                                text: qsTr("Библиотека пуста")
                                font.pixelSize: 15
                                font.bold: true
                                color: "#888888"
                                Layout.alignment: Qt.AlignHCenter
                            }
                            Text {
                                text: qsTr("Нажмите «+ Папка» для добавления каталогов с музыкой")
                                font.pixelSize: 12
                                color: "#555555"
                                Layout.alignment: Qt.AlignHCenter
                            }
                        }
                    }

                    // Виртуализированный ListView
                    ListView {
                        id: trackListView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: trackModel.count > 0
                        model: trackModel
                        spacing: 4
                        clip: true
                        displayMarginBeginning: 200
                        displayMarginEnd: 200

                        ScrollBar.vertical: ScrollBar {
                            active: true
                        }

                        delegate: Rectangle {
                            id: trackDelegate
                            width: trackListView.width - 8
                            height: 52
                            radius: 8
                            color: delegateMouse.containsMouse
                                ? "#242424"
                                : (player.currentFilePath === model.filePath && player.hasTrack ? "#202028" : "transparent")

                            Behavior on color { ColorAnimation { duration: 100 } }

                            MouseArea {
                                id: delegateMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: playTrackAtIndex(index)
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 12
                                spacing: 12

                                // Обложка трека (через QQuickImageProvider) с плейсхолдером
                                Rectangle {
                                    width: 38
                                    height: 38
                                    radius: 6
                                    color: "#2A2A2A"
                                    clip: true

                                    Text {
                                        anchors.centerIn: parent
                                        visible: model.coverUri === ""
                                        text: "♪"
                                        font.pixelSize: 18
                                        color: "#555555"
                                    }

                                    Image {
                                        anchors.fill: parent
                                        source: model.coverUri
                                        visible: model.coverUri !== ""
                                        fillMode: Image.PreserveAspectCrop
                                        smooth: true
                                        asynchronous: true
                                        cache: true
                                        sourceSize.width: 80
                                        sourceSize.height: 80
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        text: model.title
                                        font.pixelSize: 13
                                        font.bold: true
                                        color: (player.trackTitle === model.title && player.hasTrack)
                                            ? root.accentColor
                                            : "#EDEDED"
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: model.artist !== "" ? model.artist : qsTr("Неизвестный исполнитель")
                                        font.pixelSize: 11
                                        color: "#888888"
                                        elide: Text.ElideRight
                                    }
                                }

                                Text {
                                    text: model.durationText
                                    font.pixelSize: 11
                                    color: "#777777"
                                    Layout.preferredWidth: 38
                                    horizontalAlignment: Text.AlignRight
                                }
                            }
                        }
                    }
                }
            }
        }

        // Нижняя панель воспроизведения
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 128
            radius: 16
            color: "#181818"
            border.color: "#282828"
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Text {
                        text: player.positionText
                        font.pixelSize: 12
                        color: "#999999"
                        Layout.preferredWidth: 42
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
                            height: 6
                            radius: 3
                            color: "#2D2D2D"

                            Rectangle {
                                width: positionSlider.visualPosition * parent.width
                                height: parent.height
                                radius: 3
                                color: root.accentColor

                                Behavior on color { ColorAnimation { duration: 250 } }
                            }
                        }

                        handle: Rectangle {
                            x: positionSlider.leftPadding + positionSlider.visualPosition * (positionSlider.availableWidth - width)
                            y: positionSlider.topPadding + positionSlider.availableHeight / 2 - height / 2
                            width: positionSlider.pressed ? 16 : (positionSlider.hovered ? 14 : 12)
                            height: width
                            radius: width / 2
                            color: positionSlider.hovered ? "#FFFFFF" : root.accentColor
                            border.color: "#FFFFFF"
                            border.width: positionSlider.pressed ? 2 : 0

                            Behavior on width { NumberAnimation { duration: 120 } }
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                    }

                    Text {
                        text: player.durationText
                        font.pixelSize: 12
                        color: "#999999"
                        Layout.preferredWidth: 42
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Item { Layout.fillWidth: true }

                    // Кнопка перемешивания треков (Shuffle)
                    Button {
                        id: shuffleBtn
                        ToolTip.visible: hovered
                        ToolTip.text: player.shuffle ? qsTr("Перемешивание: включено") : qsTr("Перемешивание: выключено")
                        onClicked: player.toggleShuffle()

                        contentItem: Text {
                            text: "🔀"
                            font.pixelSize: 15
                            color: player.shuffle ? root.accentColor : (shuffleBtn.hovered ? "#FFFFFF" : "#777777")
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            implicitWidth: 38
                            implicitHeight: 38
                            radius: 19
                            color: player.shuffle
                                ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.22)
                                : (shuffleBtn.hovered ? "#282828" : "transparent")
                            border.color: player.shuffle ? root.accentColor : "transparent"
                            border.width: player.shuffle ? 1 : 0
                        }
                    }

                    // Кнопка предыдущего трека
                    Button {
                        id: prevBtn
                        enabled: trackModel.count > 0 && player.hasTrack
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Предыдущий трек")
                        onClicked: playPreviousTrack()

                        contentItem: Text {
                            text: "⏮"
                            font.pixelSize: 16
                            color: prevBtn.enabled ? (prevBtn.hovered ? "#FFFFFF" : "#CCCCCC") : "#444444"
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            implicitWidth: 38
                            implicitHeight: 38
                            radius: 19
                            color: prevBtn.hovered && prevBtn.enabled ? "#282828" : "transparent"
                        }
                    }

                    // Центральная кнопка Play / Pause
                    Button {
                        id: playPauseButton
                        enabled: player.hasTrack || trackModel.count > 0
                        onClicked: {
                            if (!player.hasTrack && trackModel.count > 0) {
                                if (player.shuffle) {
                                    shuffleAll();
                                } else {
                                    playTrackAtIndex(0);
                                }
                            } else {
                                player.togglePlayPause();
                            }
                        }

                        contentItem: Text {
                            text: player.isPlaying ? "❚❚" : "▶"
                            font.pixelSize: 18
                            color: (player.hasTrack || trackModel.count > 0) ? "#FFFFFF" : "#555555"
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            implicitWidth: 50
                            implicitHeight: 50
                            radius: 25
                            color: (!player.hasTrack && trackModel.count === 0)
                                ? "#262626"
                                : (playPauseButton.pressed
                                    ? Qt.darker(root.accentColor, 1.25)
                                    : (playPauseButton.hovered ? Qt.lighter(root.accentColor, 1.2) : root.accentColor))
                            scale: playPauseButton.pressed ? 0.94 : (playPauseButton.hovered ? 1.06 : 1.0)

                            Behavior on color { ColorAnimation { duration: 150 } }
                            Behavior on scale { NumberAnimation { duration: 120 } }
                        }
                    }

                    // Кнопка следующего трека
                    Button {
                        id: nextBtn
                        enabled: trackModel.count > 0
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Следующий трек")
                        onClicked: playNextTrack()

                        contentItem: Text {
                            text: "⏭"
                            font.pixelSize: 16
                            color: nextBtn.enabled ? (nextBtn.hovered ? "#FFFFFF" : "#CCCCCC") : "#444444"
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            implicitWidth: 38
                            implicitHeight: 38
                            radius: 19
                            color: nextBtn.hovered && nextBtn.enabled ? "#262626" : "transparent"
                        }
                    }

                    Item { Layout.fillWidth: true }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignRight
                        spacing: 8

                        Item { Layout.fillWidth: true }

                        Text {
                            text: player.volume === 0 ? "🔇" : (player.volume < 0.5 ? "🔉" : "🔊")
                            font.pixelSize: 14
                        }

                        Slider {
                            id: volumeSlider
                            implicitWidth: 110
                            from: 0.0
                            to: 1.0
                            value: player.volume
                            onMoved: player.setVolume(value)

                            background: Rectangle {
                                x: volumeSlider.leftPadding
                                y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                                width: volumeSlider.availableWidth
                                height: 5
                                radius: 2.5
                                color: "#2D2D2D"

                                Rectangle {
                                    width: volumeSlider.visualPosition * parent.width
                                    height: parent.height
                                    radius: 2.5
                                    color: root.accentColor
                                }
                            }

                            handle: Rectangle {
                                x: volumeSlider.leftPadding + volumeSlider.visualPosition * (volumeSlider.availableWidth - width)
                                y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                                width: volumeSlider.pressed ? 14 : (volumeSlider.hovered ? 12 : 10)
                                height: width
                                radius: width / 2
                                color: volumeSlider.hovered ? "#FFFFFF" : root.accentColor

                                Behavior on width { NumberAnimation { duration: 120 } }
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }

                        Text {
                            text: Math.round(player.volume * 100) + "%"
                            font.pixelSize: 11
                            color: "#888888"
                            Layout.preferredWidth: 32
                        }
                    }
                }
            }
        }
    }
}
