import QtQuick
import QtQuick.Layouts
import MusicPlayer

RowLayout {
    id: root

    property string title: ""
    property string subtitle: ""

    default property alias actions: actionContainer.data

    Layout.fillWidth: true
    spacing: 16

    ColumnLayout {
        Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter
        spacing: 2

        Text {
            text: root.title
            font.family: Theme.fontDisplay
            font.pixelSize: 22
            font.bold: true
            color: Theme.textPrimary
        }

        Text {
            text: root.subtitle
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            color: Theme.textSecondary
            visible: root.subtitle !== ""
        }
    }

    // Распорка: прижимает блок кнопок действий строго к правому краю страницы
    Item {
        Layout.fillWidth: true
    }

    RowLayout {
        id: actionContainer
        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
        spacing: 8
    }
}
