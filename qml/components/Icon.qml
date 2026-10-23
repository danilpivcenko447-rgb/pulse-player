import QtQuick
import QtQuick.Effects
import MusicPlayer

Item {
    id: root

    property string name: ""
    property color color: Theme.onSurface
    property int size: 24

    implicitWidth: size
    implicitHeight: size

    Image {
        id: srcImg
        anchors.fill: parent
        source: root.name ? ("qrc:/qt/qml/MusicPlayer/resources/icons/" + root.name + ".svg") : ""
        sourceSize.width: root.size * 2
        sourceSize.height: root.size * 2
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        visible: false
    }

    MultiEffect {
        anchors.fill: srcImg
        source: srcImg
        colorization: 1.0
        colorizationColor: root.color
        visible: root.name !== ""
    }
}
