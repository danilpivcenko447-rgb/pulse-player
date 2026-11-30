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
    property bool isScanning: false

    signal showToastRequested(string message)
    signal openAlbumRequested(int albumId, var albumData)
    signal backRequested()
    signal rescanRequested()

    property int selectedAlbumId: -1
    property var selectedAlbumData: null
    property real savedScrollY: 0
    property int returnSection: -1
    property int returnArtistId: -1
    property var returnArtistData: null
    readonly property bool showingDetail: root.selectedAlbumId !== -1

    // Состояние hero-анимации обложки (фокус и перелёт как при открытии/закрытии «Сейчас играет»)
    property int heroAlbumId: -1
    property string heroCoverUrl: ""
    property bool heroCaptureReady: false
    property bool openedExternally: false
    property rect originCoverRect: Qt.rect(Math.max(40, width * 0.5 - 88), Math.max(80, height * 0.42 - 88), 176, 176)
    property rect targetCoverRect: getEstimatedTargetRect()

    property bool animateTransition: true
    property real transitionProgress: showingDetail ? 1.0 : 0.0
    Behavior on transitionProgress {
        enabled: root.animateTransition
        NumberAnimation {
            duration: root.showingDetail ? Theme.duration(400) : Theme.duration(340)
            easing.type: Easing.InOutCubic
        }
    }

    function getEstimatedTargetRect() {
        var backH = (typeof albumBackBtn !== "undefined" && albumBackBtn && albumBackBtn.height > 0) ? albumBackBtn.height : Theme.buttonHeight;
        var cardH = (typeof albumHeaderCard !== "undefined" && albumHeaderCard && albumHeaderCard.height > 0) ? albumHeaderCard.height : 152;
        var topInCard = Math.max(16, (cardH - 108) * 0.5);
        return Qt.rect(Theme.pagePadding + 16, 24 + backH + 16 + topInCard, 108, 108);
    }

    function updateTargetCoverRect() {
        if (typeof albumHeaderCoverBox !== "undefined" && albumHeaderCoverBox && albumHeaderCoverBox.width > 10 && albumHeaderCoverBox.height > 10) {
            var p = albumHeaderCoverBox.mapToItem(root, 0, 0);
            var curOffsetY = (typeof albumDetailTranslate !== "undefined" && albumDetailTranslate) ? albumDetailTranslate.y : 0;
            if (p.x >= 0 && p.y - curOffsetY >= 0) {
                targetCoverRect = Qt.rect(p.x, p.y - curOffsetY, albumHeaderCoverBox.width, albumHeaderCoverBox.height);
                return;
            }
        }
        targetCoverRect = getEstimatedTargetRect();
    }

    function findVisibleCardCoverRect(albumId, scrollIfOffscreen) {
        if (!albumsGrid || albumId <= 0) return null;
        var idx = (albumModel && albumModel.indexOfId) ? albumModel.indexOfId(albumId) : -1;
        if (idx < 0) return null;

        var viewW = albumsGrid.width > 0 ? albumsGrid.width : Math.max(200, root.width - Theme.pagePadding * 2);
        var viewH = albumsGrid.height > 0 ? albumsGrid.height : Math.max(200, root.height - 160);
        var cellW = albumsGrid.cellWidth > 0 ? albumsGrid.cellWidth : Math.floor(viewW / Math.max(2, Math.floor(viewW / 160)));
        var cellH = albumsGrid.cellHeight > 0 ? albumsGrid.cellHeight : (cellW + 68);
        var cols = Math.max(1, Math.floor(viewW / cellW));
        var col = idx % cols;
        var row = Math.floor(idx / cols);
        var cellTop = row * cellH;
        var cellBottom = cellTop + cellH;

        // Если карточка за пределами видимой области при возврате, прокручиваем сетку к ней до расчёта геометрии
        if (scrollIfOffscreen && (cellBottom < albumsGrid.contentY + 12 || cellTop > albumsGrid.contentY + viewH - 12)) {
            albumsGrid.positionViewAtIndex(idx, GridView.Center);
            root.savedScrollY = albumsGrid.contentY;
        }

        var gp = albumsGrid.mapToItem(root, 0, 0);
        if (gp.y <= 0) {
            gp = Qt.point(Theme.pagePadding, albumsGrid.y > 0 ? (24 + albumsGrid.y) : 92);
        }

        // Не проверяем wrapper.visible, т.к. во время детального просмотра сам albumsGridView скрыт
        var item = albumsGrid.itemAtIndex ? albumsGrid.itemAtIndex(idx) : null;
        if (item && item.cardRef) {
            var liveRect = item.cardRef.getCoverGlobalRect(root);
            if (liveRect.width > 10 && liveRect.height > 10 &&
                liveRect.y + liveRect.height >= gp.y - 24 && liveRect.y <= gp.y + viewH + 24) {
                return liveRect;
            }
        }

        // Математический расчёт позиции обложки в сетке, если делегат не инстанцирован
        var coverSize = Math.max(40, cellW - 36);
        var cx = gp.x + col * cellW + 18;
        var cy = gp.y + cellTop - albumsGrid.contentY + 18;
        if (cy + coverSize >= gp.y - 24 && cy <= gp.y + viewH + 24) {
            return Qt.rect(cx, cy, coverSize, coverSize);
        }
        return null;
    }

    function prepareHeroFromCard(albumId, coverUri, cardItem) {
        heroAlbumId = albumId;
        heroCoverUrl = coverUri || "";
        if (cardItem && typeof cardItem.getCoverGlobalRect === "function") {
            originCoverRect = cardItem.getCoverGlobalRect(root);
            heroCaptureReady = true;
        }
    }

    function prepareHeroFromRect(albumId, coverUri, rect) {
        heroAlbumId = albumId;
        heroCoverUrl = coverUri || "";
        if (rect && rect.width > 0 && rect.height > 0) {
            originCoverRect = rect;
            heroCaptureReady = true;
        }
    }

    onTransitionProgressChanged: {
        if (showingDetail && transitionProgress > 0.005 && transitionProgress < 0.995) {
            updateTargetCoverRect();
        }
        if (transitionProgress <= 0.001 && !showingDetail) {
            heroAlbumId = -1;
            heroCoverUrl = "";
            heroCaptureReady = false;
            openedExternally = false;
            selectedAlbumData = null;
            returnSection = -1;
            returnArtistId = -1;
            returnArtistData = null;
        }
    }
    onWidthChanged: if (showingDetail) Qt.callLater(updateTargetCoverRect)
    onHeightChanged: if (showingDetail) Qt.callLater(updateTargetCoverRect)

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
        var isExternal = (fromSection !== undefined && fromSection !== -1 && fromSection !== 1);
        var shouldSnapImmediate = (!root.visible || root.opacity < 0.5) && !heroCaptureReady;
        selectedAlbumData = albumData || (albumModel.getById ? albumModel.getById(albumId) : null);
        if (!heroCaptureReady) {
            heroAlbumId = albumId;
            heroCoverUrl = (selectedAlbumData && selectedAlbumData.coverUri) ? selectedAlbumData.coverUri : "";
            var foundRect = findVisibleCardCoverRect(albumId, false);
            originCoverRect = foundRect ? foundRect : Qt.rect(Math.max(40, width * 0.5 - 88), Math.max(80, height * 0.42 - 88), 176, 176);
        } else if (!heroCoverUrl && selectedAlbumData && selectedAlbumData.coverUri) {
            heroCoverUrl = selectedAlbumData.coverUri;
        }
        openedExternally = isExternal;
        heroCaptureReady = false;
        if (shouldSnapImmediate) {
            animateTransition = false;
            selectedAlbumId = albumId;
            animateTransition = true;
        } else {
            selectedAlbumId = albumId;
        }
        returnSection = (fromSection !== undefined) ? fromSection : -1;
        returnArtistId = (fromArtistId !== undefined) ? fromArtistId : -1;
        returnArtistData = (fromArtistData !== undefined) ? fromArtistData : null;
        albumTrackModel.showAlbumTracks(albumId);
        if (albumTracksListView) albumTracksListView.contentY = 0;
        updateTargetCoverRect();
        Qt.callLater(updateTargetCoverRect);
    }

    function resetSelectionDirect() {
        var closingId = selectedAlbumId;
        var isPageVisible = root.visible && root.opacity > 0.05;
        if (albumsGrid && root.savedScrollY >= 0 && albumsGrid.contentHeight > 0) {
            var maxSyncY = Math.max(0, albumsGrid.contentHeight - albumsGrid.height);
            albumsGrid.contentY = Math.min(root.savedScrollY, maxSyncY);
        }
        updateTargetCoverRect();
        var liveRect = findVisibleCardCoverRect(closingId, isPageVisible);
        if (liveRect) {
            originCoverRect = liveRect;
        }
        // Если сама страница раздела сейчас скрыта, сбрасываем мгновенно без застрявшей анимации
        if (!isPageVisible) {
            animateTransition = false;
            selectedAlbumId = -1;
            animateTransition = true;
            heroAlbumId = -1;
            heroCoverUrl = "";
            heroCaptureReady = false;
            openedExternally = false;
            selectedAlbumData = null;
            returnSection = -1;
            returnArtistId = -1;
            returnArtistData = null;
        } else {
            openedExternally = false;
            selectedAlbumId = -1;
        }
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
        id: albumsGridView
        anchors.fill: parent
        anchors.leftMargin: Theme.pagePadding
        anchors.rightMargin: Theme.pagePadding
        anchors.topMargin: 24
        anchors.bottomMargin: 16
        spacing: 12
        visible: opacity > 0.005
        // При открытии альбома со страницы автора или поиска не показываем сетку всех альбомов
        opacity: root.openedExternally ? 0.0 : Math.max(0.0, Math.min(1.0, 1.0 - root.transitionProgress / 0.25))
        enabled: !root.showingDetail && root.transitionProgress < 0.05
        z: root.showingDetail ? 1 : 2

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
                variant: "tonal"
                iconName: "refresh"
                text: root.isScanning ? qsTr("Сканирование...") : qsTr("Пересканировать")
                tooltipText: qsTr("Пересканировать добавленные папки с музыкой")
                enabled: !root.isScanning
                onClicked: root.rescanRequested()
            }

            ExpressiveButton {
                variant: albumModel.isFetchingCovers ? "tonal" : "outlined"
                iconName: albumModel.isFetchingCovers ? "close" : "auto_awesome"
                text: albumModel.isFetchingCovers ? qsTr("Остановить") : qsTr("Найти обложки")
                tooltipText: qsTr("Автоматически найти и сохранить обложки высокого разрешения для альбомов без картинки")
                onClicked: albumModel.isFetchingCovers ? albumModel.cancelCoverFetch() : albumModel.fetchMissingCovers()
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
                property int itemAlbumId: model.id
                property alias cardRef: albumCardItem

                AlbumCard {
                    id: albumCardItem
                    anchors.fill: parent
                    anchors.margins: 6
                    title: model.title
                    artist: model.artist || qsTr("Неизвестный исполнитель")
                    coverUrl: model.coverUri || ""
                    year: model.year || 0
                    trackCount: model.trackCount || 0
                    coverHidden: (root.transitionProgress > 0.001 && root.transitionProgress < 0.999) && root.heroAlbumId === model.id

                    onClicked: {
                        root.savedScrollY = albumsGrid.contentY;
                        root.prepareHeroFromCard(model.id, model.coverUri || "", albumCardItem);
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
        id: albumDetailView
        anchors.fill: parent
        anchors.leftMargin: Theme.pagePadding
        anchors.rightMargin: Theme.pagePadding
        anchors.topMargin: 24
        anchors.bottomMargin: 16
        spacing: 16
        visible: (root.showingDetail || root.transitionProgress > 0.30) && opacity > 0.005
        opacity: Math.max(0.0, Math.min(1.0, (root.transitionProgress - 0.30) / 0.70))
        enabled: root.showingDetail
        z: root.showingDetail ? 2 : 1
        transform: Translate {
            id: albumDetailTranslate
            // Сдвиг завершается к 80% анимации, чтобы обложка садилась на неподвижную шапку без рывка в конце
            y: Math.max(0.0, 1.0 - Math.min(1.0, root.transitionProgress / 0.80)) * 16
        }

        // Кнопка назад
        ExpressiveButton {
            id: albumBackBtn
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
            id: albumHeaderCard
            Layout.fillWidth: true
            // Высота по содержимому с симметричными отступами 16px сверху и снизу
            implicitHeight: Math.max(144, albumHeaderRow.implicitHeight + 32)
            Layout.preferredHeight: implicitHeight
            level: "high"

            RowLayout {
                id: albumHeaderRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 18

                Rectangle {
                    id: albumHeaderCoverBox
                    Layout.preferredWidth: 108
                    Layout.preferredHeight: 108
                    Layout.alignment: Qt.AlignVCenter
                    radius: Theme.radiusLarge
                    color: Theme.liquidGlass ? Theme.glassCardFill : Theme.pillFill
                    border.width: 0
                    opacity: root.transitionProgress >= 0.995 ? 1.0 : 0.0
                    onXChanged: root.updateTargetCoverRect()
                    onYChanged: root.updateTargetCoverRect()
                    onWidthChanged: root.updateTargetCoverRect()
                    onHeightChanged: root.updateTargetCoverRect()

                    RoundedImage {
                        id: albumHeaderImg
                        anchors.fill: parent
                        radius: Theme.radiusLarge
                        source: root.selectedAlbumData ? (root.selectedAlbumData.coverUri || "") : ""
                        sourceSize: Qt.size(280, 280)
                        visible: hasValidImage
                        fillMode: Image.PreserveAspectCrop
                    }

                    Icon {
                        anchors.centerIn: parent
                        name: "album"
                        size: 48
                        color: Theme.glassTextMuted
                        visible: !albumHeaderImg.hasValidImage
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

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "delete"
                            text: qsTr("Удалить альбом")
                            tooltipText: qsTr("Удалить альбом из медиатеки или с диска")
                            enabled: root.selectedAlbumData !== null
                            onClicked: {
                                deleteAlbumConfirmDialog.albumToDelete = root.selectedAlbumData;
                                deleteFromDiskSwitch.checked = false;
                                deleteAlbumConfirmDialog.open();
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

    HeroCoverOverlay {
        progress: root.transitionProgress
        originRect: root.originCoverRect
        targetRect: root.targetCoverRect
        coverSource: root.heroCoverUrl || (root.selectedAlbumData ? (root.selectedAlbumData.coverUri || "") : "")
        fallbackIcon: "album"
    }
}
