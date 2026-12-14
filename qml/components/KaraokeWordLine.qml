import QtQuick
import QtQuick.Window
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

                property bool entered: false
                Component.onCompleted: entered = true

                readonly property string wordText: (modelData && modelData.word) ? modelData.word : ""
                readonly property real wStart: (modelData && modelData.startTime !== undefined) ? modelData.startTime : 0
                readonly property real wEnd: (modelData && modelData.endTime !== undefined) ? modelData.endTime : (wStart + 350)
                readonly property bool isPast: root.syncPosition >= wEnd
                readonly property bool isSinging: root.syncPosition >= wStart && root.syncPosition < wEnd
                readonly property bool liftActive: entered && isSinging
                readonly property bool pastSettled: entered && isPast
                readonly property real wordProgress: root.computeWordProgress(
                    modelData, wordText, wStart, wEnd, root.syncPosition
                )

                implicitWidth: baseText.implicitWidth
                implicitHeight: baseText.implicitHeight
                width: implicitWidth
                height: implicitHeight
                transformOrigin: Item.Center
                scale: (root.enableScale && liftActive) ? 1.045 : 1.0
                Behavior on scale {
                    enabled: root.enableScale
                    NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                }
                transform: Translate {
                    y: {
                        if (!root.enableScale) return 0.0;
                        if (wordDelegate.liftActive) return -3.0;
                        if (wordDelegate.pastSettled) return -1.4;
                        return 0.0;
                    }
                    Behavior on y {
                        enabled: root.enableScale
                        NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                    }
                }

                // 1. Чистая альфа-маска глифов (#FFFFFF, alpha = 1.0).
                //    Скрыта из прямого рендера через hideSource в ShaderEffectSource, чтобы не было двойной отрисовки
                //    и чтобы шейдер всегда получал tex.a == 1.0 внутри букв для 100% яркости activeColor.
                Text {
                    id: baseText
                    width: implicitWidth
                    height: implicitHeight
                    text: wordDelegate.wordText
                    font.family: root.fontFamily
                    font.pixelSize: root.pixelSize
                    font.bold: root.bold
                    color: "#FFFFFF"
                }

                // 2. Явный 2x-суперсэмплированный текстурный источник (live: false — рендерится 1 раз при появлении слова,
                //    а не каждый кадр, чтобы не нагружать GPU лишними FBO-проходами).
                ShaderEffectSource {
                    id: wordTextureSource
                    sourceItem: baseText
                    hideSource: true
                    live: false
                    visible: false
                    smooth: true
                    textureSize: {
                        const dpr = (Screen.devicePixelRatio > 0) ? Screen.devicePixelRatio : 1.0;
                        const ss = Math.min(2.0, Math.max(1.5, dpr));
                        return Qt.size(
                            Math.max(1, Math.ceil(baseText.implicitWidth * ss)),
                            Math.max(1, Math.ceil(baseText.implicitHeight * ss))
                        );
                    }
                    Component.onCompleted: Qt.callLater(wordTextureSource.scheduleUpdate)
                }

                Connections {
                    target: baseText
                    function onTextChanged() { wordTextureSource.scheduleUpdate(); }
                    function onImplicitWidthChanged() { wordTextureSource.scheduleUpdate(); }
                    function onImplicitHeightChanged() { wordTextureSource.scheduleUpdate(); }
                }

                // 3. Мягкая градиентная заливка (10 px) слева направо + плавная волна подъёма для каждого слова
                ShaderEffect {
                    anchors.fill: parent
                    smooth: true

                    property variant source: wordTextureSource
                    property real progress: wordDelegate.wordProgress
                    property real itemWidth: Math.max(1.0, wordDelegate.width)
                    property real featherPx: 10.0
                    property color activeColor: root.primaryColor
                    property color dimColor: root.dimColor

                    fragmentShader: "qrc:/qt/qml/MusicPlayer/shaders/karaoke_wipe.frag.qsb"
                }
            }
        }
    }
}
