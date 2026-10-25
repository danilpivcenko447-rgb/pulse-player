import QtQuick
import QtQuick.Effects
import MusicPlayer

Item {
    id: root

    property string name: ""
    property color iconColor: Theme.foreground
    property int size: 20

    implicitWidth: size
    implicitHeight: size

    Icon {
        anchors.fill: parent
        name: root.name
        color: root.iconColor
        size: root.size
    }
}
