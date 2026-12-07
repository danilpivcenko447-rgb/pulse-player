import QtQuick
import MusicPlayer

Rectangle {
    id: root

    property string level: "container" // "low", "container", "high", "highest"
    property bool interactive: false
    // HoverHandler сохраняет hovered=true даже при наведении на дочерние IconButton поверх карточки
    property bool hovered: cardHover.hovered || cardMouse.containsMouse
    property bool pressed: cardMouse.pressed
    signal clicked()
    activeFocusOnTab: interactive
    Accessible.role: interactive ? Accessible.Button : Accessible.Grouping
    Keys.onReturnPressed: { if (interactive) clicked(); }
    scale: 1

    radius: Theme.cardRadius
    clip: true
    color: {
        if (Theme.liquidGlass) {
            if (interactive && pressed) return Theme.glassCardPressed;
            if (interactive && hovered) return Theme.glassCardHover;
            return Theme.glassCardFill;
        }
        return interactive && pressed
            ? Theme.cardFillPressed
            : (interactive && hovered ? Theme.cardFillHover : Theme.cardFill);
    }

    border.width: Theme.liquidGlass ? 1 : 0
    border.color: Theme.liquidGlass
        ? Qt.rgba(1, 1, 1, Theme.isDark ? ((interactive && hovered) ? 0.20 : 0.11) : 0.26)
        : "transparent"

    Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
    Behavior on border.color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

    // Верхний стеклянный блик карточки в стиле Liquid Glass
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        visible: Theme.liquidGlass
        z: -1
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, Theme.isDark ? 0.08 : 0.22) }
            GradientStop { position: 0.42; color: "transparent" }
        }
    }

    HoverHandler {
        id: cardHover
        enabled: root.interactive
    }

    MouseArea {
        id: cardMouse
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: root.interactive
        cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }
}
