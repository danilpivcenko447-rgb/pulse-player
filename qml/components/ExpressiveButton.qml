import QtQuick
import QtQuick.Controls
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

    Accessible.name: text || tooltipText || iconName
    ExpressiveToolTip {
        visible: control.hovered && control.tooltipText.length > 0
        text: control.tooltipText
    }


    activeFocusOnTab: true
    implicitHeight: 40
    implicitWidth: Math.max(88, buttonRow.width + 32)
    padding: 0
    topPadding: 0
    bottomPadding: 0
    leftPadding: 0
    rightPadding: 0

    scale: pressed ? 0.96 : (hovered ? 1.01 : 1.0)
    Behavior on scale {
        NumberAnimation {
            duration: Theme.animFast
            easing.type: Easing.OutCubic
        }
    }

    contentItem: Item {
        Row {
            id: buttonRow
            anchors.centerIn: parent
            spacing: 8

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: control.iconName
                size: control.iconSize
                visible: control.iconName !== ""
                color: control.contentColor
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: control.text
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                font.bold: true
                color: control.contentColor
                visible: control.text !== ""
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
    }

    readonly property color contentColor: {
        if (!control.enabled) return Theme.textTertiary;
        if (control.variant === "filled") return Theme.primaryText;
        if (control.variant === "tonal") return (control.checked || control.highlighted) ? Theme.primaryContainerText : Theme.textPrimary;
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
        border.width: control.activeFocus ? 2 : (control.variant === "outlined" ? 1 : 0)

        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
    }
}
