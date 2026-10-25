import QtQuick
import MusicPlayer

// Индикатор инструментального проигрыша (паузы в песне без слов)
// Отображает плавно подпрыгивающие ноты бегущей волной в стиле PixelPlayer / Apple Music
Item {
    id: root

    // Активна ли текущая строка (играет ли прямо сейчас этот проигрыш)
    property bool active: false
    // Воспроизводится ли трек в плеере
    property bool playing: false
    // Акцентный цвет альбома
    property color accentColor: Theme.primary
    // Цвет в неактивном состоянии
    property color inactiveColor: Theme.textTertiary

    // Набор различных музыкальных нот (одиночная, двойная/соединенная, шестнадцатая, четвертная)
    readonly property var noteIcons: [
        "music_note",
        "music_note_beamed",
        "music_note_sixteenth",
        "music_note_stem",
        "music_note_beamed"
    ]

    implicitWidth: notesRow.implicitWidth
    implicitHeight: 38

    // Единая непрерывная фаза волны (от 0 до 2*PI) для синхронного движения всех нот без рассинхронизации
    property real phase: 0.0

    NumberAnimation on phase {
        running: root.active && root.playing && Theme.animationsEnabled
        from: 0.0
        to: Math.PI * 2
        duration: Theme.duration(1250)
        loops: Animation.Infinite
    }

    // БЕЗ рамки и плашки: ноты парят непосредственно в строке караоке
    Item {
        id: notesContainer
        anchors.centerIn: parent
        implicitWidth: notesRow.implicitWidth
        implicitHeight: 36

        Row {
            id: notesRow
            anchors.centerIn: parent
            spacing: 16

            Repeater {
                model: 5

                Item {
                    id: noteContainer
                    width: 24
                    height: 24

                    // Фазовый сдвиг для эффекта бегущей волны слева направо
                    readonly property real notePhase: root.phase - index * 0.65
                    // Синусоидальный подъем: верхняя полуволна (положительные значения), нижняя полуволна отсекается до 0 (нота отдыхает)
                    readonly property real waveVal: (root.active && root.playing && Theme.animationsEnabled)
                        ? Math.max(0.0, Math.sin(notePhase))
                        : 0.0

                    // Плавный прыжок ноты вверх с мягким масштабированием
                    y: -waveVal * 10
                    scale: 1.0 + waveVal * 0.22
                    opacity: root.active ? (0.70 + waveVal * 0.30) : 0.35

                    Behavior on y {
                        enabled: !root.playing
                        NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic }
                    }
                    Behavior on scale {
                        enabled: !root.playing
                        NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic }
                    }
                    Behavior on opacity {
                        NumberAnimation { duration: Theme.duration(260) }
                    }

                    Icon {
                        anchors.centerIn: parent
                        name: root.noteIcons[index % root.noteIcons.length]
                        // Центральная нота чуть выразительнее боковых для эстетичной композиции
                        size: (index === 2) ? 22 : ((index === 1 || index === 3) ? 20 : 18)
                        color: root.active ? root.accentColor : root.inactiveColor

                        Behavior on color { ColorAnimation { duration: Theme.animNormal } }
                    }
                }
            }
        }
    }
}
