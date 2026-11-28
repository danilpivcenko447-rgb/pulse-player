import QtQuick
import QtQuick.Controls
import MusicPlayer

Button {
    id: control

    property string iconName: ""
    property int iconSize: 20
    property string tooltipText: ""
    property string variant: "standard" // "standard", "filled", "tonal", "circle", "outlined", "glass"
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
        if (control.variant === "filled") return Theme.buttonFilledText;
        if (control.checked && (control.variant === "circle" || control.variant === "glass")) return Theme.glassTextPrimary;
        if (control.checked) return Theme.glassTextPrimary;
        if (control.variant === "circle" || control.variant === "glass") {
            return control.hovered ? Theme.glassTextPrimary : Theme.alpha(Theme.glassTextPrimary, 0.85);
        }
        if (control.hovered) return Theme.textPrimary;
        return Theme.textSecondary;
    }

    background: Item {
        id: bgItem

        // Тело стеклянной/тональной кнопки на токенах Theme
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
                        ? Theme.buttonFilledPressed
                        : (control.hovered ? Theme.buttonFilledHover : Theme.buttonFilledBg);
                }
                if (control.variant === "glass") {
                    return control.pressed
                        ? Theme.pillFillPressed
                        : (control.hovered ? Theme.pillFillHover : Theme.glassTint);
                }
                if (control.variant === "circle") {
                    if (control.checked) {
                        return control.pressed ? Theme.pillFillPressed : (control.hovered ? Theme.pillFillHover : Theme.pillFillActive);
                    }
                    return control.pressed ? Theme.pillFillPressed : (control.hovered ? Theme.pillFillHover : Theme.pillFill);
                }
                if (control.variant === "tonal") {
                    return control.pressed ? Theme.pillFillPressed : (control.hovered ? Theme.pillFillHover : Theme.pillFill);
                }
                if (control.variant === "outlined") {
                    return control.hovered ? Theme.pillFill : "transparent";
                }
                // standard
                return control.hovered ? Theme.pillFill : control.customColor;
            }

            // Тонкий деликатный контур (подсвечивается акцентом Theme.primary при фокусе Tab)
            border.width: control.visualFocus ? 2 : ((control.variant === "glass" || control.variant === "circle" || control.variant === "tonal" || control.variant === "outlined") ? 1 : 0)
            border.color: {
                if (control.visualFocus) return Theme.primary;
                if (!control.enabled) return "transparent";
                if (control.variant === "glass") return control.hovered ? Theme.glassHighlight : Theme.glassEdge;
                if (control.variant === "circle") {
                    return control.checked ? Theme.glassCapsuleBorder : Theme.glassEdge;
                }
                if (control.variant === "tonal") return control.hovered ? Theme.glassHighlight : Theme.glassBorderColor;
                if (control.variant === "outlined") return control.hovered ? Theme.textPrimary : Theme.glassBorderColor;
                return "transparent";
            }

            Behavior on color { ColorAnimation { duration: Theme.animFast } }
            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
        }

        // Верхний спекулярный блик для варианта "glass" (в стиле BitChord light rim)
        Rectangle {
            visible: control.variant === "glass" && control.enabled && width > control.cornerRadius
            x: control.cornerRadius * 0.45
            y: 1
            width: Math.max(0, bgItem.width - control.cornerRadius * 0.9)
            height: bgItem.height * 0.42
            radius: control.cornerRadius * 0.75
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.glassHighlight }
                GradientStop { position: 1.0; color: "transparent" }
            }
            opacity: 0.5
        }
    }
}
