import Quickshell
import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import "./components"

// Минимальный quickshell: панели Wi-Fi, Bluetooth и питания.
// Вызываются из waybar модулей network/bluetooth/custom-power через
//   qs ipc --newest call wifi toggle
//   qs ipc --newest call bluetooth toggle
//   qs ipc --newest call power toggle
// Всё остальное (бар, лаунчер, обои, плеер) переехало на нативные утилиты
// (waybar, rofi, swww/awww, pywal).

ShellRoot {
    id: root

    property string homePath: Quickshell.env("HOME")
    property string cachePath: homePath + "/.cache"

    // Видимость панелей
    property bool wifiVisible: false
    property bool btVisible: false
    property bool powerVisible: false
    property bool overviewOpen: false

    readonly property var wifiDevice: Networking.devices.values.find(d => d.type === DeviceType.Wifi) || null
    readonly property bool wifiEnabled: Networking.wifiEnabled
    readonly property var wifiNetworks: {
        if (!wifiDevice || !wifiEnabled) return []
        return wifiDevice.networks.values.filter(n => n.connected || n.signalStrength > 0)
            .sort((a, b) => Number(b.connected) - Number(a.connected) || b.signalStrength - a.signalStrength)
    }
    property WifiNetwork passwordNetwork: null
    property WifiNetwork attemptedNetwork: null
    property string wifiError: ""

    readonly property var btAdapter: Bluetooth.defaultAdapter
    readonly property bool btEnabled: !!btAdapter && btAdapter.enabled
    readonly property var btDevices: btEnabled ? btAdapter.devices.values : []
    readonly property var btPairedDevices: btDevices.filter(d => d.paired)
    readonly property var btAvailableDevices: btDevices.filter(d => !d.paired && d.name !== d.address)
    property BluetoothDevice pairingDevice: null

    // ---- Glass design tokens ----------------------------------------------
    // Общие с rofi, waybar, swaync и hyprlock. Источник — ~/.cache/wal/glass.json,
    // который пишет ~/.local/bin/gen-glass-theme.py на каждой смене обоев.
    // Акцент там уже нормализован по насыщенности, поэтому мутная палитра всё
    // равно даёт читаемый цвет — брать color5 напрямую больше не нужно.
    property color glassTint: "#12171E"
    property real  glassAlpha: 0.74
    property color accent: "#89b4fa"
    property color accentAlt: "#a6adf4"
    property color sysRed: "#FF453A"
    property color sysYellow: "#FFD60A"
    property color sysGreen: "#32D74B"

    // Материал панели и рампа текста Apple — производные, а не отдельные токены.
    readonly property color glassBg: Qt.rgba(glassTint.r, glassTint.g, glassTint.b, glassAlpha)
    readonly property color glassRaised: Qt.rgba(1, 1, 1, 0.07)
    readonly property color hairline: Qt.rgba(1, 1, 1, 0.15)
    readonly property color islandLine: Qt.rgba(1, 1, 1, 0.11)
    readonly property color hoverBg: Qt.rgba(1, 1, 1, 0.12)
    readonly property color label: "#F5F5F7"
    readonly property color labelSecondary: Qt.rgba(0.922, 0.922, 0.961, 0.62)
    readonly property color labelTertiary: Qt.rgba(0.922, 0.922, 0.961, 0.32)

    // Единая типографика с лаунчером: текст — Adwaita Sans, глифы — Nerd Font.
    readonly property string uiFont: "Adwaita Sans"
    readonly property string glyphFont: "JetBrainsMono Nerd Font"

    function toggleWifi() {
        barPopup.closePanel()
        wifiVisible = !wifiVisible
        if (wifiVisible) { overviewOpen = false; btVisible = false; powerVisible = false }
    }

    function toggleBluetooth() {
        barPopup.closePanel()
        btVisible = !btVisible
        if (btVisible) { overviewOpen = false; wifiVisible = false; powerVisible = false }
    }

    function togglePower() {
        barPopup.closePanel()
        powerVisible = !powerVisible
        if (powerVisible) { overviewOpen = false; wifiVisible = false; btVisible = false }
    }

    function setOverview(show) {
        if (show) barPopup.closePanel()
        if (show) { wifiVisible = false; btVisible = false; powerVisible = false }
        overviewOpen = show
    }

    function runPowerAction(act) {
        if (!powerVisible || powerActionProc.running)
            return

        if (act === "lock") {
            powerVisible = false
            Quickshell.execDetached(["sh", "-c", "pidof hyprlock || hyprlock"])
            return
        }

        // Перед сном logind запускает цепочку блокировки через hypridle.
        if (act === "suspend")
            powerActionProc.command = ["systemctl", "suspend"]
        else if (act === "logout")
            powerActionProc.command = ["loginctl", "terminate-session", ""]
        else if (act === "reboot")
            powerActionProc.command = ["systemctl", "reboot"]
        else if (act === "poweroff")
            powerActionProc.command = ["systemctl", "poweroff"]
        else
            return

        powerVisible = false
        powerActionProc.running = true
    }

    FileView {
        id: palette
        path: root.cachePath + "/wal/glass.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const g = JSON.parse(text())
                if (g.glass) root.glassTint = g.glass
                if (g.glassAlpha !== undefined) root.glassAlpha = g.glassAlpha
                if (g.accent) root.accent = g.accent
                if (g.accentAlt) root.accentAlt = g.accentAlt
                if (g.red) root.sysRed = g.red
                if (g.yellow) root.sysYellow = g.yellow
                if (g.green) root.sysGreen = g.green
            } catch (error) { console.warn("Invalid glass palette:", error) }
        }
    }

    Binding {
        target: root.wifiDevice
        property: "scannerEnabled"
        when: root.wifiDevice !== null
        value: root.wifiVisible && root.wifiEnabled
    }

    // NetworkManager handles the radio, saved profiles and credentials over D-Bus.
    function needsPsk(network) {
        return [WifiSecurityType.WpaPsk, WifiSecurityType.Wpa2Psk, WifiSecurityType.Sae].includes(network.security)
    }

    function selectNetwork(network) {
        if (!network || network.connected || network.stateChanging) return
        wifiError = ""
        passwordNetwork = null
        attemptedNetwork = network
        if (!network.known && needsPsk(network)) passwordNetwork = network
        else network.connect()
    }

    function submitPassword(password) {
        if (!passwordNetwork || !password) return
        attemptedNetwork = passwordNetwork
        passwordNetwork = null
        attemptedNetwork.connectWithPsk(password)
    }

    onWifiVisibleChanged: if (!wifiVisible) { passwordNetwork = null; wifiError = "" }
    onWifiEnabledChanged: if (!wifiEnabled) { passwordNetwork = null; wifiError = "" }
    Connections {
        target: root.attemptedNetwork
        function onConnectionFailed(reason) {
            if (!root.wifiVisible || !root.attemptedNetwork) return
            root.wifiError = "Подключение не удалось: " + ConnectionFailReason.toString(reason)
            if (root.needsPsk(root.attemptedNetwork)) root.passwordNetwork = root.attemptedNetwork
        }
    }
    Process {
        id: wifiRescan
        command: ["nmcli", "device", "wifi", "rescan", "ifname", root.wifiDevice ? root.wifiDevice.name : ""]
        onExited: function(code) {
            if (code && root.wifiVisible && root.wifiEnabled) root.wifiError = "Не удалось обновить список сетей"
        }
    }

    function connectBt(device) {
        device.trusted = true
        if (!device.connected && device.state !== BluetoothDeviceState.Connecting) device.connect()
    }

    Connections {
        target: root.pairingDevice
        function onPairedChanged() {
            if (root.pairingDevice && root.pairingDevice.paired) {
                root.connectBt(root.pairingDevice)
                root.pairingDevice = null
            }
        }
    }

    Timer {
        id: btScan
        interval: 12000
        readonly property BluetoothAdapter visibleAdapter: root.btVisible && root.btEnabled ? root.btAdapter : null
        property BluetoothAdapter adapter: null
        onVisibleAdapterChanged: {
            finish()
            if (visibleAdapter) begin()
        }
        function begin() {
            if (!visibleAdapter || running) return
            adapter = visibleAdapter
            adapter.discovering = true
            start()
        }
        function finish() {
            stop()
            if (adapter) adapter.discovering = false
            adapter = null
        }
        onTriggered: finish()
    }

    // ---- Питание ----
    Process {
        id: powerActionProc
        stderr: StdioCollector { id: powerActionError }
        onExited: function(exitCode, exitStatus) {
            if (exitCode === 0 && exitStatus === 0)
                return

            const error = powerActionError.text.trim()
            console.warn("Команда питания завершилась с ошибкой:", powerActionProc.command.join(" "), exitCode, error)
            Quickshell.execDetached(["notify-send", "Питание", error || "Не удалось выполнить действие"])
        }
    }

    // ---- Панели ----
    BarPopup { id: barPopup; shell: root }

    Loader {
        active: true
        asynchronous: true
        sourceComponent: Component { WifiPanel {} }
    }
    Loader {
        active: true
        asynchronous: true
        sourceComponent: Component { BluetoothPanel {} }
    }
    Loader {
        active: true
        asynchronous: true
        sourceComponent: Component { PowerPanel {} }
    }
    Loader {
        id: overviewLoader
        active: true
        asynchronous: true
        sourceComponent: Component { Overview {} }
    }

    // ---- IPC (вызывается из waybar) ----
    IpcHandler {
        target: "barPopup"
        function toggle(kind: string, cursor: string) {
            if (kind !== "volume" && kind !== "brightness" && kind !== "calendar") return
            root.wifiVisible = false
            root.btVisible = false
            root.powerVisible = false
            root.overviewOpen = false
            barPopup.togglePanel(kind, cursor)
        }
    }
    IpcHandler {
        target: "wifi"
        function toggle() { root.toggleWifi() }
    }
    IpcHandler {
        target: "bluetooth"
        function toggle() { root.toggleBluetooth() }
    }
    IpcHandler {
        target: "power"
        function toggle() { root.togglePower() }
    }
    IpcHandler {
        target: "overview"
        function toggle() { root.setOverview(!root.overviewOpen) }
        function open() { root.setOverview(true) }
        function close() { root.setOverview(false) }
        // SUPER+Q, пока обзор на экране (binds.lua): закрыть окно, выбранное
        // в обзоре. Без загруженного обзора — обычное закрытие активного окна.
        function closeSelected() {
            if (overviewLoader.item) overviewLoader.item.closeSelected()
            else Hyprland.dispatch("hl.dsp.window.close()")
        }
    }
}
