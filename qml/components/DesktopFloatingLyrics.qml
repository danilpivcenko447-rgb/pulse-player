import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import MusicPlayer

// Плавающий текст караоке поверх всех окон Windows (Desktop Floating Lyrics)
// Строго однострочный режим с автоматическим плавным центрированием по текущему слову
Window {
    id: root

    property var player: null
    property var lyricsManager: null

    // Настройки внешнего вида
    property int fontSize: 18
    property bool isLocked: false
    property bool hasTranslation: !!(root.lyricsManager && root.lyricsManager.isTranslated && currentTranslationText !== "")

    signal openMainWindowRequested()

    // Данные текущей строки текста
    readonly property int lineIdx: (root.lyricsManager && root.lyricsManager.hasLyrics) ? root.lyricsManager.currentLineIndex : -1
    readonly property var currentLineData: (root.lyricsManager && root.lyricsManager.hasLyrics && lineIdx >= 0 && lineIdx < root.lyricsManager.lines.length)
        ? root.lyricsManager.lines[lineIdx] : null
    readonly property string currentLineText: currentLineData ? (currentLineData.text ? currentLineData.text.replace(/[\r\n]+/g, " ").trim() : "") : ""
    readonly property string currentTranslationText: (root.lyricsManager && root.lyricsManager.isTranslated && currentLineData && currentLineData.translation)
        ? currentLineData.translation.replace(/[\r\n]+/g, " ").trim() : ""
    readonly property bool isInstrumentalLine: !!(root.lyricsManager && root.lyricsManager.hasLyrics && currentLineData && (
        currentLineData.isInstrumental ||
        !currentLineText ||
        currentLineText === "♪ ♪ ♪" ||
        currentLineText === "..." ||
        currentLineText === "…" ||
        /^\s*(\.{2,}|…|[\s\.\u2026♪♫♩♬]+)\s*$/.test(currentLineText)
    ))
    readonly property var currentWords: (currentLineData && currentLineData.words) ? currentLineData.words : []

    title: qsTr("Плавающий текст — Pulse")
    flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.SubWindow
    color: "transparent"

    width: 860
    height: hasTranslation ? 82 : 62
    minimumWidth: 520
    maximumWidth: 1400

    Behavior on height { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

    Component.onCompleted: {
        // Позиционируем окно по центру в нижней трети экрана
        if (root.x <= 0 || root.y <= 0) {
            root.x = Math.max(20, Math.round((Screen.width - root.width) / 2));
            root.y = Math.max(40, Math.round(Screen.height - root.height - 100));
        }
    }

    // Главная стеклянная капсула
    Rectangle {
        id: capsule
        anchors.fill: parent
        anchors.margins: 4
        radius: height / 2
        color: Qt.rgba(18/255, 18/255, 24/255, 0.88)
        border.width: 1
        border.color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.16) : Qt.rgba(0, 0, 0, 0.15)
        clip: true

        // Область свободного перетаскивания окна по экрану
        MouseArea {
            id: dragMouseArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: root.isLocked ? Qt.ArrowCursor : (containsMouse ? Qt.SizeAllCursor : Qt.ArrowCursor)

            property point clickPos: Qt.point(0, 0)
            onPressed: (mouse) => {
                if (mouse.button === Qt.LeftButton) {
                    clickPos = Qt.point(mouse.x, mouse.y);
                }
            }
            onPositionChanged: (mouse) => {
                if (!root.isLocked && pressedButtons === Qt.LeftButton) {
                    root.x += mouse.x - clickPos.x;
                    root.y += mouse.y - clickPos.y;
                }
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 12

            // 1. Мини-обложка альбома слева (клик разворачивает главное окно плеера)
            Item {
                Layout.preferredWidth: 38
                Layout.preferredHeight: 38
                Layout.alignment: Qt.AlignVCenter

                Rectangle {
                    anchors.fill: parent
                    radius: 10
                    color: Theme.surfaceContainerHighest
                    clip: true

                    Image {
                        anchors.fill: parent
                        source: (root.player && root.player.hasCover && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        mipmap: true
                        visible: !!(root.player && root.player.hasCover)
                    }

                    Icon {
                        anchors.centerIn: parent
                        name: "music_note"
                        size: 20
                        color: Theme.textTertiary
                        visible: !root.player || !root.player.hasCover
                    }
                }

                MouseArea {
                    id: miniCoverMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onClicked: root.openMainWindowRequested()
                }

                ExpressiveToolTip {
                    visible: miniCoverMouse.containsMouse
                    text: qsTr("Открыть главное окно плеера")
                }
            }

            // 2. Центральная область текста (строго в одну горизонтальную линию)
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 2
                Layout.alignment: Qt.AlignVCenter

                // Строка караоке / текста
                Item {
                    id: lyricContainer
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.fontSize + 14
                    Layout.fillHeight: !root.hasTranslation
                    clip: true

                    // 2А. Инструментальный проигрыш
                    RowLayout {
                        anchors.centerIn: parent
                        visible: root.isInstrumentalLine || !!(root.lyricsManager && root.lyricsManager.isInstrumental)
                        spacing: 8

                        InstrumentalBreakIndicator {
                            active: true
                            playing: !!(root.player && root.player.isPlaying)
                            accentColor: "#FFFFFF"
                        }

                        Text {
                            text: (root.lyricsManager && root.lyricsManager.isInstrumental)
                                ? qsTr("♫  Инструментальная композиция  ♫")
                                : qsTr("♫  Инструментальный проигрыш  ♫")
                            font.family: Theme.fontDisplay
                            font.pixelSize: root.fontSize - 1
                            font.bold: true
                            color: Qt.rgba(255, 255, 255, 0.90)
                        }
                    }

                    // 2Б. Пословное караоке в одну горизонтальную строку с плавным авто-скроллом
                    Item {
                        id: wordsContainer
                        anchors.fill: parent
                        visible: !root.isInstrumentalLine && root.currentWords && root.currentWords.length > 0

                        property real targetX: {
                            if (wordsRow.implicitWidth <= width) {
                                return Math.round((width - wordsRow.implicitWidth) / 2);
                            }
                            var singingX = wordsRow.currentSingingX;
                            var desiredX = (width / 2) - singingX;
                            return Math.round(Math.max(width - wordsRow.implicitWidth, Math.min(0, desiredX)));
                        }

                        Row {
                            id: wordsRow
                            x: wordsContainer.targetX
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6
                            property real currentSingingX: implicitWidth / 2

                            Behavior on x { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

                            Repeater {
                                model: root.currentWords

                                delegate: Item {
                                    id: wDel
                                    readonly property string wText: (modelData && modelData.word) ? modelData.word : ""
                                    readonly property real wStart: (modelData && modelData.startTime !== undefined) ? modelData.startTime : 0
                                    readonly property real wEnd: (modelData && modelData.endTime !== undefined) ? modelData.endTime : (wStart + 350)
                                    readonly property bool isPast: root.player ? (root.player.position >= wEnd) : false
                                    readonly property bool isSinging: root.player ? (root.player.position >= wStart && root.player.position < wEnd) : false
                                    readonly property real wProg: isSinging
                                        ? Math.max(0.0, Math.min(1.0, (root.player.position - wStart) / Math.max(1, (wEnd - wStart))))
                                        : (isPast ? 1.0 : 0.0)

                                    onIsSingingChanged: {
                                        if (isSinging) {
                                            wordsRow.currentSingingX = x + width / 2;
                                        }
                                    }

                                    implicitWidth: wBaseText.implicitWidth
                                    implicitHeight: wBaseText.implicitHeight

                                    // Базовый слой слова
                                    Text {
                                        id: wBaseText
                                        anchors.fill: parent
                                        text: wDel.wText
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: root.fontSize
                                        font.bold: true
                                        color: wDel.isPast ? "#FFFFFF" : Qt.rgba(255, 255, 255, 0.40)
                                    }

                                    // Слой прогрессивной заливки по буквам слева направо
                                    Item {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: wDel.isPast ? parent.width : (wDel.isSinging ? Math.round(parent.width * wDel.wProg) : 0)
                                        clip: true
                                        visible: wDel.isSinging || wDel.isPast

                                        Behavior on width {
                                            enabled: wDel.isSinging
                                            NumberAnimation {
                                                duration: 50
                                                easing.type: Easing.Linear
                                            }
                                        }

                                        Text {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            text: wDel.wText
                                            font.family: Theme.fontDisplay
                                            font.pixelSize: root.fontSize
                                            font.bold: true
                                            color: "#FFFFFF"
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 2В. Статичная строка (если пословных меток нет)
                    Text {
                        anchors.centerIn: parent
                        width: parent.width
                        visible: !root.isInstrumentalLine && (!root.currentWords || root.currentWords.length === 0) && root.currentLineText !== ""
                        text: root.currentLineText
                        font.family: Theme.fontDisplay
                        font.pixelSize: root.fontSize
                        font.bold: true
                        color: "#FFFFFF"
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    // 2Г. Название трека и артист, если текста нет
                    Text {
                        anchors.centerIn: parent
                        width: parent.width
                        visible: !root.isInstrumentalLine && !(root.lyricsManager && root.lyricsManager.isInstrumental) && ((!root.lyricsManager || !root.lyricsManager.hasLyrics) || (root.currentLineText === "" && (!root.currentWords || root.currentWords.length === 0)))
                        text: (root.player && root.player.hasTrack)
                            ? (root.player.trackTitle + ((root.player.artist && root.player.artist.length > 0) ? (" • " + root.player.artist) : ""))
                            : qsTr("Pulse — музыкальный плеер")
                        font.family: Theme.fontDisplay
                        font.pixelSize: root.fontSize - 1
                        font.bold: true
                        color: Qt.rgba(255, 255, 255, 0.85)
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                }

                // Вторая строка: русский перевод (если включен)
                Text {
                    Layout.fillWidth: true
                    visible: root.hasTranslation && !root.isInstrumentalLine
                    text: root.currentTranslationText
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    color: Qt.rgba(255, 255, 255, 0.70)
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }

            // 3. Блок управления справа (аккуратный фиксированный ряд кнопок)
            RowLayout {
                id: controlsRow
                Layout.alignment: Qt.AlignVCenter
                spacing: 4

                opacity: dragMouseArea.containsMouse ? 1.0 : 0.40
                Behavior on opacity { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                // Предыдущий трек
                IconButton {
                    implicitWidth: 30
                    implicitHeight: 30
                    iconSize: 16
                    iconName: "skip_previous"
                    tooltipText: qsTr("Предыдущий трек")
                    onClicked: if (root.player) root.player.playPrevious()
                }

                // Воспроизведение / Пауза
                IconButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    iconSize: 18
                    iconName: (root.player && root.player.isPlaying) ? "pause" : "play_arrow"
                    variant: "circle"
                    checked: true
                    tooltipText: (root.player && root.player.isPlaying) ? qsTr("Пауза") : qsTr("Воспроизведение")
                    onClicked: if (root.player) root.player.togglePlayPause()
                }

                // Следующий трек
                IconButton {
                    implicitWidth: 30
                    implicitHeight: 30
                    iconSize: 16
                    iconName: "skip_next"
                    tooltipText: qsTr("Следующий трек")
                    onClicked: if (root.player) root.player.playNext()
                }

                // Закрепление на экране
                IconButton {
                    implicitWidth: 28
                    implicitHeight: 28
                    iconSize: 15
                    iconName: root.isLocked ? "lock" : "lock_open"
                    tooltipText: root.isLocked ? qsTr("Разблокировать перемещение") : qsTr("Закрепить позицию")
                    onClicked: root.isLocked = !root.isLocked
                }

                // Закрыть
                IconButton {
                    implicitWidth: 28
                    implicitHeight: 28
                    iconSize: 15
                    iconName: "close"
                    tooltipText: qsTr("Скрыть плавающий текст (Ctrl+Alt+L)")
                    onClicked: root.visible = false
                }
            }
        }
    }
}
