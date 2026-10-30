import QtQuick
import QtQuick.Controls.impl
import MusicPlayer

Item {
    id: root

    property string name: ""
    // Theme.textPrimary — в Theme нет свойства onSurface, старый биндинг падал
    property color color: Theme.textPrimary
    property int size: 24

    implicitWidth: size
    implicitHeight: size

    IconImage {
        id: iconImg
        anchors.centerIn: parent
        width: root.width > 0 ? root.width : root.size
        height: root.height > 0 ? root.height : root.size
        source: root.name ? ("qrc:/qt/qml/MusicPlayer/resources/icons/" + root.name + ".svg") : ""
        sourceSize.width: Math.max(16, width * 2)
        sourceSize.height: Math.max(16, height * 2)
        color: root.color
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        visible: root.name !== ""
    }
}
