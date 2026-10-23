import QtQuick
import MusicPlayer

Rectangle {
    id: root

    property string level: "container" // "low", "container", "high", "highest"
    property bool interactive: false
    property bool hovered: cardMouse.containsMouse
    property bool pressed: cardMouse.pressed
    signal clicked()

    radius: Theme.radiusCard
    color: {
        if (level === "low") return Theme.surfaceContainerLow;
        if (level === "high") return Theme.surfaceContainerHigh;
        if (level === "highest") return Theme.surfaceContainerHighest;
        return Theme.isDark ? Theme.surfaceContainerHigh : Theme.surfaceContainer;
    }

    border.color: interactive && hovered
        ? (Theme.isDark ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0, 0, 0, 0.20))
        : (Theme.isDark ? Qt.rgba(1, 1, 1, 0.09) : Qt.rgba(0, 0, 0, 0.08))
    border.width: 1

    scale: interactive ? (pressed ? 0.98 : (hovered ? 1.01 : 1.0)) : 1.0
    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: Theme.animFast } }
    Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

    MouseArea {
        id: cardMouse
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: root.interactive
        cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }
}
