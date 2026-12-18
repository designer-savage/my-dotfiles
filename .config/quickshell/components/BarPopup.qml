import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Wayland

PanelWindow {
    id: panel
    required property var shell
    property string kind: ""
    readonly property bool volume: kind === "volume"
    readonly property bool calendarOpen: kind === "calendar"
    readonly property var sink: volume ? Pipewire.defaultAudioSink : null
    readonly property var audio: sink?.audio ?? null
    property int brightness: -1
    property string backlightDevice: ""
    property int maximumBrightness: 0
    property int pendingBrightness: -1
    property int anchorX: 0
    readonly property color tint: kind === "brightness" ? shell.accentAlt : shell.accent

    function closePanel() { kind = "" }
    function togglePanel(nextKind, cursor) {
        if (kind === nextKind) { closePanel(); return }
        const [x, y] = cursor.split(",").map(Number)
        const output = Quickshell.screens.find(s => x >= s.x && x < s.x + s.width
                                                   && y >= s.y && y < s.y + s.height)
        if (!output) return
        screen = output
        anchorX = x - output.x
        if (nextKind === "brightness") {
            backlightDevice = ""
            brightness = -1
            readBrightness.running = true
        }
        if (!visible) initialFocus.restart()
        kind = nextKind
        Qt.callLater(() => (calendarOpen ? card : slider).forceActiveFocus())
    }

    visible: kind !== ""
    anchors { top: true; left: !panel.calendarOpen }
    margins.top: 46
    margins.left: calendarOpen ? 0 : Math.max(6, Math.min(anchorX - implicitWidth / 2, (screen?.width ?? 0) - implicitWidth - 6))
    implicitWidth: calendarOpen ? month.implicitWidth + 24 : 264
    implicitHeight: calendarOpen ? month.implicitHeight + 20 : 56
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    focusable: true
    WlrLayershell.keyboardFocus: !visible ? WlrKeyboardFocus.None
                                : initialFocus.running ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
    Timer { id: initialFocus; interval: 150 }

    // Leave Waybar clickable while a click on the desktop dismisses the popup.
    // A separate input surface keeps focus-follows-mouse from closing it on motion.
    PanelWindow {
        visible: panel.visible
        screen: panel.screen
        anchors { top: true; bottom: true; left: true; right: true }
        margins.top: 40
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "bar-popup-dismiss"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: panel.closePanel()
        }
    }

    PwObjectTracker { objects: panel.sink ? [panel.sink] : [] }
    SystemClock { id: clock; precision: SystemClock.Hours; enabled: panel.calendarOpen }

    Process {
        id: readBrightness
        command: ["brightnessctl", "-c", "backlight", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                const fields = text.trim().split(",")
                if (panel.kind === "brightness" && Number(fields[4]) > 0) {
                    panel.maximumBrightness = Number(fields[4])
                    panel.backlightDevice = fields[0]
                    panel.brightness = Math.round(100 * Number(fields[2]) / Number(fields[4]))
                }
            }
        }
    }
    FileView {
        id: backlight
        path: panel.kind === "brightness" && panel.backlightDevice
              ? "/sys/class/backlight/" + panel.backlightDevice + "/brightness" : ""
        onLoaded: {
            const raw = text().trim()
            if (raw && panel.maximumBrightness > 0 && panel.pendingBrightness < 0 && !writer.running)
                panel.brightness = Math.round(100 * Number(raw) / panel.maximumBrightness)
        }
    }
    // Writes by brightnessctl and the hotkeys do not always emit a udev event.
    Timer {
        running: backlight.path !== ""
        repeat: true
        interval: 250
        onTriggered: backlight.reload()
    }
    // Coalesce drag events and finish the last requested write even if the panel closes.
    Timer {
        id: writeDelay
        interval: 35
        onTriggered: {
            if (writer.running || panel.pendingBrightness < 0) return
            writer.command = ["brightnessctl", "-q", "-c", "backlight", "set", panel.pendingBrightness + "%"]
            panel.pendingBrightness = -1
            writer.running = true
        }
    }
    Process {
        id: writer
        onExited: function(code) {
            if (panel.pendingBrightness >= 0) writeDelay.start()
            else if (backlight.path !== "") backlight.reload()
            if (code !== 0) console.warn("brightnessctl exited with code", code)
        }
    }

    PopupGlass {
        id: card
        anchors.fill: parent
        shell: panel.shell
        tint: panel.tint
        Keys.onEscapePressed: panel.closePanel()
        Connections {
            target: card.Window.window
            function onActiveChanged() {
                if (panel.visible && !initialFocus.running && !card.Window.active) panel.closePanel()
            }
        }

        MonthCalendar {
            id: month
            anchors.centerIn: parent
            visible: panel.calendarOpen
            shell: panel.shell
            today: clock.date
        }
        RowLayout {
            visible: !panel.calendarOpen
            anchors.fill: parent
            anchors.leftMargin: panel.volume ? 10 : 18
            anchors.rightMargin: 16
            spacing: 10
            Controls.Button {
                id: mute
                visible: panel.volume
                enabled: !!panel.audio
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                hoverEnabled: true
                Accessible.name: panel.audio?.muted ? "Включить звук" : "Выключить звук"
                onClicked: panel.audio.muted = !panel.audio.muted
                background: Rectangle {
                    radius: 10
                    color: mute.hovered || mute.down ? panel.shell.hoverBg : panel.shell.glassRaised
                    border.color: mute.visualFocus ? panel.tint : panel.shell.islandLine
                }
                contentItem: Text {
                    text: panel.audio?.muted ? "" : ""
                    font.family: "Phosphor"
                    font.pixelSize: 20
                    color: panel.audio?.muted ? panel.tint : panel.shell.label
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
            Controls.Slider {
                id: slider
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                leftPadding: 0
                rightPadding: 0
                from: 0
                to: 100
                stepSize: 1
                enabled: panel.volume ? !!panel.audio : panel.brightness >= 0
                Accessible.name: panel.volume ? "Громкость" : "Яркость"
                Binding {
                    target: slider
                    property: "value"
                    when: !slider.pressed
                    value: panel.volume ? Math.round((panel.audio?.volume ?? 0) * 100) : Math.max(0, panel.brightness)
                    restoreMode: Binding.RestoreNone
                }
                onMoved: {
                    const percent = Math.round(value)
                    if (panel.volume && panel.audio) panel.audio.volume = percent / 100
                    else if (panel.kind === "brightness") {
                        panel.brightness = Math.max(1, percent)
                        panel.pendingBrightness = panel.brightness
                        if (!writeDelay.running) writeDelay.start()
                    }
                }
                background: Rectangle {
                    x: slider.leftPadding + slider.handle.width / 2
                    y: (slider.height - height) / 2
                    width: slider.availableWidth - slider.handle.width
                    height: 6
                    radius: 3
                    color: panel.shell.hoverBg
                    Rectangle {
                        width: parent.width * slider.visualPosition
                        height: parent.height
                        radius: 3
                        color: panel.volume && panel.audio?.muted ? panel.shell.labelSecondary : panel.tint
                    }
                }
                handle: Rectangle {
                    x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                    y: (slider.height - height) / 2
                    width: 15
                    height: 15
                    radius: 8
                    color: panel.shell.label
                    border.color: slider.visualFocus || slider.pressed ? panel.tint : panel.shell.hairline
                    border.width: slider.visualFocus || slider.pressed ? 2 : 1
                }
            }
            Text {
                Layout.preferredWidth: 42
                horizontalAlignment: Text.AlignRight
                text: slider.enabled ? Math.round(slider.value) + "%" : "—"
                font.family: panel.shell.uiFont
                font.pixelSize: 14
                font.weight: Font.DemiBold
                color: panel.shell.label
            }
        }
    }
}
