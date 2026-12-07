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

    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.checkable: true
    Accessible.checked: checked
    Accessible.onPressAction: clicked()
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    implicitHeight: 32
    implicitWidth: Math.max(48, chipRow.implicitWidth + 24)
    padding: 0
    topPadding: 0
    bottomPadding: 0
    leftPadding: 0
    rightPadding: 0

    opacity: enabled ? 1.0 : 0.45
    scale: enabled && chipMouse.pressed ? 0.96 : (enabled && chipMouse.containsMouse ? 1.01 : 1.0)
    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

    contentItem: Item {
        clip: true

        RowLayout {
            id: chipRow
            anchors.centerIn: parent
            width: Math.min(implicitWidth, Math.max(0, parent.width - 24))
            spacing: 6

            Icon {
                Layout.alignment: Qt.AlignVCenter
                name: control.iconName
                size: 16
                color: control.checked
                    ? (Theme.liquidGlass ? Theme.glassTextPrimary : Theme.textOnAccent)
                    : (chipMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                visible: control.iconName !== ""
            }

            Text {
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                text: control.text
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontCaption
                font.weight: control.checked ? Font.DemiBold : Font.Normal
                renderType: Text.NativeRendering
                color: control.checked
                    ? (Theme.liquidGlass ? Theme.glassTextPrimary : Theme.textOnAccent)
                    : (chipMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary)
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            Icon {
                Layout.alignment: Qt.AlignVCenter
                name: "close"
                size: 14
                color: control.checked
                    ? (Theme.liquidGlass ? Theme.glassTextPrimary : Theme.textOnAccent)
                    : Theme.textTertiary
                visible: control.closable

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: control.closeClicked()
                }
            }
        }
    }

    background: Rectangle {
        radius: Theme.radiusPill
        clip: true
        color: {
            if (control.checked) {
                return Theme.liquidGlass ? Theme.glassFilledBg : Theme.accent;
            }
            if (Theme.liquidGlass) {
                return chipMouse.containsMouse ? Theme.glassButtonHover : Theme.glassButtonTint;
            }
            return chipMouse.containsMouse ? Theme.pillFillHover : Theme.pillFill;
        }
        border.width: Theme.liquidGlass ? 1 : 0
        border.color: Theme.liquidGlass
            ? Qt.rgba(1, 1, 1, Theme.isDark ? (control.checked ? 0.24 : (chipMouse.containsMouse ? 0.18 : 0.11)) : 0.24)
            : "transparent"

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusPill
            visible: Theme.liquidGlass
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, Theme.isDark ? (control.checked ? 0.12 : 0.07) : 0.20) }
                GradientStop { position: 0.55; color: "transparent" }
            }
        }

        Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
    }

    MouseArea {
        id: chipMouse
        anchors.fill: parent
        enabled: control.enabled
        hoverEnabled: true
        cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: {
            if (control.checkable) {
                control.checked = !control.checked;
            }
            control.clicked();
        }
    }
}