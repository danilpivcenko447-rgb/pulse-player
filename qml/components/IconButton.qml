import QtQuick
import QtQuick.Controls
import MusicPlayer

Button {
    id: control

    property string iconName: ""
    property int iconSize: 20
    property string tooltipText: ""
    property string variant: "standard" // "standard", "filled", "tonal", "outlined"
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


    activeFocusOnTab: true
    implicitWidth: 40
    implicitHeight: 40

    scale: pressed ? 0.94 : (hovered ? 1.04 : 1.0)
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
        if (control.variant === "filled") return Theme.primaryText;
        if (control.checked) return Theme.primary;
        if (control.hovered) return Theme.textPrimary;
        return Theme.textSecondary;
    }

    background: Rectangle {
        radius: control.cornerRadius
        color: {
            if (!control.enabled) return "transparent";
            if (control.variant === "filled") {
                return control.pressed ? Qt.darker(Theme.primary, 1.15) : (control.hovered ? Qt.lighter(Theme.primary, 1.1) : Theme.primary);
            }
            if (control.variant === "tonal") {
                if (control.checked) return Theme.primaryContainer;
                return control.hovered ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh;
            }
            if (control.variant === "outlined") {
                return control.hovered ? Theme.surfaceContainerHighest : "transparent";
            }
            // standard
            if (control.checked) return Theme.secondaryContainer;
            if (control.hovered) return Theme.surfaceContainerHighest;
            return control.customColor;
        }

        border.color: control.variant === "outlined" ? (control.hovered ? Theme.primary : Theme.outlineVariant) : "transparent";
        border.width: control.activeFocus ? 2 : (control.variant === "outlined" ? 1 : 0)

        Behavior on color { ColorAnimation { duration: Theme.animFast } }
    }
}
