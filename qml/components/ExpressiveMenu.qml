import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

Menu {
    id: root

    implicitWidth: 410
    width: implicitWidth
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

    // Аутентичный Liquid Glass стиль приложения с темной защитной подложкой против двоения текста
    background: GlassSurface {
        implicitWidth: root.implicitWidth
        radius: 18
        surfaceColor: Theme.surfaceContainerHighest
        elevationShadow: true

        Rectangle {
            anchors.fill: parent
            z: -1
            radius: parent.radius
            color: Theme.isDark ? Qt.rgba(14/255, 14/255, 20/255, 0.84) : Qt.rgba(255, 255, 255, 0.88)
        }
    }

    delegate: MenuItem {
        id: menuItem
        implicitWidth: Math.max(root.implicitWidth, itemLayout.implicitWidth + 32)
        implicitHeight: visible ? 38 : 0
        visible: menuItem.visible

        contentItem: RowLayout {
            id: itemLayout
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
                size: 18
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
                elide: Text.ElideNone
            }

            Icon {
                name: "arrow_forward"
                size: 14
                color: menuItem.hovered ? Theme.primary : Theme.textTertiary
                visible: !!menuItem.subMenu || (menuItem.hasSubMenu === true)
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
