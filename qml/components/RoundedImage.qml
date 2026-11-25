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

    // Исходное изображение
    Image {
        id: sourceItem
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        smooth: true
        mipmap: true
        asynchronous: true
        cache: true
        // Если скругление не требуется, показываем изображение напрямую без шейдера
        visible: root.hasValidImage && root.radius <= 0
        // Для передачи текстуры в MultiEffect при visible: false включаем слой
        layer.enabled: root.radius > 0
    }

    // Векторная маска скругления (рендерится в текстуру через layer)
    Rectangle {
        id: maskItem
        anchors.fill: parent
        radius: root.radius
        color: "black"
        visible: false
        layer.enabled: root.radius > 0
    }

    // Аппаратное наложение маски на изображение
    MultiEffect {
        anchors.fill: parent
        source: sourceItem
        maskEnabled: root.radius > 0
        maskSource: maskItem
        visible: root.hasValidImage && root.radius > 0
    }
}
