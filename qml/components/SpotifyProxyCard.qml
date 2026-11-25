import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

// Карточка настройки собственного SOCKS5/HTTP прокси для обхода региональной блокировки (HTTP 403)
Card {
    id: root

    signal toastRequested(string message)

    property string selectedType: SpotifyManager.proxyType || "socks5"
    property bool globalScope: SpotifyManager.proxyGlobal

    function syncFromManager() {
        proxyEnabledSwitch.checked = SpotifyManager.proxyEnabled;
        root.selectedType = SpotifyManager.proxyType || "socks5";
        hostField.text = SpotifyManager.proxyHost || "";
        portField.text = (SpotifyManager.proxyPort > 0 ? SpotifyManager.proxyPort : 10808).toString();
        userField.text = SpotifyManager.proxyUsername || "";
        passField.text = SpotifyManager.proxyPassword || "";
        globalScopeSwitch.checked = SpotifyManager.proxyGlobal;
    }

    function applyCurrentFields() {
        var parsedPort = parseInt(portField.text.trim(), 10);
        if (isNaN(parsedPort) || parsedPort < 1 || parsedPort > 65535) {
            parsedPort = 10808;
            portField.text = "10808";
        }
        SpotifyManager.configureProxy(
            proxyEnabledSwitch.checked,
            root.selectedType,
            hostField.text,
            parsedPort,
            userField.text,
            passField.text,
            globalScopeSwitch.checked
        );
    }

    Component.onCompleted: syncFromManager()

    Connections {
        target: SpotifyManager
        function onProxyChanged() {
            root.syncFromManager();
        }
    }

    Layout.fillWidth: true
    implicitHeight: proxyCol.implicitHeight + 32
    level: "high"

    ColumnLayout {
        id: proxyCol
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Rectangle {
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: 10
                color: Qt.rgba(29/255, 185/255, 84/255, 0.16)

                Icon {
                    anchors.centerIn: parent
                    name: "public"
                    size: 20
                    color: "#1DB954"
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    Layout.fillWidth: true
                    text: qsTr("Прокси для Spotify / сети (SOCKS5 / HTTP)")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeBody
                    font.weight: Font.DemiBold
                    color: Theme.textPrimary
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }

                Text {
                    Layout.fillWidth: true
                    text: qsTr("Помогает при ошибке 403 «Spotify is unavailable in this country» без включения VPN на весь ПК")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeCaption
                    color: Theme.textSecondary
                    wrapMode: Text.WordWrap
                }
            }

            ExpressiveSwitch {
                id: proxyEnabledSwitch
                checked: SpotifyManager.proxyEnabled
                onToggled: {
                    root.applyCurrentFields();
                    root.toastRequested(checked ? qsTr("Прокси для Spotify включён") : qsTr("Прокси отключён"));
                }
            }
        }

        // Тип протокола + хост + порт
        Flow {
            Layout.fillWidth: true
            spacing: 8

            Chip {
                text: "SOCKS5"
                checkable: true
                checked: root.selectedType === "socks5"
                onClicked: root.selectedType = "socks5"
            }

            Chip {
                text: "HTTP"
                checkable: true
                checked: root.selectedType === "http"
                onClicked: root.selectedType = "http"
            }

            // Быстрые пресеты популярных локальных туннелей
            Chip {
                text: "127.0.0.1:10808"
                onClicked: {
                    root.selectedType = "socks5";
                    hostField.text = "127.0.0.1";
                    portField.text = "10808";
                }
            }

            Chip {
                text: "127.0.0.1:7890"
                onClicked: {
                    root.selectedType = "http";
                    hostField.text = "127.0.0.1";
                    portField.text = "7890";
                }
            }

            Chip {
                text: "127.0.0.1:9050 (Tor)"
                onClicked: {
                    root.selectedType = "socks5";
                    hostField.text = "127.0.0.1";
                    portField.text = "9050";
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            TextField {
                id: hostField
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                placeholderText: qsTr("Хост / IP (или socks5://ip:port)")
                color: Theme.textPrimary
                placeholderTextColor: Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeBody
                leftPadding: 12
                rightPadding: 12
                background: Rectangle {
                    radius: Theme.radiusSmall
                    color: Theme.surfaceContainerHighest
                    border.color: hostField.activeFocus ? "#1DB954" : Theme.outlineVariant
                    border.width: 1
                }
                onAccepted: root.applyCurrentFields()
            }

            TextField {
                id: portField
                Layout.preferredWidth: 96
                Layout.preferredHeight: 38
                placeholderText: qsTr("Порт")
                inputMethodHints: Qt.ImhDigitsOnly
                validator: IntValidator { bottom: 1; top: 65535 }
                color: Theme.textPrimary
                placeholderTextColor: Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeBody
                horizontalAlignment: Text.AlignHCenter
                background: Rectangle {
                    radius: Theme.radiusSmall
                    color: Theme.surfaceContainerHighest
                    border.color: portField.activeFocus ? "#1DB954" : Theme.outlineVariant
                    border.width: 1
                }
                onAccepted: root.applyCurrentFields()
            }
        }

        // Необязательная авторизация + область действия
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            TextField {
                id: userField
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                placeholderText: qsTr("Логин (необязательно)")
                color: Theme.textPrimary
                placeholderTextColor: Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeCaption
                leftPadding: 12
                rightPadding: 12
                background: Rectangle {
                    radius: Theme.radiusSmall
                    color: Theme.surfaceContainerHighest
                    border.color: userField.activeFocus ? "#1DB954" : Theme.outlineVariant
                    border.width: 1
                }
            }

            TextField {
                id: passField
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                placeholderText: qsTr("Пароль (необязательно)")
                echoMode: TextInput.Password
                color: Theme.textPrimary
                placeholderTextColor: Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeCaption
                leftPadding: 12
                rightPadding: 12
                background: Rectangle {
                    radius: Theme.radiusSmall
                    color: Theme.surfaceContainerHighest
                    border.color: passField.activeFocus ? "#1DB954" : Theme.outlineVariant
                    border.width: 1
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ExpressiveSwitch {
                id: globalScopeSwitch
                checked: SpotifyManager.proxyGlobal
            }

            Text {
                Layout.fillWidth: true
                text: qsTr("Применять ко всему приложению (обложки, загрузки треков), а не только к Spotify API")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeCaption
                color: Theme.textSecondary
                wrapMode: Text.WordWrap
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            ExpressiveButton {
                variant: "filled"
                iconName: "save"
                text: qsTr("Сохранить и применить")
                onClicked: {
                    if (hostField.text.trim().length > 0 && !proxyEnabledSwitch.checked) {
                        proxyEnabledSwitch.checked = true;
                    }
                    root.applyCurrentFields();
                    root.toastRequested(qsTr("Настройки прокси сохранены"));
                }
            }

            ExpressiveButton {
                variant: "tonal"
                iconName: "public"
                text: SpotifyManager.isTestingProxy ? qsTr("Проверка...") : qsTr("Проверить прокси")
                enabled: !SpotifyManager.isTestingProxy
                onClicked: {
                    if (hostField.text.trim().length > 0 && !proxyEnabledSwitch.checked) {
                        proxyEnabledSwitch.checked = true;
                    }
                    root.applyCurrentFields();
                    SpotifyManager.testProxyConnection();
                }
            }

            Item { Layout.fillWidth: true }

            ExpressiveButton {
                variant: "text"
                text: qsTr("Сбросить")
                visible: SpotifyManager.proxyEnabled || hostField.text.trim().length > 0
                onClicked: {
                    SpotifyManager.resetProxy();
                    root.toastRequested(qsTr("Прокси сброшен"));
                }
            }
        }

        // Результат проверки соединения через прокси
        Rectangle {
            Layout.fillWidth: true
            visible: SpotifyManager.proxyTestStatus.length > 0
            radius: Theme.radiusSmall
            color: SpotifyManager.proxyTestOk
                ? Qt.rgba(29/255, 185/255, 84/255, 0.14)
                : Qt.rgba(231/255, 76/255, 60/255, 0.12)
            border.color: SpotifyManager.proxyTestOk
                ? Qt.rgba(29/255, 185/255, 84/255, 0.45)
                : Qt.rgba(231/255, 76/255, 60/255, 0.40)
            border.width: 1
            implicitHeight: proxyTestText.implicitHeight + 16

            Text {
                id: proxyTestText
                anchors.fill: parent
                anchors.margins: 8
                text: SpotifyManager.proxyTestStatus
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeCaption
                color: Theme.textPrimary
                wrapMode: Text.WordWrap
            }
        }
    }
}
