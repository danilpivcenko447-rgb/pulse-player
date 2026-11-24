import QtQuick
import QtQuick.Controls
import MusicPlayer

// Кнопка добавления в «Избранное» с тактильной микроанимацией Heart Burst (как в Twitter / Spotify / Apple Music)
Item {
    id: root

    property bool isFavorite: false
    property real buttonSize: 36
    property real iconSize: 20
    property color activeColor: Theme.primary
    property color inactiveColor: Theme.textSecondary
    property string tooltipText: isFavorite ? qsTr("Удалить из избранного") : qsTr("В избранное (Ctrl+L)")

    signal clicked()

    implicitWidth: buttonSize
    implicitHeight: buttonSize

    // Предыдущее состояние для детекции перехода false -> true / true -> false
    property bool _lastFavoriteState: false

    Component.onCompleted: {
        _lastFavoriteState = isFavorite;
    }

    onIsFavoriteChanged: {
        if (isFavorite !== _lastFavoriteState) {
            if (isFavorite) {
                burstAnim.restart();
            } else {
                unlikeAnim.restart();
            }
            _lastFavoriteState = isFavorite;
        }
    }

    // Внешнее расширяющееся световое кольцо при нажатии лайка
    Rectangle {
        id: burstRing
        anchors.centerIn: parent
        width: root.buttonSize
        height: root.buttonSize
        radius: width / 2
        color: "transparent"
        border.color: root.activeColor
        border.width: 2.5
        opacity: 0.0
        scale: 0.2
        z: 1
    }

    // 6 микро-искр, разлетающихся по кругу при активации
    Repeater {
        id: sparksRepeater
        model: 6
        delegate: Rectangle {
            id: spark
            readonly property real angleRad: (index * 60) * Math.PI / 180.0
            readonly property real targetDist: root.buttonSize * 0.44

            width: 3.5
            height: 3.5
            radius: 1.75
            color: (index % 2 === 0) ? root.activeColor : Qt.lighter(root.activeColor, 1.25)
            opacity: burstRing.opacity
            z: 2

            x: root.width / 2 - width / 2 + Math.cos(angleRad) * (burstRing.scale * targetDist)
            y: root.height / 2 - height / 2 + Math.sin(angleRad) * (burstRing.scale * targetDist)
        }
    }

    // Контейнер иконки сердечка с пружинящей анимацией
    Item {
        id: heartContainer
        anchors.fill: parent
        z: 3

        Icon {
            id: heartIcon
            anchors.centerIn: parent
            name: root.isFavorite ? "favorite" : "favorite_border"
            size: root.iconSize
            color: root.isFavorite ? root.activeColor : (mouseArea.containsMouse ? "#FFFFFF" : root.inactiveColor)

            Behavior on color {
                ColorAnimation { duration: Theme.animFast }
            }
        }
    }

    // Основная последовательная анимация всплеска
    ParallelAnimation {
        id: burstAnim

        // Кольцо и искры
        SequentialAnimation {
            ParallelAnimation {
                NumberAnimation {
                    target: burstRing
                    property: "scale"
                    from: 0.25
                    to: 1.45
                    duration: 360
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: burstRing
                    property: "opacity"
                    from: 0.90
                    to: 0.0
                    duration: 360
                    easing.type: Easing.InQuad
                }
            }
        }

        // Пружинящее сердце
        SequentialAnimation {
            NumberAnimation {
                target: heartContainer
                property: "scale"
                from: 1.0
                to: 0.68
                duration: 90
                easing.type: Easing.InQuad
            }
            NumberAnimation {
                target: heartContainer
                property: "scale"
                from: 0.68
                to: 1.34
                duration: 170
                easing.type: Easing.OutBack
                easing.overshoot: 2.2
            }
            NumberAnimation {
                target: heartContainer
                property: "scale"
                from: 1.34
                to: 1.00
                duration: 120
                easing.type: Easing.OutQuad
            }
        }
    }

    // Мягкая анимация снятия лайка
    SequentialAnimation {
        id: unlikeAnim
        NumberAnimation {
            target: heartContainer
            property: "scale"
            from: 1.0
            to: 0.85
            duration: 80
            easing.type: Easing.InQuad
        }
        NumberAnimation {
            target: heartContainer
            property: "scale"
            from: 0.85
            to: 1.0
            duration: 120
            easing.type: Easing.OutQuad
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (!root.isFavorite) {
                burstAnim.restart();
            } else {
                unlikeAnim.restart();
            }
            root.clicked();
        }
    }

    ExpressiveToolTip {
        visible: mouseArea.containsMouse && !mouseArea.pressed
        text: root.tooltipText
    }
}
