import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var artistModel
    required property var artistTrackModel
    required property var artistImageManager
    required property var trackContextMenu
    property var artistAlbumModel: null
    property var artistBioManager: null

    signal openAlbumRequested(int albumId, var albumData, var heroRect)
    signal openArtistRequested(int artistId, var artistData)
    signal openAlbumInSpotifyRequested(string albumTitle, string artistName, string coverUrl, var deezerAlbumId)
    signal backRequested()
    signal showToastRequested(string message)
    signal artistTabChangedByUser(string tab)

    property int selectedArtistId: -1
    property var selectedArtistData: null
    property real savedScrollY: 0
    property string artistDetailTab: "albums"
    readonly property bool showingDetail: root.selectedArtistId !== -1

    // Состояние hero-анимации фото исполнителя при входе/выходе (как в «Сейчас играет»)
    property int heroArtistId: -1
    property string heroPhotoUrl: ""
    property bool heroCaptureReady: false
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
        var backH = (typeof artistBackBtn !== "undefined" && artistBackBtn && artistBackBtn.height > 0) ? artistBackBtn.height : Theme.buttonHeight;
        var cardH = (typeof artistHeaderCard !== "undefined" && artistHeaderCard && artistHeaderCard.height > 0) ? artistHeaderCard.height : 148;
        var topInCard = Math.max(16, (cardH - 96) * 0.5);
        return Qt.rect(Theme.pagePadding + 16, 24 + backH + 16 + topInCard, 96, 96);
    }

    function updateTargetCoverRect() {
        if (typeof artistHeaderCoverBox !== "undefined" && artistHeaderCoverBox && artistHeaderCoverBox.width > 10 && artistHeaderCoverBox.height > 10) {
            var p = artistHeaderCoverBox.mapToItem(root, 0, 0);
            var curOffsetY = (typeof artistDetailTranslate !== "undefined" && artistDetailTranslate) ? artistDetailTranslate.y : 0;
            if (p.x >= 0 && p.y - curOffsetY >= 0) {
                targetCoverRect = Qt.rect(p.x, p.y - curOffsetY, artistHeaderCoverBox.width, artistHeaderCoverBox.height);
                return;
            }
        }
        targetCoverRect = getEstimatedTargetRect();
    }

    function findVisibleCardCoverRect(artistId, scrollIfOffscreen) {
        if (!artistsGrid || artistId <= 0) return null;
        var idx = (artistModel && artistModel.indexOfId) ? artistModel.indexOfId(artistId) : -1;
        if (idx < 0) return null;

        var viewW = artistsGrid.width > 0 ? artistsGrid.width : Math.max(200, root.width - Theme.pagePadding * 2);
        var viewH = artistsGrid.height > 0 ? artistsGrid.height : Math.max(200, root.height - 160);
        var cellW = artistsGrid.cellWidth > 0 ? artistsGrid.cellWidth : Math.floor(viewW / Math.max(2, Math.floor(viewW / 150)));
        var cellH = artistsGrid.cellHeight > 0 ? artistsGrid.cellHeight : (cellW + 56);
        var cols = Math.max(1, Math.floor(viewW / cellW));
        var col = idx % cols;
        var row = Math.floor(idx / cols);
        var cellTop = row * cellH;
        var cellBottom = cellTop + cellH;

        // Если карточка за пределами видимой области при возврате на экран, прокручиваем к ней до расчёта геометрии
        if (scrollIfOffscreen && (cellBottom < artistsGrid.contentY + 12 || cellTop > artistsGrid.contentY + viewH - 12)) {
            artistsGrid.positionViewAtIndex(idx, GridView.Center);
            root.savedScrollY = artistsGrid.contentY;
        }

        var gp = artistsGrid.mapToItem(root, 0, 0);
        if (gp.y <= 0) {
            gp = Qt.point(Theme.pagePadding, artistsGrid.y > 0 ? (24 + artistsGrid.y) : 92);
        }

        // Не проверяем wrapper.visible, т.к. во время детального просмотра сам artistsGridView скрыт (visible: false)
        var item = artistsGrid.itemAtIndex ? artistsGrid.itemAtIndex(idx) : null;
        if (item && item.cardRef) {
            var liveRect = item.cardRef.getCoverGlobalRect(root);
            if (liveRect.width > 10 && liveRect.height > 10 &&
                liveRect.y + liveRect.height >= gp.y - 24 && liveRect.y <= gp.y + viewH + 24) {
                return liveRect;
            }
        }

        // Точный расчёт прямоугольника обложки по индексу в сетке, если делегат ещё не инстанцирован или в пуле
        var coverSize = Math.max(40, cellW - 36);
        var cx = gp.x + col * cellW + 18;
        var cy = gp.y + cellTop - artistsGrid.contentY + 18;
        if (cy + coverSize >= gp.y - 24 && cy <= gp.y + viewH + 24) {
            return Qt.rect(cx, cy, coverSize, coverSize);
        }
        return null;
    }

    function findArtistAlbumCoverRect(albumId) {
        if (!artistAlbumsGrid || !artistAlbumsGrid.contentItem || albumId <= 0) return Qt.rect(0, 0, 0, 0);
        var kids = artistAlbumsGrid.contentItem.children;
        for (var i = 0; i < kids.length; ++i) {
            var w = kids[i];
            if (w && w.itemAlbumId === albumId && w.cardRef) {
                return w.cardRef.getCoverGlobalRect(root);
            }
        }
        return Qt.rect(0, 0, 0, 0);
    }

    function prepareHeroFromCard(artistId, photoUri, cardItem) {
        heroArtistId = artistId;
        heroPhotoUrl = photoUri || "";
        if (cardItem && typeof cardItem.getCoverGlobalRect === "function") {
            originCoverRect = cardItem.getCoverGlobalRect(root);
            heroCaptureReady = true;
        }
    }

    onTransitionProgressChanged: {
        if (showingDetail && transitionProgress > 0.005 && transitionProgress < 0.995) {
            updateTargetCoverRect();
        }
        if (transitionProgress <= 0.001 && !showingDetail) {
            heroArtistId = -1;
            heroPhotoUrl = "";
            heroCaptureReady = false;
            selectedArtistData = null;
            artistDetailTab = "albums";
            if (artistBioManager) artistBioManager.clear();
        }
    }
    onWidthChanged: if (showingDetail) Qt.callLater(updateTargetCoverRect)
    onHeightChanged: if (showingDetail) Qt.callLater(updateTargetCoverRect)
    onArtistDetailTabChanged: {
        if (root.selectedArtistId !== -1) {
            root.artistTabChangedByUser(root.artistDetailTab);
        }
    }

    function hasOpenPopup() {
        return albumContextMenu.opened;
    }

    function closeTopPopup() {
        if (albumContextMenu.opened) { albumContextMenu.close(); return true; }
        return false;
    }

    function currentScrollY() {
        if (root.selectedArtistId === -1) {
            return artistsGrid ? artistsGrid.contentY : 0;
        }
        if (root.artistDetailTab === "tracks" && artistTracksListView) return artistTracksListView.contentY;
        if (root.artistDetailTab === "discography" && artistDiscographyGrid) return artistDiscographyGrid.contentY;
        if (root.artistDetailTab === "bio" && artistBioFlickable) return artistBioFlickable.contentY;
        return artistAlbumsGrid ? artistAlbumsGrid.contentY : 0;
    }

    function setScrollY(y) {
        if (root.selectedArtistId === -1) {
            root.savedScrollY = y;
            if (artistsGrid) {
                var maxGridY = Math.max(0, artistsGrid.contentHeight - artistsGrid.height);
                artistsGrid.contentY = Math.min(y, maxGridY);
            }
            return;
        }
        if (root.artistDetailTab === "tracks" && artistTracksListView) {
            var maxTY = Math.max(0, artistTracksListView.contentHeight - artistTracksListView.height);
            artistTracksListView.contentY = Math.min(y, maxTY);
        } else if (root.artistDetailTab === "discography" && artistDiscographyGrid) {
            var maxDY = Math.max(0, artistDiscographyGrid.contentHeight - artistDiscographyGrid.height);
            artistDiscographyGrid.contentY = Math.min(y, maxDY);
        } else if (root.artistDetailTab === "bio" && artistBioFlickable) {
            var maxBY = Math.max(0, artistBioFlickable.contentHeight - artistBioFlickable.height);
            artistBioFlickable.contentY = Math.min(y, maxBY);
        } else if (artistAlbumsGrid) {
            var maxAY = Math.max(0, artistAlbumsGrid.contentHeight - artistAlbumsGrid.height);
            artistAlbumsGrid.contentY = Math.min(y, maxAY);
        }
    }

    readonly property bool isOnlineOnlyArtist: !!(selectedArtistData && selectedArtistData.isOnlineOnly) || (selectedArtistId < -1)

    onSelectedArtistIdChanged: {
        if (selectedArtistId !== -1) {
            if (artistTrackModel) {
                if (selectedArtistId > 0) {
                    artistTrackModel.showArtistTracks(selectedArtistId);
                } else {
                    artistTrackModel.showArtistTracks(-1);
                }
            }
            if (artistAlbumModel) {
                if (selectedArtistId > 0) {
                    artistAlbumModel.showArtistAlbums(selectedArtistId);
                } else {
                    artistAlbumModel.showArtistAlbums(-1);
                }
            }
            if (artistBioManager) {
                var aName = (selectedArtistData && selectedArtistData.name) ? selectedArtistData.name : "";
                artistBioManager.fetchArtistBio(selectedArtistId, aName);
            }
        }
    }

    function openArtistById(artistId, artistData, tabOverride) {
        if (root.selectedArtistId === -1 && artistsGrid) {
            root.savedScrollY = artistsGrid.contentY;
        }
        var shouldSnapImmediate = (!root.visible || root.opacity < 0.5) && !heroCaptureReady;
        var isOnline = (artistData && artistData.isOnlineOnly) || (artistId < -1);
        var targetTab = tabOverride ? tabOverride : (isOnline ? "discography" : "albums");
        selectedArtistData = artistData || (artistId > 0 && artistModel.getArtistById ? artistModel.getArtistById(artistId) : null);
        if (!heroCaptureReady) {
            heroArtistId = artistId;
            heroPhotoUrl = (selectedArtistData && selectedArtistData.coverUri) ? selectedArtistData.coverUri : "";
            var foundRect = findVisibleCardCoverRect(artistId, false);
            originCoverRect = foundRect ? foundRect : Qt.rect(Math.max(40, width * 0.5 - 88), Math.max(80, height * 0.42 - 88), 176, 176);
        } else if (!heroPhotoUrl && selectedArtistData && selectedArtistData.coverUri) {
            heroPhotoUrl = selectedArtistData.coverUri;
        }
        heroCaptureReady = false;
        if (selectedArtistId === artistId) {
            // Если этот артист уже был открыт, явно перезагружаем треки и альбомы
            if (artistTrackModel) {
                if (artistId > 0) artistTrackModel.showArtistTracks(artistId);
                else artistTrackModel.showArtistTracks(-1);
            }
            if (artistAlbumModel) {
                if (artistId > 0) artistAlbumModel.showArtistAlbums(artistId);
                else artistAlbumModel.showArtistAlbums(-1);
            }
            if (artistBioManager) {
                var aName2 = (selectedArtistData && selectedArtistData.name) ? selectedArtistData.name : "";
                artistBioManager.fetchArtistBio(artistId, aName2);
            }
        } else if (shouldSnapImmediate) {
            animateTransition = false;
            selectedArtistId = artistId;
            animateTransition = true;
        } else {
            selectedArtistId = artistId;
        }
        artistDetailTab = targetTab;
        updateTargetCoverRect();
        Qt.callLater(updateTargetCoverRect);
    }

    function openArtistByName(name, extraData) {
        if (!name || name.trim().length === 0) return;
        var cleanName = name.trim();
        var localArtist = artistModel ? artistModel.getArtistByName(cleanName) : null;
        if (localArtist && localArtist.id !== undefined && localArtist.id > 0) {
            root.openArtistRequested(localArtist.id, localArtist);
            return;
        }
        // Онлайн-артист из каталога (отсутствует в локальной библиотеке треков)
        var dId = (extraData && extraData.deezerId) ? Number(extraData.deezerId) : 0;
        var synthId = dId > 0 ? -Math.min(2000000000, dId) : -(Math.floor(Math.random() * 800000) + 100000);
        var virtualData = {
            id: synthId,
            name: cleanName,
            coverUri: (extraData && extraData.coverUri) ? extraData.coverUri : "",
            isOnlineOnly: true,
            trackCount: 0,
            albumCount: 0
        };
        root.openArtistRequested(synthId, virtualData);
    }

    function resetSelectionDirect() {
        var closingId = selectedArtistId;
        var isPageVisible = root.visible && root.opacity > 0.05;
        if (artistsGrid && root.savedScrollY >= 0) {
            var maxSyncY = Math.max(0, artistsGrid.contentHeight - artistsGrid.height);
            if (artistsGrid.contentHeight > 0) {
                artistsGrid.contentY = Math.min(root.savedScrollY, maxSyncY);
            }
        }
        updateTargetCoverRect();
        var liveRect = findVisibleCardCoverRect(closingId, isPageVisible);
        if (liveRect) {
            originCoverRect = liveRect;
        }
        // Если страница раздела скрыта, сбрасываем сразу без остаточной анимации
        if (!isPageVisible) {
            animateTransition = false;
            selectedArtistId = -1;
            animateTransition = true;
            heroArtistId = -1;
            heroPhotoUrl = "";
            heroCaptureReady = false;
            selectedArtistData = null;
            artistDetailTab = "albums";
            if (artistBioManager) artistBioManager.clear();
        } else {
            selectedArtistId = -1;
        }
        Qt.callLater(() => {
            if (artistsGrid && root.savedScrollY > 0) {
                var maxY = Math.max(0, artistsGrid.contentHeight - artistsGrid.height);
                artistsGrid.contentY = Math.min(root.savedScrollY, maxY);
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
                if (!albumContextMenu.targetAlbum || !artistAlbumModel) return;
                var tracks = artistAlbumModel.getTracksForAlbum(albumContextMenu.targetAlbum.id);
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
                if (!albumContextMenu.targetAlbum || !artistAlbumModel) return;
                var tracks = artistAlbumModel.getTracksForAlbum(albumContextMenu.targetAlbum.id);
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
                if (!albumContextMenu.targetAlbum || !root.artistAlbumModel) return;
                var tracks = root.artistAlbumModel.getTracksForAlbum(albumContextMenu.targetAlbum.id);
                for (var i = 0; i < tracks.length; ++i) {
                    root.player.addToQueue(tracks[i]);
                }
                root.showToastRequested(qsTr("Альбом «%1» добавлен в очередь").arg(albumContextMenu.targetAlbum.title));
            }
        }

        MenuItem {
            text: qsTr("Открыть альбом")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/album.svg"
            onTriggered: {
                if (!albumContextMenu.targetAlbum) return;
                root.openAlbumRequested(
                    albumContextMenu.targetAlbum.id,
                    albumContextMenu.targetAlbum,
                    root.findArtistAlbumCoverRect(albumContextMenu.targetAlbum.id)
                );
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
                deleteArtistAlbumDialog.albumToDelete = albumContextMenu.targetAlbum;
                deleteArtistAlbumDiskSwitch.checked = false;
                deleteArtistAlbumDialog.open();
            }
        }
    }

    // Диалог подтверждения удаления альбома со страницы артиста
    Popup {
        id: deleteArtistAlbumDialog
        anchors.centerIn: parent
        modal: true
        dim: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property var albumToDelete: null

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
                text: deleteArtistAlbumDialog.albumToDelete
                    ? qsTr("Вы действительно хотите удалить альбом «%1»?\nТреков: %2")
                        .arg(deleteArtistAlbumDialog.albumToDelete.title)
                        .arg(deleteArtistAlbumDialog.albumToDelete.trackCount || 0)
                    : ""
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                color: Theme.textSecondary
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ExpressiveSwitch {
                    id: deleteArtistAlbumDiskSwitch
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
                        onClicked: deleteArtistAlbumDiskSwitch.checked = !deleteArtistAlbumDiskSwitch.checked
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
                    onClicked: deleteArtistAlbumDialog.close()
                }

                ExpressiveButton {
                    variant: "filled"
                    text: qsTr("Удалить")
                    onClicked: {
                        var alb = deleteArtistAlbumDialog.albumToDelete;
                        if (!alb) {
                            deleteArtistAlbumDialog.close();
                            return;
                        }
                        if (root.player && root.player.hasTrack) {
                            var curPath = root.player.currentFilePath;
                            var tracks = artistAlbumModel.getTracksForAlbum(alb.id);
                            for (var i = 0; i < tracks.length; ++i) {
                                if (tracks[i].filePath === curPath) {
                                    root.player.stop();
                                    break;
                                }
                            }
                        }
                        var ok = artistAlbumModel.deleteAlbum(alb.id, deleteArtistAlbumDiskSwitch.checked);
                        if (ok) {
                            root.showToastRequested(qsTr("Альбом «%1» удалён").arg(alb.title));
                            if (artistTrackModel) artistTrackModel.reload();
                        } else {
                            root.showToastRequested(qsTr("Не удалось удалить альбом «%1»").arg(alb.title));
                        }
                        deleteArtistAlbumDialog.close();
                    }
                }
            }
        }
    }

    // 2А: Список исполнителей
    ColumnLayout {
        id: artistsGridView
        anchors.fill: parent
        anchors.leftMargin: Theme.pagePadding
        anchors.rightMargin: Theme.pagePadding
        anchors.topMargin: 24
        anchors.bottomMargin: 16
        spacing: 12
        visible: opacity > 0.005
        // Сетка полностью исчезает к 0.25 до появления детали (0.30..1.0), исключая наложение двух слоёв
        opacity: Math.max(0.0, Math.min(1.0, 1.0 - root.transitionProgress / 0.25))
        enabled: !root.showingDetail && root.transitionProgress < 0.05
        z: root.showingDetail ? 1 : 2

        SectionHeader {
            Layout.fillWidth: true
            title: qsTr("Исполнители")
            subtitle: artistImageManager.isFetching
                ? qsTr("• Загрузка фото (%1 в очереди)...").arg(artistImageManager.queueCount)
                : Theme.artists(artistModel.count) + qsTr(" в библиотеке")

            ExpressiveButton {
                variant: "tonal"
                iconName: "refresh"
                text: qsTr("Обновить фото")
                visible: artistModel.count > 0
                onClicked: artistImageManager.fetchPhotosForAllArtists()
            }
        }

        GridView {
            id: artistsGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: artistModel
            cellWidth: Math.floor(width / Math.max(2, Math.floor(width / 150)))
            cellHeight: cellWidth + 56
            clip: true
            cacheBuffer: 320
            reuseItems: true
            bottomMargin: Theme.bottomScrollMargin

            ScrollBar.vertical: ScrollBar { active: artistsGrid.moving || hovered }

            delegate: Item {
                width: artistsGrid.cellWidth
                height: artistsGrid.cellHeight
                property int itemArtistId: model.id
                property alias cardRef: artistCardItem

                ArtistCard {
                    id: artistCardItem
                    anchors.fill: parent
                    anchors.margins: 6
                    name: model.name
                    photoUrl: model.coverUri || ""
                    trackCount: model.trackCount || 0
                    albumCount: model.albumCount || 0
                    coverHidden: (root.transitionProgress > 0.001 && root.transitionProgress < 0.999) && root.heroArtistId === model.id

                    onClicked: {
                        root.savedScrollY = artistsGrid.contentY;
                        root.prepareHeroFromCard(model.id, model.coverUri || "", artistCardItem);
                        root.openArtistRequested(model.id, artistModel.get(index));
                        if (!model.hasPhoto) {
                            artistImageManager.fetchPhotoForArtist(model.id, model.name);
                        }
                    }

                    onPlayClicked: {
                        artistTrackModel.showArtistTracks(model.id);
                        player.shuffle = false;
                        player.setQueue(artistTrackModel.getAllTracksAsList(), 0);
                    }
                }
            }

            EmptyState {
                visible: artistModel.count === 0
                iconName: "person"
                title: artistModel.filterText.length > 0 ? qsTr("Исполнители не найдены") : qsTr("Исполнители не найдены")
                subtitle: artistModel.filterText.length > 0
                    ? qsTr("По запросу «%1» ничего не найдено").arg(artistModel.filterText)
                    : qsTr("Добавьте папки с музыкой в настройках библиотеки")
                actionText: artistModel.filterText.length > 0 ? qsTr("Сбросить поиск") : ""
                onActionClicked: { artistModel.filterText = ""; }
            }
        }
    }

    // 2Б: Детальная страница исполнителя
    ColumnLayout {
        id: artistDetailView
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
            id: artistDetailTranslate
            // Сдвиг завершается к 80% анимации, чтобы фото садилось на неподвижную шапку без рывка в конце
            y: Math.max(0.0, 1.0 - Math.min(1.0, root.transitionProgress / 0.80)) * 16
        }

        ExpressiveButton {
            id: artistBackBtn
            variant: "text"
            iconName: "arrow_back"
            text: qsTr("Назад к исполнителям")
            onClicked: root.backRequested()
        }

        Card {
            id: artistHeaderCard
            Layout.fillWidth: true
            implicitHeight: Math.max(148, artistHeaderRow.implicitHeight + 32)
            Layout.preferredHeight: implicitHeight
            level: "high"

            RowLayout {
                id: artistHeaderRow
                anchors.fill: parent
                anchors.margins: 16
                spacing: 18

                Rectangle {
                    id: artistHeaderCoverBox
                    Layout.preferredWidth: 96
                    Layout.preferredHeight: 96
                    radius: Theme.radiusLarge
                    color: Theme.liquidGlass ? Theme.glassCardFill : Theme.pillFill
                    border.width: 0
                    opacity: root.transitionProgress >= 0.995 ? 1.0 : 0.0
                    onXChanged: root.updateTargetCoverRect()
                    onYChanged: root.updateTargetCoverRect()
                    onWidthChanged: root.updateTargetCoverRect()
                    onHeightChanged: root.updateTargetCoverRect()

                    RoundedImage {
                        id: artistHeaderImg
                        anchors.fill: parent
                        radius: Theme.radiusLarge
                        source: root.selectedArtistData ? (root.selectedArtistData.coverUri || "") : ""
                        sourceSize: Qt.size(280, 280)
                        visible: hasValidImage
                        fillMode: Image.PreserveAspectCrop
                    }

                    Icon {
                        anchors.centerIn: parent
                        name: "person"
                        size: 48
                        color: Theme.glassTextMuted
                        visible: !artistHeaderImg.hasValidImage
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    clip: true

                    Text {
                        text: root.selectedArtistData ? root.selectedArtistData.name : ""
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontHeader
                        font.bold: true
                        color: Theme.textPrimary
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        Layout.fillWidth: true
                    }

                    Text {
                        text: (root.artistBioManager && root.artistBioManager.description.length > 0)
                            ? root.artistBioManager.description
                            : ""
                        font.pixelSize: Theme.fontBody
                        color: Theme.accent
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        Layout.fillWidth: true
                        visible: text.length > 0
                    }

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        text: {
                            if (root.isOnlineOnlyArtist) {
                                var albLen = (root.artistBioManager && root.artistBioManager.onlineAlbums) ? root.artistBioManager.onlineAlbums.length : 0;
                                return qsTr("Похожий артист  •  %1 в каталоге").arg(Theme.albums(albLen));
                            }
                            var albCount = (artistAlbumModel && artistAlbumModel.count > 0)
                                ? (Theme.albums(artistAlbumModel.count) + "  •  ")
                                : "";
                            return albCount + Theme.tracks(artistTrackModel.count);
                        }
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                    }

                    RowLayout {
                        spacing: 8
                        Layout.topMargin: 4
                        visible: !root.isOnlineOnlyArtist && artistTrackModel.count > 0

                        ExpressiveButton {
                            variant: "filled"
                            iconName: "play_arrow"
                            text: qsTr("Играть всё")
                            onClicked: {
                                player.shuffle = false;
                                player.setQueue(artistTrackModel.getAllTracksAsList(), 0);
                                player.play();
                            }
                        }

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "shuffle"
                            text: qsTr("Перемешать")
                            onClicked: {
                                player.shuffle = true;
                                player.setQueue(artistTrackModel.getAllTracksAsList(), Math.floor(Math.random() * artistTrackModel.count));
                                player.play();
                            }
                        }
                    }

                    RowLayout {
                        spacing: 8
                        Layout.topMargin: 4
                        visible: root.isOnlineOnlyArtist

                        Rectangle {
                            height: 24
                            width: tagRow.implicitWidth + 18
                            radius: 12
                            color: Theme.alpha(Theme.accent, 0.15)
                            border.color: Theme.alpha(Theme.accent, 0.35)
                            border.width: 1

                            RowLayout {
                                id: tagRow
                                anchors.centerIn: parent
                                spacing: 6

                                Icon {
                                    name: "auto_awesome"
                                    size: 13
                                    color: Theme.accent
                                }

                                Text {
                                    text: qsTr("Рекомендация по схожести")
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: Theme.accent
                                }
                            }
                        }
                    }
                }
            }
        }

        // Переключатель вида: Альбомы в библиотеке / Все треки / Дискография / Об исполнителе
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Chip {
                visible: !root.isOnlineOnlyArtist
                text: qsTr("Альбомы (%1)").arg(artistAlbumModel ? artistAlbumModel.count : 0)
                iconName: "album"
                checked: root.artistDetailTab === "albums"
                onClicked: root.artistDetailTab = "albums"
            }

            Chip {
                visible: !root.isOnlineOnlyArtist
                text: qsTr("Все треки (%1)").arg(artistTrackModel.count)
                iconName: "music_note"
                checked: root.artistDetailTab === "tracks"
                onClicked: root.artistDetailTab = "tracks"
            }

            Chip {
                text: qsTr("Дискография (%1)").arg(root.artistBioManager ? root.artistBioManager.onlineAlbums.length : 0)
                iconName: "library_music"
                checked: root.artistDetailTab === "discography"
                onClicked: root.artistDetailTab = "discography"
            }

            Chip {
                text: qsTr("Об исполнителе")
                iconName: "info"
                checked: root.artistDetailTab === "bio"
                onClicked: root.artistDetailTab = "bio"
            }

            Item { Layout.fillWidth: true }
        }

        // 1. Сетка альбомов исполнителя (по умолчанию)
        GridView {
            id: artistAlbumsGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.artistDetailTab === "albums"
            model: artistAlbumModel
            cellWidth: Math.floor(width / Math.max(2, Math.floor(width / 160)))
            cellHeight: cellWidth + 68
            clip: true
            reuseItems: true
            bottomMargin: 170

            ScrollBar.vertical: ScrollBar { active: artistAlbumsGrid.moving || hovered }

            delegate: Item {
                width: artistAlbumsGrid.cellWidth
                height: artistAlbumsGrid.cellHeight
                property int itemAlbumId: model.id
                property alias cardRef: artistAlbumCardItem

                AlbumCard {
                    id: artistAlbumCardItem
                    anchors.fill: parent
                    anchors.margins: 6
                    title: model.title
                    artist: model.artist || (root.selectedArtistData ? root.selectedArtistData.name : "")
                    coverUrl: model.coverUri || ""
                    year: model.year || 0
                    trackCount: model.trackCount || 0

                    onClicked: {
                        var heroRect = artistAlbumCardItem.getCoverGlobalRect(root);
                        root.openAlbumRequested(model.id, artistAlbumModel.get(index), heroRect);
                    }

                    onPlayClicked: {
                        var tracks = artistAlbumModel.getTracksForAlbum(model.id);
                        if (tracks.length > 0) {
                            player.shuffle = false;
                            player.setQueue(tracks, 0);
                            player.play();
                        }
                    }

                    onMenuClicked: (sourceItem) => {
                        albumContextMenu.openForAlbum(artistAlbumModel.get(index), sourceItem);
                    }

                    onContextMenuRequested: (mx, my) => {
                        albumContextMenu.openForAlbum(artistAlbumModel.get(index), this, mx, my);
                    }
                }
            }

            EmptyState {
                visible: artistAlbumModel && artistAlbumModel.count === 0
                iconName: "album"
                title: qsTr("Альбомы не найдены")
                subtitle: (root.artistBioManager && root.artistBioManager.onlineAlbums && root.artistBioManager.onlineAlbums.length > 0)
                    ? qsTr("В локальной библиотеке нет альбомов. Доступна онлайн-дискография!")
                    : qsTr("У этого исполнителя нет привязанных альбомов")
                actionText: (root.artistBioManager && root.artistBioManager.onlineAlbums && root.artistBioManager.onlineAlbums.length > 0)
                    ? qsTr("Открыть дискографию")
                    : ""
                onActionClicked: {
                    root.artistDetailTab = "discography";
                }
            }
        }

        // 2. Список всех треков исполнителя
        ListView {
            id: artistTracksListView
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.artistDetailTab === "tracks"
            model: artistTrackModel
            spacing: 2
            clip: true
            reuseItems: true
            bottomMargin: 170

            ScrollBar.vertical: ScrollBar { active: artistTracksListView.moving || hovered }

            delegate: TrackRow {
                width: artistTracksListView.width - (artistTracksListView.ScrollBar.vertical.visible ? 12 : 0)
                trackData: artistTrackModel.get(index)
                trackIndex: index
                isCurrentTrack: player.hasTrack && (player.currentFilePath === model.filePath)
                isPlaying: isCurrentTrack && player.isPlaying
                isLiked: model.rating === 1
                isDisliked: model.rating === -1

                onPlayClicked: {
                    player.setQueue(artistTrackModel.getAllTracksAsList(), index);
                }

                onLikeClicked: {
                    player.setTrackRating(model.filePath, isLiked ? 0 : 1);
                }

                onContextMenuRequested: (mx, my) => {
                    trackContextMenu.openForTrack(artistTrackModel.get(index), this, mx, my);
                }
            }
        }

        // 3. Онлайн-дискография исполнителя (Deezer)
        Item {
            id: artistDiscographyContainer
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.artistDetailTab === "discography"

            GridView {
                id: artistDiscographyGrid
                anchors.fill: parent
                visible: !!(root.artistBioManager && root.artistBioManager.onlineAlbums && root.artistBioManager.onlineAlbums.length > 0)
                model: root.artistBioManager ? root.artistBioManager.onlineAlbums : []
                cellWidth: Math.floor(width / Math.max(2, Math.floor(width / 170)))
                cellHeight: cellWidth + 72
                clip: true
                reuseItems: true
                bottomMargin: Theme.bottomScrollMargin

                ScrollBar.vertical: ScrollBar { active: artistDiscographyGrid.moving || hovered }

                delegate: Item {
                    width: artistDiscographyGrid.cellWidth
                    height: artistDiscographyGrid.cellHeight

                    Card {
                        id: discogCard
                        anchors.fill: parent
                        anchors.margins: 6
                        interactive: true
                        Accessible.name: modelData.title || ""
                        onClicked: {
                            var artistName = (root.selectedArtistData && root.selectedArtistData.name) ? root.selectedArtistData.name : "";
                            var cover = modelData.coverUri || modelData.coverBig || "";
                            root.openAlbumInSpotifyRequested(modelData.title || "", artistName, cover, modelData.id || 0);
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 6
                            clip: true

                            // Обложка альбома
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: width
                                radius: Theme.radiusMedium
                                color: Theme.surfaceContainerHighest
                                clip: true

                                RoundedImage {
                                    anchors.fill: parent
                                    radius: Theme.radiusMedium
                                    source: modelData.coverUri || modelData.coverBig || ""
                                    sourceSize: Qt.size(240, 240)
                                    fillMode: Image.PreserveAspectCrop
                                }

                                // Бейдж типа записи (Альбом / Сингл / EP)
                                Rectangle {
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.margins: 6
                                    height: 18
                                    width: typeText.implicitWidth + 10
                                    radius: 9
                                    color: Qt.rgba(0, 0, 0, 0.65)
                                    visible: !!modelData.recordType

                                    Text {
                                        id: typeText
                                        anchors.centerIn: parent
                                        text: {
                                            if (modelData.recordType === "album") return qsTr("Альбом");
                                            if (modelData.recordType === "single") return qsTr("Сингл");
                                            if (modelData.recordType === "compile") return qsTr("Сборник");
                                            if (modelData.recordType === "ep") return qsTr("EP");
                                            return modelData.recordType ? modelData.recordType.toUpperCase() : "";
                                        }
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: "#FFFFFF"
                                    }
                                }
                            }

                            // Название альбома
                            Text {
                                Layout.fillWidth: true
                                text: modelData.title || ""
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: discogCard.hovered ? Theme.accent : Theme.textPrimary
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }

                            // Год и треки
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                Text {
                                    text: modelData.year > 0 ? String(modelData.year) : (modelData.releaseDate || "")
                                    font.pixelSize: 11
                                    color: Theme.textSecondary
                                }

                                Text {
                                    text: "•"
                                    font.pixelSize: 10
                                    color: Theme.textTertiary
                                    visible: modelData.trackCount > 0
                                }

                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    text: Theme.tracks(modelData.trackCount)
                                    font.pixelSize: 11
                                    color: Theme.textSecondary
                                    visible: modelData.trackCount > 0
                                }

                                Item { Layout.fillWidth: true; visible: modelData.trackCount <= 0 }

                                Icon {
                                    name: "spotify"
                                    size: 14
                                    color: discogCard.hovered ? Theme.spotifyGreen : Theme.textTertiary
                                }
                            }
                        }
                    }
                }
            }

            // Индикатор загрузки
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 12
                visible: !!(root.artistBioManager && root.artistBioManager.isLoading && (!root.artistBioManager.onlineAlbums || root.artistBioManager.onlineAlbums.length === 0))

                BusyIndicator {
                    Layout.alignment: Qt.AlignHCenter
                    running: visible
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Загрузка дискографии из Deezer...")
                    font.pixelSize: Theme.fontBody
                    color: Theme.textSecondary
                }
            }

            // Пустое состояние
            EmptyState {
                anchors.centerIn: parent
                visible: !!(root.artistBioManager && !root.artistBioManager.isLoading && (!root.artistBioManager.onlineAlbums || root.artistBioManager.onlineAlbums.length === 0))
                iconName: "album"
                title: qsTr("Дискография не найдена")
                subtitle: qsTr("Не удалось найти альбомы исполнителя в каталоге")
            }
        }

        // 3. Биография и похожие исполнители (Wikipedia / Deezer)
        Flickable {
            id: artistBioFlickable
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.artistDetailTab === "bio"
            contentWidth: width
            contentHeight: bioCol.implicitHeight + Theme.bottomScrollMargin
            clip: true

            ScrollBar.vertical: ScrollBar { active: artistBioFlickable.moving || hovered }

            ColumnLayout {
                id: bioCol
                width: parent.width
                spacing: 20

                // Карточка биографии
                Card {
                    Layout.fillWidth: true
                    implicitHeight: bioInnerCol.implicitHeight + 36
                    level: "high"

                    ColumnLayout {
                        id: bioInnerCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 18
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Rectangle {
                                width: 36
                                height: 36
                                radius: 10
                                color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.20)
                                Icon {
                                    anchors.centerIn: parent
                                    name: "menu_book"
                                    size: 20
                                    color: Theme.accent
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: qsTr("Биография")
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: 18
                                    font.bold: true
                                    color: Theme.textPrimary
                                }
                                Text {
                                    text: qsTr("Информация из свободной энциклопедии Wikipedia")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                }
                            }

                            BusyIndicator {
                                running: !!(root.artistBioManager && root.artistBioManager.isLoading)
                                visible: running
                                implicitWidth: 28
                                implicitHeight: 28
                            }
                        }

                        // Год основания / Дата рождения и статус
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            visible: !!(root.artistBioManager && (root.artistBioManager.formedYear.length > 0 || (root.artistBioManager.description && root.artistBioManager.description.length > 0)))

                            Rectangle {
                                height: 26
                                radius: 13
                                color: Theme.surfaceContainerHighest
                                visible: !!(root.artistBioManager && root.artistBioManager.formedYear.length > 0)
                                implicitWidth: formedRow.implicitWidth + 20

                                RowLayout {
                                    id: formedRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Icon {
                                        name: "calendar_today"
                                        size: 14
                                        color: Theme.textSecondary
                                    }
                                    Text {
                                        text: root.artistBioManager ? root.artistBioManager.formedYear : ""
                                        font.pixelSize: 12
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }
                                }
                            }

                            Rectangle {
                                height: 26
                                radius: 13
                                color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.15)
                                visible: !!(root.artistBioManager && root.artistBioManager.description.length > 0)
                                implicitWidth: descRow.implicitWidth + 20

                                RowLayout {
                                    id: descRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Text {
                                        text: root.artistBioManager ? root.artistBioManager.description : ""
                                        font.pixelSize: 12
                                        color: Theme.accent
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: Theme.alpha(Theme.outlineVariant, 0.25)
                        }

                        // Текст биографии
                        Text {
                            Layout.fillWidth: true
                            text: {
                                if (root.artistBioManager && root.artistBioManager.hasBio) {
                                    return root.artistBioManager.biography;
                                }
                                if (root.artistBioManager && root.artistBioManager.isLoading) {
                                    return qsTr("Загрузка биографии...");
                                }
                                return qsTr("Информация об этом исполнителе пока не найдена в Википедии.");
                            }
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            lineHeight: 1.55
                            wrapMode: Text.WordWrap
                            color: (root.artistBioManager && root.artistBioManager.hasBio) ? Theme.textPrimary : Theme.textSecondary
                        }

                        // Кнопка перехода к полной статье в браузере
                        RowLayout {
                            Layout.topMargin: 4
                            visible: !!(root.artistBioManager && root.artistBioManager.wikipediaUrl.length > 0)

                            ExpressiveButton {
                                variant: "tonal"
                                iconName: "public"
                                text: qsTr("Читать полностью на Wikipedia")
                                onClicked: {
                                    if (root.artistBioManager && root.artistBioManager.wikipediaUrl) {
                                        Qt.openUrlExternally(root.artistBioManager.wikipediaUrl);
                                    }
                                }
                            }
                        }
                    }
                }

                // Секция похожих исполнителей (Similar Artists)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    visible: !!(root.artistBioManager && root.artistBioManager.similarArtists && root.artistBioManager.similarArtists.length > 0)

                    SectionHeader {
                        title: qsTr("Похожие исполнители")
                        subtitle: qsTr("Артисты в схожем стиле и жанре")
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 12

                        Repeater {
                            model: root.artistBioManager ? root.artistBioManager.similarArtists : []

                            delegate: Card {
                                id: simCard
                                implicitWidth: 170
                                implicitHeight: 180
                                interactive: true
                                onClicked: root.openArtistByName(modelData.name, modelData)

                                readonly property var localArtist: root.artistModel ? root.artistModel.getArtistByName(modelData.name) : null
                                readonly property bool inLibrary: !!(localArtist && localArtist.id !== undefined && localArtist.id > 0)

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 8
                                    clip: true

                                    Rectangle {
                                        Layout.preferredWidth: 84
                                        Layout.preferredHeight: 84
                                        Layout.alignment: Qt.AlignHCenter
                                        radius: 42
                                        color: Theme.surfaceContainerHighest
                                        clip: true

                                        Icon {
                                            anchors.centerIn: parent
                                            name: "person"
                                            size: 40
                                            color: Theme.textTertiary
                                            visible: !modelData.coverUri
                                        }

                                        RoundedImage {
                                            anchors.fill: parent
                                            radius: 42
                                            source: modelData.coverUri || ""
                                            sourceSize: Qt.size(168, 168)
                                            visible: !!modelData.coverUri
                                            fillMode: Image.PreserveAspectCrop
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.name || ""
                                        font.pixelSize: Theme.fontBody
                                        font.bold: true
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                        color: simCard.hovered ? Theme.accent : Theme.textPrimary
                                    }

                                    Rectangle {
                                        Layout.alignment: Qt.AlignHCenter
                                        height: 20
                                        radius: 10
                                        color: inLibrary
                                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.20)
                                            : Theme.alpha(Theme.surfaceContainerHighest, 0.6)
                                        implicitWidth: inLibText.implicitWidth + 14

                                        Text {
                                            id: inLibText
                                            anchors.centerIn: parent
                                            text: inLibrary ? qsTr("В библиотеке") : qsTr("Рекомендация")
                                            font.pixelSize: 10
                                            font.bold: inLibrary
                                            color: inLibrary ? Theme.accent : Theme.textTertiary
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

    HeroCoverOverlay {
        progress: root.transitionProgress
        originRect: root.originCoverRect
        targetRect: root.targetCoverRect
        coverSource: root.heroPhotoUrl || (root.selectedArtistData ? (root.selectedArtistData.coverUri || "") : "")
        fallbackIcon: "person"
    }
}
