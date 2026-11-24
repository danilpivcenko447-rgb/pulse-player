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

        // Тень под кнопкой
        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 2
            anchors.bottomMargin: -2
            radius: control.cornerRadius
            z: -2
            color: Qt.rgba(0, 0, 0, control.hovered ? 0.28 : 0.16)
            opacity: control.pressed ? 0.3 : 1.0
            visible: control.enabled
            Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
        }

        // Прозрачное тело кнопки (без окрашивания в цвет обложки и без белых полос)
        Rectangle {
            id: mainGlassBody
            anchors.fill: parent
            radius: control.cornerRadius

            color: {
                if (!control.enabled) return Qt.rgba(255, 255, 255, 0.04);
                if (control.variant === "filled") {
                    // Чистая белая кнопка (как в Apple Music)
                    return control.pressed
                        ? Qt.rgba(215/255, 215/255, 220/255, 1.0)
                        : (control.hovered ? Qt.rgba(242/255, 242/255, 246/255, 1.0) : "#FFFFFF");
                }
                if (control.variant === "tonal") {
                    // Прозрачное тёмное стекло
                    return control.pressed
                        ? Qt.rgba(255, 255, 255, 0.05)
                        : (control.hovered ? Qt.rgba(255, 255, 255, 0.15) : Qt.rgba(255, 255, 255, 0.08));
                }
                if (control.variant === "outlined") {
                    return control.hovered ? Qt.rgba(255, 255, 255, 0.10) : "transparent";
                }
                return control.hovered ? Qt.rgba(255, 255, 255, 0.08) : "transparent";
            }

            // Тонкий аккуратный контур (подсвечивается Theme.primary только при клавиатурном фокусе Tab)
            border.width: control.visualFocus ? 2 : 1
            border.color: {
                if (control.visualFocus) return Theme.primary;
                if (!control.enabled) return Qt.rgba(255, 255, 255, 0.04);
                if (control.variant === "filled") return "transparent";
                if (control.variant === "tonal") return Qt.rgba(255, 255, 255, control.hovered ? 0.22 : 0.12);
                if (control.variant === "outlined") return control.hovered ? "#FFFFFF" : Qt.rgba(255, 255, 255, 0.22);
                return "transparent";
            }

            Behavior on color { ColorAnimation { duration: Theme.animFast } }
            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }
        }
    }
}
