import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

Menu {
    id: root

    implicitWidth: 340
    padding: 6
    transformOrigin: Item.TopRight

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(180); easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.94; to: 1.0; duration: Theme.duration(180); easing.type: Easing.OutBack; easing.overshoot: 1.15 }
        }
    }

    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(140); easing.type: Easing.InCubic }
            NumberAnimation { property: "scale"; from: 1.0; to: 0.95; duration: Theme.duration(140); easing.type: Easing.InCubic }
        }
    }

    background: Rectangle {
        implicitWidth: 340
        radius: Theme.radiusLarge
        // 0.97: почти непрозрачный фон, чтобы треки под меню не просвечивали
        color: Qt.rgba(Theme.surfaceContainerHighest.r, Theme.surfaceContainerHighest.g, Theme.surfaceContainerHighest.b, 0.97)
        border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
        border.width: 1

        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: Theme.radiusLarge - 1
            color: "transparent"
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(255, 255, 255, 0.4)
            border.width: 1
        }
    }

    delegate: MenuItem {
        id: menuItem
        implicitWidth: 340
        implicitHeight: 40

        contentItem: RowLayout {
            spacing: 12
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12

            Icon {
                id: itemIcon
                name: {
                    if (!menuItem.icon.source) return "";
                    var s = menuItem.icon.source.toString();
                    var fn = s.substring(s.lastIndexOf('/') + 1);
                    return fn.replace(".svg", "");
                }
                size: 20
                color: menuItem.hovered ? Theme.primary : Theme.textPrimary
                visible: name !== ""
            }

            Text {
                text: menuItem.text
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                color: menuItem.hovered ? Theme.primary : Theme.textPrimary
                verticalAlignment: Text.AlignVCenter
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
        }

        background: Rectangle {
            radius: Theme.radiusSmall
            anchors.fill: parent
            anchors.margins: 2
            color: menuItem.highlighted || menuItem.hovered
                ? (menuItem.pressed ? Theme.primaryContainer : Theme.surfaceContainerHigh)
                : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.animFast } }
        }
    }
}
