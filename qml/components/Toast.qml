import QtQuick
import QtQuick.Layouts
import MusicPlayer

GlassSurface {
    id: root

    property string message: ""
    property string actionText: ""
    signal actionClicked()

    implicitHeight: 48
    implicitWidth: Math.min(500, contentRow.implicitWidth + 32)
    radius: Theme.radiusMedium
    surfaceColor: Theme.surfaceContainerHighest
    elevationShadow: true

    opacity: visible ? 1.0 : 0.0
    visible: false
    y: visible ? 0 : 20

    Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
    Behavior on y { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

    Timer {
        id: hideTimer
        interval: 4000
        onTriggered: root.visible = false
    }

    function show(msg, action) {
        message = msg;
        actionText = action || "";
        visible = true;
        hideTimer.restart();
    }

    RowLayout {
        id: contentRow
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 12
        spacing: 12

        Text {
            Layout.fillWidth: true
            text: root.message
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            color: Theme.foreground
            elide: Text.ElideRight
        }

        ExpressiveButton {
            variant: "text"
            text: root.actionText
            visible: root.actionText !== ""
            onClicked: {
                root.actionClicked();
                root.visible = false;
            }
        }

        IconButton {
            iconName: "close"
            iconSize: 16
            implicitWidth: 32
            implicitHeight: 32
            onClicked: root.visible = false
        }
    }
}
