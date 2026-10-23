import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    required property var folderModel
    required property var folderDialog

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 14

        SectionHeader {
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

            ScrollBar.vertical: ScrollBar { active: foldersListView.moving || foldersListView.hovered }

            delegate: Card {
                width: foldersListView.width - (foldersListView.ScrollBar.vertical.visible ? 12 : 0)
                height: 52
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

                    Text {
                        text: model.path
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        color: Theme.textPrimary
                        elide: Text.ElideMiddle
                        Layout.fillWidth: true
                    }

                    IconButton {
                        iconName: "delete"
                        iconSize: 18
                        tooltipText: qsTr("Удалить папку из библиотеки")
                        onClicked: folderModel.removeFolder(model.id)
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
