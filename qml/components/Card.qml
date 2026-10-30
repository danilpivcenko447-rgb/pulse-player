import QtQuick
import MusicPlayer

GlassSurface {
    id: root

    property string level: "container" // "low", "container", "high", "highest"
    property bool interactive: false
    property bool hovered: cardMouse.containsMouse
    property bool pressed: cardMouse.pressed
    signal clicked()
    activeFocusOnTab: interactive
    Accessible.role: interactive ? Accessible.Button : Accessible.Grouping
    Keys.onReturnPressed: { if (interactive) clicked(); }
    // При наведении НЕ увеличиваем карточку: масштаб >1 визуально выходит
    // за рамку контейнера и окна. Реакция на наведение — рамка и фон выше.
    scale: 1

    radius: Theme.radiusCard
    clip: true
    surfaceColor: {
        if (level === "low") return Theme.surfaceContainerLow;
        if (level === "high") return Theme.surfaceContainerHigh;
        if (level === "highest") return Theme.surfaceContainerHighest;
        return Theme.isDark ? Theme.surfaceContainerHigh : Theme.surfaceContainer;
    }

    border.color: interactive && hovered
        ? (Theme.isDark ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0, 0, 0, 0.20))
        : (Theme.isDark ? Qt.rgba(1, 1, 1, 0.09) : Qt.rgba(0, 0, 0, 0.08))
    border.width: 1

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
