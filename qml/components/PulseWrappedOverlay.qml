import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import MusicPlayer
import "../components"

// Полноэкранный интерактивный режим итогов прослушивания Pulse Wrapped (в стиле Spotify Wrapped / Apple Music Replay)
// Автоперелистывание, пошаговые анимированные истории, карточки главного артиста, топ-5 треков, музыкального архетипа
Item {
    id: root

    required property var statsManager

    property bool isOpen: false
    property int currentSlide: 0
    property real slideProgress: 0.0
    property bool isPaused: false
    readonly property int totalSlides: 10

    // ================== ВЫЧИСЛЯЕМЫЕ СВОЙСТВА НА УРОВНЕ ROOT ==================
    // Гарантирует доступ ко всем метрикам из любого слайда без поломок контекста
    readonly property var topArtist: (statsManager && statsManager.topArtists && statsManager.topArtists.length > 0)
        ? statsManager.topArtists[0] : null
    readonly property var topAlbum: (statsManager && statsManager.topAlbums && statsManager.topAlbums.length > 0)
        ? statsManager.topAlbums[0] : null
    readonly property var topTrack: (statsManager && statsManager.topTracks && statsManager.topTracks.length > 0)
        ? statsManager.topTracks[0] : null
    readonly property var obsession: (statsManager && statsManager.obsessionTrack)
        ? statsManager.obsessionTrack : null
    readonly property var audiophile: (statsManager && statsManager.audiophileStats)
        ? statsManager.audiophileStats : null
    readonly property var peakDay: (statsManager && statsManager.peakDay)
        ? statsManager.peakDay : null
    readonly property var eraStats: (statsManager && statsManager.eraStats)
        ? statsManager.eraStats : null
    readonly property var archetype: root.getMusicalArchetype(statsManager ? statsManager.genreShares : [])

    visible: opacity > 0.001
    opacity: isOpen ? 1.0 : 0.0
    enabled: isOpen

    Behavior on opacity {
        NumberAnimation { duration: Theme.duration(300); easing.type: Easing.OutCubic }
    }

    function open() {
        if (statsManager) {
            statsManager.refresh();
        }
        currentSlide = 0;
        slideProgress = 0.0;
        isPaused = false;
        isOpen = true;
        root.forceActiveFocus();
    }

    function close() {
        isOpen = false;
        slideProgress = 0.0;
    }

    function nextSlide() {
        slideProgress = 0.0;
        if (currentSlide < totalSlides - 1) {
            currentSlide++;
        } else {
            isPaused = true;
        }
    }

    function prevSlide() {
        slideProgress = 0.0;
        if (currentSlide > 0) {
            currentSlide--;
        }
    }

    function restart() {
        currentSlide = 0;
        slideProgress = 0.0;
        isPaused = false;
    }

    // Клавиатурное управление
    Keys.onEscapePressed: close()
    Keys.onRightPressed: nextSlide()
    Keys.onLeftPressed: prevSlide()
    Keys.onSpacePressed: isPaused = !isPaused

    // Таймер автоперелистывания историй (7 секунд на слайд)
    Timer {
        id: storyTimer
        interval: 50
        running: root.isOpen && !root.isPaused && root.currentSlide < (root.totalSlides - 1)
        repeat: true
        onTriggered: {
            root.slideProgress += 0.05 / 7.0;
            if (root.slideProgress >= 1.0) {
                root.nextSlide();
            }
        }
    }

    // ================== ДИНАМИЧЕСКИЕ ЦВЕТА ИСТОРИЙ ==================
    property color slideColorA: {
        switch (root.currentSlide) {
            case 0: return Theme.primary; // Время с музыкой
            case 1: return "#3D5AFE";     // Ночной вайб / пиковый час
            case 2: return "#FFB300";     // Главный артист
            case 3: return "#00E676";     // Топ треков
            case 4: return "#FF4081";     // Главный альбом
            case 5: return "#AB47BC";     // Залипон на повторе
            case 6: return "#00E5FF";     // Эпоха
            case 7: return "#26A69A";     // Ритм недели
            case 8: return (root.archetype && root.archetype.accentColor) ? root.archetype.accentColor : "#FF9100"; // ДНК
            case 9: return Theme.primary; // Итоги
            default: return Theme.primary;
        }
    }
    property color slideColorB: {
        switch (root.currentSlide) {
            case 0: return Theme.secondary;
            case 1: return "#7C4DFF";
            case 2: return "#FF5252";
            case 3: return "#1DE9B6";
            case 4: return "#FF6E40";
            case 5: return "#7C4DFF";
            case 6: return "#E040FB";
            case 7: return "#80D8FF";
            case 8: return "#FFD700";
            case 9: return Theme.secondary;
            default: return Theme.secondary;
        }
    }

    Behavior on slideColorA { ColorAnimation { duration: 600 } }
    Behavior on slideColorB { ColorAnimation { duration: 600 } }

    // ================== МУЗЫКАЛЬНЫЙ АРХЕТИП ==================
    function getMusicalArchetype(genres) {
        if (!genres || genres.length === 0) {
            return {
                title: qsTr("Музыкальный первооткрыватель"),
                icon: "explore",
                accentColor: "#00E5FF",
                desc: qsTr("Вы только начинаете исследовать коллекцию или слушаете редкие записи без указания жанра.")
            };
        }
        var top = (genres[0].genre || "").toLowerCase();
        if (top.indexOf("rap") !== -1 || top.indexOf("hip-hop") !== -1 || top.indexOf("trap") !== -1) {
            return {
                title: qsTr("Хип-хоп конносьер"),
                icon: "music_note",
                accentColor: "#FFD54F",
                desc: qsTr("Качающий бит, глубокие панчи и уличная энергия — ваш главный саундтрек периода.")
            };
        }
        if (top.indexOf("rock") !== -1 || top.indexOf("metal") !== -1 || top.indexOf("punk") !== -1 || top.indexOf("grunge") !== -1) {
            return {
                title: qsTr("Рок-бунтарь"),
                icon: "equalizer",
                accentColor: "#FF5252",
                desc: qsTr("Энергия перегруженных гитар, мощные барабаны и неподдельный огонь.")
            };
        }
        if (top.indexOf("electronic") !== -1 || top.indexOf("techno") !== -1 || top.indexOf("house") !== -1 || top.indexOf("edm") !== -1 || top.indexOf("ambient") !== -1) {
            return {
                title: qsTr("Электронный визионер"),
                icon: "auto_awesome",
                accentColor: "#7C4DFF",
                desc: qsTr("Синтезаторы, гипнотический грув и футуристичный ночной клубный вайб.")
            };
        }
        if (top.indexOf("pop") !== -1 || top.indexOf("dance") !== -1 || top.indexOf("r&b") !== -1 || top.indexOf("soul") !== -1) {
            return {
                title: qsTr("Меломан-хитмейкер"),
                icon: "diamond",
                accentColor: "#FF4081",
                desc: qsTr("Цепляющие мелодии, топовый продакшн и безупречное чувство ритма.")
            };
        }
        if (top.indexOf("jazz") !== -1 || top.indexOf("classic") !== -1 || top.indexOf("blues") !== -1 || top.indexOf("acoustic") !== -1) {
            return {
                title: qsTr("Аудиофил-эстет"),
                icon: "lossless",
                accentColor: "#69F0AE",
                desc: qsTr("Тонкий слух, богатые инструментальные аранжировки и живое акустическое звучание.")
            };
        }
        return {
            title: qsTr("Эклектичный исследователь"),
            icon: "public",
            accentColor: "#40C4FF",
            desc: qsTr("Вы не ограничиваете себя рамками одного стиля и цените отличную музыку во всех её проявлениях.")
        };
    }

    // Фоновая темная подложка
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0.04, 0.04, 0.07, 0.90)

        // Блокируем клики под оверлей
        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }
    }

    // Живой градиентный фон историй (Pulse Liquid Glow)
    Item {
        anchors.fill: parent
        opacity: 0.95

        property real glowPhase: 0.0
        SequentialAnimation on glowPhase {
            loops: Animation.Infinite
            running: root.isOpen
            NumberAnimation { from: 0.0; to: 6.28318; duration: 24000; easing.type: Easing.Linear }
        }

        Rectangle {
            width: parent.width * 0.75
            height: width
            radius: width / 2
            x: -width * 0.20 + 40 * Math.sin(parent.glowPhase)
            y: -height * 0.20 + 35 * Math.cos(parent.glowPhase * 0.8)
            color: Theme.alpha(root.slideColorA, 0.40)
        }

        Rectangle {
            width: parent.width * 0.70
            height: width
            radius: width / 2
            x: parent.width - width * 0.65 + 45 * Math.cos(parent.glowPhase * 0.9)
            y: parent.height - height * 0.55 + 40 * Math.sin(parent.glowPhase * 1.1)
            color: Theme.alpha(root.slideColorB, 0.35)
        }

        Rectangle {
            width: parent.width * 0.60
            height: width
            radius: width / 2
            x: parent.width * 0.25 + 30 * Math.sin(parent.glowPhase * 1.2)
            y: parent.height * 0.25 + 35 * Math.cos(parent.glowPhase * 0.7)
            color: Theme.alpha(Theme.tertiary, 0.28)
        }

        layer.enabled: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 96
            blur: 1.0
        }
    }

    // ================== КАРТОЧКА ИСТОРИИ (STORY CONTAINER) ==================
    Rectangle {
        id: storyCard
        anchors.centerIn: parent
        width: Math.min(460, parent.width - 32)
        height: Math.min(740, parent.height - 32)
        radius: 24
        color: Qt.rgba(14/255, 14/255, 20/255, 0.82)
        border.color: Qt.rgba(1, 1, 1, 0.16)
        border.width: 1
        clip: true

        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Qt.rgba(0, 0, 0, 0.60)
            shadowBlur: 0.6
            shadowVerticalOffset: 12
        }

        // ================== ИНТЕРАКТИВНОЕ НАЖАТИЕ ДЛЯ ПЕРЕЛИСТЫВАНИЯ ==================
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onPressed: root.isPaused = true
            onReleased: {
                root.isPaused = false;
                if (mouse.x < storyCard.width * 0.35) {
                    root.prevSlide();
                } else if (mouse.x > storyCard.width * 0.65) {
                    root.nextSlide();
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 16

            // 1. Верхняя панель историй: Индикаторы прогресса + Шапка + Кнопка закрытия
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12

                // Индикаторы прогресса (полоски вверху историй)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: root.totalSlides
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 3
                            radius: 1.5
                            color: Qt.rgba(1, 1, 1, 0.22)

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: index < root.currentSlide
                                    ? parent.width
                                    : (index === root.currentSlide ? parent.width * Math.min(1.0, root.slideProgress) : 0)
                                radius: 1.5
                                color: Qt.rgba(1, 1, 1, 0.95)
                            }
                        }
                    }
                }

                // Шапка карточки: Логотип Pulse Wrapped и кнопка закрытия
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        implicitWidth: 26
                        implicitHeight: 26
                        radius: 13
                        color: Theme.primary

                        Icon {
                            anchors.centerIn: parent
                            name: "auto_awesome"
                            size: 15
                            color: Theme.primaryText
                        }
                    }

                    Column {
                        spacing: 1

                        Text {
                            text: qsTr("PULSE WRAPPED")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 13
                            font.bold: true
                            font.letterSpacing: 1.2
                            color: Theme.primary
                        }

                        Text {
                            text: statsManager ? statsManager.periodTitle : qsTr("Итоги")
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                        }
                    }

                    // Распорка, прижимающая кнопку закрытия к правому краю карточки историй
                    Item {
                        Layout.fillWidth: true
                    }

                    IconButton {
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                        iconName: "close"
                        tooltipText: qsTr("Закрыть (Esc)")
                        onClicked: root.close()
                    }
                }
            }

            // ================== СЛАЙДЫ ИСТОРИЙ ==================
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                // Слайд 1: Время с музыкой и серия
                Item {
                    id: slide0
                    anchors.fill: parent
                    readonly property bool isActive: root.currentSlide === 0
                    visible: opacity > 0.001
                    opacity: isActive ? 1.0 : 0.0
                    scale: isActive ? 1.0 : 0.94
                    transform: Translate {
                        y: slide0.isActive ? 0 : 20
                        Behavior on y { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 20

                        Item { Layout.fillHeight: true }

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: 68
                            implicitHeight: 68
                            radius: 34
                            color: Theme.alpha(Theme.primary, 0.20)
                            border.color: Theme.primary
                            border.width: 1

                            Icon {
                                anchors.centerIn: parent
                                name: "history"
                                size: 34
                                color: Theme.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                text: qsTr("Вы провели с музыкой")
                                font.pixelSize: 16
                                color: Theme.textSecondary
                                horizontalAlignment: Text.AlignHCenter
                            }

                            Text {
                                Layout.fillWidth: true
                                text: statsManager ? statsManager.totalTimeFormatted : "0 мин"
                                font.family: Theme.fontDisplay
                                font.pixelSize: 38
                                font.bold: true
                                color: Theme.primary
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }

                        // Сетка достижений
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 12
                            rowSpacing: 12

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 76
                                radius: Theme.radiusMedium
                                color: Qt.rgba(1, 1, 1, 0.05)
                                border.color: Qt.rgba(1, 1, 1, 0.08)

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 4

                                    RowLayout {
                                        Layout.alignment: Qt.AlignHCenter
                                        spacing: 6

                                        Rectangle {
                                            width: 28
                                            height: 28
                                            radius: 14
                                            color: Qt.rgba(255/255, 112/255, 67/255, 0.20)
                                            Icon {
                                                anchors.centerIn: parent
                                                name: "auto_awesome"
                                                size: 16
                                                color: "#FF7043"
                                            }
                                        }

                                        Text {
                                            text: qsTr("%1 дн.").arg(statsManager ? statsManager.streakDays : 0)
                                            font.pixelSize: 20
                                            font.bold: true
                                            color: Theme.textPrimary
                                        }
                                    }
                                    Text {
                                        text: qsTr("Музыкальная серия")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textTertiary
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 76
                                radius: Theme.radiusMedium
                                color: Qt.rgba(1, 1, 1, 0.05)
                                border.color: Qt.rgba(1, 1, 1, 0.08)

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 4

                                    RowLayout {
                                        Layout.alignment: Qt.AlignHCenter
                                        spacing: 6

                                        Rectangle {
                                            width: 28
                                            height: 28
                                            radius: 14
                                            color: Qt.rgba(66/255, 165/255, 245/255, 0.20)
                                            Icon {
                                                anchors.centerIn: parent
                                                name: "output_buds"
                                                size: 16
                                                color: "#42A5F5"
                                            }
                                        }

                                        Text {
                                            text: "" + (statsManager ? statsManager.completedPlays : 0)
                                            font.pixelSize: 20
                                            font.bold: true
                                            color: Theme.textPrimary
                                        }
                                    }
                                    Text {
                                        text: qsTr("Треков завершено")
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textTertiary
                                    }
                                }
                            }
                        }

                        // Любимое время суток
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 52
                            radius: Theme.radiusPill
                            color: Qt.rgba(1, 1, 1, 0.05)
                            border.color: Qt.rgba(1, 1, 1, 0.08)

                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 8

                                Icon {
                                    name: "dark_mode"
                                    size: 20
                                    color: Theme.secondary
                                }

                                Text {
                                    text: qsTr("Любимое время: %1%2").arg(statsManager ? statsManager.favoriteTimeOfDay : qsTr("Вечер")).arg((statsManager && statsManager.peakHour) ? (" • Пик в " + statsManager.peakHour) : "")
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    color: Theme.textPrimary
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // Слайд 2: Главный артист периода
                Item {
                    id: slide1
                    anchors.fill: parent
                    readonly property bool isActive: root.currentSlide === 1
                    visible: opacity > 0.001
                    opacity: isActive ? 1.0 : 0.0
                    scale: isActive ? 1.0 : 0.94
                    transform: Translate {
                        y: slide1.isActive ? 0 : 20
                        Behavior on y { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 20

                        Item { Layout.fillHeight: true }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Ваш главный артист")
                            font.pixelSize: 16
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                        }

                        // Аватар артиста с золотым нимбом
                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            width: 170
                            height: 170

                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: "transparent"
                                border.color: "#FFD54F"
                                border.width: 3
                            }

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 6
                                radius: width / 2
                                color: Theme.surfaceContainerHighest
                                clip: true

                                RoundedImage {
                                    anchors.fill: parent
                                    radius: width / 2
                                    source: (root.topArtist && root.topArtist.coverUri)
                                        ? root.topArtist.coverUri : ""
                                    visible: !!(root.topArtist && root.topArtist.coverUri)
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    name: "person"
                                    size: 64
                                    color: Theme.textTertiary
                                    visible: !root.topArtist || !root.topArtist.coverUri
                                }
                            }

                            // Значок топ-1
                            Rectangle {
                                anchors.top: parent.top
                                anchors.right: parent.right
                                width: 38
                                height: 38
                                radius: 19
                                color: "#FFD54F"
                                border.color: "#1A1A1A"
                                border.width: 1.5

                                Icon {
                                    anchors.centerIn: parent
                                    name: "diamond"
                                    size: 20
                                    color: "#1A1A1A"
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                Layout.fillWidth: true
                                text: root.topArtist ? root.topArtist.name : qsTr("Недостаточно данных")
                                font.family: Theme.fontDisplay
                                font.pixelSize: 28
                                font.bold: true
                                color: Theme.textPrimary
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: root.topArtist
                                    ? qsTr("%1 прослушиваний • %2 минут").arg(root.topArtist.playCount).arg(root.topArtist.totalMinutes)
                                    : qsTr("Слушайте больше треков")
                                font.pixelSize: Theme.fontBody
                                color: "#FFD54F"
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 48
                            radius: Theme.radiusPill
                            color: Qt.rgba(255/255, 213/255, 79/255, 0.15)
                            border.color: Qt.rgba(255/255, 213/255, 79/255, 0.35)

                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 8

                                Icon {
                                    name: "auto_awesome"
                                    size: 16
                                    color: "#FFD54F"
                                }

                                Text {
                                    text: qsTr("Вы в числе главных фанатов этого артиста!")
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    color: Theme.textPrimary
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // Слайд 3: Альбом на репите (Топ-1 Альбом периода)
                Item {
                    id: slide2
                    anchors.fill: parent
                    readonly property bool isActive: root.currentSlide === 2
                    visible: opacity > 0.001
                    opacity: isActive ? 1.0 : 0.0
                    scale: isActive ? 1.0 : 0.94
                    transform: Translate {
                        y: slide2.isActive ? 0 : 20
                        Behavior on y { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 16

                        Item { Layout.fillHeight: true }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Альбом на репите")
                            font.pixelSize: 16
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                        }

                        // Большая обложка альбома
                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: 160
                            implicitHeight: 160
                            radius: Theme.radiusLarge
                            color: Theme.surfaceContainerHighest
                            clip: true

                            RoundedImage {
                                anchors.fill: parent
                                radius: Theme.radiusLarge
                                source: (root.topAlbum && root.topAlbum.coverUri) ? root.topAlbum.coverUri : ""
                                visible: !!(root.topAlbum && root.topAlbum.coverUri)
                            }

                            Icon {
                                anchors.centerIn: parent
                                name: "album"
                                size: 64
                                color: Theme.textTertiary
                                visible: !root.topAlbum || !root.topAlbum.coverUri
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                text: root.topAlbum ? root.topAlbum.title : qsTr("Недостаточно данных")
                                font.family: Theme.fontDisplay
                                font.pixelSize: 24
                                font.bold: true
                                color: Theme.textPrimary
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: root.topAlbum ? (root.topAlbum.artist + (root.topAlbum.year > 0 ? (" • " + root.topAlbum.year) : "")) : ""
                                font.pixelSize: Theme.fontBody
                                color: Theme.textSecondary
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 48
                            radius: Theme.radiusPill
                            color: Qt.rgba(255/255, 64/255, 129/255, 0.15)
                            border.color: Qt.rgba(255/255, 64/255, 129/255, 0.35)

                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 8

                                Icon {
                                    name: "album"
                                    size: 18
                                    color: "#FF4081"
                                }

                                Text {
                                    text: root.topAlbum
                                        ? qsTr("%1 воспроизведений • %2 мин").arg(root.topAlbum.playCount).arg(root.topAlbum.totalMinutes)
                                        : qsTr("Слушайте альбомы целиком")
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    color: Theme.textPrimary
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // Слайд 4: Топ-5 треков («Застряли в голове»)
                Item {
                    id: slide3
                    anchors.fill: parent
                    readonly property bool isActive: root.currentSlide === 3
                    visible: opacity > 0.001
                    opacity: isActive ? 1.0 : 0.0
                    scale: isActive ? 1.0 : 0.94
                    transform: Translate {
                        y: slide3.isActive ? 0 : 20
                        Behavior on y { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 12

                        Text {
                            text: qsTr("Застряли в голове")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 22
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        Text {
                            text: qsTr("Ваши самые любимые и заслушанные треки")
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                        }

                        Item { height: 4 }

                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 8
                            interactive: false
                            model: statsManager ? statsManager.topTracks.slice(0, 5) : []

                            delegate: Rectangle {
                                width: ListView.view.width
                                height: index === 0 ? 64 : 52
                                radius: Theme.radiusMedium
                                color: index === 0 ? Theme.alpha(Theme.primary, 0.22) : Qt.rgba(1, 1, 1, 0.05)
                                border.color: index === 0 ? Theme.primary : Qt.rgba(1, 1, 1, 0.08)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    // Номер места
                                    Rectangle {
                                        implicitWidth: 26
                                        implicitHeight: 26
                                        radius: 13
                                        color: index === 0 ? "#FFD700" : Qt.rgba(1, 1, 1, 0.12)

                                        Icon {
                                            visible: index === 0
                                            anchors.centerIn: parent
                                            name: "diamond"
                                            size: 14
                                            color: "#1A1A1A"
                                        }

                                        Text {
                                            visible: index > 0
                                            anchors.centerIn: parent
                                            text: "" + (index + 1)
                                            font.pixelSize: 12
                                            font.bold: true
                                            color: Theme.textPrimary
                                        }
                                    }

                                    // Обложка трека
                                    Rectangle {
                                        implicitWidth: index === 0 ? 44 : 36
                                        implicitHeight: implicitWidth
                                        radius: Theme.radiusSmall
                                        color: Theme.surfaceContainerHighest
                                        clip: true

                                        RoundedImage {
                                            anchors.fill: parent
                                            radius: Theme.radiusSmall
                                            source: modelData.coverUri || ""
                                            visible: !!modelData.coverUri
                                        }

                                        Icon {
                                            anchors.centerIn: parent
                                            name: "music_note"
                                            size: 18
                                            color: Theme.textTertiary
                                            visible: !modelData.coverUri
                                        }
                                    }

                                    // Название и артист
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.title || qsTr("Без названия")
                                            font.pixelSize: index === 0 ? 15 : 13
                                            font.bold: true
                                            color: Theme.textPrimary
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.artist || qsTr("Неизвестный исполнитель")
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                            elide: Text.ElideRight
                                        }
                                    }

                                    // Количество воспроизведений
                                    Text {
                                        text: qsTr("%1 раз").arg(modelData.playCount || 0)
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: index === 0 ? Theme.primary : Theme.textTertiary
                                    }
                                }
                            }
                        }
                    }
                }

                // Слайд 5: Главный залипон (Obsession — трек на повторе)
                Item {
                    id: slide4
                    anchors.fill: parent
                    readonly property bool isActive: root.currentSlide === 4
                    visible: opacity > 0.001
                    opacity: isActive ? 1.0 : 0.0
                    scale: isActive ? 1.0 : 0.94
                    transform: Translate {
                        y: slide4.isActive ? 0 : 20
                        Behavior on y { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 16

                        Item { Layout.fillHeight: true }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Главный залипон")
                            font.pixelSize: 16
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                        }

                        // Бейдж с обложкой и повтором
                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            width: 140
                            height: 140

                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.radiusMedium
                                color: Theme.surfaceContainerHighest
                                clip: true

                                RoundedImage {
                                    anchors.fill: parent
                                    radius: Theme.radiusMedium
                                    source: (root.obsession && root.obsession.coverUri) ? root.obsession.coverUri : ""
                                    visible: !!(root.obsession && root.obsession.coverUri)
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    name: "music_note"
                                    size: 48
                                    color: Theme.textTertiary
                                    visible: !root.obsession || !root.obsession.coverUri
                                }
                            }

                            Rectangle {
                                anchors.bottom: parent.bottom
                                anchors.right: parent.right
                                anchors.bottomMargin: -6
                                anchors.rightMargin: -6
                                width: 42
                                height: 42
                                radius: 21
                                color: "#AB47BC"
                                border.color: Qt.rgba(0, 0, 0, 0.4)
                                border.width: 1

                                Icon {
                                    anchors.centerIn: parent
                                    name: "repeat"
                                    size: 22
                                    color: "#FFFFFF"
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                text: root.obsession ? root.obsession.title : qsTr("Недостаточно данных")
                                font.family: Theme.fontDisplay
                                font.pixelSize: 24
                                font.bold: true
                                color: Theme.textPrimary
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: root.obsession ? root.obsession.artist : ""
                                font.pixelSize: Theme.fontBody
                                color: Theme.textSecondary
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 64
                            radius: Theme.radiusMedium
                            color: Qt.rgba(1, 1, 1, 0.06)
                            border.color: Qt.rgba(1, 1, 1, 0.12)

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 2

                                Text {
                                    text: root.obsession && root.obsession.repeats > 1
                                        ? qsTr("Включён %1 раз за один день").arg(root.obsession.repeats)
                                        : qsTr("Слушайте треки на повторе")
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    color: "#AB47BC"
                                    Layout.alignment: Qt.AlignHCenter
                                }

                                Text {
                                    text: root.obsession && root.obsession.dayStr
                                        ? qsTr("День одержимости: %1").arg(root.obsession.dayStr)
                                        : ""
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                    visible: !!(root.obsession && root.obsession.dayStr)
                                    Layout.alignment: Qt.AlignHCenter
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // Слайд 6: Аудиофильский профиль (FLAC / Lossless vs MP3)
                Item {
                    id: slide5
                    anchors.fill: parent
                    readonly property bool isActive: root.currentSlide === 5
                    visible: opacity > 0.001
                    opacity: isActive ? 1.0 : 0.0
                    scale: isActive ? 1.0 : 0.94
                    transform: Translate {
                        y: slide5.isActive ? 0 : 20
                        Behavior on y { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 16

                        Item { Layout.fillHeight: true }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Аудиофильский профиль")
                            font.pixelSize: 16
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                        }

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: 84
                            implicitHeight: 84
                            radius: 42
                            color: Theme.alpha(Theme.primary, 0.20)
                            border.color: Theme.primary
                            border.width: 1

                            Icon {
                                anchors.centerIn: parent
                                name: "lossless"
                                size: 42
                                color: Theme.primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                text: (root.audiophile && root.audiophile.qualityTitle) ? root.audiophile.qualityTitle : qsTr("Hi-Fi Аудиофил")
                                font.family: Theme.fontDisplay
                                font.pixelSize: 24
                                font.bold: true
                                color: Theme.textPrimary
                                horizontalAlignment: Text.AlignHCenter
                            }

                            Text {
                                Layout.fillWidth: true
                                text: qsTr("%1% музыки прослушано в Lossless / Hi-Res").arg((root.audiophile && root.audiophile.losslessPercentage) ? root.audiophile.losslessPercentage : 87)
                                font.pixelSize: Theme.fontBody
                                color: Theme.primary
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }

                        // Диаграмма форматов
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Repeater {
                                model: (root.audiophile && root.audiophile.formats) ? root.audiophile.formats.slice(0, 4) : []
                                delegate: ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: modelData.format + (modelData.format === "FLAC" ? " (Lossless)" : "")
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: Theme.textPrimary
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: modelData.percentage + "% (" + modelData.minutes + " мин)"
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 6
                                        radius: 3
                                        color: Qt.rgba(1, 1, 1, 0.10)

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            width: parent.width * Math.min(1.0, (modelData.percentage || 0) / 100.0)
                                            radius: 3
                                            color: (modelData.format === "FLAC" || modelData.format === "WAV") ? Theme.primary : Theme.textTertiary
                                        }
                                    }
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // Слайд 7: Машина времени (Любимая эпоха)
                Item {
                    id: slide6
                    anchors.fill: parent
                    readonly property bool isActive: root.currentSlide === 6
                    visible: opacity > 0.001
                    opacity: isActive ? 1.0 : 0.0
                    scale: isActive ? 1.0 : 0.94
                    transform: Translate {
                        y: slide6.isActive ? 0 : 20
                        Behavior on y { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 16

                        Item { Layout.fillHeight: true }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Машина времени")
                            font.pixelSize: 16
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                        }

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: 84
                            implicitHeight: 84
                            radius: 42
                            color: Theme.alpha(Theme.secondary, 0.20)
                            border.color: Theme.secondary
                            border.width: 1

                            Icon {
                                anchors.centerIn: parent
                                name: "history"
                                size: 42
                                color: Theme.secondary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                text: qsTr("Ваша эпоха: %1").arg((root.eraStats && root.eraStats.topEra) ? root.eraStats.topEra : "2020-е")
                                font.family: Theme.fontDisplay
                                font.pixelSize: 26
                                font.bold: true
                                color: Theme.textPrimary
                                horizontalAlignment: Text.AlignHCenter
                            }

                            Text {
                                Layout.fillWidth: true
                                text: qsTr("%1% прослушиваний пришлись на это десятилетие").arg((root.eraStats && root.eraStats.topEraPercentage) ? root.eraStats.topEraPercentage : 0)
                                font.pixelSize: Theme.fontBody
                                color: Theme.secondary
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }

                        // Список эпох
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Repeater {
                                model: (root.eraStats && root.eraStats.eras) ? root.eraStats.eras.slice(0, 3) : []
                                delegate: ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: modelData.era
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: Theme.textPrimary
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: modelData.percentage + "%"
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 6
                                        radius: 3
                                        color: Qt.rgba(1, 1, 1, 0.10)

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            width: parent.width * Math.min(1.0, (modelData.percentage || 0) / 100.0)
                                            radius: 3
                                            color: Theme.secondary
                                        }
                                    }
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // Слайд 8: Пиковый день недели & Индекс терпения
                Item {
                    id: slide7
                    anchors.fill: parent
                    readonly property bool isActive: root.currentSlide === 7
                    visible: opacity > 0.001
                    opacity: isActive ? 1.0 : 0.0
                    scale: isActive ? 1.0 : 0.94
                    transform: Translate {
                        y: slide7.isActive ? 0 : 20
                        Behavior on y { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 16

                        Item { Layout.fillHeight: true }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Ритм и терпение")
                            font.pixelSize: 16
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                        }

                        // Карточка 1: Пиковый день
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 100
                            radius: Theme.radiusMedium
                            color: Qt.rgba(1, 1, 1, 0.05)
                            border.color: Theme.primary
                            border.width: 1

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 4

                                RowLayout {
                                    Layout.alignment: Qt.AlignHCenter
                                    spacing: 8
                                    Rectangle {
                                        width: 28
                                        height: 28
                                        radius: 14
                                        color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.20)
                                        Icon {
                                            anchors.centerIn: parent
                                            name: "calendar_today"
                                            size: 16
                                            color: Theme.primary
                                        }
                                    }
                                    Text {
                                        text: (root.peakDay && root.peakDay.dayName) ? root.peakDay.dayName : "—"
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 22
                                        font.bold: true
                                        color: Theme.primary
                                    }
                                }

                                Text {
                                    text: qsTr("Ваш самый музыкальный день недели")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                    Layout.alignment: Qt.AlignHCenter
                                }

                                Text {
                                    text: (root.peakDay && root.peakDay.minutes > 0)
                                        ? qsTr("%1 мин музыки • %2 треков").arg(root.peakDay.minutes).arg(root.peakDay.playCount)
                                        : ""
                                    font.pixelSize: Theme.fontCaption
                                    font.bold: true
                                    color: Theme.textTertiary
                                    Layout.alignment: Qt.AlignHCenter
                                }
                            }
                        }

                        // Карточка 2: Индекс терпения
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 110
                            radius: Theme.radiusMedium
                            color: Qt.rgba(1, 1, 1, 0.05)
                            border.color: Theme.secondary
                            border.width: 1

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 4

                                RowLayout {
                                    Layout.alignment: Qt.AlignHCenter
                                    spacing: 8
                                    Rectangle {
                                        width: 28
                                        height: 28
                                        radius: 14
                                        color: Qt.rgba(Theme.secondary.r, Theme.secondary.g, Theme.secondary.b, 0.20)
                                        Icon {
                                            anchors.centerIn: parent
                                            name: "auto_awesome"
                                            size: 16
                                            color: Theme.secondary
                                        }
                                    }
                                    Text {
                                        text: statsManager ? statsManager.patienceTitle : qsTr("Дзен-слушатель")
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 20
                                        font.bold: true
                                        color: Theme.secondary
                                    }
                                }

                                Text {
                                    text: statsManager ? statsManager.patienceDescription : ""
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                    wrapMode: Text.WordWrap
                                    horizontalAlignment: Text.AlignHCenter
                                    Layout.preferredWidth: parent.width - 24
                                    Layout.alignment: Qt.AlignHCenter
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // Слайд 9: Музыкальная ДНК и жанры
                Item {
                    id: slide8
                    anchors.fill: parent
                    readonly property bool isActive: root.currentSlide === 8
                    visible: opacity > 0.001
                    opacity: isActive ? 1.0 : 0.0
                    scale: isActive ? 1.0 : 0.94
                    transform: Translate {
                        y: slide8.isActive ? 0 : 20
                        Behavior on y { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 16

                        Item { Layout.fillHeight: true }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Ваша музыкальная ДНК")
                            font.pixelSize: 16
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                        }

                        // Иконка архетипа
                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: 84
                            implicitHeight: 84
                            radius: 42
                            color: Theme.alpha((root.archetype && root.archetype.accentColor) ? root.archetype.accentColor : Theme.secondary, 0.20)
                            border.color: (root.archetype && root.archetype.accentColor) ? root.archetype.accentColor : Theme.secondary
                            border.width: 1

                            Icon {
                                anchors.centerIn: parent
                                name: (root.archetype && root.archetype.icon) ? root.archetype.icon : "explore"
                                size: 42
                                color: (root.archetype && root.archetype.accentColor) ? root.archetype.accentColor : Theme.secondary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                Layout.fillWidth: true
                                text: root.archetype.title
                                font.family: Theme.fontDisplay
                                font.pixelSize: 26
                                font.bold: true
                                color: Theme.textPrimary
                                horizontalAlignment: Text.AlignHCenter
                            }

                            Text {
                                Layout.fillWidth: true
                                text: root.archetype.desc
                                font.pixelSize: Theme.fontBody
                                color: Theme.textSecondary
                                wrapMode: Text.WordWrap
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }

                        Item { height: 8 }

                        // Топ-3 жанра
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Repeater {
                                model: statsManager ? statsManager.genreShares.slice(0, 3) : []
                                delegate: ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true

                                        Text {
                                            text: modelData.genre || qsTr("Без жанра")
                                            font.pixelSize: Theme.fontBody
                                            font.bold: true
                                            color: Theme.textPrimary
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            text: Math.round(modelData.percentage || 0) + "%"
                                            font.pixelSize: Theme.fontBody
                                            font.bold: true
                                            color: Theme.secondary
                                        }
                                    }

                                    // Полоса процента
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 6
                                        radius: 3
                                        color: Qt.rgba(1, 1, 1, 0.10)

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            width: parent.width * Math.min(1.0, (modelData.percentage || 0) / 100.0)
                                            radius: 3
                                            color: Theme.secondary
                                        }
                                    }
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // Слайд 10: Итоговая карточка / Pulse Snapshot
                Item {
                    id: slide9
                    anchors.fill: parent
                    readonly property bool isActive: root.currentSlide === 9
                    visible: opacity > 0.001
                    opacity: isActive ? 1.0 : 0.0
                    scale: isActive ? 1.0 : 0.94
                    transform: Translate {
                        y: slide9.isActive ? 0 : 20
                        Behavior on y { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 16

                        Text {
                            text: qsTr("Ваш Pulse Snapshot")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 22
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        // Итоговая открытка
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Theme.radiusLarge
                            color: Qt.rgba(0.10, 0.10, 0.14, 0.85)
                            border.color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.5)
                            border.width: 1
                            clip: true

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 18
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true

                                    Text {
                                        text: "PULSE"
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 18
                                        font.bold: true
                                        font.letterSpacing: 2
                                        color: Theme.primary
                                    }

                                    Item { Layout.fillWidth: true }

                                    Text {
                                        text: statsManager ? statsManager.periodTitle : ""
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textTertiary
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: Qt.rgba(1, 1, 1, 0.10) }

                                // 1. Время
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        implicitWidth: 34
                                        implicitHeight: 34
                                        radius: 17
                                        color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.18)
                                        Icon {
                                            anchors.centerIn: parent
                                            name: "history"
                                            size: 18
                                            color: Theme.primary
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Время с музыкой"); font.pixelSize: Theme.fontCaption; color: Theme.textTertiary }
                                        Text { text: statsManager ? statsManager.totalTimeFormatted : "0 мин"; font.pixelSize: 16; font.bold: true; color: Theme.textPrimary }
                                    }
                                }

                                // 2. Главный артист
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        implicitWidth: 34
                                        implicitHeight: 34
                                        radius: 17
                                        color: Qt.rgba(1, 0.85, 0.3, 0.18)
                                        Icon {
                                            anchors.centerIn: parent
                                            name: "diamond"
                                            size: 18
                                            color: "#FFD54F"
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Главный артист"); font.pixelSize: Theme.fontCaption; color: Theme.textTertiary }
                                        Text {
                                            text: root.topArtist ? root.topArtist.name : "—"
                                            font.pixelSize: 16
                                            font.bold: true
                                            color: Theme.textPrimary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                // 3. Топ трек
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        implicitWidth: 34
                                        implicitHeight: 34
                                        radius: 17
                                        color: Qt.rgba(Theme.secondary.r, Theme.secondary.g, Theme.secondary.b, 0.18)
                                        Icon {
                                            anchors.centerIn: parent
                                            name: "music_note"
                                            size: 18
                                            color: Theme.secondary
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Любимый трек"); font.pixelSize: Theme.fontCaption; color: Theme.textTertiary }
                                        Text {
                                            text: root.topTrack ? root.topTrack.title : "—"
                                            font.pixelSize: 16
                                            font.bold: true
                                            color: Theme.textPrimary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                // 3.5. Топ альбом
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        implicitWidth: 34
                                        implicitHeight: 34
                                        radius: 17
                                        color: Qt.rgba(Theme.tertiary.r, Theme.tertiary.g, Theme.tertiary.b, 0.18)
                                        Icon {
                                            anchors.centerIn: parent
                                            name: "album"
                                            size: 18
                                            color: Theme.tertiary
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Любимый альбом"); font.pixelSize: Theme.fontCaption; color: Theme.textTertiary }
                                        Text {
                                            text: root.topAlbum ? root.topAlbum.title : "—"
                                            font.pixelSize: 16
                                            font.bold: true
                                            color: Theme.textPrimary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                // 3.7. Аудиофильское качество
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        implicitWidth: 34
                                        implicitHeight: 34
                                        radius: 17
                                        color: Qt.rgba(0.0, 0.9, 1.0, 0.18)
                                        Icon {
                                            anchors.centerIn: parent
                                            name: "lossless"
                                            size: 18
                                            color: "#00E5FF"
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Качество звука"); font.pixelSize: Theme.fontCaption; color: Theme.textTertiary }
                                        Text {
                                            text: qsTr("%1% Lossless / FLAC").arg((root.audiophile && root.audiophile.losslessPercentage) ? root.audiophile.losslessPercentage : 87)
                                            font.pixelSize: 16
                                            font.bold: true
                                            color: Theme.primary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                // 4. Музыкальная личность
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Rectangle {
                                        implicitWidth: 34
                                        implicitHeight: 34
                                        radius: 17
                                        color: Qt.rgba(Theme.secondary.r, Theme.secondary.g, Theme.secondary.b, 0.18)
                                        Icon {
                                            anchors.centerIn: parent
                                            name: (root.archetype && root.archetype.icon) ? root.archetype.icon : "explore"
                                            size: 18
                                            color: (root.archetype && root.archetype.accentColor) ? root.archetype.accentColor : Theme.secondary
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Музыкальный типаж"); font.pixelSize: Theme.fontCaption; color: Theme.textTertiary }
                                        Text {
                                            text: root.archetype.title
                                            font.pixelSize: 16
                                            font.bold: true
                                            color: Theme.secondary
                                        }
                                    }
                                }

                                Item { Layout.fillHeight: true }
                            }
                        }

                        // Кнопки управления на последнем слайде
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            ExpressiveButton {
                                Layout.fillWidth: true
                                variant: "tonal"
                                iconName: "restart_alt"
                                text: qsTr("Смотреть снова")
                                onClicked: root.restart()
                            }

                            ExpressiveButton {
                                Layout.fillWidth: true
                                variant: "filled"
                                iconName: "check"
                                text: qsTr("Отлично")
                                onClicked: root.close()
                            }
                        }
                    }
                }
            }

            // Нижние подсказки навигации
            RowLayout {
                Layout.fillWidth: true

                Text {
                    text: root.isPaused ? qsTr("⏸ На паузе") : qsTr("Нажмите для переключения • Удерживайте для паузы")
                    font.pixelSize: Theme.fontCaption
                    color: Theme.textTertiary
                    horizontalAlignment: Text.AlignHCenter
                    Layout.fillWidth: true
                }
            }
        }
    }
}
