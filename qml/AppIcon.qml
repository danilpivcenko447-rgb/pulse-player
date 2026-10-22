import QtQuick
import QtQuick.Controls

// Векторная иконка Material Symbols из qrc; цвет задаётся через icon.color.
AbstractButton {
    id: root

    property string name
    property color iconColor: Theme.onSurface

    implicitWidth: 22
    implicitHeight: 22
    padding: 0
    spacing: 0
    hoverEnabled: false
    focusPolicy: Qt.NoFocus
    display: AbstractButton.IconOnly
    enabled: true

    icon.source: name ? ("qrc:/qt/qml/MusicPlayer/resources/icons/" + name + ".svg") : ""
    icon.width: width > 0 ? width : implicitWidth
    icon.height: height > 0 ? height : implicitHeight
    icon.color: iconColor

    background: Item {}
}
