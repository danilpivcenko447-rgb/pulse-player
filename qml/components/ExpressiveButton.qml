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
    property Item glassBackdrop: null
    property bool glassLive: Theme.ambientMotion
    readonly property bool useTrueGlass: Theme.liquidGlass && control.enabled && control.variant !== "text"

    Accessible.name: text || tooltipText || iconName
    ExpressiveToolTip {
        visible: control.hovered && control.tooltipText.length > 0
        text: control.tooltipText
    }

    focusPolicy: Qt.TabFocus
    activeFocusOnTab: true
    implicitHeight: Theme.buttonHeight
    implicitWidth: Math.max(96, contentRow.implicitWidth + 36)
    padding: 0
    topPadding: 0
    bottomPadding: 0
    leftPadding: 0
    rightPadding: 0
    topInset: 0
    bottomInset: 0
    leftInset: 0
    rightInset: 0
    Layout.alignment: Qt.AlignVCenter
    Layout.preferredHeight: implicitHeight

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
        implicitWidth: Math.max(96, contentRow.implicitWidth + 36)
        implicitHeight: control.implicitHeight
        clip: true

        Row {
            id: contentRow
            anchors.centerIn: parent
            height: Math.max(control.iconSize, btnText.implicitHeight)
            spacing: 8

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: control.iconName
                size: control.iconSize
                visible: control.iconName !== ""
                color: control.contentColor
            }

            Text {
                id: btnText
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(
                    implicitWidth,
                    Math.max(0, control.width - 24 - (control.iconName !== "" ? (control.iconSize + 8) : 0))
                )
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
        implicitWidth: 96
        implicitHeight: control.implicitHeight

        // Настоящий Liquid Glass (нейтральное стекло без цвета обложки) для всех кнопок ExpressiveButton
        GlassPanel {
            id: trueGlassPill
            anchors.fill: parent
            visible: control.useTrueGlass
            backdrop: control.glassBackdrop ? control.glassBackdrop : (Theme.pageBackdropItem ? Theme.pageBackdropItem : Theme.backdropItem)
            cornerRadius: control.cornerRadius
            elevationShadow: false
            live: control.glassLive
            tint: {
                if (control.variant === "filled") {
                    return control.pressed ? Theme.glassFilledPressed : (control.hovered ? Theme.glassFilledHover : Theme.glassFilledBg);
                }
                if (control.variant === "outlined") {
                    // Умножаем альфу на 0.65, а не перезаписываем её через Theme.alpha(), чтобы outlined не становился молочным
                    return control.pressed ? Theme.glassButtonPressed : (control.hovered ? Theme.glassButtonHover : Qt.rgba(Theme.glassButtonTint.r, Theme.glassButtonTint.g, Theme.glassButtonTint.b, Theme.glassButtonTint.a * 0.65));
                }
                return control.pressed ? Theme.glassButtonPressed : (control.hovered ? Theme.glassButtonHover : Theme.glassButtonTint);
            }
            fallbackTint: control.variant === "filled" ? Theme.glassFilledBg : Theme.glassButtonTint
            edgeColor: control.visualFocus
                ? Theme.primary
                : Qt.rgba(1, 1, 1, Theme.isDark ? (control.hovered ? 0.24 : 0.14) : 0.28)
            highlightColor: Qt.rgba(1, 1, 1, Theme.isDark ? 0.28 : 0.40)
        }

        // Запасное тело кнопки (для стандартной темы / text / disabled)
        Rectangle {
            id: mainGlassBody
            anchors.fill: parent
            radius: control.cornerRadius
            visible: !control.useTrueGlass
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

            border.width: control.visualFocus ? 2 : 0
            border.color: control.visualFocus ? Theme.primary : "transparent"

            // Деликатный нейтральный стеклянный перелив сверху без белой окантовки
            Rectangle {
                anchors.fill: parent
                radius: mainGlassBody.radius
                visible: Theme.liquidGlass && control.enabled && control.variant !== "text"
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, Theme.isDark ? (control.variant === "filled" ? 0.14 : 0.09) : 0.20) }
                    GradientStop { position: 0.55; color: "transparent" }
                }
            }

            Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
        }
    }
}
