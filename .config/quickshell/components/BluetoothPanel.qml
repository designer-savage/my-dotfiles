import Quickshell
import Quickshell.Bluetooth
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

PanelWindow {
    id: btPanel
    visible: root.btVisible
    anchors { top: true; right: true }
    margins { top: 46; right: 5 }
    implicitHeight: 460
    implicitWidth: 320
    color: "transparent"
    focusable: true
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: !root.btVisible ? WlrKeyboardFocus.None
                               : releaseTimer.running ? WlrKeyboardFocus.Exclusive
                               : WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore

    Item {
        anchors.fill: parent
        focus: root.btVisible

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                root.btVisible = false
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
                    title: "Bluetooth"
                    glyph: ""
                    powered: root.btEnabled
                    canToggle: !!root.btAdapter && root.btAdapter.state !== BluetoothAdapterState.Blocked
                    scanning: btScan.running
                    scanLabel: "Найти"
                    onToggleRequested: root.btAdapter.enabled = !root.btAdapter.enabled
                    onScanRequested: btScan.begin()
                }

                Text {
                    text: "Сопряжённые устройства"
                    font.weight: Font.DemiBold
                    color: root.accentAlt
                    font.pixelSize: 12
                    font.family: root.uiFont
                    visible: root.btEnabled
                }

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(48, Math.min(4, root.btPairedDevices.length) * 50 - 2)
                    visible: root.btEnabled
                    RadioListView {
                        anchors.fill: parent
                        clip: true
                        spacing: 2
                        model: root.btPairedDevices
                        delegate: RadioRow {
                            shell: root
                            connected: modelData.connected
                            hovered: btPairedMa.containsMouse
                            height: 48
                            PanelAction {
                                id: btPairedMa
                                anchors.fill: parent
                                hoverEnabled: true
                                onActivated: {
                                    if (modelData.connected)
                                        modelData.disconnect()
                                    else
                                        root.connectBt(modelData)
                                }
                            }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10
                                Text {
                                    text: modelData.connected ? "" : ""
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
                                            if ((modelData.pairing || modelData.state === BluetoothDeviceState.Connecting)) return "Подключение…"
                                            if (modelData.connected) return "✓  Подключено"
                                            return "Сопряжено"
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
                                    color: btConnBtnMa.containsMouse ? Qt.rgba(1,1,1,0.1) : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.connected ? "󰅖" : "󰐕"
                                        color: modelData.connected ? root.sysRed : root.accent
                                        font.pixelSize: 13
                                        font.family: root.uiFont
                                    }
                                    PanelAction {
                                        id: btConnBtnMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onActivated: {
                                            if (modelData.connected)
                                                modelData.disconnect()
                                            else
                                                root.connectBt(modelData)
                                        }
                                    }
                                }
                                Rectangle {
                                    width: 28
                                    height: 28
                                    radius: 8
                                    color: btForgetMa.containsMouse ? Qt.rgba(1,1,1,0.1) : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "󰆴"
                                        color: root.labelSecondary
                                        font.pixelSize: 12
                                        font.family: root.glyphFont
                                    }
                                    PanelAction {
                                        id: btForgetMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onActivated: modelData.forget()
                                    }
                                }
                            }
                        }
                        ScrollBar.vertical: ScrollBar { active: true; width: 4 }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: root.btPairedDevices.length === 0
                        text: "Сопряжённых устройств нет"
                        color: root.labelSecondary
                        font.pixelSize: 13
                        font.family: root.uiFont
                    }
                }

                Text {
                    visible: root.btEnabled
                    text: "Доступные устройства"
                    color: root.accentAlt
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    font.family: root.uiFont
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.btEnabled
                    RadioListView {
                        anchors.fill: parent
                        clip: true
                        spacing: 2
                        model: root.btAvailableDevices
                        delegate: RadioRow {
                            shell: root
                            connected: modelData.connected
                            hovered: btAvailMa.containsMouse
                            height: 44
                            PanelAction {
                                id: btAvailMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                enabled: !modelData.pairing && !(root.pairingDevice && root.pairingDevice.pairing)
                                onActivated: { root.pairingDevice = modelData; modelData.pair() }
                            }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10
                                Text {
                                    text: ""
                                    color: root.labelSecondary
                                    font.pixelSize: 16
                                    font.family: "Phosphor"
                                }
                                Text {
                                    textFormat: Text.PlainText
                                    text: modelData.name
                                    color: root.label
                                    font.pixelSize: 14
                                    font.family: root.uiFont
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    visible: modelData.connected || modelData.pairing || modelData.state === BluetoothDeviceState.Connecting
                                    text: modelData.connected ? "✓" : "…"
                                    color: root.labelSecondary
                                    font.pixelSize: 13
                                    font.family: root.uiFont
                                }
                            }
                        }
                        ScrollBar.vertical: ScrollBar { active: true; width: 4 }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: root.btAvailableDevices.length === 0 && !btScan.running
                        text: "Нажмите «Найти» для поиска устройств"
                        color: root.labelSecondary
                        font.pixelSize: 12
                        font.family: root.uiFont
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: btScan.running && root.btAvailableDevices.length === 0
                        text: "Поиск…"
                        color: root.labelSecondary
                        font.pixelSize: 12
                        font.family: root.uiFont
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: !root.btEnabled
                    color: "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: !root.btAdapter ? "Нет адаптера Bluetooth" : root.btAdapter.state === BluetoothAdapterState.Blocked ? "Bluetooth заблокирован" : "Bluetooth выключен"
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
        function onBtVisibleChanged() {
            if (root.btVisible) {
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
