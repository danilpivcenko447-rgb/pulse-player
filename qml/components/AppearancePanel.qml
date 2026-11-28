import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import MusicPlayer

ColumnLayout {
    id: root
    spacing: 16
    property string colorTarget: "accent"

    function editColor(target, initial) {
        colorTarget = target;
        colorPicker.selectedColor = initial;
        colorPicker.open();
    }
    ColorDialog {
        id: colorPicker
        title: qsTr("Выберите свой цвет")
        options: ColorDialog.DontUseNativeDialog
        onAccepted: {
            Theme.dynamicColors = false;
            if (root.colorTarget === "accent") AppearanceSettings.accent = selectedColor;
            else if (root.colorTarget === "companion") AppearanceSettings.companion = selectedColor;
            else if (PaletteExtractor.effectiveIsDark) AppearanceSettings.darkBackground = selectedColor;
            else AppearanceSettings.lightBackground = selectedColor;
        }
    }

    Text {
        text: qsTr("Сделайте плеер своим")
        font.family: Theme.fontFamily
        font.pixelSize: 23
        font.bold: true
        color: Theme.textPrimary
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
    }
    Text {
        text: qsTr("Мягкие оттенки, прозрачные поверхности и движение. Все изменения видны сразу и сохраняются автоматически.")
        color: Theme.textSecondary
        font.pixelSize: Theme.fontBody
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
    }
    Flow {
        Layout.fillWidth: true
        spacing: 8
        Repeater {
            model: [ {key: "liquid", name: "Liquid Glass"}, {key: "material", name: "Material"}, {key: "minimal", name: qsTr("Минимализм")} ]
            Chip {
                text: modelData.name
                checked: AppearanceSettings.visualStyle === modelData.key
                onClicked: AppearanceSettings.visualStyle = modelData.key
            }
        }
    }
    Text { text: qsTr("Палитра"); color: Theme.textPrimary; font.bold: true; font.pixelSize: Theme.fontSubtitle }
    Flow {
        Layout.fillWidth: true
        spacing: 10
        Repeater {
            model: [
                {key: "rose", title: qsTr("Розовый"), a: "#F39BC2", b: "#CBB7F5"},
                {key: "blush", title: qsTr("Нежно-розовый"), a: "#F5BFD6", b: "#E7D6F5"},
                {key: "lavender", title: qsTr("Лаванда"), a: "#BCA9FF", b: "#F0AED2"},
                {key: "ocean", title: qsTr("Океан"), a: "#85CEE8", b: "#A8B9F6"},
                {key: "mint", title: qsTr("Мята"), a: "#9BD9C1", b: "#C2D9EE"}
            ]
            Button {
                id: presetButton
                required property var modelData
                implicitWidth: 144
                implicitHeight: 76
                hoverEnabled: true
                Accessible.name: modelData.title
                Accessible.description: qsTr("Применить цветовую палитру")
                onClicked: { Theme.dynamicColors = false; AppearanceSettings.applyPreset(modelData.key); }
                scale: pressed ? 0.96 : (hovered ? 1.02 : 1.0)
                Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle {
                    radius: Theme.radiusMedium
                    color: Theme.liquidGlass
                        ? (presetButton.pressed ? Theme.glassCardPressed : (presetButton.hovered ? Theme.glassCardHover : Theme.glassCardFill))
                        : (presetButton.pressed ? Theme.cardFillPressed : (presetButton.hovered ? Theme.cardFillHover : Theme.cardFill))
                    border.width: presetButton.activeFocus || (!Theme.dynamicColors && AppearanceSettings.preset === presetButton.modelData.key) ? 2 : 0
                    border.color: Theme.primary
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                }
                contentItem: Column {
                    spacing: 8
                    anchors.centerIn: parent
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: -7
                        Rectangle { width: 24; height: 24; radius: 12; color: presetButton.modelData.a }
                        Rectangle { width: 24; height: 24; radius: 12; color: presetButton.modelData.b }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 124
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        text: presetButton.modelData.title
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                    }
                }
            }
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 8
        Repeater {
            model: [
                {key: "accent", title: qsTr("Акцент"), value: AppearanceSettings.accent},
                {key: "companion", title: qsTr("Второй оттенок"), value: AppearanceSettings.companion},
                {key: "background", title: qsTr("Фон"), value: PaletteExtractor.effectiveIsDark ? AppearanceSettings.darkBackground : AppearanceSettings.lightBackground}
            ]
            Button {
                id: colorButton
                required property var modelData
                implicitWidth: 178
                implicitHeight: 44
                hoverEnabled: true
                Accessible.name: modelData.title + ": " + modelData.value
                onClicked: root.editColor(modelData.key, modelData.value)
                scale: pressed ? 0.96 : (hovered ? 1.02 : 1.0)
                Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle {
                    radius: Theme.radiusMedium
                    color: Theme.liquidGlass
                        ? (colorButton.pressed ? Theme.glassCardPressed : (colorButton.hovered ? Theme.glassCardHover : Theme.glassCardFill))
                        : (colorButton.pressed ? Theme.cardFillPressed : (colorButton.hovered ? Theme.cardFillHover : Theme.cardFill))
                    border.width: colorButton.activeFocus ? 2 : 0
                    border.color: Theme.primary
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                }
                contentItem: Row {
                    spacing: 8
                    anchors.centerIn: parent
                    Rectangle { width: 22; height: 22; radius: Theme.radiusSmall; color: colorButton.modelData.value; border.color: Theme.outline }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: colorButton.modelData.title
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                }
            }
        }
    }
    Text {
        Layout.fillWidth: true
        text: Theme.dynamicColors ? qsTr("Сейчас активны цвета обложки. Выбор палитры или своего цвета переключит плеер на ручное оформление.") : qsTr("Ваши цвета активны. Для дневного и ночного режима сохраняются отдельные цвета фона.")
        wrapMode: Text.WordWrap
        color: Theme.textSecondary
        font.pixelSize: Theme.fontCaption
    }
    GlassSurface {
        Layout.fillWidth: true
        implicitHeight: 92
        surfaceColor: Theme.surfaceContainerHigh
        RowLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 14
            Rectangle {
                Layout.preferredWidth: 52; Layout.preferredHeight: 52; radius: 17
                gradient: Gradient { GradientStop { position: 0; color: Theme.primary } GradientStop { position: 1; color: Theme.secondary } }
                Icon { anchors.centerIn: parent; name: "music_note"; size: 25; color: Theme.primaryText }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Text { text: qsTr("Ваша музыка. Ваше настроение."); color: Theme.textPrimary; font.pixelSize: 15; font.bold: true; Layout.fillWidth: true; elide: Text.ElideRight }
                Text { text: AppearanceSettings.visualStyle === "liquid" ? "Liquid Glass" : (AppearanceSettings.visualStyle === "material" ? "Material" : qsTr("Минимализм")); color: Theme.textSecondary; font.pixelSize: 12 }
            }
            IconButton { iconName: "play_arrow"; variant: "filled"; tooltipText: qsTr("Пример кнопки воспроизведения"); enabled: false }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: Theme.liquidGlass
        spacing: 12

        Text {
            text: qsTr("Прозрачность стекла")
            color: Theme.textPrimary
            font.pixelSize: Theme.fontBody
            Layout.fillWidth: true
        }

        ExpressiveSlider {
            id: glassOpacitySlider
            Layout.preferredWidth: Math.min(210, root.width * 0.35)
            from: 0.60
            to: 0.98
            value: AppearanceSettings.glassOpacity
            stepSize: 0.01
            Accessible.name: qsTr("Плотность стеклянных панелей")
            onMoved: AppearanceSettings.glassOpacity = Math.round(value * 100) / 100
        }

        Text {
            text: Math.round(AppearanceSettings.glassOpacity * 100) + "%"
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.bold: true
            color: Theme.textSecondary
            Layout.preferredWidth: 38
            horizontalAlignment: Text.AlignRight
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Text { text: qsTr("Плавные анимации"); color: Theme.textPrimary; font.pixelSize: Theme.fontBody; Layout.fillWidth: true }
        ExpressiveSwitch { checked: AppearanceSettings.animationsEnabled; Accessible.name: qsTr("Плавные анимации"); onToggled: AppearanceSettings.animationsEnabled = checked }
    }
    RowLayout {
        Layout.fillWidth: true
        Text { text: qsTr("Движение фонового света"); color: Theme.textPrimary; font.pixelSize: Theme.fontBody; Layout.fillWidth: true }
        ExpressiveSwitch { checked: AppearanceSettings.ambientMotion; enabled: AppearanceSettings.animationsEnabled; Accessible.name: qsTr("Движение фонового света"); onToggled: AppearanceSettings.ambientMotion = checked }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        Text {
            text: qsTr("Темп анимаций")
            color: Theme.textPrimary
            font.pixelSize: Theme.fontBody
            Layout.fillWidth: true
        }

        ExpressiveSlider {
            id: animSpeedSlider
            Layout.preferredWidth: Math.min(210, root.width * 0.35)
            from: 0.5
            to: 1.5
            value: AppearanceSettings.animationSpeed
            stepSize: 0.1
            enabled: AppearanceSettings.animationsEnabled
            Accessible.name: qsTr("Темп анимаций")
            onMoved: AppearanceSettings.animationSpeed = Math.round(value * 10) / 10
        }

        Text {
            text: AppearanceSettings.animationSpeed.toFixed(1) + "x"
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontCaption
            font.bold: true
            color: Theme.textSecondary
            Layout.preferredWidth: 38
            horizontalAlignment: Text.AlignRight
        }
    }
    ExpressiveButton {
        text: qsTr("Сбросить оформление")
        iconName: "refresh"
        onClicked: { AppearanceSettings.reset(); Theme.dynamicColors = false; Theme.themeMode = "dark"; }
    }
}
