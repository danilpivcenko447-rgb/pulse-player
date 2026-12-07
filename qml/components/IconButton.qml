import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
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
    property bool glassLive: Theme.ambientMotion
    property Item glassBackdrop: null
    readonly property bool useTrueGlass: Theme.liquidGlass && control.enabled
        && (control.variant === "glass" || control.variant === "circle" || control.variant === "tonal")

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
    Layout.alignment: Qt.AlignVCenter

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
    topInset: 0
    bottomInset: 0
    leftInset: 0
    rightInset: 0

    contentItem: Item {
        implicitWidth: control.implicitWidth
        implicitHeight: control.implicitHeight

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
        implicitWidth: control.implicitWidth
        implicitHeight: control.implicitHeight

        // Настоящий GlassPanel (нейтральное жидкое стекло без цвета обложки) для всех стеклянных/тональных кнопок
        GlassPanel {
            id: trueGlassDisk
            anchors.fill: parent
            visible: control.useTrueGlass
            backdrop: control.glassBackdrop ? control.glassBackdrop : (Theme.pageBackdropItem ? Theme.pageBackdropItem : Theme.backdropItem)
            cornerRadius: control.cornerRadius
            elevationShadow: false
            live: control.glassLive
            tint: control.checked
                ? (control.pressed ? Theme.glassFilledPressed : (control.hovered ? Theme.glassFilledHover : Theme.glassFilledBg))
                : (control.pressed ? Theme.glassButtonPressed : (control.hovered ? Theme.glassButtonHover : Theme.glassButtonTint))
            fallbackTint: control.checked ? Theme.glassFilledBg : Theme.glassButtonTint
            edgeColor: control.visualFocus
                ? Theme.primary
                : Qt.rgba(1, 1, 1, Theme.isDark ? (control.hovered ? 0.24 : 0.14) : 0.28)
            highlightColor: Qt.rgba(1, 1, 1, Theme.isDark ? 0.30 : 0.42)
        }

        // Тело стеклянной/тональной кнопки на токенах Theme (запасной режим / стандартная тема)
        Rectangle {
            id: glassDisk
            anchors.fill: parent
            radius: control.cornerRadius
            visible: !control.useTrueGlass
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
                        : (control.hovered ? Theme.glassButtonHover : Theme.glassButtonTint);
                }
                if (control.variant === "circle") {
                    if (control.checked) {
                        return control.pressed ? Theme.glassFilledPressed : (control.hovered ? Theme.glassFilledHover : Theme.glassFilledBg);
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

            border.width: control.visualFocus ? 2 : 0
            border.color: control.visualFocus ? Theme.primary : "transparent"

            Rectangle {
                anchors.fill: parent
                radius: glassDisk.radius
                visible: Theme.liquidGlass && control.enabled && control.variant !== "standard"
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, Theme.isDark ? (control.variant === "filled" ? 0.14 : 0.09) : 0.20) }
                    GradientStop { position: 0.55; color: "transparent" }
                }
            }

            Behavior on color { ColorAnimation { duration: Theme.animFast } }
            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
        }
    }
}
