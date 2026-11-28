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
        if (control.variant === "filled") return Theme.liquidGlass ? Theme.glassFilledText : Theme.buttonFilledText;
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

        // Настоящий GlassPanel для одиночных стеклянных кнопок (верхняя навигация, шапка NowPlaying и т.д.)
        GlassPanel {
            id: trueGlassDisk
            anchors.fill: parent
            visible: Theme.liquidGlass && control.variant === "glass" && control.enabled
            cornerRadius: control.cornerRadius
            elevationShadow: false
            live: Theme.ambientMotion
            tint: control.pressed
                ? Theme.glassButtonPressed
                : (control.hovered ? Theme.glassButtonHover : Theme.glassTint)
            edgeColor: control.visualFocus
                ? Theme.primary
                : (control.hovered ? Theme.alpha(Theme.glassHighlight, 0.78) : Theme.glassEdge)
        }

        // Тело стеклянной/тональной кнопки на токенах Theme
        Rectangle {
            id: glassDisk
            anchors.fill: parent
            radius: control.cornerRadius
            visible: !(Theme.liquidGlass && control.variant === "glass" && control.enabled)
            clip: true

            color: {
                if (!control.enabled) return "transparent";
                if (control.customColor !== "transparent" && control.customColor.a > 0) {
                    return control.pressed
                        ? Qt.darker(control.customColor, 1.15)
                        : (control.hovered ? Qt.lighter(control.customColor, 1.15) : control.customColor);
                }
                if (control.variant === "filled") {
                    if (Theme.liquidGlass) {
                        return control.pressed
                            ? Theme.glassFilledPressed
                            : (control.hovered ? Theme.glassFilledHover : Theme.glassFilledBg);
                    }
                    return control.pressed
                        ? Theme.buttonFilledPressed
                        : (control.hovered ? Theme.buttonFilledHover : Theme.buttonFilledBg);
                }
                if (control.variant === "glass") {
                    return control.pressed
                        ? Theme.glassButtonPressed
                        : (control.hovered ? Theme.glassButtonHover : Theme.glassTint);
                }
                if (control.variant === "circle") {
                    if (control.checked) {
                        return control.pressed ? Theme.glassButtonPressed : (control.hovered ? Theme.glassButtonHover : Theme.glassCapsuleFill);
                    }
                    return control.pressed ? Theme.glassButtonPressed : (control.hovered ? Theme.glassButtonHover : Theme.glassButtonTint);
                }
                if (control.variant === "tonal") {
                    return control.pressed
                        ? (Theme.liquidGlass ? Theme.glassButtonPressed : Theme.pillFillPressed)
                        : (control.hovered ? (Theme.liquidGlass ? Theme.glassButtonHover : Theme.pillFillHover) : (Theme.liquidGlass ? Theme.glassButtonTint : Theme.pillFill));
                }
                if (control.variant === "outlined") {
                    return control.hovered ? (Theme.liquidGlass ? Theme.glassButtonHover : Theme.pillFill) : (Theme.liquidGlass ? Theme.alpha(Theme.glassButtonTint, 0.5) : "transparent");
                }
                // standard
                return control.hovered ? (Theme.liquidGlass ? Theme.glassButtonTint : Theme.pillFill) : control.customColor;
            }

            border.width: {
                if (control.visualFocus) return 2;
                if (Theme.liquidGlass && control.enabled && control.variant !== "standard") return 1;
                return 0;
            }
            border.color: {
                if (control.visualFocus) return Theme.primary;
                if (!Theme.liquidGlass || control.variant === "standard") return "transparent";
                if (control.variant === "filled") return Theme.glassFilledBorder;
                if (control.checked) return Theme.glassCapsuleBorder;
                return control.hovered ? Theme.alpha(Theme.glassHighlight, 0.70) : Theme.glassEdge;
            }

            Rectangle {
                anchors.fill: parent
                radius: glassDisk.radius
                visible: Theme.liquidGlass && control.enabled && control.variant !== "standard"
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.alpha(Theme.glassHighlight, control.variant === "filled" ? 0.28 : 0.22) }
                    GradientStop { position: 0.45; color: Theme.alpha(Theme.glassHighlight, 0.02) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            Behavior on color { ColorAnimation { duration: Theme.animFast } }
            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
        }
    }
}
