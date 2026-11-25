import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

// Плавающее окно быстрого поиска и команд (Spotlight / Command Palette — Ctrl+F / Ctrl+P)
// В стиле macOS Spotlight / Raycast / VS Code: поиск по всей библиотеке треков, альбомов, артистов и быстрых команд
Item {
    id: root

    property var player: null
    property var playlistManager: null

    signal playTrackRequested(var trackData)
    signal openAlbumRequested(int albumId, var albumData)
    signal openArtistRequested(int artistId, var artistData)
    signal executeCommandRequested(string commandId)

    anchors.fill: parent
    z: 9999
    readonly property bool isOpen: opacity > 0.01
    visible: opacity > 0.001
    opacity: 0.0

    Behavior on opacity {
        NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic }
    }

    // Локальные модели для изоляции поиска от основных списков страниц
    TrackListModel {
        id: spotTrackModel
        filterText: searchField.text
    }

    AlbumListModel {
        id: spotAlbumModel
        filterText: searchField.text
    }

    ArtistListModel {
        id: spotArtistModel
        filterText: searchField.text
    }

    // Базовый список системных команд плеера
    readonly property var allCommands: [
        {
            type: "action",
            id: "shuffle_all",
            title: qsTr("Перемешать всю библиотеку"),
            subtitle: qsTr("Воспроизвести все треки в случайном порядке"),
            icon: "shuffle",
            keywords: "перемешать shuffle mix случайный треки слушать"
        },
        {
            type: "action",
            id: "floating_lyrics",
            title: qsTr("Плавающий текст караоке на рабочем столе"),
            subtitle: qsTr("Включить или скрыть текст поверх всех окон (Ctrl+Alt+L)"),
            icon: "lyrics",
            keywords: "плавающий текст караоке desktop lyrics слова"
        },
        {
            type: "action",
            id: "equalizer",
            title: qsTr("Эквалайзер и звуковые эффекты"),
            subtitle: qsTr("10-полосный эквалайзер и пресеты звука"),
            icon: "equalizer",
            keywords: "эквалайзер eq equalizer звук частоты бас"
        },
        {
            type: "action",
            id: "focus_mode",
            title: qsTr("Режим фокуса «Трек + Караоке»"),
            subtitle: qsTr("Фокусировка на обложке и синхронизированном тексте (Ctrl+K)"),
            icon: "center_focus_strong",
            keywords: "фокус караоке focus обложка текст"
        },
        {
            type: "action",
            id: "queue_drawer",
            title: qsTr("Очередь воспроизведения"),
            subtitle: qsTr("Открыть список треков текущей очереди (Ctrl+Q)"),
            icon: "queue",
            keywords: "очередь плейлист список queue треки"
        },
        {
            type: "action",
            id: "mini_player",
            title: qsTr("Компактный мини-плеер"),
            subtitle: qsTr("Режим компактного окна поверх других окон (Ctrl+M)"),
            icon: "expand",
            keywords: "мини плеер мини-плеер mini player окно"
        },
        {
            type: "action",
            id: "favorites_page",
            title: qsTr("Перейти в «Избранное»"),
            subtitle: qsTr("Открыть коллекцию понравившихся треков"),
            icon: "favorite",
            keywords: "избранное лайки favorites любимое сердечко"
        },
        {
            type: "action",
            id: "daily_playlist",
            title: qsTr("Плейлист дня"),
            subtitle: qsTr("Сгенерировать персональный умный микс на сегодня"),
            icon: "auto_awesome",
            keywords: "плейлист дня микс daily рекомендации"
        },
        {
            type: "action",
            id: "filter_forgotten",
            title: qsTr("Умный плейлист: Забытые хиты"),
            subtitle: qsTr("Любимые треки, которые давно не слушались"),
            icon: "history",
            keywords: "забытые хиты forgotten старое ностальгия умный плейлист"
        },
        {
            type: "action",
            id: "filter_recent",
            title: qsTr("Умный плейлист: Недавние новинки"),
            subtitle: qsTr("Свежие треки, недавно добавленные в библиотеку"),
            icon: "auto_awesome",
            keywords: "новинки недавние свежие новые добавленные recent"
        },
        {
            type: "action",
            id: "filter_unplayed",
            title: qsTr("Умный плейлист: Никогда не играли"),
            subtitle: qsTr("Треки из вашей коллекции с 0 прослушиваний"),
            icon: "explore",
            keywords: "никогда не играли не слушали нетронутые unplayed"
        },
        {
            type: "action",
            id: "settings_page",
            title: qsTr("Настройки плеера"),
            subtitle: qsTr("Внешний вид, папки библиотеки, горячие клавиши"),
            icon: "settings",
            keywords: "настройки опции параметры settings тема"
        }
    ]

    // Итоговый плоский список результатов для удобной клавиатурной навигации
    property var combinedResults: []
    property int selectedIndex: 0

    function updateResults() {
        var query = searchField.text.trim().toLowerCase();
        var list = [];

        // 1. Поиск по быстрым командам
        if (query.length === 0) {
            // Если строка пустая — предлагаем топ-4 частых команд
            list.push(allCommands[0]);
            list.push(allCommands[1]);
            list.push(allCommands[2]);
            list.push(allCommands[7]);
        } else {
            for (var i = 0; i < allCommands.length; i++) {
                var cmd = allCommands[i];
                if (cmd.title.toLowerCase().indexOf(query) !== -1 ||
                    cmd.keywords.indexOf(query) !== -1) {
                    list.push(cmd);
                }
            }
        }

        // 2. Треки (до 6 совпадений)
        if (query.length > 0) {
            var trackCount = Math.min(6, spotTrackModel.count);
            for (var t = 0; t < trackCount; t++) {
                var trk = spotTrackModel.get(t);
                if (trk && trk.title) {
                    list.push({
                        type: "track",
                        id: trk.id,
                        title: trk.title,
                        subtitle: (trk.artist || qsTr("Неизвестный")) + " • " + (trk.album || qsTr("Без альбома")),
                        durationText: trk.durationText || "",
                        coverUri: trk.coverUri || "",
                        data: trk
                    });
                }
            }

            // 3. Альбомы (до 3 совпадений)
            var albumCount = Math.min(3, spotAlbumModel.count);
            for (var a = 0; a < albumCount; a++) {
                var alb = spotAlbumModel.get(a);
                if (alb && alb.title) {
                    list.push({
                        type: "album",
                        id: alb.id,
                        title: alb.title,
                        subtitle: qsTr("Альбом") + " • " + (alb.artist || "") + " (" + (alb.trackCount || 0) + ")",
                        coverUri: alb.coverUri || "",
                        data: alb
                    });
                }
            }

            // 4. Артисты (до 3 совпадений)
            var artistCount = Math.min(3, spotArtistModel.count);
            for (var ar = 0; ar < artistCount; ar++) {
                var art = spotArtistModel.get(ar);
                if (art && art.name) {
                    list.push({
                        type: "artist",
                        id: art.id,
                        title: art.name,
                        subtitle: qsTr("Исполнитель") + " • " + (art.albumCount || 0) + " " + qsTr("альбомов"),
                        coverUri: art.coverUri || "",
                        data: art
                    });
                }
            }
        }

        combinedResults = list;
        selectedIndex = Math.max(0, Math.min(selectedIndex, list.length - 1));
    }

    Connections {
        target: searchField
        function onTextChanged() {
            root.updateResults();
        }
    }

    Connections {
        target: spotTrackModel
        function onCountChanged() {
            if (searchField.text.trim().length > 0) root.updateResults();
        }
    }

    Connections {
        target: spotAlbumModel
        function onCountChanged() {
            if (searchField.text.trim().length > 0) root.updateResults();
        }
    }

    Connections {
        target: spotArtistModel
        function onCountChanged() {
            if (searchField.text.trim().length > 0) root.updateResults();
        }
    }

    function open() {
        opacity = 1.0;
        searchField.text = "";
        selectedIndex = 0;
        root.updateResults();
        searchField.forceActiveFocus();
    }

    function close() {
        opacity = 0.0;
        searchField.focus = false;
    }

    function executeCurrent() {
        if (combinedResults.length === 0 || selectedIndex < 0 || selectedIndex >= combinedResults.length) {
            return;
        }

        var item = combinedResults[selectedIndex];
        root.close();

        if (item.type === "track") {
            root.playTrackRequested(item.data);
        } else if (item.type === "album") {
            root.openAlbumRequested(item.id, item.data);
        } else if (item.type === "artist") {
            root.openArtistRequested(item.id, item.data);
        } else if (item.type === "action") {
            root.executeCommandRequested(item.id);
        }
    }

    // Затемненный кликабельный фон
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.65)

        MouseArea {
            anchors.fill: parent
            onClicked: root.close()
        }
    }

    // Центральная парящая карточка Spotlight в стиле Liquid Glass
    Rectangle {
        id: spotlightCard
        width: Math.min(parent.width - 40, 640)
        height: Math.min(parent.height - 80, 520)
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(48, Math.round((parent.height - height) * 0.28))
        radius: 20
        color: Qt.rgba(20/255, 20/255, 26/255, 0.96)
        border.width: 1
        border.color: Qt.rgba(255, 255, 255, 0.16)
        clip: true

        // Предотвращаем клики сквозь карточку
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // 1. Поисковая строка ввода
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 64
                color: Qt.rgba(255, 255, 255, 0.04)
                border.width: 0

                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 1
                    color: Qt.rgba(255, 255, 255, 0.10)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 20
                    anchors.rightMargin: 16
                    spacing: 12

                    Icon {
                        name: "search"
                        size: 22
                        color: Theme.primary
                    }

                    TextInput {
                        id: searchField
                        Layout.fillWidth: true
                        font.family: Theme.fontDisplay
                        font.pixelSize: 18
                        color: "#FFFFFF"
                        selectByMouse: true
                        clip: true

                        Text {
                            anchors.fill: parent
                            text: qsTr("Поиск треков, альбомов, артистов, команд...")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 18
                            color: Qt.rgba(255, 255, 255, 0.35)
                            visible: !searchField.text
                            verticalAlignment: Text.AlignVCenter
                        }

                        Keys.onDownPressed: {
                            if (root.combinedResults.length > 0) {
                                root.selectedIndex = (root.selectedIndex + 1) % root.combinedResults.length;
                                resultsList.positionViewAtIndex(root.selectedIndex, ListView.Contain);
                            }
                        }

                        Keys.onUpPressed: {
                            if (root.combinedResults.length > 0) {
                                root.selectedIndex = (root.selectedIndex - 1 + root.combinedResults.length) % root.combinedResults.length;
                                resultsList.positionViewAtIndex(root.selectedIndex, ListView.Contain);
                            }
                        }

                        Keys.onReturnPressed: root.executeCurrent()
                        Keys.onEnterPressed: root.executeCurrent()
                        Keys.onEscapePressed: root.close()
                    }

                    // Чип клавиши Esc
                    Rectangle {
                        implicitWidth: 38
                        implicitHeight: 24
                        radius: 6
                        color: Qt.rgba(255, 255, 255, 0.10)
                        border.width: 1
                        border.color: Qt.rgba(255, 255, 255, 0.15)

                        Text {
                            anchors.centerIn: parent
                            text: "ESC"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.bold: true
                            color: Qt.rgba(255, 255, 255, 0.70)
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.close()
                        }
                    }
                }
            }

            // 2. Список результатов
            ListView {
                id: resultsList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: root.combinedResults
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds

                ScrollBar.vertical: ScrollBar {
                    active: resultsList.moving || hovered
                }

                delegate: Rectangle {
                    id: itemDelegate
                    width: resultsList.width - 16
                    height: 52
                    anchors.horizontalCenter: parent.horizontalCenter
                    radius: 12

                    readonly property bool isSelected: index === root.selectedIndex

                    color: isSelected
                        ? Qt.rgba(255, 255, 255, 0.14)
                        : (itemMouse.containsMouse ? Qt.rgba(255, 255, 255, 0.07) : "transparent")
                    border.width: isSelected ? 1 : 0
                    border.color: Qt.rgba(255, 255, 255, 0.20)

                    Behavior on color { ColorAnimation { duration: 100 } }

                    MouseArea {
                        id: itemMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.selectedIndex = index
                        onClicked: {
                            root.selectedIndex = index;
                            root.executeCurrent();
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 14
                        spacing: 12

                        // Мини-обложка или иконка категории
                        Rectangle {
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                            radius: (modelData.type === "artist") ? 18 : 8
                            color: Qt.rgba(255, 255, 255, 0.08)
                            clip: true

                            Image {
                                anchors.fill: parent
                                source: (modelData.coverUri) ? modelData.coverUri : ""
                                fillMode: Image.PreserveAspectCrop
                                smooth: true
                                mipmap: true
                                visible: !!modelData.coverUri
                            }

                            Icon {
                                anchors.centerIn: parent
                                name: modelData.icon ? modelData.icon : (modelData.type === "track" ? "music_note" : (modelData.type === "album" ? "album" : "person"))
                                size: 18
                                color: (modelData.type === "action") ? Theme.primary : Theme.textTertiary
                                visible: !modelData.coverUri
                            }
                        }

                        // Заголовок и подзаголовок
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Layout.alignment: Qt.AlignVCenter

                            Text {
                                text: modelData.title || ""
                                font.family: Theme.fontDisplay
                                font.pixelSize: 14
                                font.bold: true
                                color: itemDelegate.isSelected ? "#FFFFFF" : Theme.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: modelData.subtitle || ""
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: itemDelegate.isSelected ? Qt.rgba(255, 255, 255, 0.80) : Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        // Правая часть (длительность или тип команды)
                        Text {
                            text: modelData.durationText || (modelData.type === "action" ? qsTr("Команда") : "")
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.textTertiary
                            visible: text !== ""
                        }

                        Icon {
                            name: "arrow_forward"
                            size: 16
                            color: itemDelegate.isSelected ? "#FFFFFF" : Qt.rgba(255, 255, 255, 0.30)
                            visible: itemDelegate.isSelected
                        }
                    }
                }
            }

            // 3. Подвал с подсказками по горячим клавишам
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 38
                color: Qt.rgba(0, 0, 0, 0.20)
                border.width: 0

                Rectangle {
                    anchors.top: parent.top
                    width: parent.width
                    height: 1
                    color: Qt.rgba(255, 255, 255, 0.08)
                }

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 20

                    Text {
                        text: qsTr("↑ / ↓  навигация")
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Qt.rgba(255, 255, 255, 0.50)
                    }

                    Text {
                        text: qsTr("↵  выбрать")
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Qt.rgba(255, 255, 255, 0.50)
                    }

                    Text {
                        text: qsTr("Esc  закрыть")
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Qt.rgba(255, 255, 255, 0.50)
                    }
                }
            }
        }
    }
}
