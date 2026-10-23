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

    implicitWidth: 40
    implicitHeight: 40

    scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
    Behavior on scale {
        NumberAnimation {
            duration: Theme.animFast
            easing.type: Easing.OutBack
            easing.overshoot: 1.3
        }
    }

    ToolTip.visible: tooltipText !== "" && hovered
    ToolTip.delay: 300
    ToolTip.timeout: 4000
    ToolTip.text: tooltipText

    contentItem: Icon {
        anchors.centerIn: parent
        name: control.iconName
        size: control.iconSize
        color: control.resolvedIconColor
    }

    readonly property color resolvedIconColor: {
        if (control.iconColor !== "transparent" && control.iconColor.a > 0) return control.iconColor;
        if (!control.enabled) return Theme.textTertiary;
        if (control.variant === "filled") return Theme.onPrimary;
        if (control.checked) return Theme.onPrimaryContainer;
        if (control.hovered) return Theme.primary;
        return Theme.onSurface;
    }

    background: Rectangle {
        radius: control.cornerRadius
        color: {
            if (control.customColor !== "transparent") return control.customColor;
            if (!control.enabled) return "transparent";
            if (control.checked) return Theme.primaryContainer;
            if (control.variant === "filled") {
                return control.hovered ? Qt.lighter(Theme.primary, 1.1) : Theme.primary;
            }
            if (control.variant === "tonal") {
                return control.hovered ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh;
            }
            return control.hovered ? Theme.surfaceContainerHigh : "transparent";
        }

        border.color: control.variant === "outlined" ? (control.hovered ? Theme.primary : Theme.outlineVariant) : "transparent"
        border.width: control.variant === "outlined" ? 1 : 0

        Behavior on color { ColorAnimation { duration: Theme.animFast } }
    }
}
