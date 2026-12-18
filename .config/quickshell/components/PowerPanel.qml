import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: powerPanel
    visible: root.powerVisible
    anchors { top: true; right: true }
    margins { top: 46; right: 5 }
    implicitHeight: content.implicitHeight + 28
    implicitWidth: 320
    color: "transparent"
    focusable: true
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: !root.powerVisible ? WlrKeyboardFocus.None
                               : releaseTimer.running ? WlrKeyboardFocus.Exclusive
                               : WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore

    readonly property var actions: [
        { icon: "\ue308", title: "Заблокировать", subtitle: "Экран блокировки",               tint: root.accent, act: "lock" },
        { icon: "\ue330", title: "Сон",           subtitle: "Приложения остаются открытыми",  tint: root.accentAlt, act: "suspend" },
        { icon: "\ue42a", title: "Выйти",         subtitle: "Завершить сеанс и закрыть окна", tint: root.sysRed, act: "logout" },
        { icon: "\ue036", title: "Перезагрузить", subtitle: "Закрыть всё и загрузиться снова", tint: root.sysRed, act: "reboot" },
        { icon: "\ue3da", title: "Выключить",     subtitle: "Завершить работу",                tint: root.sysRed, act: "poweroff" }
    ]
    property int selected: -1

    Item {
        anchors.fill: parent
        focus: root.powerVisible

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                root.powerVisible = false
                event.accepted = true
            } else if (event.key === Qt.Key_Down) {
                powerPanel.selected = (powerPanel.selected + 1) % powerPanel.actions.length
                event.accepted = true
            } else if (event.key === Qt.Key_Up) {
                powerPanel.selected = powerPanel.selected <= 0 ? powerPanel.actions.length - 1 : powerPanel.selected - 1
                event.accepted = true
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                if (!event.isAutoRepeat && powerPanel.selected >= 0)
                    root.runPowerAction(powerPanel.actions[powerPanel.selected].act)
                event.accepted = true
            }
        }

        PopupGlass {
            anchors.fill: parent
            shell: root

            ColumnLayout {
                id: content
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 14 }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        text: "\ue3da"
                        color: root.labelSecondary
                        font.pixelSize: 20
                        font.family: "Phosphor"
                    }
                    Text {
                        text: "Питание"
                        color: root.label
                        font.pixelSize: 20
                        font.weight: Font.DemiBold
                        font.family: root.uiFont
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        implicitWidth: 28
                        implicitHeight: 28
                        radius: 8
                        color: powerCloseMa.containsMouse ? root.hoverBg : "transparent"
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Text {
                            anchors.centerIn: parent
                            text: "\ue4f6"
                            color: powerCloseMa.containsMouse ? root.label : root.labelSecondary
                            font.pixelSize: 14
                            font.family: "Phosphor"
                        }
                        MouseArea {
                            id: powerCloseMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.powerVisible = false
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Repeater {
                        model: powerPanel.actions
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 48
                            Layout.topMargin: modelData.act === "logout" ? 10 : 0
                            radius: 9
                            color: powerPanel.selected === index ? Qt.alpha(modelData.tint, 0.21) : "transparent"
                            Behavior on color { ColorAnimation { duration: 140 } }

                            Rectangle {
                                visible: modelData.act === "logout"
                                anchors { left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10 }
                                y: -7
                                height: 1
                                color: root.hairline
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10
                                Text {
                                    text: modelData.icon
                                    color: powerPanel.selected === index ? modelData.tint : Qt.alpha(modelData.tint, 0.84)
                                    font.pixelSize: 18
                                    font.family: "Phosphor"
                                    Behavior on color { ColorAnimation { duration: 140 } }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        text: modelData.title
                                        color: root.label
                                        font.pixelSize: 14
                                        font.weight: Font.Medium
                                        font.family: root.uiFont
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: modelData.subtitle
                                        color: root.labelSecondary
                                        font.pixelSize: 12
                                        font.family: root.uiFont
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }
                            }

                            MouseArea {
                                id: powerActionMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: powerPanel.selected = index
                                onPositionChanged: powerPanel.selected = index
                                onExited: if (powerPanel.selected === index) powerPanel.selected = -1
                                onClicked: root.runPowerAction(modelData.act)
                            }
                        }
                    }
                }
            }
        }
    }

    Connections {
        target: root
        function onPowerVisibleChanged() {
            if (root.powerVisible) {
                powerPanel.selected = -1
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
        repeat: false
    }
}
