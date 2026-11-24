import QtQuick
import MusicPlayer

Rectangle {
    id: root

    property string level: "container" // "low", "container", "high", "highest"
    property bool interactive: false
    property bool hovered: cardMouse.containsMouse
    property bool pressed: cardMouse.pressed
    signal clicked()
    activeFocusOnTab: interactive
    Accessible.role: interactive ? Accessible.Button : Accessible.Grouping
    Keys.onReturnPressed: { if (interactive) clicked(); }
    scale: 1

    radius: Theme.cardRadius
    clip: true
    color: interactive && pressed
        ? Qt.rgba(1, 1, 1, 0.14)
        : (interactive && hovered ? Qt.rgba(1, 1, 1, 0.11) : Qt.rgba(1, 1, 1, 0.07))

    border.width: 0
    border.color: "transparent"

    Behavior on color { ColorAnimation { duration: Theme.animFast } }

    MouseArea {
        id: cardMouse
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: root.interactive
        cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }
}
