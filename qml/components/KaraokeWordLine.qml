import QtQuick
import QtQuick.Layouts
import MusicPlayer

// Пословное/послоговое отображение строки караоке (в стиле BitChord / Apple Music):
// мягкий градиентный край заливки (12 px shader wipe), поддержка LyricSyllable внутри слова и плавный микро-подъём активного слова.
Item {
    id: root

    property var words: []
    property real currentPosition: 0
    // Компенсация задержки аудиовывода WASAPI/буфера звуковой карты + зрительное опережение (~70 мс)
    property int leadInMs: 70
    readonly property real syncPosition: currentPosition + leadInMs
    property color accentColor: Theme.primary
    property color primaryColor: Theme.textPrimary
    property color dimColor: Qt.rgba(Theme.textPrimary.r, Theme.textPrimary.g, Theme.textPrimary.b, 0.40)
    property string fontFamily: Theme.fontDisplay
    property int pixelSize: 24
    property bool bold: true
    property bool enableScale: true
    property int alignment: Text.AlignLeft

    function computeWordProgress(wordData, wordText, wStart, wEnd, syncPos) {
        if (syncPos <= wStart) return 0.0;
        if (syncPos >= wEnd) return 1.0;
        if (wordData && wordData.syllables && wordData.syllables.length > 0 && wordText.length > 0) {
            const syls = wordData.syllables;
            const totalChars = Math.max(1, wordText.length);
            for (let i = 0; i < syls.length; ++i) {
                const syl = syls[i];
                if (syncPos < syl.startTime) {
                    return Math.max(0.0, Math.min(1.0, syl.startChar / totalChars));
                }
                if (syncPos < syl.endTime) {
                    const span = Math.max(1, syl.endTime - syl.startTime);
                    const through = (syncPos - syl.startTime) / span;
                    const chars = syl.startChar + through * (syl.endChar - syl.startChar);
                    return Math.max(0.0, Math.min(1.0, chars / totalChars));
                }
            }
            return 1.0;
        }
        return Math.max(0.0, Math.min(1.0, (syncPos - wStart) / Math.max(1, (wEnd - wStart))));
    }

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
                readonly property real wordProgress: root.computeWordProgress(
                    modelData, wordText, wStart, wEnd, root.syncPosition
                )
                readonly property real singEnvelope: isSinging ? Math.sin(Math.PI * wordProgress) : 0.0

                implicitWidth: baseText.implicitWidth
                implicitHeight: baseText.implicitHeight
                transformOrigin: Item.Bottom
                scale: (root.enableScale && isSinging) ? (1.0 + 0.036 * singEnvelope) : 1.0
                Behavior on scale {
                    enabled: root.enableScale
                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                }
                transform: Translate {
                    y: {
                        if (!root.enableScale) return 0.0;
                        if (wordDelegate.isSinging) return -2.5 * (0.55 + 0.45 * wordDelegate.singEnvelope);
                        if (wordDelegate.isPast) return -1.0;
                        return 0.0;
                    }
                    Behavior on y {
                        enabled: root.enableScale
                        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                    }
                }

                // 1. Базовый текст слова; во время пения (isSinging) рендерится с 2x суперсэмплингом для идеальной чёткости при подъёме
                Text {
                    id: baseText
                    anchors.fill: parent
                    text: wordDelegate.wordText
                    font.family: root.fontFamily
                    font.pixelSize: root.pixelSize
                    font.bold: root.bold
                    color: wordDelegate.isPast ? root.primaryColor : root.dimColor
                    layer.enabled: wordDelegate.isSinging
                    layer.smooth: true
                    layer.textureSize: {
                        const dpr = (root.Window.window && root.Window.window.devicePixelRatio > 0)
                            ? root.Window.window.devicePixelRatio
                            : 1.0;
                        const ss = Math.max(2.0, dpr * 1.5);
                        return Qt.size(Math.max(1, Math.ceil(width * ss)), Math.max(1, Math.ceil(height * ss)));
                    }
                }

                // 2. Чёткий, но мягкий край заливки (5 px) поверх 2x суперсэмплированной текстуры
                ShaderEffect {
                    anchors.fill: parent
                    visible: wordDelegate.isSinging
                    smooth: true

                    property variant source: baseText
                    property real progress: wordDelegate.wordProgress
                    property real itemWidth: Math.max(1.0, wordDelegate.width)
                    property real featherPx: 5.0
                    property color activeColor: root.primaryColor
                    property color dimColor: root.dimColor

                    fragmentShader: "qrc:/qt/qml/MusicPlayer/shaders/karaoke_wipe.frag.qsb"
                }
            }
        }
    }
}
