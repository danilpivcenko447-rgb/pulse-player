import QtQuick
import QtQuick.Layouts
import MusicPlayer

// Пословное отображение строки караоке с ультра-плавной анимацией прогрессивной заливки по буквам
// В стиле Spotify / Apple Music: стабильная типографика без дергания/зума слов, шелковистая интерполяция заливки
Item {
    id: root

    property var words: []
    property real currentPosition: 0
    // Компенсация задержки аудиовывода WASAPI/буфера звуковой карты + зрительное опережение (~70 мс)
    // Создаёт идеальное совпадение подсветки буквы со звуком вокала в наушниках/колонках (Apple Music style)
    property int leadInMs: 70
    readonly property real syncPosition: currentPosition + leadInMs
    property color accentColor: Theme.primary
    property color primaryColor: Theme.textPrimary
    property color dimColor: Qt.rgba(Theme.textPrimary.r, Theme.textPrimary.g, Theme.textPrimary.b, 0.40)
    property string fontFamily: Theme.fontDisplay
    property int pixelSize: 24
    property bool bold: true
    property bool enableScale: false
    property int alignment: Text.AlignLeft

    implicitWidth: wordsFlow.implicitWidth
    implicitHeight: Math.max(wordsFlow.implicitHeight, wordsFlow.childrenRect.height)
    height: implicitHeight

    Flow {
        id: wordsFlow
        // Ширина всегда равна parent.width (иначе привязка к implicitWidth схлопывает Flow до 1 слова в строке),
        // а горизонтальное смещение считаем по фактической ширине childrenRect.width.
        x: (root.alignment === Text.AlignHCenter)
            ? Math.max(0, (parent.width - childrenRect.width) * 0.5)
            : ((root.alignment === Text.AlignRight) ? Math.max(0, parent.width - childrenRect.width) : 0)
        anchors.top: parent.top
        width: parent.width
        spacing: (root.pixelSize < 20) ? 6 : 8

        Repeater {
            model: root.words

            delegate: Item {
                id: wordDelegate

                readonly property string wordText: (modelData && modelData.word) ? modelData.word : ""
                readonly property real wStart: (modelData && modelData.startTime !== undefined) ? modelData.startTime : 0
                readonly property real wEnd: (modelData && modelData.endTime !== undefined) ? modelData.endTime : (wStart + 350)
                readonly property bool isPast: root.syncPosition >= wEnd
                readonly property bool isSinging: root.syncPosition >= wStart && root.syncPosition < wEnd
                readonly property real wordProgress: isSinging
                    ? Math.max(0.0, Math.min(1.0, (root.syncPosition - wStart) / Math.max(1, (wEnd - wStart))))
                    : (isPast ? 1.0 : 0.0)

                implicitWidth: baseText.implicitWidth
                implicitHeight: baseText.implicitHeight

                // 1. Базовый фоновый слой слова: приглушённый для будущих слов, яркий для уже спетых
                Text {
                    id: baseText
                    anchors.fill: parent
                    text: wordDelegate.wordText
                    font.family: root.fontFamily
                    font.pixelSize: root.pixelSize
                    font.bold: root.bold
                    color: wordDelegate.isPast ? root.primaryColor : root.dimColor
                }

                // 2. Слой прогрессивной активной заливки по буквам слева направо (субпиксельная ширина без лишних аллокаций аниматоров)
                Item {
                    id: fillContainer
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: wordDelegate.isPast ? parent.width : (wordDelegate.isSinging ? (parent.width * wordDelegate.wordProgress) : 0)
                    clip: true
                    visible: wordDelegate.isSinging || wordDelegate.isPast

                    Text {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        text: wordDelegate.wordText
                        font.family: root.fontFamily
                        font.pixelSize: root.pixelSize
                        font.bold: root.bold
                        color: root.primaryColor
                    }
                }
            }
        }
    }
}
