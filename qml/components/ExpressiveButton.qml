import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

Button {
    id: control

    // Варианты стиля: "filled", "tonal", "outlined", "text"
    property string variant: "tonal"
    property string iconName: ""
    property int iconSize: 18
    property color customAccent: Theme.primary
    property string tooltipText: ""
    property real cornerRadius: height / 2

    Accessible.name: text || tooltipText || iconName
    ExpressiveToolTip {
        visible: control.hovered && control.tooltipText.length > 0
        text: control.tooltipText
    }

    focusPolicy: Qt.TabFocus
    activeFocusOnTab: true
    implicitHeight: Theme.buttonHeight
    implicitWidth: Math.max(96, buttonRow.implicitWidth + 36)
    padding: 0
    topPadding: 0
    bottomPadding: 0
    leftPadding: 0
    rightPadding: 0

    HoverHandler {
        cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    opacity: control.enabled ? 1.0 : 0.48
    scale: !control.enabled ? 1.0 : (pressed ? 0.96 : (hovered ? 1.025 : 1.0))
    Behavior on scale {
        NumberAnimation {
            duration: Theme.animFast
            easing.type: Easing.OutCubic
        }
    }

    contentItem: Item {
        clip: true

        RowLayout {
            id: buttonRow
            anchors.centerIn: parent
            width: Math.min(implicitWidth, Math.max(0, parent.width - 24))
            spacing: 8

            Icon {
                Layout.alignment: Qt.AlignVCenter
                name: control.iconName
                size: control.iconSize
                visible: control.iconName !== ""
                color: control.contentColor
            }

            Text {
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                text: control.text
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                font.bold: true
                color: control.contentColor
                visible: control.text !== ""
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
    }

    readonly property color contentColor: {
        if (!control.enabled) return Theme.textTertiary;
        if (control.variant === "filled") {
            return Theme.liquidGlass ? Theme.glassFilledText : Theme.buttonFilledText;
        }
        if (control.variant === "tonal" || control.variant === "outlined") {
            return control.hovered ? Theme.glassTextPrimary : Theme.alpha(Theme.glassTextPrimary, 0.92);
        }
        return control.hovered ? Theme.glassTextPrimary : Theme.textSecondary;
    }

    background: Item {
        id: bgContainer

        // Единая капсула кнопки в стиле Liquid Glass (с кромкой и верхним световым бликом)
        Rectangle {
            id: mainGlassBody
            anchors.fill: parent
            radius: control.cornerRadius
            clip: true

            color: {
                if (!control.enabled) return Theme.alpha(Theme.foreground, 0.04);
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
                if (control.variant === "tonal") {
                    if (Theme.liquidGlass) {
                        return control.pressed
                            ? Theme.glassButtonPressed
                            : (control.hovered ? Theme.glassButtonHover : Theme.glassButtonTint);
                    }
                    return control.pressed
                        ? Theme.pillFillPressed
                        : (control.hovered ? Theme.pillFillHover : Theme.pillFill);
                }
                if (control.variant === "outlined") {
                    if (Theme.liquidGlass) {
                        return control.pressed
                            ? Theme.glassButtonPressed
                            : (control.hovered ? Theme.glassButtonHover : Theme.alpha(Theme.glassButtonTint, 0.65));
                    }
                    return control.hovered ? Theme.pillFillHover : Theme.pillFill;
                }
                // "text"
                return control.hovered ? (Theme.liquidGlass ? Theme.glassButtonTint : Theme.pillFill) : "transparent";
            }

            border.width: {
                if (control.visualFocus) return 2;
                if (Theme.liquidGlass && control.variant !== "text") return 1;
                return 0;
            }
            border.color: {
                if (control.visualFocus) return Theme.primary;
                if (!Theme.liquidGlass || control.variant === "text") return "transparent";
                if (control.variant === "filled") return Theme.glassFilledBorder;
                return control.hovered ? Theme.alpha(Theme.glassHighlight, 0.72) : Theme.glassEdge;
            }

            // Деликатный стеклянный блик на верхней кромке капсулы (повторяет оптику GlassTabBar)
            Rectangle {
                anchors.fill: parent
                radius: mainGlassBody.radius
                visible: Theme.liquidGlass && control.enabled && control.variant !== "text"
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.alpha(Theme.glassHighlight, control.variant === "filled" ? 0.30 : 0.24) }
                    GradientStop { position: 0.45; color: Theme.alpha(Theme.glassHighlight, 0.03) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        }
    }
}
