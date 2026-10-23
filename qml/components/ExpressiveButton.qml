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
    property real cornerRadius: Theme.radiusPill

    implicitHeight: 40
    implicitWidth: Math.max(88, buttonRow.implicitWidth + 32)

    scale: pressed ? 0.95 : (hovered ? 1.02 : 1.0)
    Behavior on scale {
        NumberAnimation {
            duration: Theme.animFast
            easing.type: Easing.OutBack
            easing.overshoot: 1.2
        }
    }

    ToolTip.visible: tooltipText !== "" && hovered
    ToolTip.delay: 350
    ToolTip.timeout: 4000
    ToolTip.text: tooltipText

    contentItem: RowLayout {
        id: buttonRow
        spacing: 8
        anchors.centerIn: parent

        Icon {
            name: control.iconName
            size: control.iconSize
            visible: control.iconName !== ""
            color: control.contentColor
        }

        Text {
            text: control.text
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            font.bold: true
            color: control.contentColor
            visible: control.text !== ""
            verticalAlignment: Text.AlignVCenter
        }
    }

    readonly property color contentColor: {
        if (!control.enabled) return Theme.textTertiary;
        if (control.variant === "filled") return Theme.onPrimary;
        if (control.variant === "tonal") return (control.checked || control.highlighted) ? Theme.onPrimaryContainer : Theme.textPrimary;
        if (control.variant === "outlined") return Theme.primary;
        return (control.hovered ? Theme.primary : Theme.textPrimary);
    }

    background: Rectangle {
        radius: control.cornerRadius
        color: {
            if (!control.enabled) return Theme.surfaceContainerLow;
            if (control.variant === "filled") {
                return control.pressed ? Qt.darker(Theme.primary, 1.15) : (control.hovered ? Qt.lighter(Theme.primary, 1.1) : Theme.primary);
            }
            if (control.variant === "tonal") {
                if (control.checked || control.highlighted) {
                    return Theme.primaryContainer;
                }
                return control.hovered ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh;
            }
            if (control.variant === "outlined") {
                return control.hovered ? Theme.surfaceContainerHighest : "transparent";
            }
            return control.hovered ? Theme.surfaceContainerHigh : "transparent";
        }

        border.color: control.variant === "outlined" ? (control.hovered ? Theme.primary : Theme.outlineVariant) : "transparent";
        border.width: control.variant === "outlined" ? 1 : 0

        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
    }
}
