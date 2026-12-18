import Quickshell
import Quickshell.Networking
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

PanelWindow {
    id: wifiPanel
    visible: root.wifiVisible
    anchors { top: true; right: true }
    margins { top: 46; right: 5 }
    implicitHeight: 436
    implicitWidth: 320
    color: "transparent"
    focusable: true
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: !root.wifiVisible ? WlrKeyboardFocus.None
                               : releaseTimer.running ? WlrKeyboardFocus.Exclusive
                               : WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore

    Item {
        anchors.fill: parent
        focus: root.wifiVisible

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                if (!!root.passwordNetwork) {
                    root.passwordNetwork = null
                    wifiPassInput.text = ""
                } else {
                    root.wifiVisible = false
                }
                event.accepted = true
            }
        }

        PopupGlass {
            anchors.fill: parent
            shell: root

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                RadioPanelHeader {
                    Layout.fillWidth: true
                    shell: root
                    title: "Wi-Fi"
                    glyph: ""
                    powered: root.wifiEnabled && !!root.wifiDevice
                    canToggle: !!root.wifiDevice && Networking.wifiHardwareEnabled
                    scanning: wifiRescan.running
                    scanLabel: "Обновить"
                    onToggleRequested: Networking.wifiEnabled = !Networking.wifiEnabled
                    onScanRequested: {
                        root.wifiError = ""
                        wifiRescan.running = true
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    radius: 10
                    color: root.glassRaised
                    border.width: 1
                    border.color: root.islandLine
                    visible: !!root.passwordNetwork
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8
                        Text {
                            text: ""
                            color: root.labelSecondary
                            font.pixelSize: 12
                            font.family: "Phosphor"
                        }
                        TextInput {
                            id: wifiPassInput
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            color: root.label
                            font.pixelSize: 13
                            font.family: root.uiFont
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password
                            clip: true
                            Text {
                                textFormat: Text.PlainText
                                text: "Пароль для " + (root.passwordNetwork ? root.passwordNetwork.name : "")
                                color: root.labelSecondary
                                visible: !parent.text
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                font: parent.font
                            }
                            Keys.onReturnPressed: root.submitPassword(text)
                            Keys.onEscapePressed: {
                                root.passwordNetwork = null
                                wifiPassInput.text = ""
                            }
                        }
                        Rectangle {
                            width: 24
                            height: 24
                            radius: 6
                            color: root.accent
                            Text {
                                anchors.centerIn: parent
                                text: "→"
                                color: root.glassTint
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                font.family: root.uiFont
                            }
                            PanelAction {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                enabled: wifiPassInput.text.length > 0
                                onActivated: root.submitPassword(wifiPassInput.text)
                            }
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.wifiError.length > 0
                    textFormat: Text.PlainText
                    text: root.wifiError
                    color: root.label
                    font.family: root.uiFont
                    wrapMode: Text.Wrap
                }

                Text {
                    visible: root.wifiEnabled
                    text: "Доступные сети"
                    color: root.accentAlt
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    font.family: root.uiFont
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    RadioListView {
                        anchors.fill: parent
                        clip: true
                        spacing: 2
                        model: root.wifiNetworks
                        delegate: RadioRow {
                            shell: root
                            connected: modelData.connected
                            hovered: wifiNetMa.containsMouse
                            height: 48
                            PanelAction {
                                id: wifiNetMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onActivated: root.selectNetwork(modelData)
                            }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10
                                Text {
                                    text: modelData.connected ? "" : (modelData.signalStrength > 0.66 ? "" : modelData.signalStrength > 0.33 ? "" : "")
                                    color: modelData.connected ? root.accent : root.labelSecondary
                                    font.pixelSize: 18
                                    font.family: "Phosphor"
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        textFormat: Text.PlainText
                                        text: modelData.name
                                        color: root.label
                                        font.pixelSize: 14
                                        font.weight: modelData.connected ? Font.DemiBold : Font.Medium
                                        font.family: root.uiFont
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: {
                                            if (modelData.stateChanging)
                                                return "Подключение…"
                                            if (modelData.connected)
                                                return "✓  Подключено"
                                            return (modelData.security === WifiSecurityType.Open ? "Открытая" : "󰌾 " + WifiSecurityType.toString(modelData.security)) + " · " + Math.round(modelData.signalStrength * 100) + "%"
                                        }
                                        color: modelData.connected ? root.accent : root.labelSecondary
                                        font.pixelSize: 12
                                        font.family: root.uiFont
                                    }
                                }
                                Rectangle {
                                    width: 28
                                    height: 28
                                    radius: 8
                                    visible: modelData.connected
                                    color: wifiConnBtnMa.containsMouse ? Qt.rgba(1,1,1,0.1) : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "󰅖"
                                        color: root.sysRed
                                        font.pixelSize: 12
                                        font.family: root.glyphFont
                                    }
                                    PanelAction {
                                        id: wifiConnBtnMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onActivated: modelData.disconnect()
                                    }
                                }
                            }
                        }
                        ScrollBar.vertical: ScrollBar { active: true; width: 4 }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: root.wifiNetworks.length === 0 && !wifiRescan.running
                        text: root.wifiEnabled ? "Сети не найдены" : "Wi-Fi выключен"
                        color: root.labelSecondary
                        font.pixelSize: 13
                        font.family: root.uiFont
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: wifiRescan.running && root.wifiNetworks.length === 0
                        text: "Поиск…"
                        color: root.labelSecondary
                        font.pixelSize: 13
                        font.family: root.uiFont
                    }
                }
            }
        }
    }

    Connections {
        target: root
        function onPasswordNetworkChanged() {
            wifiPassInput.text = ""
            if (root.passwordNetwork) wifiPassInput.forceActiveFocus()
        }
        function onWifiVisibleChanged() {
            if (root.wifiVisible) {
                focusTimer.start()
            } else {
                focusTimer.stop()
                releaseTimer.stop()
            }
        }
    }

    Timer {
        id: focusTimer
        interval: 50
        repeat: false
        onTriggered: releaseTimer.start()
    }

    Timer {
        id: releaseTimer
        interval: 100
    }
}
