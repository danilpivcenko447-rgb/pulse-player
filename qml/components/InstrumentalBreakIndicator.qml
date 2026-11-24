import QtQuick
import MusicPlayer

// Индикатор инструментального проигрыша (паузы в треке без слов)
// Плавная, живая музыкальная волна из танцующих нот с физикой отскока, световым сиянием и динамической сменой нот (Apple Music / PixelPlayer style)
Item {
    id: root

    // Активна ли текущая строка (играет ли прямо сейчас этот проигрыш)
    property bool active: false
    // Воспроизводится ли трек в плеере
    property bool playing: false
    // Акцентный цвет альбома
    property color accentColor: Theme.primary
    // Цвет в неактивном состоянии
    property color inactiveColor: Qt.rgba(Theme.textPrimary.r, Theme.textPrimary.g, Theme.textPrimary.b, 0.25)

    // Богатый набор музыкальных глифов и символов: четвертная, двойная, шестнадцатая, одиночная, искры
    readonly property var iconPool: [
        "music_note",           // Четвертная нота ♩
        "music_note_beamed",    // Двойная соединенная нота ♫
        "music_note_sixteenth", // Шестнадцатая нота ♬
        "music_note_stem",      // Восьмая нота ♪
        "auto_awesome"          // Музыкальные искры ✨
    ]

    // Динамический сдвиг набора нот во времени
    property int iconShift: 0

    implicitWidth: notesRow.implicitWidth + 32
    implicitHeight: 48

    // Непрерывная фаза волны (0 .. 2*PI)
    property real phase: 0.0

    SequentialAnimation {
        running: root.active && root.playing && Theme.animationsEnabled
        loops: Animation.Infinite

        NumberAnimation {
            target: root
            property: "phase"
            from: 0.0
            to: Math.PI * 2
            duration: Theme.duration(1350)
            easing.type: Easing.Linear
        }
    }

    // Таймер динамической смены нот: каждую волну символы гармонично сменяются на другие
    Timer {
        interval: Theme.duration(1350)
        running: root.active && root.playing && Theme.animationsEnabled
        repeat: true
        onTriggered: {
            root.iconShift = (root.iconShift + 1) % root.iconPool.length;
        }
    }

    Item {
        id: notesContainer
        anchors.centerIn: parent
        implicitWidth: notesRow.implicitWidth
        implicitHeight: 44

        Row {
            id: notesRow
            anchors.centerIn: parent
            spacing: 22

            Repeater {
                model: 4

                Item {
                    id: noteContainer
                    width: 28
                    height: 38

                    // Индивидуальный индекс иконки для данной позиции
                    property int currentIconIdx: (index + root.iconShift) % root.iconPool.length

                    // Фазовый сдвиг бегущей волны
                    readonly property real notePhase: root.phase - index * 0.72
                    // Сглаженная колоколообразная полуволна для естественного прыжка
                    readonly property real rawSin: Math.sin(notePhase)
                    readonly property real waveVal: (root.active && root.playing && Theme.animationsEnabled)
                        ? Math.max(0.0, rawSin)
                        : 0.0

                    // Мягкое овальное световое пятно на "полу" (только когда проигрыш активен)
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 2
                        width: Math.max(6, parent.width * (0.65 - noteContainer.waveVal * 0.35))
                        height: 3
                        radius: 1.5
                        color: root.accentColor
                        opacity: root.active ? (0.35 * (1.0 - noteContainer.waveVal * 0.75)) : 0.0
                        visible: root.active
                    }

                    // Танцующая нота с пружинистым отскоком (Squash & Stretch)
                    Item {
                        id: bouncingNote
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 8
                        width: 24
                        height: 24

                        // Вертикальный взлет по красивой параболе
                        y: -Math.pow(noteContainer.waveVal, 1.35) * 18
                        // Динамический наклон в такт музыке
                        rotation: noteContainer.waveVal * (index % 2 === 0 ? 15 : -15)
                        // Сжатие при приземлении, растяжение при взлете
                        scale: 1.0 + noteContainer.waveVal * 0.22
                        opacity: root.active ? (0.45 + noteContainer.waveVal * 0.55) : 0.25

                        Behavior on y {
                            enabled: !root.playing
                            NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic }
                        }
                        Behavior on rotation {
                            enabled: !root.playing
                            NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic }
                        }
                        Behavior on scale {
                            enabled: !root.playing
                            NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic }
                        }

                        // Сама музыкальная нота / символ
                        Icon {
                            id: noteIcon
                            anchors.centerIn: parent
                            name: root.iconPool[noteContainer.currentIconIdx]
                            size: 22
                            color: {
                                if (!root.active) return root.inactiveColor;
                                // На пике волны нота загорается ярким сияющим цветом
                                if (noteContainer.waveVal > 0.50) {
                                    return Qt.lighter(root.accentColor, 1.35);
                                }
                                return root.accentColor;
                            }
                            Behavior on color { ColorAnimation { duration: Theme.duration(120) } }

                            // Плавный флип при смене символа
                            Behavior on scale {
                                NumberAnimation { duration: Theme.duration(180); easing.type: Easing.OutBack }
                            }
                        }

                        // Анимация плавного превращения в другую ноту
                        SequentialAnimation {
                            id: morphAnim
                            NumberAnimation { target: noteIcon; property: "scale"; to: 0.1; duration: Theme.duration(110); easing.type: Easing.InQuad }
                            ScriptAction { script: { noteIcon.name = root.iconPool[noteContainer.currentIconIdx]; } }
                            NumberAnimation { target: noteIcon; property: "scale"; to: 1.0; duration: Theme.duration(160); easing.type: Easing.OutBack }
                        }
                    }

                    onCurrentIconIdxChanged: {
                        if (root.active && Theme.animationsEnabled) {
                            morphAnim.restart();
                        } else {
                            noteIcon.name = root.iconPool[currentIconIdx];
                        }
                    }

                    // Интерактивность: при клике нота мгновенно сменяется на следующую и делает оборот 360°
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            noteContainer.currentIconIdx = (noteContainer.currentIconIdx + 1) % root.iconPool.length;
                            spinAnim.restart();
                        }
                    }

                    NumberAnimation {
                        id: spinAnim
                        target: bouncingNote
                        property: "rotation"
                        from: bouncingNote.rotation
                        to: bouncingNote.rotation + 360
                        duration: Theme.duration(450)
                        easing.type: Easing.OutBack
                    }
                }
            }
        }
    }
}
