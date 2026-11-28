import QtQuick
import QtQuick.Layouts
import MusicPlayer

// Единая стеклянная панель вкладок поверх GlassPanel с эффектом жидкого растяжения капсулы (BitChord)
GlassPanel {
    id: root

    property var model: []
    property int activeIndex: -1
    property real maxCapsuleWidth: 72
    property int labelPixelSize: 11

    signal tabClicked(int index, var tabData)

    height: 56
    implicitHeight: 56
    cornerRadius: height / 2
    elevationShadow: false

    // Отслеживаем цель для расчёта мгновенного растяжения при перелёте капсулы
    property real targetCapsuleX: activeCapsule.visible
        ? Math.round(16 + root.activeIndex * activeCapsule.tabWidth + (activeCapsule.tabWidth - activeCapsule.width) / 2)
        : -100

    // Полупрозрачная акцентная капсула под активной вкладкой (с «жидким» растяжением как в BitChord GlassSelectionPill)
    Rectangle {
        id: activeCapsule
        y: 7
        height: 42
        radius: height / 2
        color: Theme.glassCapsuleFill
        border.color: Theme.glassCapsuleBorder
        border.width: 1

        readonly property int tabCount: Math.max(1, tabRepeater.count)
        readonly property real availWidth: Math.max(0, root.width - 32)
        readonly property real tabWidth: availWidth / tabCount

        width: Math.min(Math.round(tabWidth - 6), root.maxCapsuleWidth)
        visible: root.activeIndex >= 0 && root.activeIndex < tabRepeater.count

        x: root.targetCapsuleX

        readonly property real lag: activeCapsule.tabWidth > 0
            ? Math.min(1.0, Math.abs(root.targetCapsuleX - x) / activeCapsule.tabWidth)
            : 0.0

        transformOrigin: Item.Center
        scale: 1.0
        transform: Scale {
            origin.x: activeCapsule.width * 0.5
            origin.y: activeCapsule.height * 0.5
            xScale: 1.0 + activeCapsule.lag * Theme.glassTabStretch
            yScale: 1.0 - activeCapsule.lag * Theme.glassTabStretch * Theme.glassTabSquash
        }

        Behavior on x {
            NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic }
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        spacing: 0

        Repeater {
            id: tabRepeater
            model: root.model

            delegate: Item {
                id: tabItem
                required property var modelData
                required property int index

                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                clip: true

                readonly property bool isActive: root.activeIndex === index
                readonly property bool isHovered: tabMouse.containsMouse
                readonly property color activeTextColor: (modelData && modelData.accentColor)
                                                         ? modelData.accentColor
                                                         : Theme.glassTextPrimary

                Accessible.role: Accessible.Button
                Accessible.name: modelData ? modelData.name : ""
                Accessible.onPressAction: root.tabClicked(index, modelData)

                MouseArea {
                    id: tabMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData ? modelData.name : ""
                    Accessible.onPressAction: root.tabClicked(index, modelData)
                    onClicked: root.tabClicked(index, modelData)
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 2
                    width: Math.min(parent.width - 4, root.maxCapsuleWidth)

                    Icon {
                        Layout.alignment: Qt.AlignHCenter
                        name: modelData ? modelData.icon : ""
                        size: 19
                        color: {
                            if (tabItem.isActive) return tabItem.activeTextColor;
                            if (tabItem.isHovered) return Theme.glassTextPrimary;
                            return Theme.glassTextMuted;
                        }
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData ? modelData.name : ""
                        font.family: Theme.fontFamily
                        font.pixelSize: root.labelPixelSize
                        font.bold: tabItem.isActive
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        color: {
                            if (tabItem.isActive) return tabItem.activeTextColor;
                            if (tabItem.isHovered) return Theme.glassTextPrimary;
                            return Theme.glassTextMuted;
                        }
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    }
                }
            }
        }
    }
}
