import QtQuick
import QtQuick.Controls.impl

// Векторная иконка Material Symbols из ресурсов с динамической перекраской (tinting)
Item {
    id: root

    property string name: ""
    property color iconColor: Theme.textPrimary
    property int size: 20

    implicitWidth: size
    implicitHeight: size

    IconImage {
        id: iconImg
        anchors.centerIn: parent
        width: root.width > 0 ? root.width : root.implicitWidth
        height: root.height > 0 ? root.height : root.implicitHeight
        source: root.name ? ("qrc:/qt/qml/MusicPlayer/resources/icons/" + root.name + ".svg") : ""
        sourceSize.width: Math.max(16, width * 2)
        sourceSize.height: Math.max(16, height * 2)
        color: root.iconColor
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        visible: root.name !== ""
    }
}
