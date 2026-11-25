import QtQuick
import QtQuick.Controls
import MusicPlayer

Button {
    id: control

    property string iconName: ""
    property int iconSize: 20
    property string tooltipText: ""
    property string variant: "standard" // "standard", "filled", "tonal", "circle", "outlined"
    property color customColor: "transparent"
    property color iconColor: "transparent"
    property real cornerRadius: width / 2

    Accessible.name: tooltipText || text || iconName
    Accessible.description: tooltipText
    ExpressiveToolTip {
        id: btnToolTip
        visible: control.hovered && !control.pressed && !control.down && control.tooltipText.length > 0
        text: control.tooltipText
    }

    onClicked: {
        if (btnToolTip) btnToolTip.hide();
    }

    HoverHandler {
        cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    focusPolicy: Qt.TabFocus
    activeFocusOnTab: true
    implicitWidth: 40
    implicitHeight: 40

    opacity: control.enabled ? 1.0 : 0.45
    scale: !control.enabled ? 1.0 : (pressed ? 0.93 : (hovered ? 1.05 : 1.0))
    Behavior on scale {
        NumberAnimation {
            duration: Theme.animFast
            easing.type: Easing.OutCubic
        }
    }

    padding: 0
    topPadding: 0
    bottomPadding: 0
    leftPadding: 0
    rightPadding: 0

    contentItem: Item {
        Icon {
            anchors.centerIn: parent
            name: control.iconName
            size: control.iconSize
            color: control.resolvedIconColor
        }
    }

    readonly property color resolvedIconColor: {
        if (control.iconColor !== "transparent" && control.iconColor.a > 0) return control.iconColor;
        if (!control.enabled) return Theme.textTertiary;
        if (control.variant === "filled") return "#111114";
        if (control.checked && control.variant === "circle") return "#FFFFFF";
        if (control.checked) return "#FFFFFF";
        if (control.variant === "circle") return control.hovered ? "#FFFFFF" : Qt.rgba(255, 255, 255, 0.85);
        if (control.hovered) return "#FFFFFF";
        return Qt.rgba(255, 255, 255, 0.70);
    }

    background: Item {
        id: bgItem

        // Тело прозрачной стеклянной кнопки (без окрашивания в цвет обложки и без белых полос)
        Rectangle {
            id: glassDisk
            anchors.fill: parent
            radius: control.cornerRadius

            color: {
                if (!control.enabled) return "transparent";
                if (control.customColor !== "transparent" && control.customColor.a > 0) {
                    return control.pressed
                        ? Qt.darker(control.customColor, 1.15)
                        : (control.hovered ? Qt.lighter(control.customColor, 1.15) : control.customColor);
                }
                if (control.variant === "filled") {
                    return control.pressed
                        ? Qt.rgba(215/255, 215/255, 220/255, 1.0)
                        : (control.hovered ? Qt.rgba(242/255, 242/255, 246/255, 1.0) : "#FFFFFF");
                }
                if (control.variant === "circle") {
                    if (control.checked) {
                        // Активное состояние: светлое полупрозрачное стекло, НЕ цвет обложки
                        return control.pressed
                            ? Qt.rgba(255, 255, 255, 0.16)
                            : (control.hovered ? Qt.rgba(255, 255, 255, 0.28) : Qt.rgba(255, 255, 255, 0.20));
                    }
                    // Выключенное состояние: прозрачное темное стекло
                    return control.pressed
                        ? Qt.rgba(255, 255, 255, 0.05)
                        : (control.hovered ? Qt.rgba(255, 255, 255, 0.15) : Qt.rgba(255, 255, 255, 0.08));
                }
                if (control.variant === "tonal") {
                    return control.pressed
                        ? Qt.rgba(255, 255, 255, 0.05)
                        : (control.hovered ? Qt.rgba(255, 255, 255, 0.14) : Qt.rgba(255, 255, 255, 0.08));
                }
                if (control.variant === "outlined") {
                    return control.hovered ? Qt.rgba(255, 255, 255, 0.10) : "transparent";
                }
                // standard
                return control.hovered ? Qt.rgba(255, 255, 255, 0.10) : control.customColor;
            }

            // Тонкий деликатный контур (подсвечивается акцентом Theme.primary только при клавиатурном фокусе Tab)
            border.width: control.visualFocus ? 2 : ((control.variant === "circle" || control.variant === "tonal" || control.variant === "outlined") ? 1 : 0)
            border.color: {
                if (control.visualFocus) return Theme.primary;
                if (!control.enabled) return "transparent";
                if (control.variant === "circle") {
                    return control.checked
                        ? Qt.rgba(255, 255, 255, control.hovered ? 0.45 : 0.30)
                        : Qt.rgba(255, 255, 255, control.hovered ? 0.22 : 0.12);
                }
                if (control.variant === "tonal") return Qt.rgba(255, 255, 255, control.hovered ? 0.20 : 0.10);
                if (control.variant === "outlined") return control.hovered ? "#FFFFFF" : Qt.rgba(255, 255, 255, 0.20);
                return "transparent";
            }

            Behavior on color { ColorAnimation { duration: Theme.animFast } }
            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
        }
    }
}
