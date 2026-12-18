import Quickshell
import Quickshell.Io
import QtQuick

// The compositor may destroy empty workspaces; the overview keeps its own list.
Scope {
    id: store

    property var workspaces: []
    property var toplevels: []
    property string monitorName: ""
    property int activeId: -1
    property bool ready: false
    property string statePath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
        + "/quickshell/overview-workspaces.json"
    property string sessionId: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || Quickshell.env("XDG_SESSION_ID")
    property bool loaded: false
    property bool writable: true
    property var catalog: ({ version: 1, session: sessionId, monitors: {} })

    readonly property var entry: catalog.monitors[monitorName] || ({ ids: [], hidden: [] })
    readonly property var ids: {
        var out = []
        for (var i = 0; i < entry.ids.length; i++) {
            var id = entry.ids[i]
            var w = workspaceById(id)
            if (w && w.monitor && w.monitor.name !== monitorName) continue
            out.push(id)
        }
        return out
    }

    // QObject membership can change without replacing either ObjectModel array.
    readonly property var liveWorkspaceState: {
        var out = []
        for (var i = 0; i < workspaces.length; i++) {
            var w = workspaces[i]
            if (w) out.push({ id: w.id, monitor: w.monitor ? w.monitor.name : "",
                windows: w.toplevels ? w.toplevels.values.length : 0 })
        }
        return out
    }
    readonly property var liveWindowWorkspaces: {
        var out = []
        for (var i = 0; i < toplevels.length; i++) {
            var t = toplevels[i]
            if (t && t.workspace) out.push(t.workspace.id)
        }
        return out
    }
    onLiveWorkspaceStateChanged: syncState()
    onLiveWindowWorkspacesChanged: syncState()

    FileView {
        id: stateFile
        path: store.statePath
        atomicWrites: true
        printErrors: false
        onLoaded: {
            if (store.loaded) return
            try {
                var data = JSON.parse(text())
                if (data.version !== 1 || !data.monitors || Array.isArray(data.monitors))
                    throw new Error("Unsupported workspace state")
                var clean = {}
                for (var name in data.monitors) {
                    var item = data.monitors[name]
                    if (!item || !Array.isArray(item.ids) || !Array.isArray(item.hidden))
                        throw new Error("Invalid workspace list")
                    clean[name] = { ids: store.cleanIds(item.ids), hidden: store.cleanIds(item.hidden) }
                }
                // Keep virtual desks across shell reloads, reset them on a new compositor session.
                var sameSession = !store.sessionId || data.session === store.sessionId
                store.catalog = { version: 1, session: store.sessionId, monitors: sameSession ? clean : {} }
            } catch (error) {
                // Preserve an unreadable state file instead of overwriting it.
                store.writable = false
                console.warn("Workspace state could not be read:", error)
            }
            store.loaded = true
            store.syncState()
        }
        onLoadFailed: function(error) {
            if (store.loaded) return
            store.writable = error === FileViewError.FileNotFound
            if (!store.writable) console.warn("Workspace state could not be loaded:", error)
            store.loaded = true
            store.syncState()
        }
        onSaveFailed: function(error) { console.warn("Workspace state could not be saved:", error) }
    }

    Timer {
        id: saveState
        interval: 100
        onTriggered: if (store.loaded && store.writable)
            stateFile.setText(JSON.stringify(store.catalog) + "\n")
    }

    function validId(id) {
        return typeof id === "number" && isFinite(id) && Math.floor(id) === id && id > 0 && id <= 2147483647
    }

    function cleanIds(values) {
        var out = []
        for (var i = 0; i < values.length; i++)
            if (validId(values[i]) && out.indexOf(values[i]) < 0) out.push(values[i])
        return out.sort(function(a, b) { return a - b })
    }

    function workspaceById(id) {
        for (var i = 0; i < workspaces.length; i++)
            if (workspaces[i] && workspaces[i].id === id) return workspaces[i]
        return null
    }

    function windowCount(id) {
        var count = 0
        for (var i = 0; i < toplevels.length; i++) {
            var t = toplevels[i]
            if (t && t.workspace && t.workspace.id === id) count++
        }
        var w = workspaceById(id)
        if (w && w.toplevels) count = Math.max(count, w.toplevels.values.length)
        return count
    }

    function commit(item) {
        item.ids = cleanIds(item.ids)
        item.hidden = cleanIds(item.hidden)
        if (JSON.stringify(catalog.monitors[monitorName]) === JSON.stringify(item)) return
        var next = JSON.parse(JSON.stringify(catalog))
        next.monitors[monitorName] = item
        catalog = next
        if (loaded && writable) saveState.restart()
    }

    function syncState() {
        if (!loaded || !ready || !monitorName) return
        var item = { ids: entry.ids.slice(), hidden: entry.hidden.slice() }
        var discovered = []
        if (validId(activeId)) discovered.push(activeId)
        for (var i = 0; i < workspaces.length; i++) {
            var w = workspaces[i]
            if (!w || !validId(w.id)) continue
            if (w.monitor && w.monitor.name !== monitorName) continue
            // A persistent empty Hyprland object must not resurrect a hidden tile.
            if (item.hidden.indexOf(w.id) >= 0 && w.id !== activeId && windowCount(w.id) === 0) continue
            discovered.push(w.id)
        }
        for (var j = 0; j < discovered.length; j++) {
            var id = discovered[j]
            item.ids.push(id)
            var hiddenIndex = item.hidden.indexOf(id)
            if (hiddenIndex >= 0) item.hidden.splice(hiddenIndex, 1)
        }
        if (item.ids.length === 0) item.ids.push(1)
        commit(item)
    }

    function remember(id) {
        if (!loaded || !ready || !monitorName || !validId(id)) return false
        var item = { ids: entry.ids.concat([id]), hidden: entry.hidden.filter(function(n) { return n !== id }) }
        commit(item)
        return true
    }

    function remove(id) {
        if (!loaded || !ready || !monitorName || id === activeId || ids.length <= 1 || windowCount(id) !== 0) return false
        if (ids.indexOf(id) < 0) return false
        commit({ ids: entry.ids.filter(function(n) { return n !== id }), hidden: entry.hidden.concat([id]) })
        return true
    }

    function nextId() {
        var id = entry.ids.length ? entry.ids[entry.ids.length - 1] + 1 : 1
        while (workspaceById(id) && workspaceById(id).monitor
                && workspaceById(id).monitor.name !== monitorName) id++
        return validId(id) ? id : -1
    }

    onWorkspacesChanged: syncState()
    onToplevelsChanged: syncState()
    onActiveIdChanged: syncState()
    onMonitorNameChanged: syncState()
    onReadyChanged: syncState()
}
