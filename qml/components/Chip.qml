import QtQuick
import QtQuick.Controls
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

    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.checkable: true
    Accessible.checked: checked
    Accessible.onPressAction: clicked()
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    implicitHeight: 32
    implicitWidth: Math.max(48, chipRow.width + 24)
    padding: 0
    topPadding: 0
    bottomPadding: 0
    leftPadding: 0
    rightPadding: 0

    scale: chipMouse.pressed ? 0.96 : (chipMouse.containsMouse ? 1.01 : 1.0)
    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

    contentItem: Item {
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: control.iconName
                size: 16
                color: control.checked ? (Theme.isDark ? "#FFFFFF" : Theme.textPrimary) : (chipMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                visible: control.iconName !== ""
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: control.text
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: control.checked ? Font.DemiBold : Font.Normal
                renderType: Text.NativeRendering
                color: control.checked ? (Theme.isDark ? "#FFFFFF" : Theme.textPrimary) : (chipMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: "close"
                size: 14
                color: control.checked ? (Theme.isDark ? "#FFFFFF" : Theme.textPrimary) : Theme.textTertiary
                visible: control.closable

                MouseArea {
                    anchors.fill: parent
                    onClicked: control.closeClicked()
                }
            }
        }
    }

    background: Rectangle {
        radius: Theme.radiusSmall
        color: control.checked
            ? (Theme.isDark ? Qt.rgba(255, 255, 255, 0.20) : Theme.primaryContainer)
            : (chipMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
        border.color: control.checked
            ? (Theme.isDark ? Qt.rgba(255, 255, 255, 0.38) : Theme.primary)
            : (chipMouse.containsMouse ? Theme.outline : Theme.outlineVariant)
        border.width: 1

        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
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