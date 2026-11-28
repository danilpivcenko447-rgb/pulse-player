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

    // Реактивное отслеживание геометрии предков и размеров окна/backdrop гарантирует,
    // что при уменьшении окна (когда сдвигается родительский контейнер) sourceRect не устареет и не уйдёт в чёрную область.
    readonly property rect clampedSourceRect: {
        if (!root.useCapture || !root.effectiveBackdrop) {
            return Qt.rect(0, 0, 1, 1);
        }
        var _track = root.x + root.y + root.width + root.height
                   + root.effectiveBackdrop.x + root.effectiveBackdrop.y
                   + root.effectiveBackdrop.width + root.effectiveBackdrop.height;
        if (root.parent) {
            _track += root.parent.x + root.parent.y + root.parent.width + root.parent.height;
            if (root.parent.parent) {
                _track += root.parent.parent.x + root.parent.parent.y
                        + root.parent.parent.width + root.parent.parent.height;
                if (root.parent.parent.parent) {
                    _track += root.parent.parent.parent.x + root.parent.parent.parent.y
                            + root.parent.parent.parent.width + root.parent.parent.parent.height;
                }
            }
        }
        void(_track);
        const bw = root.effectiveBackdrop.width;
        const bh = root.effectiveBackdrop.height;
        if (bw <= 1 || bh <= 1) {
            return Qt.rect(0, 0, 1, 1);
        }
        const p = root.mapToItem(root.effectiveBackdrop, 0, 0);
        const sx = Math.max(0, Math.min(bw - 1, p.x));
        const sy = Math.max(0, Math.min(bh - 1, p.y));
        const sw = Math.max(1, Math.min(bw - sx, root.width - Math.max(0, -p.x)));
        const sh = Math.max(1, Math.min(bh - sy, root.height - Math.max(0, -p.y)));
        return Qt.rect(sx, sy, sw, sh);
    }

    // 1. Захват области под панелью с понижением разрешения (BitChord: 0.33x для высокой производительности)
    ShaderEffectSource {
        id: snapshot
        anchors.fill: parent
        sourceItem: root.effectiveBackdrop
        sourceRect: root.clampedSourceRect
        visible: false
        live: root.useCapture && root.live
        recursive: false
        textureSize: Qt.size(
            Math.max(48, Math.round(root.width * root.resolutionScale)),
            Math.max(24, Math.round(root.height * root.resolutionScale))
        )
    }

    // Принудительно пересчитываем sourceRect при открытии/появлении внутри Overlay (Popup/Menu/Toast)
    Connections {
        target: root.effectiveBackdrop
        function onWidthChanged() { snapshot.scheduleUpdate(); }
        function onHeightChanged() { snapshot.scheduleUpdate(); }
    }

    // 2. Внешняя тень через отдельный SDF-шейдер: рисуется ТОЛЬКО снаружи контура, никогда не создаёт белый/чёрный прямоугольник под стеклом
    ShaderEffect {
        id: glassDropShadow
        readonly property real shadowPad: 22
        x: -shadowPad
        y: -shadowPad
        width: root.width + shadowPad * 2
        height: root.height + shadowPad * 2
        z: -1
        visible: root.elevationShadow && root.width > 0 && root.height > 0

        property size effectSize: Qt.size(width, height)
        property size panelSize: Qt.size(root.width, root.height)
        property real cornerRadius: root.cornerRadius
        property real shadowSpread: 9.0
        property real shadowOffsetY: Theme.glassShadowOffsetY
        property color shadowColor: Theme.alpha(Theme.glassShadowColor, Theme.glassShadowOpacity)

        fragmentShader: "qrc:/qt/qml/MusicPlayer/shaders/glass_shadow.frag.qsb"
    }

    // 3. Маска скруглённой формы (используется исключительно для безшейдерного режима без прямого рендера)
    Rectangle {
        id: maskShape
        anchors.fill: parent
        radius: root.cornerRadius
        color: "black"
        visible: false
        layer.enabled: root.useCapture && !root.useRefractionShader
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

    // Живой захват выхода MultiEffect для GLSL-шейдера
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
        opacity: 0.55
    }

    // 7. Контент панели
    Item {
        id: contentItem
        anchors.fill: parent
    }
}
