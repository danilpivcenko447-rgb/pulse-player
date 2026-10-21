import QtQuick
import QtQuick.Controls

ApplicationWindow {
    id: root

    // Стартовые размеры окна
    width: 960
    height: 640

    // Минимальные допустимые размеры окна
    minimumWidth: 600
    minimumHeight: 400

    visible: true
    title: qsTr("Music Player")

    // Тёмный цвет фона окна
    color: "#121212"

    // Подложка с тёмным фоном для переопределения стандартного фона темы
    background: Rectangle {
        color: "#121212"
    }
}
