import QtQuick
import QtQuick.Layouts
import MusicPlayer

// Пословное отображение строки караоке с плавной анимацией в стиле Apple Music и BitChord
// Поддерживает пословное свечение (bloom), микро-подъём при пении и прогрессивную заливку
Item {
    id: root

    property var words: []
    property qint64 currentPosition: 0
    property color accentColor: Theme.primary
    property color primaryColor: Theme.textPrimary
    property color dimColor: Qt.rgba(Theme.textPrimary.r, Theme.textPrimary.g, Theme.textPrimary.b, 0.40)
    property string fontFamily: Theme.fontDisplay
    property int pixelSize: 23
    property bool bold: true
    property int alignment: Text.AlignLeft

    implicitWidth: wordsFlow.implicitWidth
    implicitHeight: wordsFlow.implicitHeight

    Flow {
        id: wordsFlow
        anchors.horizontalCenter: (root.alignment === Text.AlignHCenter) ? parent.horizontalCenter : undefined
        anchors.left: (root.alignment !== Text.AlignHCenter) ? parent.left : undefined
        anchors.right: (root.alignment !== Text.AlignHCenter) ? parent.right : undefined
        width: (root.alignment === Text.AlignHCenter) ? Math.min(parent.width, implicitWidth) : parent.width
        spacing: 8

        Repeater {
            model: root.words

            delegate: Item {
                id: wordDelegate

                readonly property string wordText: (modelData && modelData.word) ? modelData.word : ""
                readonly property qint64 wStart: (modelData && modelData.startTime !== undefined) ? modelData.startTime : 0
                readonly property qint64 wEnd: (modelData && modelData.endTime !== undefined) ? modelData.endTime : (wStart + 350)
                readonly property bool isPast: root.currentPosition >= wEnd
                readonly property bool isSinging: root.currentPosition >= wStart && root.currentPosition < wEnd
                readonly property real wordProgress: isSinging
                    ? Math.max(0.0, Math.min(1.0, (root.currentPosition - wStart) / Math.max(1, (wEnd - wStart))))
                    : (isPast ? 1.0 : 0.0)

                implicitWidth: baseText.implicitWidth
                implicitHeight: baseText.implicitHeight

                // Мягкий неоновый ореол (Bloom Glow) под поющимся словом в стиле BitChord (GLOW_ALPHA = 0.62)
                Rectangle {
                    anchors.centerIn: parent
                    width: baseText.implicitWidth + 14
                    height: baseText.implicitHeight + 8
                    radius: height / 2
                    color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.38)
                    visible: wordDelegate.isSinging
                    opacity: wordDelegate.isSinging ? (0.45 + 0.55 * Math.sin(wordDelegate.wordProgress * Math.PI)) : 0.0
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                }

                // 1. Базовый слой: приглушённый для предстоящих слов или ярко-белый для уже спетых
                Text {
                    id: baseText
                    anchors.fill: parent
                    text: wordDelegate.wordText
                    font.family: root.fontFamily
                    font.pixelSize: root.pixelSize
                    font.bold: root.bold
                    color: wordDelegate.isPast ? root.primaryColor : root.dimColor
                    Behavior on color { ColorAnimation { duration: 180 } }

                    scale: wordDelegate.isSinging ? 1.08 : 1.0
                    transformOrigin: Item.Center
                    transform: Translate {
                        y: wordDelegate.isSinging ? -2.5 : 0
                        Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
                    }
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
                }

                // 2. Слой прогрессивной заливки (акцентный цвет, заполняющийся слева направо по мере пения слова)
                Item {
                    id: fillContainer
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Math.round(parent.width * wordDelegate.wordProgress)
                    clip: true
                    visible: wordDelegate.isSinging

                    Text {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        text: wordDelegate.wordText
                        font.family: root.fontFamily
                        font.pixelSize: root.pixelSize
                        font.bold: root.bold
                        color: root.accentColor

                        scale: baseText.scale
                        transformOrigin: Item.Center
                        transform: Translate { y: wordDelegate.isSinging ? -2.5 : 0 }
                    }
                }
            }
        }
    }
}
