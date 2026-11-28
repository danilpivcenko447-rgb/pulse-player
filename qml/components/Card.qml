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
        ? (interactive && hovered ? Theme.alpha(Theme.glassHighlight, 0.65) : Theme.glassCardBorder)
        : "transparent"

    Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
    Behavior on border.color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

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
