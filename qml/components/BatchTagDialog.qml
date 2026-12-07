import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import MusicPlayer

// Массовый пакетный редактор тегов, RegExp-замены и переименования файлов/папок в едином стиле Liquid Glass
Dialog {
    id: root

    signal batchTagsApplied(int count)
    signal showToastRequested(string message)

    function openForFilter(filterText) {
        searchField.text = filterText || "";
        batchMgr.loadLibraryTracks(searchField.text);
        refreshPreview();
        root.open();
    }

    function refreshPreview() {
        batchMgr.computePreview(
            root.opMode,
            artistField.text,
            albumField.text,
            genreField.text,
            yearField.text,
            autoTrackSwitch.checked,
            root.caseMode,
            root.regexField,
            rxPatternField.text,
            rxReplaceField.text,
            regexSwitch.checked,
            caseSwitch.checked,
            parseTplField.text,
            renameTplField.text,
            root.targetRootUrl
        );
    }

    property int opMode: 0 // 0: Теги и RegExp, 1: Имя -> Теги, 2: Переименование
    property int caseMode: 0
    property string regexField: "title"
    property url targetRootUrl: ""

    anchors.centerIn: Overlay.overlay
    modal: true
    dim: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    padding: 18
    width: Math.min(820, Overlay.overlay ? Overlay.overlay.width - 32 : 820)
    height: Math.min(720, Overlay.overlay ? Overlay.overlay.height - 32 : 720)

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.94; to: 1.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
        }
    }
    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.animFast; easing.type: Easing.InCubic }
            NumberAnimation { property: "scale"; from: 1.0; to: 0.95; duration: Theme.animFast; easing.type: Easing.InCubic }
        }
    }
    Overlay.modal: Rectangle {
        color: Qt.rgba(0, 0, 0, 0.56)
        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
    }

    background: GlassSurface {
        radius: Theme.radiusCard
        surfaceColor: Theme.surfaceContainerHighest
        elevationShadow: true
        live: false
    }

    BatchTagManager {
        id: batchMgr
        onBatchApplied: (cnt) => root.batchTagsApplied(cnt)
    }

    FolderDialog {
        id: rootDirDialog
        title: qsTr("Выберите корневую папку для раскладки треков")
        onAccepted: {
            root.targetRootUrl = selectedFolder;
            root.refreshPreview();
        }
    }

    contentItem: ColumnLayout {
        clip: true
        spacing: 12

        // Шапка диалога
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Rectangle {
                width: 36
                height: 36
                radius: Theme.radiusMedium
                color: Theme.accentDim
                border.width: 1
                border.color: Theme.alpha(Theme.accent, 0.5)

                Icon {
                    anchors.centerIn: parent
                    name: "edit"
                    size: 18
                    color: Theme.accent
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: qsTr("Пакетный менеджер тегов и файлов")
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.fontTitle
                    font.bold: true
                    color: Theme.textPrimary
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                Text {
                    text: qsTr("Выбрано: %1 из %2 • К изменению: %3")
                        .arg(batchMgr.selectedCount)
                        .arg(batchMgr.totalCount)
                        .arg(batchMgr.changedCount)
                    font.pixelSize: Theme.fontCaption
                    color: batchMgr.changedCount > 0 ? Theme.accent : Theme.textSecondary
                }
            }

            IconButton {
                iconName: "close"
                tooltipText: qsTr("Закрыть")
                onClicked: root.close()
            }
        }

        // Переключатель режимов в едином стиле GlassFilterBar
        GlassFilterBar {
            Layout.fillWidth: true
            currentKey: "" + root.opMode
            model: [
                { key: "0", text: qsTr("Теги и RegExp"), icon: "edit" },
                { key: "1", text: qsTr("Имя файла → Теги"), icon: "audio_file" },
                { key: "2", text: qsTr("Переименовать / Папки"), icon: "folder_open" }
            ]
            onItemSelected: (idx, key) => {
                root.opMode = parseInt(key);
                root.refreshPreview();
            }
        }

        // Фильтр выборки из библиотеки + массовое выделение
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 34
                radius: Theme.radiusPill
                color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.08 : 0.06)
                border.width: 1
                border.color: Theme.alpha(Theme.glassEdge, 0.22)

                TextInput {
                    id: searchField
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    verticalAlignment: Text.AlignVCenter
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fontCaption
                    clip: true
                    selectByMouse: true
                    onAccepted: {
                        batchMgr.loadLibraryTracks(text);
                        root.refreshPreview();
                    }
                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: qsTr("Фильтр по названию, артисту, альбому или папке (Enter)...")
                        color: Theme.textTertiary
                        font.pixelSize: Theme.fontCaption
                        visible: !searchField.text && !searchField.activeFocus
                    }
                }
            }

            ExpressiveButton {
                variant: "tonal"
                text: qsTr("Найти")
                implicitHeight: 34
                onClicked: {
                    batchMgr.loadLibraryTracks(searchField.text);
                    root.refreshPreview();
                }
            }

            ExpressiveButton {
                variant: "tonal"
                text: qsTr("Все")
                implicitHeight: 34
                onClicked: {
                    batchMgr.setAllSelected(true);
                    root.refreshPreview();
                }
            }

            ExpressiveButton {
                variant: "tonal"
                text: qsTr("Снять")
                implicitHeight: 34
                onClicked: {
                    batchMgr.setAllSelected(false);
                    root.refreshPreview();
                }
            }
        }

        // Панель параметров выбранного режима
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: paramsCol.implicitHeight + 20
            radius: Theme.radiusMedium
            color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.06 : 0.05)
            border.width: 1
            border.color: Theme.alpha(Theme.glassEdge, 0.25)
            clip: true

            ColumnLayout {
                id: paramsCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 8

                // Режим 0: Массовые теги + RegExp поиск/замена
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    visible: root.opMode === 0

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 4
                        columnSpacing: 8
                        rowSpacing: 6

                        TextField {
                            id: artistField
                            Layout.fillWidth: true
                            placeholderText: qsTr("Задать исполнителя...")
                            font.pixelSize: Theme.fontCaption
                            onTextChanged: root.refreshPreview()
                        }
                        TextField {
                            id: albumField
                            Layout.fillWidth: true
                            placeholderText: qsTr("Задать альбом...")
                            font.pixelSize: Theme.fontCaption
                            onTextChanged: root.refreshPreview()
                        }
                        TextField {
                            id: genreField
                            Layout.fillWidth: true
                            placeholderText: qsTr("Задать жанр...")
                            font.pixelSize: Theme.fontCaption
                            onTextChanged: root.refreshPreview()
                        }
                        TextField {
                            id: yearField
                            Layout.preferredWidth: 100
                            placeholderText: qsTr("Год...")
                            font.pixelSize: Theme.fontCaption
                            onTextChanged: root.refreshPreview()
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        TextField {
                            id: rxPatternField
                            Layout.fillWidth: true
                            placeholderText: qsTr("Поиск / RegExp (например: \\s*\\(feat\\.[^)]+\\)|_)")
                            font.pixelSize: Theme.fontCaption
                            onTextChanged: root.refreshPreview()
                        }
                        TextField {
                            id: rxReplaceField
                            Layout.fillWidth: true
                            placeholderText: qsTr("Заменить на (пусто = удалить)...")
                            font.pixelSize: Theme.fontCaption
                            onTextChanged: root.refreshPreview()
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 8

                        Repeater {
                            model: [
                                { id: "title", label: qsTr("Название") },
                                { id: "artist", label: qsTr("Артист") },
                                { id: "album", label: qsTr("Альбом") },
                                { id: "all", label: qsTr("Все поля") }
                            ]
                            Chip {
                                text: modelData.label
                                checked: root.regexField === modelData.id
                                onClicked: {
                                    root.regexField = modelData.id;
                                    root.refreshPreview();
                                }
                            }
                        }

                        RowLayout {
                            height: 32
                            spacing: 6
                            ExpressiveSwitch {
                                id: regexSwitch
                                checked: true
                                onToggled: root.refreshPreview()
                            }
                            Text {
                                text: "RegExp"
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textPrimary
                            }
                        }

                        RowLayout {
                            height: 32
                            spacing: 6
                            ExpressiveSwitch {
                                id: caseSwitch
                                checked: false
                                onToggled: root.refreshPreview()
                            }
                            Text {
                                text: qsTr("Регистр")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                            }
                        }

                        RowLayout {
                            height: 32
                            spacing: 6
                            ExpressiveSwitch {
                                id: autoTrackSwitch
                                checked: false
                                onToggled: root.refreshPreview()
                            }
                            Text {
                                text: qsTr("Нумерация 1..N")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                            }
                        }

                        Chip {
                            text: qsTr("Title Case")
                            checked: root.caseMode === 1
                            onClicked: {
                                root.caseMode = (root.caseMode === 1) ? 0 : 1;
                                root.refreshPreview();
                            }
                        }
                    }
                }

                // Режим 1: Извлечение тегов из имени файла
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    visible: root.opMode === 1

                    TextField {
                        id: parseTplField
                        Layout.fillWidth: true
                        text: "%track% - %title%"
                        placeholderText: qsTr("Шаблон (напр.: %artist% - %title% или %track% - %title%)")
                        font.pixelSize: Theme.fontCaption
                        onTextChanged: root.refreshPreview()
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: [
                                "%track% - %title%",
                                "%artist% - %title%",
                                "%track%. %title%",
                                "%artist% - %album% - %track% - %title%"
                            ]
                            Chip {
                                text: modelData
                                checked: parseTplField.text === modelData
                                onClicked: {
                                    parseTplField.text = modelData;
                                    root.refreshPreview();
                                }
                            }
                        }
                    }
                }

                // Режим 2: Пакетное переименование и раскладка по папкам
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    visible: root.opMode === 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        TextField {
                            id: renameTplField
                            Layout.fillWidth: true
                            text: "%track2% - %title%"
                            placeholderText: qsTr("Шаблон файла/папок (напр.: %artist%/%album% (%year%)/%track2% - %title%)")
                            font.pixelSize: Theme.fontCaption
                            onTextChanged: root.refreshPreview()
                        }

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "folder_open"
                            text: root.targetRootUrl.toString().length > 0 ? qsTr("Папка выбрана") : qsTr("Корневая папка...")
                            onClicked: rootDirDialog.open()
                        }

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "close"
                            visible: root.targetRootUrl.toString().length > 0
                            tooltipText: qsTr("Оставлять в текущих папках")
                            onClicked: {
                                root.targetRootUrl = "";
                                root.refreshPreview();
                            }
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: [
                                "%track2% - %title%",
                                "%artist% - %title%",
                                "%artist%/%album% (%year%)/%track2% - %title%",
                                "%album%/%track2% - %artist% - %title%"
                            ]
                            Chip {
                                text: modelData
                                checked: renameTplField.text === modelData
                                onClicked: {
                                    renameTplField.text = modelData;
                                    root.refreshPreview();
                                }
                            }
                        }
                    }
                }
            }
        }

        Text {
            visible: batchMgr.lastStatus.length > 0
            text: batchMgr.lastStatus
            font.pixelSize: Theme.fontCaption
            color: Theme.accent
            Layout.fillWidth: true
        }

        // Таблица живого предпросмотра «Было -> Стало»
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Theme.radiusMedium
            color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.05 : 0.04)
            border.width: 1
            border.color: Theme.alpha(Theme.glassEdge, 0.22)
            clip: true

            ListView {
                id: previewList
                anchors.fill: parent
                anchors.margins: 6
                spacing: 4
                clip: true
                model: batchMgr.items

                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Rectangle {
                    width: previewList.width - 6
                    height: 52
                    radius: Theme.radiusSmall
                    color: modelData.selected
                        ? (modelData.conflict
                           ? Theme.alpha("#FF5252", 0.16)
                           : (modelData.changed ? Theme.alpha(Theme.accent, 0.14) : Theme.alpha(Theme.glassTextPrimary, 0.06)))
                        : "transparent"
                    border.width: modelData.changed ? 1 : 0
                    border.color: modelData.conflict ? "#FF5252" : Theme.alpha(Theme.accent, 0.45)

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            batchMgr.toggleSelected(index);
                            root.refreshPreview();
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        // Индикатор выбора
                        Rectangle {
                            width: 18
                            height: 18
                            radius: 5
                            color: modelData.selected ? Theme.accent : "transparent"
                            border.width: 1.5
                            border.color: modelData.selected ? Theme.accent : Theme.textTertiary

                            Icon {
                                anchors.centerIn: parent
                                name: "check"
                                size: 12
                                color: Theme.textOnAccent
                                visible: modelData.selected
                            }
                        }

                        // Было
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            spacing: 1

                            Text {
                                text: root.opMode === 2 ? modelData.fileName : (modelData.artist + " — " + modelData.title)
                                font.pixelSize: Theme.fontCaption
                                font.bold: true
                                color: Theme.textSecondary
                                elide: Text.ElideMiddle
                                Layout.fillWidth: true
                            }
                            Text {
                                text: root.opMode === 2 ? modelData.filePath : (modelData.album + (modelData.year > 0 ? " (" + modelData.year + ")" : "") + (modelData.trackNumber > 0 ? " • #" + modelData.trackNumber : ""))
                                font.pixelSize: 10
                                color: Theme.textTertiary
                                elide: Text.ElideMiddle
                                Layout.fillWidth: true
                            }
                        }

                        Icon {
                            name: "arrow_forward"
                            size: 14
                            color: modelData.changed ? Theme.accent : Theme.textTertiary
                        }

                        // Стало
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            spacing: 1

                            Text {
                                text: modelData.conflict
                                    ? qsTr("Конфликт имени файла!")
                                    : (root.opMode === 2 ? modelData.previewFileName : (modelData.previewArtist + " — " + modelData.previewTitle))
                                font.pixelSize: Theme.fontCaption
                                font.bold: modelData.changed
                                color: modelData.conflict ? "#FF5252" : (modelData.changed ? Theme.accent : Theme.textPrimary)
                                elide: Text.ElideMiddle
                                Layout.fillWidth: true
                            }
                            Text {
                                text: root.opMode === 2 ? modelData.previewPath : (modelData.previewAlbum + (modelData.previewYear > 0 ? " (" + modelData.previewYear + ")" : "") + (modelData.previewTrackNumber > 0 ? " • #" + modelData.previewTrackNumber : ""))
                                font.pixelSize: 10
                                color: modelData.changed ? Theme.textPrimary : Theme.textTertiary
                                elide: Text.ElideMiddle
                                Layout.fillWidth: true
                            }
                        }
                    }
                }
            }
        }

        // Нижние кнопки действий
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Text {
                text: qsTr("Подсказка: кликните по строке для включения/исключения")
                font.pixelSize: Theme.fontCaption
                color: Theme.textTertiary
                Layout.fillWidth: true
                elide: Text.ElideRight
            }

            ExpressiveButton {
                variant: "outlined"
                text: qsTr("Закрыть")
                onClicked: root.close()
            }

            ExpressiveButton {
                variant: "filled"
                iconName: "check"
                enabled: batchMgr.changedCount > 0
                text: qsTr("Применить (%1)").arg(batchMgr.changedCount)
                onClicked: {
                    const cnt = batchMgr.applyChanges();
                    root.showToastRequested(batchMgr.lastStatus || qsTr("Обновлено треков: %1").arg(cnt));
                }
            }
        }
    }
}
