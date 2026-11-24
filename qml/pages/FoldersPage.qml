import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    required property var folderModel
    required property var folderDialog
    required property var scanner

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 14

        SectionHeader {
            Layout.fillWidth: true
            title: qsTr("Папки библиотеки")
            subtitle: qsTr("Музыка из этих папок сканируется в библиотеку. Исходные файлы никогда не удаляются.")

            ExpressiveButton {
                variant: "filled"
                iconName: "add"
                text: qsTr("Добавить папку")
                onClicked: folderDialog.open()
            }
        }

        ListView {
            id: foldersListView
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: folderModel
            spacing: 6
            clip: true

            ScrollBar.vertical: ScrollBar { active: foldersListView.moving || hovered }

            delegate: Card {
                width: foldersListView.width - (foldersListView.ScrollBar.vertical.visible ? 12 : 0)
                height: 74
                level: "container"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 12
                    spacing: 12

                    Icon {
                        name: "folder"
                        size: 24
                        color: Theme.primary
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            text: model.path
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            color: pathHover.containsMouse ? Theme.primary : Theme.textPrimary
                            elide: Text.ElideMiddle
                            Layout.fillWidth: true
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        }

                        Text {
                            text: (model.available ? qsTr("Доступна") : qsTr("Папка недоступна")) + " · " + Theme.tracks(model.trackCount)
                            color: model.available ? Theme.textSecondary : Theme.primary
                            font.pixelSize: Theme.fontCaption
                        }

                        MouseArea {
                            id: pathHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: model.available ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (!model.available || !model.path) return;
                                var p = model.path.replace(/\\/g, "/");
                                if (!p.startsWith("file:///")) p = "file:///" + p;
                                Qt.openUrlExternally(p);
                            }
                        }
                    }

                    IconButton {
                        iconName: "folder_open"
                        iconSize: 20
                        tooltipText: qsTr("Открыть папку в проводнике")
                        enabled: model.available
                        onClicked: {
                            if (!model.path) return;
                            var p = model.path.replace(/\\/g, "/");
                            if (!p.startsWith("file:///")) p = "file:///" + p;
                            Qt.openUrlExternally(p);
                        }
                    }

                    IconButton {
                        iconName: "refresh"
                        enabled: !scanner.isScanning && model.available
                        tooltipText: qsTr("Пересканировать папку")
                        onClicked: scanner.rescanFolder(model.path)
                    }
                    IconButton {
                        iconName: "delete"
                        iconSize: 18
                        tooltipText: qsTr("Удалить папку из библиотеки")
                        enabled: !scanner.isScanning
                        onClicked: scanner.removeFolder(model.id)
                    }
                }
            }

            EmptyState {
                visible: folderModel.count === 0
                iconName: "folder"
                title: qsTr("Нет добавленных папок")
                subtitle: qsTr("Добавьте одну или несколько папок с музыкальными файлами (MP3, FLAC, M4A, OGG, WAV)")
                actionText: qsTr("Выбрать папку")
                onActionClicked: folderDialog.open()
            }
        }
    }
}
