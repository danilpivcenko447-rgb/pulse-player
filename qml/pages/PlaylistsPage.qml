import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import ".."
import "../components"

Item {
    id: root

    required property var player
    required property var playlistManager
    required property var trackContextMenu
    required property var exportPlaylistDialog
    required property var importPlaylistDialog

    signal showToastRequested(string message)
    signal openPlaylistRequested(int playlistId, var playlistData)
    signal backRequested()

    property int selectedPlaylistId: -1
    property var selectedPlaylistData: null
    property var playlistTracks: []
    property real savedScrollY: 0

    function hasOpenPopup() {
        return createPlaylistDialog.opened || renamePlaylistDialog.opened || deletePlaylistDialog.opened || playlistMenu.opened;
    }

    function closeTopPopup() {
        if (deletePlaylistDialog.opened) { deletePlaylistDialog.close(); return true; }
        if (renamePlaylistDialog.opened) { renamePlaylistDialog.close(); return true; }
        if (createPlaylistDialog.opened) { createPlaylistDialog.close(); return true; }
        if (playlistMenu.opened) { playlistMenu.close(); return true; }
        return false;
    }

    function currentScrollY() {
        return root.selectedPlaylistId !== -1 ? playlistTracksListView.contentY : playlistsGrid.contentY;
    }

    function setScrollY(y) {
        if (root.selectedPlaylistId !== -1) {
            let maxTrackY = Math.max(0, playlistTracksListView.contentHeight - playlistTracksListView.height);
            playlistTracksListView.contentY = Math.min(y, maxTrackY);
        } else {
            root.savedScrollY = y;
            let maxGridY = Math.max(0, playlistsGrid.contentHeight - playlistsGrid.height);
            playlistsGrid.contentY = Math.min(y, maxGridY);
        }
    }

    function openPlaylist(id, data) {
        if (root.selectedPlaylistId === -1 && playlistsGrid) {
            root.savedScrollY = playlistsGrid.contentY;
        }
        selectedPlaylistId = id;
        selectedPlaylistData = data || (playlistManager ? playlistManager.getPlaylistDetails(id) : null);
        loadTracks();
        if (playlistTracksListView) playlistTracksListView.contentY = 0;
    }

    function resetSelectionDirect() {
        selectedPlaylistId = -1;
        selectedPlaylistData = null;
        playlistTracks = [];
        Qt.callLater(() => {
            if (playlistsGrid && root.savedScrollY > 0) {
                let maxY = Math.max(0, playlistsGrid.contentHeight - playlistsGrid.height);
                playlistsGrid.contentY = Math.min(root.savedScrollY, maxY);
            }
        });
    }

    function loadTracks() {
        if (selectedPlaylistId > 0 && playlistManager) {
            playlistTracks = playlistManager.getPlaylistTracks(selectedPlaylistId);
            selectedPlaylistData = playlistManager.getPlaylistDetails(selectedPlaylistId);
        } else {
            playlistTracks = [];
        }
    }

    Connections {
        target: playlistManager
        function onPlaylistsChanged() {
            if (root.selectedPlaylistId > 0) {
                root.loadTracks();
            }
        }
    }

    // =========================================================================
    // Диалог создания нового плейлиста
    // =========================================================================
    Dialog {
        id: createPlaylistDialog
        title: qsTr("Новый плейлист")
        anchors.centerIn: parent
        modal: true
        width: 380
        standardButtons: Dialog.NoButton

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.animNormal; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.95; to: 1.0; duration: Theme.animNormal; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.95; duration: Theme.animFast; easing.type: Easing.OutCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
        }

        background: GlassSurface {
            radius: Theme.radiusLarge
            elevationShadow: true
        }

        contentItem: ColumnLayout {
            spacing: 16

            Text {
                text: qsTr("Создание плейлиста")
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.fontHeader
                font.bold: true
                color: Theme.textPrimary
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            TextField {
                id: newPlaylistNameInput
                placeholderText: qsTr("Название плейлиста...")
                placeholderTextColor: Theme.textTertiary
                Layout.fillWidth: true
                color: Theme.textPrimary
                padding: 10
                background: Rectangle {
                    color: Theme.pillFill
                    radius: Theme.radiusSmall
                    border.color: newPlaylistNameInput.activeFocus ? Theme.primary : Theme.glassBorderColor
                    border.width: 1
                }
                Keys.onReturnPressed: createBtn.clicked()
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 10

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Отмена")
                    onClicked: {
                        newPlaylistNameInput.text = "";
                        createPlaylistDialog.close();
                    }
                }

                ExpressiveButton {
                    id: createBtn
                    variant: "filled"
                    text: qsTr("Создать")
                    enabled: newPlaylistNameInput.text.trim().length > 0
                    onClicked: {
                        let name = newPlaylistNameInput.text.trim();
                        if (name.length > 0) {
                            let newId = playlistManager.createPlaylist(name);
                            if (newId > 0) {
                                root.showToastRequested(qsTr("Плейлист «%1» создан").arg(name));
                                root.openPlaylistRequested(newId, playlistManager.getPlaylistDetails(newId));
                            }
                        }
                        newPlaylistNameInput.text = "";
                        createPlaylistDialog.close();
                    }
                }
            }
        }

        onOpened: {
            newPlaylistNameInput.forceActiveFocus();
        }
    }

    // =========================================================================
    // Диалог переименования плейлиста
    // =========================================================================
    Dialog {
        id: renamePlaylistDialog
        property int targetPlaylistId: -1
        property string initialName: ""
        title: qsTr("Переименование плейлиста")
        anchors.centerIn: parent
        modal: true
        width: 380
        standardButtons: Dialog.NoButton

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.animNormal; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.95; to: 1.0; duration: Theme.animNormal; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.95; duration: Theme.animFast; easing.type: Easing.OutCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
        }

        background: GlassSurface {
            radius: Theme.radiusLarge
            elevationShadow: true
        }

        contentItem: ColumnLayout {
            spacing: 16

            Text {
                text: qsTr("Новое название")
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.fontHeader
                font.bold: true
                color: Theme.textPrimary
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            TextField {
                id: renameInput
                text: renamePlaylistDialog.initialName
                Layout.fillWidth: true
                color: Theme.textPrimary
                padding: 10
                background: Rectangle {
                    color: Theme.pillFill
                    radius: Theme.radiusSmall
                    border.color: renameInput.activeFocus ? Theme.primary : Theme.glassBorderColor
                    border.width: 1
                }
                Keys.onReturnPressed: saveRenameBtn.clicked()
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 10

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Отмена")
                    onClicked: renamePlaylistDialog.close()
                }

                ExpressiveButton {
                    id: saveRenameBtn
                    variant: "filled"
                    text: qsTr("Сохранить")
                    enabled: renameInput.text.trim().length > 0
                    onClicked: {
                        var newName = renameInput.text.trim();
                        if (newName.length > 0 && renamePlaylistDialog.targetPlaylistId > 0) {
                            playlistManager.renamePlaylist(renamePlaylistDialog.targetPlaylistId, newName);
                            if (root.selectedPlaylistId === renamePlaylistDialog.targetPlaylistId) {
                                root.selectedPlaylistData = playlistManager.getPlaylistDetails(renamePlaylistDialog.targetPlaylistId);
                            }
                            root.showToastRequested(qsTr("Плейлист переименован"));
                        }
                        renamePlaylistDialog.close();
                    }
                }
            }
        }

        onOpened: {
            renameInput.selectAll();
            renameInput.forceActiveFocus();
        }
    }

    // =========================================================================
    // Диалог подтверждения удаления плейлиста
    // =========================================================================
    Dialog {
        id: deletePlaylistDialog
        property int targetPlaylistId: -1
        property string targetPlaylistName: ""
        title: qsTr("Удаление плейлиста")
        anchors.centerIn: parent
        modal: true
        width: 380
        standardButtons: Dialog.NoButton

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.animNormal; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.95; to: 1.0; duration: Theme.animNormal; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.95; duration: Theme.animFast; easing.type: Easing.OutCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
        }

        background: GlassSurface {
            radius: Theme.radiusLarge
            elevationShadow: true
        }

        contentItem: ColumnLayout {
            spacing: 16

            RowLayout {
                spacing: 12
                Icon {
                    name: "delete"
                    size: 26
                    color: Theme.error
                }
                Text {
                    text: qsTr("Удалить плейлист?")
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.fontHeader
                    font.bold: true
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                }
            }

            Text {
                text: qsTr("Вы действительно хотите удалить плейлист «%1»? Сами аудиофайлы на диске затронуты не будут.")
                    .arg(deletePlaylistDialog.targetPlaylistName)
                font.pixelSize: Theme.fontBody
                color: Theme.textSecondary
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 10
                Layout.topMargin: 8

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Отмена")
                    onClicked: deletePlaylistDialog.close()
                }

                ExpressiveButton {
                    variant: "filled"
                    text: qsTr("Удалить")
                    onClicked: {
                        var id = deletePlaylistDialog.targetPlaylistId;
                        if (id > 0) {
                            playlistManager.deleteUserPlaylist(id);
                            if (root.selectedPlaylistId === id) {
                                root.backRequested();
                            }
                            root.showToastRequested(qsTr("Плейлист удалён"));
                        }
                        deletePlaylistDialog.close();
                    }
                }
            }
        }
    }

    // =========================================================================
    // Контекстное меню карточки плейлиста
    // =========================================================================
    ExpressiveMenu {
        id: playlistMenu
        property var targetPlaylist: null

        function openForPlaylist(playlistData, sourceItem, mx, my) {
            targetPlaylist = playlistData;
            if (!targetPlaylist) return;
            let overlayItem = Overlay.overlay || root;
            if (sourceItem && mx !== undefined && my !== undefined) {
                let p = sourceItem.mapToItem(overlayItem, mx, my);
                popup(overlayItem, p.x, p.y);
            } else if (sourceItem) {
                let p2 = sourceItem.mapToItem(overlayItem, 0, sourceItem.height + 4);
                popup(overlayItem, p2.x, p2.y);
            } else {
                popup();
            }
        }

        MenuItem {
            text: qsTr("Воспроизвести")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/play_arrow.svg"
            onTriggered: {
                if (playlistMenu.targetPlaylist) {
                    playlistManager.playPlaylist(playlistMenu.targetPlaylist.id, player);
                }
            }
        }

        MenuItem {
            text: qsTr("Воспроизвести вразброс")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/shuffle.svg"
            onTriggered: {
                if (playlistMenu.targetPlaylist) {
                    playlistManager.shufflePlayPlaylist(playlistMenu.targetPlaylist.id, player);
                }
            }
        }

        MenuSeparator {}

        MenuItem {
            text: qsTr("Переименовать")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/edit.svg"
            onTriggered: {
                if (playlistMenu.targetPlaylist) {
                    renamePlaylistDialog.targetPlaylistId = playlistMenu.targetPlaylist.id;
                    renamePlaylistDialog.initialName = playlistMenu.targetPlaylist.name;
                    renamePlaylistDialog.open();
                }
            }
        }

        MenuItem {
            text: qsTr("Экспорт в .m3u8")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/download.svg"
            onTriggered: {
                if (playlistMenu.targetPlaylist) {
                    exportPlaylistDialog.playlistIdToExport = playlistMenu.targetPlaylist.id;
                    exportPlaylistDialog.suggestedFileName = playlistMenu.targetPlaylist.name + ".m3u8";
                    exportPlaylistDialog.open();
                }
            }
        }

        MenuSeparator {}

        MenuItem {
            text: qsTr("Удалить")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/delete.svg"
            onTriggered: {
                if (playlistMenu.targetPlaylist) {
                    deletePlaylistDialog.targetPlaylistId = playlistMenu.targetPlaylist.id;
                    deletePlaylistDialog.targetPlaylistName = playlistMenu.targetPlaylist.name;
                    deletePlaylistDialog.open();
                }
            }
        }
    }

    // =========================================================================
    // ВИД 1: Сетка всех плейлистов (selectedPlaylistId === -1)
    // =========================================================================
    Item {
        anchors.fill: parent
        visible: opacity > 0.01
        opacity: root.selectedPlaylistId === -1 ? 1.0 : 0.0
        enabled: root.selectedPlaylistId === -1
        Behavior on opacity { NumberAnimation { duration: Theme.duration(200); easing.type: Easing.OutCubic } }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.pagePadding
            anchors.rightMargin: Theme.pagePadding
            anchors.topMargin: 24
            anchors.bottomMargin: 16
            spacing: 16

            // Верхняя панель заголовка раздела
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ColumnLayout {
                    spacing: 2
                    Text {
                        text: qsTr("Плейлисты")
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontHeader
                        font.bold: true
                        color: Theme.textPrimary
                    }
                    Text {
                        text: Theme.countLabel(playlistManager ? playlistManager.allPlaylists.length : 0, qsTr("плейлист"), qsTr("плейлиста"), qsTr("плейлистов"))
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                    }
                }

                Item { Layout.fillWidth: true }

                ExpressiveButton {
                    variant: "filled"
                    iconName: "add"
                    text: qsTr("Создать плейлист")
                    onClicked: createPlaylistDialog.open()
                }

                ExpressiveButton {
                    variant: "tonal"
                    iconName: "folder"
                    text: qsTr("Импорт .m3u")
                    onClicked: importPlaylistDialog.open()
                }


            }

            // Сетка карточек плейлистов
            GridView {
                id: playlistsGrid
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                reuseItems: true
                cellWidth: 200
                cellHeight: 250
                cacheBuffer: 320
                bottomMargin: Theme.bottomScrollMargin
                model: playlistManager ? playlistManager.allPlaylists : []

                ScrollBar.vertical: ScrollBar {
                    active: playlistsGrid.moving || hovered
                }

                delegate: Card {
                    id: cardItem
                    readonly property var playlistInfo: modelData
                    width: playlistsGrid.cellWidth - 12
                    height: playlistsGrid.cellHeight - 12
                    interactive: true
                    level: "container"

                    onClicked: root.openPlaylistRequested(modelData.id, modelData)

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton) {
                                playlistMenu.openForPlaylist(modelData, cardItem, mouse.x, mouse.y);
                            }
                        }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8
                        clip: true

                        // Обложка плейлиста (коллаж 2x2 или иконка)
                        Rectangle {
                            id: plCardCoverRect
                            Layout.fillWidth: true
                            Layout.preferredHeight: width
                            radius: Theme.radiusLarge
                            color: Theme.cardFill
                            clip: true

                            // Если обложек нет -> аккуратная иконка плейлиста
                            Icon {
                                anchors.centerIn: parent
                                name: "queue_music"
                                size: 48
                                color: Theme.textTertiary
                            }

                            // Если есть 4 обложки -> коллаж 2x2
                            Grid {
                                id: plCardGrid
                                anchors.fill: parent
                                columns: 2
                                rows: 2
                                visible: cardItem.playlistInfo && cardItem.playlistInfo.covers && cardItem.playlistInfo.covers.length >= 4

                                readonly property real cellW: Math.ceil(plCardCoverRect.width / 2.0)
                                readonly property real cellH: Math.ceil(plCardCoverRect.height / 2.0)

                                Repeater {
                                    model: (cardItem.playlistInfo && cardItem.playlistInfo.covers && cardItem.playlistInfo.covers.length >= 4) ? 4 : 0
                                    delegate: Rectangle {
                                        width: plCardGrid.cellW
                                        height: plCardGrid.cellH
                                        color: Theme.pillFill
                                        clip: true

                                        Image {
                                            anchors.fill: parent
                                            source: (cardItem.playlistInfo && cardItem.playlistInfo.covers && index < cardItem.playlistInfo.covers.length) ? cardItem.playlistInfo.covers[index] : ""
                                            sourceSize: Qt.size(160, 160)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            cache: true
                                        }
                                    }
                                }
                            }

                            // Если от 1 до 3 обложек -> одиночная обложка
                            Image {
                                anchors.fill: parent
                                source: (cardItem.playlistInfo && cardItem.playlistInfo.covers && cardItem.playlistInfo.covers.length > 0 && cardItem.playlistInfo.covers.length < 4) ? cardItem.playlistInfo.covers[0] : ""
                                sourceSize: Qt.size(240, 240)
                                fillMode: Image.PreserveAspectCrop
                                visible: cardItem.playlistInfo && cardItem.playlistInfo.covers && cardItem.playlistInfo.covers.length > 0 && cardItem.playlistInfo.covers.length < 4
                                asynchronous: true
                                cache: true
                            }

                            // Кнопка меню действий на обложке при ховере
                            IconButton {
                                id: cardMenuBtn
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 6
                                variant: "tonal"
                                iconName: "more_horiz"
                                iconSize: 18
                                implicitWidth: 32
                                implicitHeight: 32
                                visible: cardItem.hovered || cardMenuBtn.hovered
                                tooltipText: qsTr("Действия с плейлистом")
                                onClicked: playlistMenu.openForPlaylist(modelData, cardMenuBtn)
                            }

                            // Кнопка быстрого воспроизведения на обложке при ховере
                            IconButton {
                                id: cardPlayBtn
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.margins: 6
                                variant: "filled"
                                iconName: "play_arrow"
                                iconSize: 18
                                implicitWidth: 38
                                implicitHeight: 38
                                visible: (cardItem.hovered || cardPlayBtn.hovered || cardPlayBtn.pressed) && modelData.trackCount > 0
                                onClicked: playlistManager.playPlaylist(modelData.id, player)
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: modelData.name || qsTr("Без названия")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            font.bold: true
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }

                        Text {
                            Layout.fillWidth: true
                            text: Theme.tracks(modelData.trackCount) + (modelData.durationFormatted ? (" • " + modelData.durationFormatted) : "")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }
                    }
                }

                EmptyState {
                    visible: !playlistManager || playlistManager.allPlaylists.length === 0
                    iconName: "queue"
                    title: qsTr("Нет плейлистов")
                    subtitle: qsTr("Создайте свой первый плейлист или импортируйте файл .m3u8")
                    actionText: qsTr("Создать плейлист")
                    onActionClicked: createPlaylistDialog.open()
                }
            }
        }
    }

    // =========================================================================
    // ВИД 2: Просмотр содержимого выбранного плейлиста (selectedPlaylistId !== -1)
    // =========================================================================
    Item {
        anchors.fill: parent
        visible: opacity > 0.01
        opacity: root.selectedPlaylistId !== -1 ? 1.0 : 0.0
        enabled: root.selectedPlaylistId !== -1
        Behavior on opacity { NumberAnimation { duration: Theme.duration(200); easing.type: Easing.OutCubic } }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.pagePadding
            anchors.rightMargin: Theme.pagePadding
            anchors.topMargin: 24
            anchors.bottomMargin: 16
            spacing: 12

            // Кнопка возврата к списку плейлистов
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                ExpressiveButton {
                    variant: "text"
                    iconName: "arrow_back"
                    text: qsTr("Все плейлисты")
                    onClicked: root.backRequested()
                }
            }

            // Hero-карточка плейлиста
            Card {
                Layout.fillWidth: true
                // Точный запас 32px под anchors.margins: 16 сверху и снизу
                implicitHeight: playlistHeroCol.implicitHeight + 32
                level: "high"

                ColumnLayout {
                    id: playlistHeroCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 16
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 16

                        // Коллаж / обложка плейлиста
                        Rectangle {
                            id: plHeroCoverRect
                            Layout.preferredWidth: 84
                            Layout.preferredHeight: 84
                            radius: Theme.radiusMedium
                            color: Theme.cardFill
                            clip: true

                            // Иконка-заглушка по умолчанию (всегда видна, пока обложки не загрузились)
                            Icon {
                                anchors.centerIn: parent
                                name: "queue_music"
                                size: 38
                                color: Theme.textTertiary
                            }

                            // 2x2 коллаж
                            Grid {
                                anchors.fill: parent
                                columns: 2
                                rows: 2
                                visible: root.selectedPlaylistData && root.selectedPlaylistData.covers && root.selectedPlaylistData.covers.length >= 4

                                Repeater {
                                    model: (root.selectedPlaylistData && root.selectedPlaylistData.covers && root.selectedPlaylistData.covers.length >= 4) ? 4 : 0
                                    delegate: Rectangle {
                                        width: 42
                                        height: 42
                                        color: Theme.pillFill
                                        clip: true

                                        Image {
                                            anchors.fill: parent
                                            source: (root.selectedPlaylistData && root.selectedPlaylistData.covers && index < root.selectedPlaylistData.covers.length) ? root.selectedPlaylistData.covers[index] : ""
                                            sourceSize: Qt.size(84, 84)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            cache: true
                                        }
                                    }
                                }
                            }

                            // 1 обложка
                            Image {
                                anchors.fill: parent
                                source: (root.selectedPlaylistData && root.selectedPlaylistData.covers && root.selectedPlaylistData.covers.length > 0 && root.selectedPlaylistData.covers.length < 4) ? root.selectedPlaylistData.covers[0] : ""
                                sourceSize: Qt.size(168, 168)
                                fillMode: Image.PreserveAspectCrop
                                visible: root.selectedPlaylistData && root.selectedPlaylistData.covers && root.selectedPlaylistData.covers.length > 0 && root.selectedPlaylistData.covers.length < 4
                                asynchronous: true
                                cache: true
                            }
                        }

                        // Информация о плейлисте
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            RowLayout {
                                spacing: 8
                                Chip {
                                    text: qsTr("ПОЛЬЗОВАТЕЛЬСКИЙ ПЛЕЙЛИСТ")
                                    iconName: "queue"
                                    checked: true
                                }
                            }

                            Text {
                                text: root.selectedPlaylistData ? root.selectedPlaylistData.name : ""
                                font.family: Theme.fontDisplay
                                font.pixelSize: Theme.fontHeader
                                font.bold: true
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                Layout.fillWidth: true
                            }

                            Text {
                                text: Theme.tracks(root.playlistTracks.length) + (root.selectedPlaylistData && root.selectedPlaylistData.durationFormatted ? (" • " + root.selectedPlaylistData.durationFormatted) : "")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // Панель действий с открытым плейлистом
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        ExpressiveButton {
                            variant: "filled"
                            iconName: "play_arrow"
                            text: qsTr("Слушать всё")
                            enabled: root.playlistTracks.length > 0
                            onClicked: playlistManager.playPlaylist(root.selectedPlaylistId, player)
                        }

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "shuffle"
                            text: qsTr("Перемешать")
                            enabled: root.playlistTracks.length > 0
                            onClicked: playlistManager.shufflePlayPlaylist(root.selectedPlaylistId, player)
                        }

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "swap_vert"
                            text: qsTr("Перетасовать треки")
                            enabled: root.playlistTracks.length > 1
                            tooltipText: qsTr("Перемешать порядок композиций внутри этого плейлиста")
                            onClicked: {
                                playlistManager.shufflePlaylistTracks(root.selectedPlaylistId);
                                root.loadTracks();
                                root.showToastRequested(qsTr("Порядок треков перемешан"));
                            }
                        }

                        Item { Layout.fillWidth: true }

                        IconButton {
                            iconName: "edit"
                            tooltipText: qsTr("Переименовать плейлист")
                            onClicked: {
                                renamePlaylistDialog.targetPlaylistId = root.selectedPlaylistId;
                                renamePlaylistDialog.initialName = root.selectedPlaylistData ? root.selectedPlaylistData.name : "";
                                renamePlaylistDialog.open();
                            }
                        }

                        IconButton {
                            iconName: "download"
                            tooltipText: qsTr("Экспортировать в файл .m3u8")
                            onClicked: {
                                exportPlaylistDialog.playlistIdToExport = root.selectedPlaylistId;
                                exportPlaylistDialog.suggestedFileName = (root.selectedPlaylistData ? root.selectedPlaylistData.name : "playlist") + ".m3u8";
                                exportPlaylistDialog.open();
                            }
                        }

                        IconButton {
                            iconName: "delete"
                            iconColor: Theme.error
                            tooltipText: qsTr("Удалить плейлист")
                            onClicked: {
                                deletePlaylistDialog.targetPlaylistId = root.selectedPlaylistId;
                                deletePlaylistDialog.targetPlaylistName = root.selectedPlaylistData ? root.selectedPlaylistData.name : "";
                                deletePlaylistDialog.open();
                            }
                        }
                    }
                }
            }

            // Заголовок таблицы треков в стиле Spotify (#, НАЗВАНИЕ, АЛЬБОМ, ДЛИТЕЛЬНОСТЬ)
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 28
                color: "transparent"
                visible: root.playlistTracks.length > 0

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

                    // Отступ под кнопки действий в строке
                    Item {
                        Layout.preferredWidth: 96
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

            // Список треков плейлиста
            ListView {
                id: playlistTracksListView
                Layout.fillWidth: true
                Layout.fillHeight: true
                model: root.playlistTracks
                spacing: 2
                clip: true
                reuseItems: true
                cacheBuffer: 320
                bottomMargin: Theme.bottomScrollMargin

                ScrollBar.vertical: ScrollBar {
                    active: playlistTracksListView.moving || hovered
                }

                delegate: Rectangle {
                    id: trackRowItem
                    width: playlistTracksListView.width - (playlistTracksListView.ScrollBar.vertical.visible ? 12 : 0)
                    implicitHeight: 56
                    radius: Theme.radiusMedium
                    clip: true

                    readonly property bool isCurrentTrack: player.hasTrack && (player.currentFilePath === modelData.filePath)
                    readonly property bool isPlayingTrack: isCurrentTrack && player.isPlaying
                    readonly property bool isLiked: modelData.rating === 1
                    readonly property bool isRowHovered: rowHoverHandler.hovered || rowMouseArea.containsMouse

                    color: isCurrentTrack
                        ? Theme.primaryContainer
                        : (trackRowItem.isRowHovered ? Theme.surfaceContainerHighest : "transparent")

                    Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                    HoverHandler {
                        id: rowHoverHandler
                    }

                    MouseArea {
                        id: rowMouseArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton) {
                                trackContextMenu.openForTrack(modelData, trackRowItem, mouse.x, mouse.y);
                            } else {
                                playlistManager.playPlaylist(root.selectedPlaylistId, player, index);
                            }
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 16
                        spacing: 12

                        // Номер трека
                        Text {
                            Layout.preferredWidth: 28
                            text: (index + 1)
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            font.bold: trackRowItem.isCurrentTrack
                            color: trackRowItem.isCurrentTrack ? Theme.primary : Theme.textTertiary
                            horizontalAlignment: Text.AlignRight
                        }

                        // Обложка с индикатором воспроизведения
                        Rectangle {
                            Layout.preferredWidth: 40
                            Layout.preferredHeight: 40
                            radius: Theme.radiusSmall
                            color: Theme.surfaceContainerHighest

                            RoundedImage {
                                anchors.fill: parent
                                radius: Theme.radiusSmall
                                source: modelData.coverUri || ""
                                sourceSize: Qt.size(80, 80)
                                fillMode: Image.PreserveAspectCrop
                                visible: !!modelData.coverUri
                                cache: true
                            }

                            Icon {
                                anchors.centerIn: parent
                                name: "music_note"
                                size: 20
                                color: Theme.textTertiary
                                visible: !modelData.coverUri
                            }

                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.radiusSmall
                                color: Qt.rgba(0, 0, 0, 0.45)
                                visible: rowMouseArea.containsMouse || trackRowItem.isPlayingTrack

                                Icon {
                                    anchors.centerIn: parent
                                    name: trackRowItem.isPlayingTrack ? "pause" : "play_arrow"
                                    size: 20
                                    color: Qt.rgba(1, 1, 1, 0.95)
                                    visible: !trackRowItem.isPlayingTrack || rowMouseArea.containsMouse
                                }

                                WaveformBars {
                                    anchors.centerIn: parent
                                    playing: trackRowItem.isPlayingTrack
                                    barCount: 3
                                    barWidth: 3
                                    barSpacing: 2
                                    maxHeight: 14
                                    barColor: Qt.rgba(1, 1, 1, 0.95)
                                    visible: trackRowItem.isPlayingTrack && !rowMouseArea.containsMouse
                                }
                            }
                        }

                        // Название и артист
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                text: modelData.title || qsTr("Без названия")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                font.bold: trackRowItem.isCurrentTrack
                                color: trackRowItem.isCurrentTrack ? Theme.primaryContainerText : Theme.textPrimary
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }

                            Text {
                                Layout.fillWidth: true
                                text: modelData.artist || qsTr("Неизвестный исполнитель")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontCaption
                                color: trackRowItem.isCurrentTrack ? Theme.primaryContainerText : Theme.textSecondary
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }
                        }

                        // Альбом на широких экранах
                        Text {
                            Layout.preferredWidth: 180
                            text: modelData.album || qsTr("Без альбома")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            visible: playlistTracksListView.width > 700
                        }

                        // Кнопки управления порядком (вверх / вниз)
                        RowLayout {
                            spacing: 2
                            visible: trackRowItem.isRowHovered

                            IconButton {
                                z: 2
                                implicitWidth: 28
                                implicitHeight: 28
                                iconSize: 16
                                iconName: "arrow_upward"
                                enabled: index > 0
                                tooltipText: qsTr("Переместить выше")
                                onClicked: {
                                    playlistManager.moveTrackInPlaylist(root.selectedPlaylistId, index, index - 1);
                                    root.loadTracks();
                                }
                            }

                            IconButton {
                                z: 2
                                implicitWidth: 28
                                implicitHeight: 28
                                iconSize: 16
                                iconName: "arrow_downward"
                                enabled: index < root.playlistTracks.length - 1
                                tooltipText: qsTr("Переместить ниже")
                                onClicked: {
                                    playlistManager.moveTrackInPlaylist(root.selectedPlaylistId, index, index + 1);
                                    root.loadTracks();
                                }
                            }

                            IconButton {
                                z: 2
                                implicitWidth: 28
                                implicitHeight: 28
                                iconSize: 16
                                iconName: "close"
                                iconColor: Theme.error
                                tooltipText: qsTr("Удалить из плейлиста")
                                onClicked: {
                                    playlistManager.removeTrackFromPlaylist(root.selectedPlaylistId, modelData.id, index);
                                    root.loadTracks();
                                    root.showToastRequested(qsTr("Трек удалён из плейлиста"));
                                }
                            }
                        }

                        // Лайк
                        IconButton {
                            z: 2
                            implicitWidth: 32
                            implicitHeight: 32
                            iconSize: 18
                            iconName: trackRowItem.isLiked ? "favorite" : "favorite_border"
                            iconColor: trackRowItem.isLiked ? Theme.primary : Theme.textTertiary
                            opacity: (trackRowItem.isLiked || trackRowItem.isRowHovered) ? 1.0 : 0.0
                            Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                            tooltipText: trackRowItem.isLiked ? qsTr("Удалить из избранного") : qsTr("В избранное")
                            onClicked: {
                                player.setTrackRating(modelData.filePath, trackRowItem.isLiked ? 0 : 1);
                            }
                        }

                        // Длительность трека
                        Text {
                            Layout.preferredWidth: 44
                            text: modelData.durationText || ""
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            color: trackRowItem.isCurrentTrack ? Theme.primaryContainerText : Theme.textTertiary
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                }

                EmptyState {
                    visible: root.playlistTracks.length === 0
                    iconName: "queue"
                    title: qsTr("Плейлист пуст")
                    subtitle: qsTr("Добавляйте композиции через контекстное меню любого трека (ПКМ -> Добавить в плейлист)")
                }
            }
        }
    }
}
