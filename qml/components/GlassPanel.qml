// GlassPanel.qml — "Liquid Glass" панель для Qt 6.5+ (QtQuick.Effects)
//
// Использование:
//   GlassPanel {
//       backdrop: pageContent          // Item, который лежит ПОД панелью (не её родитель-контейнер с самой панелью!)
//       width: 360; height: 64
//       RowLayout { anchors.fill: parent; ... }   // содержимое кладётся внутрь
//   }
import QtQuick
import QtQuick.Effects
import MusicPlayer

Item {
    id: root

    // Что размываем: Item с контентом страницы (обложка, список и т.д.)
    required property Item backdrop

    property real cornerRadius: height / 2
    property real blurAmount: Theme.glassBlurAmount        // 0..1 (множитель blurMax)
    property int  blurMax: Theme.glassBlur
    property real saturationBoost: Theme.glassSaturation   // стекло делает цвета насыщеннее
    property real brightnessBoost: Theme.glassBrightness
    property color tint: Theme.glassTint                   // вуаль стекла
    property color edgeColor: Theme.glassEdge              // тонкая обводка
    property color highlightColor: Theme.glassHighlight    // блик сверху

    default property alias content: contentItem.data

    // 1. Снимок того, что находится под панелью
    ShaderEffectSource {
        id: snapshot
        anchors.fill: parent
        sourceItem: root.backdrop
        visible: false
        live: true
        recursive: false
        textureSize: Qt.size(Math.max(48, Math.round(root.width * 0.35)), Math.max(24, Math.round(root.height * 0.35)))
    }

    // sourceRect пересчитывается только при изменении геометрии, а не каждый кадр
    function updateSourceRect() {
        if (!root.backdrop || !root.visible) return
        const p = root.mapToItem(root.backdrop, 0, 0)
        snapshot.sourceRect = Qt.rect(p.x, p.y, root.width, root.height)
    }
    onXChanged: updateSourceRect()
    onYChanged: updateSourceRect()
    onWidthChanged: updateSourceRect()
    onHeightChanged: updateSourceRect()
    onVisibleChanged: if (visible) Qt.callLater(updateSourceRect)
    onBackdropChanged: updateSourceRect()
    Component.onCompleted: updateSourceRect()

    // 2. Маска скруглённой формы
    Rectangle {
        id: maskShape
        anchors.fill: parent
        radius: root.cornerRadius
        visible: false
        layer.enabled: true
    }

    // 3. Тень под панелью
    MultiEffect {
        anchors.fill: parent
        source: maskShape
        z: -1
        shadowEnabled: true
        shadowColor: Qt.rgba(0, 0, 0, 0.35)
        shadowBlur: 1.0
        shadowVerticalOffset: 6
        shadowOpacity: 0.6
    }

    // 4. Размытый, насыщенный фон в форме пилюли
    MultiEffect {
        anchors.fill: parent
        source: snapshot
        blurEnabled: true
        blurMax: root.blurMax
        blur: root.blurAmount
        saturation: root.saturationBoost
        brightness: root.brightnessBoost
        maskEnabled: true
        maskSource: maskShape
    }

    // 5. Белая вуаль + тонкая обводка
    Rectangle {
        anchors.fill: parent
        radius: root.cornerRadius
        color: root.tint
        border.width: 1
        border.color: root.edgeColor
    }

    // 6. Блик по верхнему краю (имитация преломления)
    Rectangle {
        x: root.cornerRadius * 0.5
        y: 1
        width: root.width - root.cornerRadius
        height: root.height * 0.45
        radius: root.cornerRadius * 0.8
        gradient: Gradient {
            GradientStop { position: 0.0; color: root.highlightColor }
            GradientStop { position: 1.0; color: "transparent" }
        }
        opacity: 0.6
    }

    // 7. Контент панели (иконки, текст)
    Item {
        id: contentItem
        anchors.fill: parent
    }
}
