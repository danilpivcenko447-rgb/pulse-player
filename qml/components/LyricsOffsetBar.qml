import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

// Панель точной подстройки синхронизации текста караоке в стиле Liquid Glass
// Позволяет на лету сдвигать слова песни с шагом 0.5 с или колесом мыши с шагом 0.1 с
Item {
    id: root

    property var lyricsManager: null
    property bool compact: false

    readonly property var currentOffset: (lyricsManager && lyricsManager.offsetMs !== undefined) ? lyricsManager.offsetMs : 0
    readonly property bool hasOffset: currentOffset !== 0

    function formatOffset(ms) {
        if (ms === 0) return qsTr("0.0 с");
        var sec = (ms / 1000.0).toFixed(1);
        return (ms > 0 ? "+" : "") + sec + qsTr(" с");
    }

    implicitHeight: 34
    implicitWidth: layoutRow.implicitWidth + 16

    // Плавное появление/исчезновение
    opacity: (lyricsManager && lyricsManager.hasLyrics && lyricsManager.isSynced) ? 1.0 : 0.0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }

    // Тень под стеклянным чипом (Elevation Shadow)
    Rectangle {
        anchors.fill: bgCard
        anchors.topMargin: 3
        anchors.bottomMargin: -2
        radius: 17
        color: Qt.rgba(0, 0, 0, Theme.isDark ? 0.35 : 0.12)
        z: -2
    }

    // Стеклянная капсула в стиле Liquid Glass
    Rectangle {
        id: bgCard
        anchors.fill: parent
        radius: 17
        color: root.hasOffset
            ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.24)
            : Qt.rgba(1, 1, 1, Theme.isDark ? 0.07 : 0.40)
        border.color: root.hasOffset
            ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.55)
            : Qt.rgba(1.0, 1.0, 1.0, Theme.isDark ? 0.16 : 0.35)
        border.width: 1

        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

        // Верхний оптический блик стекла (Liquid Glass Specular Highlight)
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: 16
            color: "transparent"
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, Theme.isDark ? 0.18 : 0.35) }
                GradientStop { position: 0.35; color: "transparent" }
            }
        }

        RowLayout {
            id: layoutRow
            anchors.centerIn: parent
            spacing: 3

            // Кнопка «−0.5с» (слова появятся раньше)
            Rectangle {
                id: minusBtn
                implicitWidth: 40
                implicitHeight: 26
                radius: 13
                color: minusMouse.pressed ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.28)
                     : (minusMouse.containsMouse ? Qt.rgba(1, 1, 1, Theme.isDark ? 0.12 : 0.30) : "transparent")
                scale: minusMouse.pressed ? 0.94 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.animFast } }
                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                Text {
                    anchors.centerIn: parent
                    text: qsTr("−0.5с")
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.bold: true
                    color: minusMouse.containsMouse ? Theme.primary : Theme.textPrimary
                }

                MouseArea {
                    id: minusMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.lyricsManager) {
                            root.lyricsManager.adjustSyncOffset(-500);
                        }
                    }
                }

                ExpressiveToolTip {
                    visible: minusMouse.containsMouse
                    text: qsTr("Сдвиг назад на 0.5 с\n(слова текста появятся раньше)")
                }
            }

            // Тонкий вертикальный стеклянный разделитель
            Rectangle {
                implicitWidth: 1
                implicitHeight: 14
                color: Qt.rgba(1, 1, 1, Theme.isDark ? 0.14 : 0.25)
            }

            // Центральный стеклянный чип: текущее смещение (клик = сброс на 0.0с, колесо мыши = ±0.1с)
            Rectangle {
                id: centerBadge
                implicitWidth: Math.max(54, offsetRow.implicitWidth + 16)
                implicitHeight: 26
                radius: 13
                color: root.hasOffset
                    ? (centerMouse.containsMouse ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.38)
                                                : Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.22))
                    : (centerMouse.containsMouse ? Qt.rgba(1, 1, 1, Theme.isDark ? 0.12 : 0.30) : "transparent")
                scale: centerMouse.pressed ? 0.94 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.animFast } }
                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                RowLayout {
                    id: offsetRow
                    anchors.centerIn: parent
                    spacing: 4

                    Icon {
                        visible: root.hasOffset
                        name: "refresh"
                        size: 13
                        color: Theme.primary
                    }

                    Text {
                        text: root.formatOffset(root.currentOffset)
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.bold: true
                        color: root.hasOffset ? Theme.primary : Theme.textPrimary
                    }
                }

                MouseArea {
                    id: centerMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: root.hasOffset ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        if (root.lyricsManager && root.hasOffset) {
                            root.lyricsManager.resetSyncOffset();
                        }
                    }
                }

                WheelHandler {
                    id: offsetWheel
                    target: centerBadge
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: (event) => {
                        if (!root.lyricsManager) return;
                        if (event.angleDelta.y > 0) {
                            root.lyricsManager.adjustSyncOffset(100);
                        } else if (event.angleDelta.y < 0) {
                            root.lyricsManager.adjustSyncOffset(-100);
                        }
                    }
                }

                ExpressiveToolTip {
                    visible: centerMouse.containsMouse
                    text: root.hasOffset
                        ? qsTr("Текущий сдвиг: %1\nНажмите для сброса на 0.0 с\nКолесо мыши: шаг ±0.1 с").arg(root.formatOffset(root.currentOffset))
                        : qsTr("Синхронизация точная (0.0 с)\nКолесо мыши: подстройка ±0.1 с")
                }
            }

            // Тонкий вертикальный стеклянный разделитель
            Rectangle {
                implicitWidth: 1
                implicitHeight: 14
                color: Qt.rgba(1, 1, 1, Theme.isDark ? 0.14 : 0.25)
            }

            // Кнопка «+0.5с» (слова появятся позже)
            Rectangle {
                id: plusBtn
                implicitWidth: 40
                implicitHeight: 26
                radius: 13
                color: plusMouse.pressed ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.28)
                     : (plusMouse.containsMouse ? Qt.rgba(1, 1, 1, Theme.isDark ? 0.12 : 0.30) : "transparent")
                scale: plusMouse.pressed ? 0.94 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.animFast } }
                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                Text {
                    anchors.centerIn: parent
                    text: qsTr("+0.5с")
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.bold: true
                    color: plusMouse.containsMouse ? Theme.primary : Theme.textPrimary
                }

                MouseArea {
                    id: plusMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.lyricsManager) {
                            root.lyricsManager.adjustSyncOffset(500);
                        }
                    }
                }

                ExpressiveToolTip {
                    visible: plusMouse.containsMouse
                    text: qsTr("Сдвиг вперёд на 0.5 с\n(слова текста появятся позже)")
                }
            }
        }
    }
}
