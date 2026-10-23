import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

Control {
    id: control

    property string text: ""
    property string iconName: ""
    property bool checkable: false
    property bool checked: false
    property bool closable: false
    signal clicked()
    signal closeClicked()

    implicitHeight: 32
    implicitWidth: chipRow.implicitWidth + 24

    scale: chipMouse.pressed ? 0.96 : (chipMouse.containsMouse ? 1.02 : 1.0)
    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutQuad } }

    contentItem: RowLayout {
        id: chipRow
        spacing: 6
        anchors.centerIn: parent

        Icon {
            name: control.iconName
            size: 16
            color: control.checked ? Theme.onSecondaryContainer : Theme.onSurfaceVariant
            visible: control.iconName !== ""
        }

        Text {
            text: control.text
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.bold: control.checked
            color: control.checked ? Theme.onSecondaryContainer : Theme.onSurface
            verticalAlignment: Text.AlignVCenter
        }

        Icon {
            name: "close"
            size: 14
            color: control.checked ? Theme.onSecondaryContainer : Theme.textTertiary
            visible: control.closable

            MouseArea {
                anchors.fill: parent
                onClicked: control.closeClicked()
            }
        }
    }

    background: Rectangle {
        radius: Theme.radiusSmall
        color: control.checked ? Theme.secondaryContainer : (chipMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)

        Behavior on color { ColorAnimation { duration: Theme.animFast } }
    }

    MouseArea {
        id: chipMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (control.checkable) {
                control.checked = !control.checked;
            }
            control.clicked();
        }
    }
}
