// GlassPanel.qml — единый компонент «Жидкого стекла» (Liquid Glass) в стиле BitChord / iOS 26.
// Пайплайн: ShaderEffectSource (scale 0.33x) -> MultiEffect (blur + vibrancy) -> GLSL ShaderEffect (преломление, дисперсия, SDF-блик под 45°) или запасной вариант без шейдера.
import QtQuick
import QtQuick.Effects
import MusicPlayer

Item {
    id: root

    // Что размываем: по умолчанию страница целиком; для вложенных карточек автоматически берётся фон Theme.backdropItem.
    property Item backdrop: Theme.pageBackdropItem ? Theme.pageBackdropItem : Theme.backdropItem

    property real cornerRadius: height / 2
    property real blurAmount: Theme.glassBlurAmount
    property int blurMax: Theme.glassBlur
    property real saturationBoost: Theme.glassSaturation
    property real brightnessBoost: Theme.glassBrightness
    property color tint: Theme.glassTint
    property color edgeColor: Theme.glassEdge
    property color highlightColor: Theme.glassHighlight
    property color fallbackTint: Theme.glassFallbackTint

    // Опциональное преломление краёв и хроматическая аберрация через скомпилированный GLSL-шейдер (.frag -> .qsb)
    property bool refraction: Theme.glassRefraction
    property real refractionHeight: Theme.glassRefractionHeight
    property real refractionAmount: Theme.glassRefractionAmount
    property real chromaticAberration: Theme.glassChromaticAberration
    property real highlightStrength: Theme.glassHighlightStrength
    property real resolutionScale: Theme.glassResolutionScale

    property bool glassEnabled: Theme.liquidGlass
    property bool elevationShadow: true
    property bool live: true

    default property alias content: contentItem.data

    function isAncestorOf(candidate, target) {
        var cur = target;
        while (cur) {
            if (cur === candidate) return true;
            cur = cur.parent;
        }
        return false;
    }

    // Исключаем рекурсивный захват, если панель сама находится внутри выбранного backdrop
    readonly property Item effectiveBackdrop: {
        if (!root.glassEnabled) return null;
        if (root.backdrop && root.backdrop !== root && !root.isAncestorOf(root.backdrop, root)) {
            return root.backdrop;
        }
        if (Theme.backdropItem && Theme.backdropItem !== root && !root.isAncestorOf(Theme.backdropItem, root)) {
            return Theme.backdropItem;
        }
        return null;
    }

    readonly property bool useCapture: root.glassEnabled && root.visible && root.width > 0 && root.height > 0 && root.effectiveBackdrop !== null
    readonly property bool useRefractionShader: root.useCapture && root.refraction

    // 1. Захват области под панелью с понижением разрешения (BitChord: 0.33x для высокой производительности)
    ShaderEffectSource {
        id: snapshot
        anchors.fill: parent
        sourceItem: root.effectiveBackdrop
        visible: false
        live: root.useCapture && root.live
        recursive: false
        textureSize: Qt.size(
            Math.max(48, Math.round(root.width * root.resolutionScale)),
            Math.max(24, Math.round(root.height * root.resolutionScale))
        )
    }

    function updateSourceRect() {
        if (!root.effectiveBackdrop || !root.visible || root.width <= 0 || root.height <= 0) return;
        const p = root.mapToItem(root.effectiveBackdrop, 0, 0);
        snapshot.sourceRect = Qt.rect(p.x, p.y, root.width, root.height);
    }
    onXChanged: updateSourceRect()
    onYChanged: updateSourceRect()
    onWidthChanged: updateSourceRect()
    onHeightChanged: updateSourceRect()
    onVisibleChanged: if (visible) Qt.callLater(updateSourceRect)
    onEffectiveBackdropChanged: Qt.callLater(updateSourceRect)
    Component.onCompleted: Qt.callLater(updateSourceRect)

    // 2. Маска скруглённой формы (для тени и безшейдерного запасного варианта)
    Rectangle {
        id: maskShape
        anchors.fill: parent
        radius: root.cornerRadius
        visible: false
        layer.enabled: root.elevationShadow || (root.useCapture && !root.useRefractionShader)
    }

    // 3. Мягкая внешняя тень под панелью (параметры из Theme)
    MultiEffect {
        anchors.fill: parent
        source: maskShape
        z: -1
        visible: root.elevationShadow && root.width > 0 && root.height > 0
        shadowEnabled: visible
        shadowColor: Theme.glassShadowColor
        shadowBlur: Theme.glassShadowBlur
        shadowVerticalOffset: Theme.glassShadowOffsetY
        shadowOpacity: Theme.glassShadowOpacity
    }

    // 4. Размытие и насыщенность (MultiEffect поверх 0.33x снимка)
    MultiEffect {
        id: blurEffect
        anchors.fill: parent
        source: snapshot
        visible: root.useCapture
        blurEnabled: true
        blurMax: root.blurMax
        blur: root.blurAmount
        saturation: root.saturationBoost
        brightness: root.brightnessBoost
        maskEnabled: !root.useRefractionShader
        maskSource: root.useRefractionShader ? null : maskShape
    }

    // Живой захват выхода MultiEffect для GLSL-шейдера (hideSource: true гарантирует актуальные кадры при прокрутке)
    ShaderEffectSource {
        id: blurredSnapshot
        anchors.fill: parent
        sourceItem: blurEffect
        visible: false
        hideSource: root.useRefractionShader
        live: root.useCapture && root.live && root.useRefractionShader
        recursive: false
    }

    // 5А. Путь с GLSL-шейдером (линзовое преломление краёв, дисперсия, тонировка и блик под 45°)
    ShaderEffect {
        id: glassRefractionShader
        anchors.fill: parent
        visible: root.useRefractionShader

        property variant source: blurredSnapshot
        property size itemSize: Qt.size(root.width, root.height)
        property real cornerRadius: root.cornerRadius
        property real refractionHeight: root.refractionHeight
        property real refractionAmount: root.refractionAmount
        property real chromaticAberration: root.chromaticAberration
        property real highlightStrength: root.highlightStrength
        property color tintColor: root.tint
        property color edgeColor: root.edgeColor
        property color highlightColor: root.highlightColor

        fragmentShader: "qrc:/qt/qml/MusicPlayer/shaders/liquid_glass.frag.qsb"
    }

    // 5Б. Запасной вариант без шейдера или при выключенном динамическом захвате фона
    Rectangle {
        anchors.fill: parent
        visible: !root.useRefractionShader
        radius: root.cornerRadius
        color: root.useCapture ? root.tint : root.fallbackTint
        border.width: 1
        border.color: root.edgeColor
    }

    // 6. Верхний блик поверхности для безшейдерного запасного режима
    Rectangle {
        visible: !root.useRefractionShader && root.glassEnabled && root.width > root.cornerRadius
        x: root.cornerRadius * 0.5
        y: 1
        width: Math.max(0, root.width - root.cornerRadius)
        height: root.height * 0.45
        radius: root.cornerRadius * 0.8
        gradient: Gradient {
            GradientStop { position: 0.0; color: root.highlightColor }
            GradientStop { position: 1.0; color: "transparent" }
        }
        opacity: 0.6
    }

    // 7. Контент панели
    Item {
        id: contentItem
        anchors.fill: parent
    }
}
