import QtQuick
import QtQuick.Effects

// Компонент для отображения изображений с аппаратным скруглением углов через MultiEffect.
// Стандартный clip: true в Qt Quick обрезает только прямоугольную область (AABB)
// и игнорирует radius родительского Rectangle. RoundedImage решает эту проблему.
Item {
    id: root

    property alias source: sourceItem.source
    property real radius: 0
    property alias fillMode: sourceItem.fillMode
    property alias smooth: sourceItem.smooth
    property alias mipmap: sourceItem.mipmap
    property alias asynchronous: sourceItem.asynchronous
    property alias cache: sourceItem.cache
    property alias status: sourceItem.status
    property alias sourceSize: sourceItem.sourceSize

    readonly property bool hasValidImage: sourceItem.status === Image.Ready && sourceItem.source.toString() !== ""
    readonly property bool useRoundedLayer: root.radius > 0 && root.hasValidImage && root.width > 0 && root.height > 0

    // Исходное изображение
    Image {
        id: sourceItem
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        smooth: true
        mipmap: root.width > 128 || root.height > 128
        asynchronous: true
        cache: true
        // Если скругление не требуется, показываем изображение напрямую без шейдера
        visible: root.hasValidImage && root.radius <= 0
        // Включаем FBO-слой только когда изображение реально загружено и имеет размер
        layer.enabled: root.useRoundedLayer
    }

    // Векторная маска скругления (рендерится в текстуру только при активном изображении)
    Rectangle {
        id: maskItem
        anchors.fill: parent
        radius: root.radius
        color: "black"
        visible: false
        layer.enabled: root.useRoundedLayer
    }

    // Аппаратное наложение маски на изображение
    MultiEffect {
        anchors.fill: parent
        source: sourceItem
        maskEnabled: root.useRoundedLayer
        maskSource: maskItem
        visible: root.useRoundedLayer
    }
}
