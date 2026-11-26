import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var albumModel
    required property var albumTrackModel
    required property var trackContextMenu

    signal showToastRequested(string message)
    signal openAlbumRequested(int albumId, var albumData)
    signal backRequested()

    property int selectedAlbumId: -1
    property var selectedAlbumData: null
    property real savedScrollY: 0
    property int returnSection: -1
    property int returnArtistId: -1
    property var returnArtistData: null

    function hasOpenPopup() {
        return albumContextMenu.opened || deleteAlbumConfirmDialog.opened;
    }

    function closeTopPopup() {
        if (deleteAlbumConfirmDialog.opened) { deleteAlbumConfirmDialog.close(); return true; }
        if (albumContextMenu.opened) { albumContextMenu.close(); return true; }
        return false;
    }

    function currentScrollY() {
        return root.selectedAlbumId !== -1 ? albumTracksListView.contentY : albumsGrid.contentY;
    }

    function setScrollY(y) {
        if (root.selectedAlbumId !== -1) {
            var maxTrackY = Math.max(0, albumTracksListView.contentHeight - albumTracksListView.height);
            albumTracksListView.contentY = Math.min(y, maxTrackY);
        } else {
            root.savedScrollY = y;
            var maxGridY = Math.max(0, albumsGrid.contentHeight - albumsGrid.height);
            albumsGrid.contentY = Math.min(y, maxGridY);
        }
    }

    function openAlbumById(albumId, albumData, fromSection, fromArtistId, fromArtistData) {
        if (root.selectedAlbumId === -1 && albumsGrid) {
            root.savedScrollY = albumsGrid.contentY;
        }
        selectedAlbumId = albumId;
        selectedAlbumData = albumData || (albumModel.getById ? albumModel.getById(albumId) : null);
        returnSection = (fromSection !== undefined) ? fromSection : -1;
        returnArtistId = (fromArtistId !== undefined) ? fromArtistId : -1;
        returnArtistData = (fromArtistData !== undefined) ? fromArtistData : null;
        albumTrackModel.showAlbumTracks(albumId);
        if (albumTracksListView) albumTracksListView.contentY = 0;
    }

    function resetSelectionDirect() {
        selectedAlbumId = -1;
        selectedAlbumData = null;
        returnSection = -1;
        returnArtistId = -1;
        returnArtistData = null;
        Qt.callLater(() => {
            if (albumsGrid && root.savedScrollY > 0) {
                var maxY = Math.max(0, albumsGrid.contentHeight - albumsGrid.height);
                albumsGrid.contentY = Math.min(root.savedScrollY, maxY);
            }
        });
    }

    // ================== МЕНЮ ДЕЙСТВИЙ С АЛЬБОМОМ ==================
    ExpressiveMenu {
        id: albumContextMenu
        property var targetAlbum: null

        function openForAlbum(albumData, sourceItem, mx, my) {
            targetAlbum = albumData;
            if (!targetAlbum) return;

            var overlayItem = Overlay.overlay || root;
            if (sourceItem && mx !== undefined && my !== undefined) {
                var p = sourceItem.mapToItem(overlayItem, mx, my);
                popup(overlayItem, p.x, p.y);
            } else if (sourceItem) {
                var p2 = sourceItem.mapToItem(overlayItem, 0, sourceItem.height + 4);
                popup(overlayItem, p2.x, p2.y);
            } else {
                popup();
            }
        }

        MenuItem {
            text: qsTr("Воспроизвести")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/play_arrow.svg"
            onTriggered: {
                if (!albumContextMenu.targetAlbum) return;
                var tracks = albumModel.getTracksForAlbum(albumContextMenu.targetAlbum.id);
                if (tracks.length > 0) {
                    player.shuffle = false;
                    player.setQueue(tracks, 0);
                    player.play();
                }
            }
        }

        MenuItem {
            text: qsTr("Воспроизвести следующим")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/skip_next.svg"
            onTriggered: {
                if (!albumContextMenu.targetAlbum) return;
                var tracks = albumModel.getTracksForAlbum(albumContextMenu.targetAlbum.id);
                for (var i = tracks.length - 1; i >= 0; --i) {
                    player.playNextInQueue(tracks[i]);
                }
                root.showToastRequested(qsTr("Альбом «%1» будет сыгран следующим").arg(albumContextMenu.targetAlbum.title));
            }
        }

        MenuItem {
            text: qsTr("Добавить в очередь")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/queue.svg"
            onTriggered: {
                if (!albumContextMenu.targetAlbum) return;
                var tracks = albumModel.getTracksForAlbum(albumContextMenu.targetAlbum.id);
                for (var i = 0; i < tracks.length; ++i) {
                    player.addToQueue(tracks[i]);
                }
                root.showToastRequested(qsTr("Альбом «%1» добавлен в очередь").arg(albumContextMenu.targetAlbum.title));
            }
        }

        MenuItem {
            text: qsTr("Показать в Проводнике")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/folder.svg"
            onTriggered: {
                if (!albumContextMenu.targetAlbum) return;
                var tracks = albumModel.getTracksForAlbum(albumContextMenu.targetAlbum.id);
                if (tracks.length > 0 && tracks[0].filePath) {
                    player.showInExplorer(tracks[0].filePath);
                }
            }
        }

        MenuSeparator {
            contentItem: Rectangle {
                implicitHeight: 1
                color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
            }
        }

        MenuItem {
            text: qsTr("Удалить альбом...")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/delete.svg"
            onTriggered: {
                if (!albumContextMenu.targetAlbum) return;
                deleteAlbumConfirmDialog.albumToDelete = albumContextMenu.targetAlbum;
                deleteFromDiskSwitch.checked = false;
                deleteAlbumConfirmDialog.open();
            }
        }
    }

    // ================== ДИАЛОГ ПОДТВЕРЖДЕНИЯ УДАЛЕНИЯ АЛЬБОМА ==================
    Dialog {
        id: deleteAlbumConfirmDialog
        anchors.centerIn: parent
        modal: true
        dim: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property var albumToDelete: null

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.95; to: 1.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.95; duration: Theme.animFast; easing.type: Easing.OutCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.60)
            Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        }

        background: GlassSurface {
            implicitWidth: 420
            radius: Theme.radiusCard
            surfaceColor: Theme.surfaceContainerHighest
            elevationShadow: true
        }

        contentItem: ColumnLayout {
            spacing: 16

            RowLayout {
                spacing: 12
                Layout.fillWidth: true

                Icon {
                    name: "delete"
                    size: 26
                    color: Theme.error
                }

                Text {
                    text: qsTr("Удалить альбом?")
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.fontHeader
                    font.bold: true
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                }
            }

            Text {
                text: deleteAlbumConfirmDialog.albumToDelete
                    ? qsTr("Вы действительно хотите удалить альбом «%1»?\nИсполнитель: %2 • Треков: %3")
                        .arg(deleteAlbumConfirmDialog.albumToDelete.title)
                        .arg(deleteAlbumConfirmDialog.albumToDelete.artist || qsTr("Неизвестный исполнитель"))
                        .arg(deleteAlbumConfirmDialog.albumToDelete.trackCount || 0)
                    : ""
                font.pixelSize: Theme.fontBody
                color: Theme.textSecondary
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            // Переключатель физического удаления файлов
            RowLayout {
                spacing: 12
                Layout.fillWidth: true
                Layout.topMargin: 4

                ExpressiveSwitch {
                    id: deleteFromDiskSwitch
                    checked: false
                }

                Text {
                    text: qsTr("Также удалить аудиофайлы с диска (в Корзину)")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: deleteFromDiskSwitch.checked = !deleteFromDiskSwitch.checked
                    }
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 10
                Layout.topMargin: 8

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Отмена")
                    onClicked: deleteAlbumConfirmDialog.close()
                }

                ExpressiveButton {
                    variant: "filled"
                    text: qsTr("Удалить")
                    onClicked: {
                        var alb = deleteAlbumConfirmDialog.albumToDelete;
                        if (!alb) {
                            deleteAlbumConfirmDialog.close();
                            return;
                        }

                        // Если сейчас воспроизводится трек из этого альбома, останавливаем плеер
                        if (player.hasTrack) {
                            var curPath = player.currentFilePath;
                            var tracks = albumModel.getTracksForAlbum(alb.id);
                            for (var i = 0; i < tracks.length; ++i) {
                                if (tracks[i].filePath === curPath) {
                                    player.stop();
                                    break;
                                }
                            }
                        }

                        var currentY = (albumsGrid && albumsGrid.visible) ? albumsGrid.contentY : root.savedScrollY;
                        var ok = albumModel.deleteAlbum(alb.id, deleteFromDiskSwitch.checked);
                        if (ok) {
                            root.showToastRequested(qsTr("Альбом «%1» удалён").arg(alb.title));
                            if (root.selectedAlbumId === alb.id) {
                                root.backRequested();
                            } else {
                                Qt.callLater(() => {
                                    if (albumsGrid) {
                                        var maxY = Math.max(0, albumsGrid.contentHeight - albumsGrid.height);
                                        albumsGrid.contentY = Math.min(currentY, maxY);
                                    }
                                });
                            }
                        } else {
                            root.showToastRequested(qsTr("Не удалось удалить альбом «%1»").arg(alb.title));
                        }
                        deleteAlbumConfirmDialog.close();
                    }
                }
            }
        }
    }

    // ================== 1А: СЕТКА АЛЬБОМОВ (GRID VIEW) ==================
    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.pagePadding
        anchors.rightMargin: Theme.pagePadding
        anchors.topMargin: 24
        anchors.bottomMargin: 16
        spacing: 12
        visible: root.selectedAlbumId === -1

        SectionHeader {
            Layout.fillWidth: true
            title: qsTr("Альбомы")
            subtitle: {
                if (albumModel.coverFetchStatus.length > 0) {
                    return albumModel.coverFetchStatus;
                }
                return albumModel.filterText.length > 0
                    ? qsTr("Найдено: %1").arg(Theme.albums(albumModel.count))
                    : Theme.albums(albumModel.count) + qsTr(" в коллекции");
            }

            ExpressiveButton {
                variant: albumModel.isFetchingCovers ? "tonal" : "outlined"
                iconName: albumModel.isFetchingCovers ? "close" : "auto_awesome"
                text: albumModel.isFetchingCovers ? qsTr("Остановить") : qsTr("Найти обложки")
                tooltipText: qsTr("Автоматически найти и сохранить обложки высокого разрешения для альбомов без картинки")
                onClicked: albumModel.isFetchingCovers ? albumModel.cancelCoverFetch() : albumModel.fetchMissingCovers()
            }

            // Локальное поле быстрого поиска альбомов прямо на странице
            Rectangle {
                implicitWidth: 230
                implicitHeight: 36
                radius: Theme.radiusPill
                color: Theme.pillFill
                border.color: albumSearchField.activeFocus ? Theme.primary : Theme.glassBorderColor
                border.width: 1

                Behavior on border.color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 8
                    spacing: 6

                    AppIcon {
                        name: "search"
                        implicitWidth: 14
                        implicitHeight: 14
                        iconColor: Theme.textTertiary
                    }

                    TextInput {
                        id: albumSearchField
                        Layout.fillWidth: true
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontBody
                        clip: true
                        selectByMouse: true
                        text: albumModel.filterText
                        onTextChanged: {
                            if (albumModel.filterText !== text) {
                                albumModel.filterText = text;
                            }
                        }

                        Text {
                            anchors.fill: parent
                            text: qsTr("Поиск по альбомам...")
                            color: Theme.textTertiary
                            font.pixelSize: Theme.fontBody
                            visible: !albumSearchField.text && !albumSearchField.activeFocus
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                        }
                    }

                    IconButton {
                        visible: albumSearchField.text !== ""
                        implicitWidth: 22
                        implicitHeight: 22
                        iconName: "close"
                        iconSize: 14
                        tooltipText: qsTr("Очистить поиск")
                        onClicked: {
                            albumSearchField.text = "";
                            albumModel.filterText = "";
                        }
                    }
                }
            }
        }

        GridView {
            id: albumsGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: albumModel
            cellWidth: Math.floor(width / Math.max(2, Math.floor(width / 160)))
            cellHeight: cellWidth + 68
            clip: true
            cacheBuffer: 320
            reuseItems: true
            bottomMargin: Theme.bottomScrollMargin

            ScrollBar.vertical: ScrollBar { active: albumsGrid.moving || hovered }

            delegate: Item {
                width: albumsGrid.cellWidth
                height: albumsGrid.cellHeight

                AlbumCard {
                    anchors.fill: parent
                    anchors.margins: 6
                    title: model.title
                    artist: model.artist || qsTr("Неизвестный исполнитель")
                    coverUrl: model.coverUri || ""
                    year: model.year || 0
                    trackCount: model.trackCount || 0

                    onClicked: {
                        root.savedScrollY = albumsGrid.contentY;
                        root.openAlbumRequested(model.id, albumModel.get(index));
                    }

                    onPlayClicked: {
                        albumTrackModel.showAlbumTracks(model.id);
                        player.shuffle = false;
                        player.setQueue(albumTrackModel.getAllTracksAsList(), 0);
                    }

                    onMenuClicked: (sourceItem) => {
                        root.savedScrollY = albumsGrid.contentY;
                        albumContextMenu.openForAlbum(albumModel.get(index), sourceItem);
                    }

                    onContextMenuRequested: (mx, my) => {
                        root.savedScrollY = albumsGrid.contentY;
                        albumContextMenu.openForAlbum(albumModel.get(index), this, mx, my);
                    }
                }
            }

            EmptyState {
                visible: albumModel.count === 0
                iconName: "album"
                title: albumModel.filterText.length > 0 ? qsTr("Альбомы не найдены") : qsTr("Альбомы не найдены")
                subtitle: albumModel.filterText.length > 0
                    ? qsTr("По запросу «%1» ничего не найдено").arg(albumModel.filterText)
                    : qsTr("Добавьте папки с музыкой в настройках библиотеки")
                actionText: albumModel.filterText.length > 0 ? qsTr("Сбросить поиск") : ""
                onActionClicked: {
                    albumModel.filterText = "";
                }
            }
        }
    }

    // ================== 1Б: ДЕТАЛЬНЫЙ ПРОСМОТР АЛЬБОМА ==================
    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.pagePadding
        anchors.rightMargin: Theme.pagePadding
        anchors.topMargin: 24
        anchors.bottomMargin: 16
        spacing: 16
        visible: root.selectedAlbumId !== -1

        // Кнопка назад
        ExpressiveButton {
            variant: "text"
            iconName: "arrow_back"
            text: (root.returnSection === 2 && root.returnArtistData && root.returnArtistData.name)
                ? qsTr("Назад к %1").arg(root.returnArtistData.name)
                : (root.returnSection === 2
                    ? qsTr("Назад к исполнителю")
                    : (root.returnSection === 0 ? qsTr("Назад к поиску") : qsTr("Назад к альбомам")))
            onClicked: root.backRequested()
        }

        // Шапка альбома
        Card {
            Layout.fillWidth: true
            implicitHeight: 140
            level: "high"

            RowLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 18

                Rectangle {
                    Layout.preferredWidth: 108
                    Layout.preferredHeight: 108
                    radius: Theme.radiusLarge
                    color: Theme.pillFill

                    Icon {
                        anchors.centerIn: parent
                        name: "album"
                        size: 48
                        color: Theme.textTertiary
                        visible: !root.selectedAlbumData || !root.selectedAlbumData.coverUri
                    }

                    RoundedImage {
                        anchors.fill: parent
                        radius: Theme.radiusLarge
                        source: root.selectedAlbumData ? (root.selectedAlbumData.coverUri || "") : ""
                        sourceSize: Qt.size(280, 280)
                        visible: !!(root.selectedAlbumData && root.selectedAlbumData.coverUri)
                        fillMode: Image.PreserveAspectCrop
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    clip: true

                    Text {
                        text: root.selectedAlbumData ? root.selectedAlbumData.title : ""
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontHeader
                        font.bold: true
                        color: Theme.textPrimary
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        Layout.fillWidth: true
                    }

                    Text {
                        text: root.selectedAlbumData ? root.selectedAlbumData.artist : ""
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSubtitle
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        Layout.fillWidth: true
                    }

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        text: {
                            if (!root.selectedAlbumData) return "";
                            var yr = root.selectedAlbumData.year > 0 ? (root.selectedAlbumData.year + " год  •  ") : "";
                            return yr + Theme.tracks(albumTrackModel.count);
                        }
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textTertiary
                    }

                    RowLayout {
                        spacing: 8
                        Layout.topMargin: 4

                        ExpressiveButton {
                            variant: "filled"
                            iconName: "play_arrow"
                            text: qsTr("Играть альбом")
                            enabled: albumTrackModel.count > 0
                            onClicked: {
                                player.shuffle = false;
                                player.setQueue(albumTrackModel.getAllTracksAsList(), 0);
                            }
                        }

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "shuffle"
                            text: qsTr("Перемешать")
                            enabled: albumTrackModel.count > 0
                            onClicked: {
                                player.shuffle = true;
                                player.setQueue(albumTrackModel.getAllTracksAsList(), Math.floor(Math.random() * albumTrackModel.count));
                                player.play();
                            }
                        }

                        // Кнопка меню действий с альбомом
                        IconButton {
                            id: albumHeaderMenuBtn
                            variant: "tonal"
                            iconName: "more_horiz"
                            implicitWidth: 40
                            implicitHeight: 40
                            tooltipText: qsTr("Действия с альбомом")
                            onClicked: {
                                albumContextMenu.openForAlbum(root.selectedAlbumData, albumHeaderMenuBtn);
                            }
                        }
                    }
                }
            }
        }

        // Заголовок таблицы треков альбома в стиле Spotify (#, НАЗВАНИЕ, ДЛИТЕЛЬНОСТЬ)
        Rectangle {
            Layout.fillWidth: true
            height: 28
            color: "transparent"
            visible: albumTrackModel.count > 0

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

        // Список треков альбома
        ListView {
            id: albumTracksListView
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: albumTrackModel
            spacing: 2
            clip: true
            cacheBuffer: 320
            reuseItems: true
            bottomMargin: Theme.bottomScrollMargin

            ScrollBar.vertical: ScrollBar { active: albumTracksListView.moving || hovered }

            delegate: TrackRow {
                width: albumTracksListView.width - (albumTracksListView.ScrollBar.vertical.visible ? 12 : 0)
                trackData: albumTrackModel.get(index)
                trackIndex: model.trackNumber > 0 ? (model.trackNumber - 1) : index
                showAlbum: false
                isCurrentTrack: player.hasTrack && (player.currentFilePath === model.filePath)
                isPlaying: isCurrentTrack && player.isPlaying
                isLiked: model.rating === 1
                isDisliked: model.rating === -1

                onPlayClicked: {
                    player.setQueue(albumTrackModel.getAllTracksAsList(), index);
                }

                onLikeClicked: {
                    player.setTrackRating(model.filePath, isLiked ? 0 : 1);
                }

                onContextMenuRequested: (mx, my) => {
                    trackContextMenu.openForTrack(albumTrackModel.get(index), this, mx, my);
                }
            }

            EmptyState {
                visible: albumTrackModel.count === 0
                iconName: "music_note"
                title: albumTrackModel.filterText && albumTrackModel.filterText.length > 0
                    ? qsTr("Треки не найдены")
                    : qsTr("В этом альбоме нет треков")
                subtitle: albumTrackModel.filterText && albumTrackModel.filterText.length > 0
                    ? qsTr("По запросу «%1» ничего не найдено").arg(albumTrackModel.filterText)
                    : qsTr("Список треков пуст")
                actionText: albumTrackModel.filterText && albumTrackModel.filterText.length > 0 ? qsTr("Сбросить поиск") : ""
                onActionClicked: {
                    albumTrackModel.filterText = "";
                }
            }
        }
    }
}
