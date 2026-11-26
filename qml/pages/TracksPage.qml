import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var trackModel
    required property var trackContextMenu
    property var albumModel: null

    signal requestPlayDaily()
    signal addFolder()
    signal openFiles()
    signal clearSearch()
    signal openAlbumRequested(int albumId, var albumData)
    signal smartFilterChangedByUser(string filter)

    function selectSmartFilter(filter) {
        if (trackModel.smartFilter !== filter) {
            trackModel.smartFilter = filter;
            root.smartFilterChangedByUser(filter);
        }
    }

    function currentScrollY() {
        return tracksListView ? tracksListView.contentY : 0;
    }

    function setScrollY(y) {
        if (tracksListView) {
            var maxY = Math.max(0, tracksListView.contentHeight - tracksListView.height);
            tracksListView.contentY = Math.min(y, maxY);
        }
    }

    // Плавная интерполяция позиции прокрутки ленты альбомов
    property real searchAlbumsAnimX: 0
    onSearchAlbumsAnimXChanged: {
        if (searchAlbumsScrollAnim.running && searchAlbumsList) {
            searchAlbumsList.contentX = searchAlbumsAnimX;
        }
    }

    NumberAnimation {
        id: searchAlbumsScrollAnim
        target: root
        property: "searchAlbumsAnimX"
        duration: 250
        easing.type: Easing.OutCubic
        onRunningChanged: {
            if (!running && searchAlbumsList) {
                searchAlbumsList.contentX = to;
            }
        }
    }

    function scrollSearchAlbumsBy(deltaX) {
        if (!searchAlbumsList) return;
        var count = (albumModel && albumModel.count > 0) ? albumModel.count : 0;
        var totalW = Math.max(searchAlbumsList.contentWidth, count * 148);
        var listW = searchAlbumsList.width > 0 ? searchAlbumsList.width : 800;
        var maxScroll = Math.max(0, totalW - listW);
        if (maxScroll <= 0) return;

        var startX = searchAlbumsScrollAnim.running ? searchAlbumsScrollAnim.to : searchAlbumsList.contentX;
        var target = Math.max(0, Math.min(maxScroll, startX + deltaX));

        if (Math.abs(target - searchAlbumsList.contentX) < 1) return;

        searchAlbumsScrollAnim.stop();
        searchAlbumsAnimX = searchAlbumsList.contentX;
        searchAlbumsScrollAnim.from = searchAlbumsList.contentX;
        searchAlbumsScrollAnim.to = target;
        searchAlbumsScrollAnim.restart();
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.pagePadding
        anchors.rightMargin: Theme.pagePadding
        anchors.topMargin: 24
        anchors.bottomMargin: 16
        spacing: 12

        // Заголовок раздела и кнопка перемешивания
        SectionHeader {
            Layout.fillWidth: true
            title: {
                if (trackModel.filterText.length > 0) return qsTr("Результаты поиска");
                if (trackModel.smartFilter === "forgotten") return qsTr("Забытые хиты");
                if (trackModel.smartFilter === "recent") return qsTr("Недавние новинки");
                if (trackModel.smartFilter === "unplayed") return qsTr("Никогда не играли");
                if (trackModel.smartFilter === "lossless") return qsTr("Lossless / Hi-Res");
                if (trackModel.smartFilter === "favorites") return qsTr("Любимые треки");
                if (trackModel.smartFilter === "nocover") return qsTr("Без обложки");
                return qsTr("Все треки");
            }
            subtitle: {
                if (trackModel.filterText.length > 0) {
                    var albCount = (albumModel && albumModel.count > 0) ? (Theme.albums(albumModel.count) + " • ") : "";
                    return albCount + Theme.tracks(trackModel.count);
                }
                if (trackModel.smartFilter === "forgotten") return qsTr("Любимые треки, которые давно не звучали • %1").arg(Theme.tracks(trackModel.count));
                if (trackModel.smartFilter === "recent") return qsTr("Свежие добавления в библиотеку • %1").arg(Theme.tracks(trackModel.count));
                if (trackModel.smartFilter === "unplayed") return qsTr("Музыка из коллекции с 0 прослушиваний • %1").arg(Theme.tracks(trackModel.count));
                if (trackModel.smartFilter === "lossless") return qsTr("FLAC, WAV, ALAC, AIFF и DSD без потерь • %1").arg(Theme.tracks(trackModel.count));
                if (trackModel.smartFilter === "favorites") return qsTr("Отмеченные сердечком треки • %1").arg(Theme.tracks(trackModel.count));
                if (trackModel.smartFilter === "nocover") return qsTr("Треки без встроенной или альбомной обложки • %1").arg(Theme.tracks(trackModel.count));
                return Theme.tracks(trackModel.count);
            }

            ExpressiveButton {
                variant: "tonal"
                iconName: "close"
                text: qsTr("Очистить поиск")
                visible: trackModel.filterText.length > 0
                onClicked: root.clearSearch()
            }
            ExpressiveButton {
                text: qsTr("Открыть файлы")
                iconName: "audio_file"
                tooltipText: qsTr("Выбрать один или несколько аудиофайлов (Ctrl / Shift)")
                visible: trackModel.filterText.length === 0
                onClicked: root.openFiles()
            }
            ExpressiveButton {
                text: qsTr("Добавить папку")
                iconName: "create_new_folder"
                tooltipText: qsTr("Выбрать папку с музыкой для добавления в библиотеку")
                visible: trackModel.filterText.length === 0
                onClicked: root.addFolder()
            }
            ExpressiveButton {
                variant: "filled"
                iconName: "shuffle"
                text: qsTr("Перемешать всё")
                visible: trackModel.count > 0 && trackModel.filterText.length === 0
                onClicked: {
                    if (trackModel.count > 0) {
                        player.shuffle = true;
                        const randIdx = Math.floor(Math.random() * trackModel.count);
                        player.setQueue(trackModel.getAllTracksAsList(), randIdx);
                        player.play();
                    }
                }
            }
        }

        // Панель умных плейлистов и сортировки (скрывается при активном поиске)
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            visible: trackModel.filterText.length === 0

            // Чипы умных плейлистов
            Flow {
                Layout.fillWidth: true
                spacing: 8
                Layout.alignment: Qt.AlignVCenter

                Chip {
                    text: qsTr("Все треки")
                    iconName: "music_note"
                    checked: trackModel.smartFilter === "all"
                    onClicked: root.selectSmartFilter("all")
                }

                Chip {
                    text: qsTr("Lossless / Hi-Res")
                    iconName: "high_quality"
                    checked: trackModel.smartFilter === "lossless"
                    onClicked: root.selectSmartFilter("lossless")
                }

                Chip {
                    text: qsTr("Любимые")
                    iconName: "favorite"
                    checked: trackModel.smartFilter === "favorites"
                    onClicked: root.selectSmartFilter("favorites")
                }

                Chip {
                    text: qsTr("Забытые хиты")
                    iconName: "history"
                    checked: trackModel.smartFilter === "forgotten"
                    onClicked: root.selectSmartFilter("forgotten")
                }

                Chip {
                    text: qsTr("Недавние новинки")
                    iconName: "auto_awesome"
                    checked: trackModel.smartFilter === "recent"
                    onClicked: root.selectSmartFilter("recent")
                }

                Chip {
                    text: qsTr("Никогда не играли")
                    iconName: "explore"
                    checked: trackModel.smartFilter === "unplayed"
                    onClicked: root.selectSmartFilter("unplayed")
                }

                Chip {
                    text: qsTr("Без обложки")
                    iconName: "album"
                    checked: trackModel.smartFilter === "nocover"
                    onClicked: root.selectSmartFilter("nocover")
                }
            }

            Item { Layout.fillWidth: true }

            ComboBox {
                id: sortComboBox
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                Layout.preferredWidth: 210
            Accessible.name: qsTr("Сортировка треков")
            model: [qsTr("Порядок библиотеки"), qsTr("По названию"), qsTr("По исполнителю"), qsTr("По альбому"), qsTr("По длительности"), qsTr("Сначала изменённые")]
            onActivated: trackModel.sortMode = ["default", "title", "artist", "album", "duration", "newest"][currentIndex]

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }

            // Полупрозрачный фон и окантовка как у ExpressiveMenu
            background: Rectangle {
                implicitHeight: 40
                radius: Theme.radiusSmall
                color: Qt.rgba(Theme.surfaceContainerHighest.r, Theme.surfaceContainerHighest.g, Theme.surfaceContainerHighest.b, 0.92)
                border.color: sortComboBox.hovered
                    ? Theme.alpha(Theme.textPrimary, 0.22)
                    : Theme.glassBorderColor
                border.width: 1
                Behavior on border.color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
            }

            contentItem: Text {
                leftPadding: 12
                rightPadding: 34
                topPadding: 10
                bottomPadding: 10
                text: sortComboBox.displayText
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                color: Theme.textPrimary
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }

            // Индикатор-стрелка, как в референсе
            indicator: Canvas {
                x: sortComboBox.width - width - 10
                y: (sortComboBox.height - height) / 2
                width: 12
                height: 8
                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    ctx.strokeStyle = Theme.textSecondary;
                    ctx.lineWidth = 1.6;
                    ctx.beginPath();
                    ctx.moveTo(0, 0);
                    ctx.lineTo(width / 2, height);
                    ctx.lineTo(width, 0);
                    ctx.stroke();
                }
                Connections {
                    target: sortComboBox.popup
                    function onOpened() { arrowCanvas.requestPaint() }
                    function onClosed() { arrowCanvas.requestPaint() }
                }
                opacity: sortComboBox.popup.visible ? 1 : 0.9
            }
            // доступ к Canvas из Connections выше
            property Canvas arrowCanvas: null
            Component.onCompleted: arrowCanvas = indicator

            // Выпадающая панель в стиле ExpressiveMenu
            popup: Popup {
                y: sortComboBox.height + 6
                width: sortComboBox.width
                padding: 6
                implicitHeight: contentItem.implicitHeight + 12

                background: GlassSurface {
                    radius: Theme.radiusLarge
                    surfaceColor: Theme.surfaceContainerHighest
                    elevationShadow: true
                }

                contentItem: ListView {
                    clip: true
                    implicitHeight: contentHeight
                    model: sortComboBox.popup.visible ? sortComboBox.delegateModel : null
                    currentIndex: sortComboBox.highlightedIndex
                    interactive: false
                }
            }
        }
        }

        // Блок найденных альбомов при поиске
        ColumnLayout {
            id: searchAlbumsBlock
            Layout.fillWidth: true
            spacing: 8
            visible: trackModel.filterText.length > 0 && albumModel && albumModel.count > 0

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: qsTr("Альбомы (%1)").arg(albumModel ? albumModel.count : 0)
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.fontSubheader
                    font.bold: true
                    color: Theme.textPrimary
                }

                Item { Layout.fillWidth: true }

                IconButton {
                    iconName: "arrow_back"
                    iconSize: 18
                    implicitWidth: 32
                    implicitHeight: 32
                    variant: "tonal"
                    tooltipText: qsTr("Прокрутить влево")
                    enabled: searchAlbumsList.contentX > 4
                    opacity: enabled ? 1.0 : 0.35
                    onClicked: {
                        root.scrollSearchAlbumsBy(-Math.max(260, searchAlbumsList.width * 0.75));
                    }
                }

                IconButton {
                    iconName: "arrow_forward"
                    iconSize: 18
                    implicitWidth: 32
                    implicitHeight: 32
                    variant: "tonal"
                    tooltipText: qsTr("Прокрутить вправо")
                    enabled: {
                        var count = (albumModel && albumModel.count > 0) ? albumModel.count : 0;
                        var totalW = Math.max(searchAlbumsList.contentWidth, count * 148);
                        var listW = searchAlbumsList.width > 0 ? searchAlbumsList.width : 800;
                        return searchAlbumsList.contentX < (totalW - listW - 4);
                    }
                    opacity: enabled ? 1.0 : 0.35
                    onClicked: {
                        root.scrollSearchAlbumsBy(Math.max(260, searchAlbumsList.width * 0.75));
                    }
                }
            }

            ListView {
                id: searchAlbumsList
                Layout.fillWidth: true
                implicitHeight: 205
                orientation: ListView.Horizontal
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                cacheBuffer: 320
                spacing: 12
                clip: true
                model: albumModel

                ScrollBar.horizontal: ScrollBar {
                    id: albumsScrollBar
                    policy: ScrollBar.AsNeeded
                    active: searchAlbumsList.moving || albumsScrollBar.hovered
                    onPressedChanged: {
                        if (pressed && searchAlbumsScrollAnim.running) searchAlbumsScrollAnim.stop();
                    }
                }

                WheelHandler {
                    target: null
                    parent: searchAlbumsList
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: (event) => {
                        var dy = event.angleDelta.y;
                        var dx = event.angleDelta.x;
                        var delta = (Math.abs(dx) > Math.abs(dy)) ? dx : dy;
                        if (delta !== 0) {
                            // delta > 0: колесо вверх -> прокрутка влево (отрицательное смещение)
                            // delta < 0: колесо вниз -> прокрутка вправо (положительное смещение)
                            root.scrollSearchAlbumsBy(-delta * 1.5);
                            event.accepted = true;
                        }
                    }
                }

                delegate: Item {
                    width: 136
                    height: 195

                    AlbumCard {
                        anchors.fill: parent
                        title: model.title
                        artist: model.artist || qsTr("Неизвестный исполнитель")
                        coverUrl: model.coverUri || ""
                        year: model.year || 0
                        trackCount: model.trackCount || 0

                        onClicked: {
                            root.openAlbumRequested(model.id, albumModel.get(index));
                        }

                        onPlayClicked: {
                            var tracks = albumModel.getTracksForAlbum(model.id);
                            if (tracks.length > 0) {
                                player.shuffle = false;
                                player.setQueue(tracks, 0);
                                player.play();
                            }
                        }

                        onMenuClicked: (sourceItem) => {
                            root.openAlbumRequested(model.id, albumModel.get(index));
                        }
                    }
                }
            }
        }

        // Подзаголовок для найденных треков, если найдены и альбомы
        Text {
            Layout.fillWidth: true
            visible: trackModel.filterText.length > 0 && albumModel && albumModel.count > 0 && trackModel.count > 0
            text: qsTr("Треки (%1)").arg(trackModel.count)
            font.family: Theme.fontDisplay
            font.pixelSize: Theme.fontSubheader
            font.bold: true
            color: Theme.textPrimary
        }

        // Заголовок таблицы треков в стиле Spotify (#, НАЗВАНИЕ, АЛЬБОМ, ДЛИТЕЛЬНОСТЬ)
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            color: "transparent"
            visible: trackModel.count > 0

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 16
                spacing: 12

                Text {
                    text: "#"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.textTertiary
                    Layout.preferredWidth: 28
                    horizontalAlignment: Text.AlignRight
                }

                // Отступ под обложку (40px)
                Item {
                    Layout.preferredWidth: 40
                    Layout.preferredHeight: 1
                }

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
                    Layout.preferredWidth: 180
                    visible: parent.width > 700
                }

                // Отступ под формат / Like (32px)
                Item {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 1
                }

                Icon {
                    name: "history"
                    size: 14
                    color: Theme.textTertiary
                    Layout.preferredWidth: 44
                    Layout.alignment: Qt.AlignRight
                }
            }

            Rectangle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                height: 1
                color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.08) : Qt.rgba(0, 0, 0, 0.06)
            }
        }

        // Список всех треков
        ListView {
            id: tracksListView
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: trackModel
            currentIndex: -1
            highlightFollowsCurrentItem: false
            spacing: 2
            clip: true
            displayMarginBeginning: 200
            displayMarginEnd: 200
            cacheBuffer: 320
            reuseItems: true
            bottomMargin: Theme.bottomScrollMargin

            ScrollBar.vertical: ScrollBar {
                active: tracksListView.moving || hovered
            }

            delegate: TrackRow {
                width: tracksListView.width - (tracksListView.ScrollBar.vertical.visible ? 12 : 0)
                trackData: trackModel.get(index)
                trackIndex: index
                isCurrentTrack: player.hasTrack && (player.currentFilePath === model.filePath)
                isPlaying: isCurrentTrack && player.isPlaying
                isLiked: model.rating === 1
                isDisliked: model.rating === -1

                onPlayClicked: {
                    player.setQueue(trackModel.getAllTracksAsList(), index);
                }

                onLikeClicked: {
                    player.setTrackRating(model.filePath, isLiked ? 0 : 1);
                }

                onContextMenuRequested: (mx, my) => {
                    trackContextMenu.openForTrack(trackModel.get(index), this, mx, my);
                }
            }

            // Состояние пустой библиотеки / фильтра
            EmptyState {
                visible: trackModel.count === 0 && (!albumModel || albumModel.count === 0 || trackModel.filterText.length === 0)
                iconName: trackModel.filterText.length > 0 ? "search_off" : (trackModel.smartFilter === "forgotten" ? "history" : (trackModel.smartFilter === "unplayed" ? "check" : "music_note"))
                title: {
                    if (trackModel.filterText.length > 0) return qsTr("Ничего не найдено");
                    if (trackModel.smartFilter === "forgotten") return qsTr("Нет забытых хитов");
                    if (trackModel.smartFilter === "unplayed") return qsTr("Все треки уже прослушаны!");
                    return qsTr("Библиотека пуста");
                }
                subtitle: {
                    if (trackModel.filterText.length > 0) return qsTr("По запросу «%1» ничего не найдено").arg(trackModel.filterText);
                    if (trackModel.smartFilter === "forgotten") return qsTr("Любимые треки появятся здесь, когда вы сделаете перерыв в их прослушивании");
                    if (trackModel.smartFilter === "unplayed") return qsTr("Вы послушали хотя бы раз каждый трек из вашей коллекции");
                    return qsTr("Добавьте папку или перетащите сюда музыку из Проводника");
                }
                actionText: {
                    if (trackModel.filterText.length > 0) return qsTr("Очистить поиск");
                    if (trackModel.smartFilter !== "all") return qsTr("Ко всем трекам");
                    return qsTr("Добавить папку");
                }
                onActionClicked: {
                    if (trackModel.filterText.length > 0) {
                        root.clearSearch();
                    } else if (trackModel.smartFilter !== "all") {
                        root.selectSmartFilter("all");
                    } else {
                        root.addFolder();
                    }
                }
            }
        }
    }
}