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
    property real cornerRadius: height / 2

    Accessible.name: text || tooltipText || iconName
    ExpressiveToolTip {
        visible: control.hovered && control.tooltipText.length > 0
        text: control.tooltipText
    }

    focusPolicy: Qt.TabFocus
    activeFocusOnTab: true
    implicitHeight: 40
    implicitWidth: Math.max(92, buttonRow.width + 36)
    padding: 0
    topPadding: 0
    bottomPadding: 0
    leftPadding: 0
    rightPadding: 0

    scale: pressed ? 0.96 : (hovered ? 1.025 : 1.0)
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
        if (control.variant === "filled") return "#111114";
        if (control.variant === "tonal") return "#FFFFFF";
        if (control.variant === "outlined") return control.hovered ? "#FFFFFF" : Qt.rgba(255, 255, 255, 0.85);
        return (control.hovered ? "#FFFFFF" : Theme.textPrimary);
    }

    background: Item {
        id: bgContainer

        // Прозрачное тело кнопки без обводок и лишних теней
        Rectangle {
            id: mainGlassBody
            anchors.fill: parent
            radius: control.cornerRadius

            color: {
                if (!control.enabled) return Qt.rgba(255, 255, 255, 0.04);
                if (control.variant === "filled") {
                    // Основная кнопка белая
                    return control.pressed
                        ? Qt.rgba(215/255, 215/255, 220/255, 1.0)
                        : (control.hovered ? Qt.rgba(242/255, 242/255, 246/255, 1.0) : "#FFFFFF");
                }
                if (control.variant === "tonal") {
                    // Полупрозрачная белая вуаль без обводки
                    return control.pressed
                        ? Qt.rgba(255, 255, 255, 0.06)
                        : (control.hovered ? Qt.rgba(255, 255, 255, 0.18) : Qt.rgba(255, 255, 255, 0.10));
                }
                if (control.variant === "outlined") {
                    return control.hovered ? Qt.rgba(255, 255, 255, 0.14) : Qt.rgba(255, 255, 255, 0.08);
                }
                return control.hovered ? Qt.rgba(255, 255, 255, 0.08) : "transparent";
            }

            // Контур только при клавиатурном фокусе Tab
            border.width: control.visualFocus ? 2 : 0
            border.color: control.visualFocus ? Theme.primary : "transparent"

            Behavior on color { ColorAnimation { duration: Theme.animFast } }
            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
        }
    }
}
