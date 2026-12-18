import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

// Mission Control: сверху полоса всех рабочих столов с миниатюрами окон,
// под ней окна текущего стола, разложенные без перекрытий.
//
// Открывается через `qs ipc call overview toggle|open|close` (SUPER+Tab,
// свайп тремя пальцами вверх/вниз). Окна-карточки при открытии вылетают из
// своих настоящих позиций на экране и при закрытии возвращаются в них, поэтому
// в начале и в конце анимации карточка ровно лежит поверх реального окна и
// подмены не видно.
//
// Карточку можно перетащить на миниатюру стола или на «+»: окно уезжает туда
// без перехода, обзор остаётся открытым (см. «Перетаскивание» ниже).
//
// Пространство имён слоя своё (`mission-control`), а не `quickshell`: правило
// блюра из layerrules.lua размыло бы рабочий стол мгновенно в первом кадре,
// а здесь фон (размытые обои) проявляется вместе с анимацией.
PanelWindow {
    id: overview

    // open — что хочет пользователь (root.overviewOpen), shown — что панель
    // приняла открытие (ставится после выбора монитора), progress — где
    // сейчас анимация. Слой на экране, пока закрытие не доиграет.
    readonly property bool open: root.overviewOpen
    property bool shown: false
    property real progress: 0
    readonly property bool active: shown || progress > 0
    // Keep the backing surface ready; a closed overview must pass all input through.
    visible: true
    mask: Region {
        width: overview.active ? overview.width : 0
        height: overview.active ? overview.height : 0
    }

    // Монитор фиксируется в момент открытия (monPinned): если фокус уйдёт на
    // другой монитор, панель не должна прыгать между экранами посреди
    // анимации. Hyprland.focusedMonitor бывает пустым долго — у свежего
    // процесса quickshell до первого события focusedmon, — поэтому есть
    // запасные варианты, а сама привязка реактивна и подхватит данные, как
    // только они придут.
    property var monPinned: null
    readonly property var mon: monPinned || pickMonitor()
    function pickMonitor() {
        if (Hyprland.focusedMonitor) return Hyprland.focusedMonitor
        var ms = Hyprland.monitors.values
        for (var i = 0; i < ms.length; i++) if (ms[i].focused) return ms[i]
        return ms.length > 0 ? ms[0] : null
    }
    screen: {
        if (!mon) return Quickshell.screens[0]
        for (var i = 0; i < Quickshell.screens.length; i++)
            if (Quickshell.screens[i].name === mon.name) return Quickshell.screens[i]
        return Quickshell.screens[0]
    }

    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: overview.active ? WlrLayer.Overlay : WlrLayer.Background
    WlrLayershell.namespace: "mission-control"
    // Клавиатура: Exclusive только на миг, чтобы забрать фокус, дальше
    // OnDemand (как у PowerPanel). Пока слой держит Exclusive, Hyprland не
    // может отдать фокус ни одному окну: смена стола свайпом не меняла
    // активное окно, клик по карточке игнорировался, а при закрытии Hyprland
    // возвращал фокус старому окну — и уводил на его стол. С OnDemand смена
    // стола фокусирует окно нового стола, а мы сразу забираем клавиатуру
    // обратно (grabKeyboard), так что Esc и стрелки продолжают работать.
    property int kbMode: WlrKeyboardFocus.None
    WlrLayershell.keyboardFocus: kbMode
    function grabKeyboard() {
        kbMode = WlrKeyboardFocus.Exclusive
        kbRelease.restart()
    }
    Timer {
        id: kbRelease
        interval: 100
        onTriggered: if (overview.shown) overview.kbMode = WlrKeyboardFocus.OnDemand
    }

    // ---- Геометрия --------------------------------------------------------
    readonly property real winRounding: 16      // decoration.lua rounding
    readonly property real cardRounding: 14
    readonly property real stripTop: 28
    readonly property real thumbH: Math.max(90, Math.min(176, height * 0.11))
    // До первого configure размер слоя нулевой — без защиты всё уехало бы в Infinity.
    readonly property real thumbAspect: width > 0 && height > 0 ? width / height : 1.6
    readonly property real thumbSpacing: 72
    readonly property real labelH: 36
    // Разделитель между обычными столами и спецстолом (SUPER+S).
    readonly property real sepW: 1
    // Если столов много, миниатюры сжимаются, чтобы полоса влезла в экран.
    property bool stripGeometryLocked: false
    property real lockedThumbW: 0
    property real lockedStripX: 0
    property bool lockedTrailingVisible: false
    readonly property bool trailingSlotVisible: stripGeometryLocked ? lockedTrailingVisible : canCreateTrailing
    readonly property real thumbW: {
        if (stripGeometryLocked) return lockedThumbW
        var n = workspaceList.length + (trailingSlotVisible ? 1 : 0) + 1
        // Плиток n, плюс разделитель: промежутков между детьми полосы n + 1.
        var fit = (width - 160 - thumbSpacing * n - sepW) / n
        return Math.max(60, Math.min(thumbH * thumbAspect, fit))
    }
    readonly property real thumbHEff: thumbW / thumbAspect
    readonly property real areaTop: stripTop + thumbHEff + labelH + 36
    // По вертикали зазор больше: под карточкой висят иконка приложения
    // (наполовину за краем) и подпись при наведении.
    readonly property real gapX: 40
    readonly property real gapY: 64
    readonly property var area: ({
        x: 72,
        y: areaTop,
        w: Math.max(100, width - 144),
        h: Math.max(100, height - areaTop - 72)
    })

    // ---- Данные Hyprland ---------------------------------------------------
    readonly property int wsId: {
        if (mon && mon.activeWorkspace) return mon.activeWorkspace.id
        return Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1
    }

    WorkspaceState {
        id: workspaceState
        workspaces: Hyprland.workspaces.values
        toplevels: Hyprland.toplevels.values
        monitorName: overview.mon ? overview.mon.name : ""
        activeId: overview.wsId
        ready: overview.hyprReady
    }

    readonly property var workspaceList: {
        var out = []
        for (var i = 0; i < workspaceState.ids.length; i++) {
            var id = workspaceState.ids[i]
            out.push({ id: id, workspace: workspaceState.workspaceById(id) })
        }
        return out
    }

    readonly property bool canCreateTrailing: {
        if (!workspaceState.loaded || !hyprReady || workspaceList.length === 0) return false
        for (var i = 0; i < workspaceList.length; i++)
            if (workspaceState.windowCount(workspaceList[i].id) === 0) return false
        return workspaceState.nextId() > 0
    }

    function gapWorkspaceAfter(index) {
        if (index < -1 || index + 1 >= workspaceList.length) return -1
        var id = index === -1 ? 1 : workspaceList[index].id + 1
        var end = workspaceList[index + 1].id
        while (id < end) {
            var w = workspaceState.workspaceById(id)
            if (!w || !w.monitor || !mon || w.monitor.name === mon.name) return id
            id++
        }
        return -1
    }

    function insertWorkspace(index) {
        if (!shown || stripGeometryLocked) return
        var id = gapWorkspaceAfter(index)
        if (id > 0) workspaceState.remember(id)
    }

    property int pendingRemoval: -1
    property int removalTarget: -1
    function canRemoveWorkspace(id) {
        return hyprReady && workspaceState.loaded && workspaceList.length > 1 && workspaceState.windowCount(id) === 0
            && pendingRemoval === -1 && !stripGeometryLocked && shown && progress === 1
    }

    function cancelRemoval() {
        removalTimeout.stop()
        pendingRemoval = -1
        removalTarget = -1
    }

    function removeWorkspace(id) {
        if (!canRemoveWorkspace(id)) return
        if (id !== wsId) { workspaceState.remove(id); return }
        var nearest = -1, distance = Infinity
        for (var i = 0; i < workspaceList.length; i++) {
            var other = workspaceList[i].id
            if (other === id) continue
            var d = Math.abs(other - id)
            if (d < distance) { distance = d; nearest = other }
        }
        if (nearest < 0) return
        pendingRemoval = id
        removalTarget = nearest
        removalTimeout.restart()
        goWorkspace(nearest)
    }

    function finishRemoval() {
        if (pendingRemoval < 0 || wsId !== removalTarget) return
        workspaceState.remove(pendingRemoval)
        cancelRemoval()
    }
    Timer { id: removalTimeout; interval: 1000; onTriggered: overview.cancelRemoval() }
    readonly property bool removalOccupied: pendingRemoval > 0 && workspaceState.windowCount(pendingRemoval) > 0
    onRemovalOccupiedChanged: if (removalOccupied) cancelRemoval()

    // Спецстол — безымянный special-стол Hyprland, тот, что открывается по
    // SUPER+S (binds.lua: toggle_special("")). В актуальном IPC его адрес
    // "special:special". Пока на нём нет окон и он закрыт, Hyprland его не
    // создаёт, поэтому specialWs бывает null — плитка тогда просто пустая.
    readonly property int specialId: -99  // локальный маркер цели drag/drop
    readonly property string specialName: "special:special"
    readonly property string specialGlyph: "󰌨"
    readonly property var specialWs: {
        var vals = Hyprland.workspaces.values
        for (var i = 0; i < vals.length; i++)
            if (vals[i] && vals[i].name === specialName) return vals[i]
        return null
    }

    // Открыт ли спецстол на этом мониторе. Quickshell этого не отдаёт
    // (lastIpcObject монитора обновляется только refreshMonitors, а его звать
    // нельзя, см. ниже), поэтому: при открытии обзора — hyprctl, дальше —
    // событие activespecial.
    property bool specialOpen: false
    Process {
        id: specialProbe
        command: ["hyprctl", "-j", "monitors"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                try {
                    var ms = JSON.parse(data)
                    for (var i = 0; i < ms.length; i++) {
                        if (overview.mon && ms[i].name !== overview.mon.name) continue
                        var sw = ms[i].specialWorkspace
                        overview.specialOpen = !!(sw && sw.name === overview.specialName)
                        return
                    }
                } catch (e) {}
            }
        }
    }

    function openSpecial() {
        if (!specialOpen) Hyprland.dispatch('hl.dsp.workspace.toggle_special("")')
        root.overviewOpen = false
    }

    // Окно попадает в обзор, если оно на столе id этого монитора, Hyprland
    // уже прислал его геометрию (без неё карточка сначала встала бы в центр,
    // а потом прыгнула), оно замаплено, не нулевого размера (служебные
    // xwayland-окна бывают 0x0) и не спрятано во вкладках группы.
    function belongs(t, id) {
        if (!t || !t.workspace) return false
        if (id === specialId ? t.workspace.name !== specialName : t.workspace.id !== id) return false
        if (mon && t.monitor && t.monitor.name !== mon.name) return false
        var ipc = t.lastIpcObject
        if (!ipc || !ipc.at || !ipc.size) return false
        if (ipc.mapped === false || ipc.hidden === true) return false
        if (ipc.size[0] < 2 || ipc.size[1] < 2) return false
        return true
    }

    // Настоящий прямоугольник окна в координатах этого слоя.
    function realRect(t) {
        var ipc = t ? t.lastIpcObject : null
        if (ipc && ipc.at && ipc.size && ipc.size[0] > 0 && ipc.size[1] > 0) {
            var mx = mon ? mon.x : 0
            var my = mon ? mon.y : 0
            return { x: ipc.at[0] - mx, y: ipc.at[1] - my, w: ipc.size[0], h: ipc.size[1] }
        }
        return { x: width * 0.3, y: height * 0.3, w: width * 0.4, h: height * 0.4 }
    }

    function appIdOf(t) {
        if (!t) return ""
        if (t.wayland && t.wayland.appId) return t.wayland.appId
        var ipc = t.lastIpcObject
        return ipc && ipc.class ? ipc.class : ""
    }

    // heuristicLookup не реактивен, а DesktopEntries сканирует .desktop-файлы
    // асинхронно: без чтения applications первая же оценка (до конца
    // скана) навсегда осталась бы без иконки.
    function entryFor(t) {
        var id = appIdOf(t)
        return id && DesktopEntries.applications.values.length >= 0 ? DesktopEntries.heuristicLookup(id) : null
    }

    function iconFor(t) {
        var entry = entryFor(t)
        var name = entry && entry.icon ? entry.icon : appIdOf(t)
        var p = name ? Quickshell.iconPath(name, true) : ""
        return p || Quickshell.iconPath("application-x-executable", true) || ""
    }

    function nameFor(t) {
        var entry = entryFor(t)
        return entry && entry.name ? entry.name : appIdOf(t)
    }

    // Уникальные приложения стола в порядке окон.
    function appsOn(ws) {
        var seen = {}, out = []
        var vals = ws ? ws.toplevels.values : []
        for (var i = 0; i < vals.length; i++) {
            if (!belongs(vals[i], ws.name === specialName ? specialId : ws.id)) continue
            var id = appIdOf(vals[i])
            if (seen[id]) continue
            seen[id] = true
            out.push(vals[i])
        }
        return out
    }

    // Раскладка в стиле Exposé: окна делятся на ряды в порядке их положения
    // на экране (сверху вниз, слева направо), у всех один общий масштаб —
    // так сохраняется соотношение размеров. Перебираются все числа рядов,
    // выигрывает то, где карточки получаются крупнее.
    function arrange(items, a, gx, gy, maxScale) {
        var n = items.length
        var out = { map: {}, order: [] }
        if (n === 0) return out

        var byY = items.slice().sort(function(p, q) {
            return (p.r.y + p.r.h / 2) - (q.r.y + q.r.h / 2) || p.r.x - q.r.x
        })
        var byX = function(p, q) { return p.r.x - q.r.x || p.r.y - q.r.y }

        var best = null
        for (var rows = 1; rows <= n; rows++) {
            var per = Math.ceil(n / rows)
            var groups = []
            for (var i = 0; i < n; i += per)
                groups.push(byY.slice(i, i + per).sort(byX))

            var s = maxScale
            var sumMaxH = 0
            for (var g = 0; g < groups.length; g++) {
                var sumW = 0, maxH = 0
                for (var k = 0; k < groups[g].length; k++) {
                    sumW += groups[g][k].r.w
                    maxH = Math.max(maxH, groups[g][k].r.h)
                }
                s = Math.min(s, (a.w - gx * (groups[g].length - 1)) / sumW)
                sumMaxH += maxH
            }
            s = Math.min(s, (a.h - gy * (groups.length - 1)) / sumMaxH)
            if (!best || s > best.s + 1e-4) best = { s: s, groups: groups }
        }

        var sc = Math.max(0.01, best.s)
        var totalH = gy * (best.groups.length - 1)
        for (var g2 = 0; g2 < best.groups.length; g2++) {
            var mh = 0
            for (var k2 = 0; k2 < best.groups[g2].length; k2++) mh = Math.max(mh, best.groups[g2][k2].r.h)
            totalH += mh * sc
        }
        var y = a.y + (a.h - totalH) / 2
        for (var g3 = 0; g3 < best.groups.length; g3++) {
            var row = best.groups[g3]
            var rowH = 0, rowW = gx * (row.length - 1)
            for (var k3 = 0; k3 < row.length; k3++) {
                rowH = Math.max(rowH, row[k3].r.h * sc)
                rowW += row[k3].r.w * sc
            }
            var x = a.x + (a.w - rowW) / 2
            for (var k4 = 0; k4 < row.length; k4++) {
                var it = row[k4]
                var cw = it.r.w * sc, ch = it.r.h * sc
                out.map[it.address] = { x: x, y: y + (rowH - ch) / 2, w: cw, h: ch }
                out.order.push(it.address)
                x += cw + gx
            }
            y += rowH + gy
        }
        return out
    }

    // Пересчитывается сам: binding читает Hyprland.toplevels, workspace и
    // lastIpcObject каждого окна, поэтому новое/закрытое/переехавшее окно
    // сразу перестраивает раскладку.
    readonly property var layout: {
        var items = []
        var vals = Hyprland.toplevels.values
        for (var i = 0; i < vals.length; i++) {
            var t = vals[i]
            if (belongs(t, wsId)) items.push({ address: t.address, r: realRect(t) })
        }
        return arrange(items, area, gapX, gapY, 0.8)
    }
    // Закрытое окно не должно оставаться выбранным: Enter по нему закрыл бы обзор.
    // Окно, которое тащат, могло закрыться или уехать с этого стола (свайп,
    // цифра на клавиатуре) — тогда перетаскивание отменяется.
    onLayoutChanged: {
        if (selected && !layout.map[selected]) selected = ""
        if (dragAddr && !layout.map[dragAddr]) cancelDrag()
    }

    // ---- Выбор: клавиатура и мышь ------------------------------------------
    property string selected: ""

    // Tab ходит по порядку чтения, стрелки — к ближайшей карточке в
    // направлении стрелки (по центрам, со штрафом за увод вбок).
    function step(dir) {
        var order = layout.order
        if (order.length === 0) return
        var i = order.indexOf(selected)
        if (i < 0) i = dir > 0 ? -1 : 0
        selected = order[(i + dir + order.length) % order.length]
    }

    function moveSpatial(dx, dy) {
        var order = layout.order
        if (order.length === 0) return
        var cur = layout.map[selected]
        if (!cur) { selected = order[0]; return }
        var cx = cur.x + cur.w / 2, cy = cur.y + cur.h / 2
        var best = "", bestD = Infinity
        for (var i = 0; i < order.length; i++) {
            if (order[i] === selected) continue
            var r = layout.map[order[i]]
            var ox = r.x + r.w / 2 - cx, oy = r.y + r.h / 2 - cy
            var along = ox * dx + oy * dy
            if (along <= 1) continue
            var d = along + 2 * Math.abs(ox * dy + oy * dx)
            if (d < bestD) { bestD = d; best = order[i] }
        }
        if (best) selected = best
    }

    // Выделение мышью — только после настоящего движения курсора (больше
    // 6 px от точки, где он был при открытии) и только когда карточки
    // встали. Иначе Qt шлёт hover, когда карточка сама проезжает под
    // неподвижным курсором, и выделяется случайное окно.
    property var pointerOrigin: null
    property bool pointerMoved: false
    function notePointer(item, mx, my, address) {
        if (progress < 1) return
        var p = item.mapToItem(null, mx, my)
        if (!pointerMoved) {
            if (!pointerOrigin) { pointerOrigin = { x: p.x, y: p.y }; return }
            if (Math.abs(p.x - pointerOrigin.x) + Math.abs(p.y - pointerOrigin.y) < 6) return
            pointerMoved = true
        }
        if (address !== null) selected = address
    }

    // ---- Действия ----------------------------------------------------------
    function addrArg(address) {
        var a = String(address)
        return "address:" + (a.indexOf("0x") === 0 ? a : "0x" + a)
    }

    // Фокус окну просим только после того, как слой отпустил клавиатуру
    // (beginClose ставит None): запрос, пришедший раньше, Hyprland бы
    // проигнорировал. 40 мс — с запасом на коммит поверхности; фон в это
    // время ещё непрозрачен, так что промежуточная смена фокуса не видна.
    property string focusAfterClose: ""
    function activate(t) {
        focusAfterClose = t ? addrArg(t.address) : ""
        root.overviewOpen = false
        if (focusAfterClose) focusDispatch.restart()
    }
    Timer {
        id: focusDispatch
        interval: 40
        onTriggered: {
            if (overview.focusAfterClose)
                Hyprland.dispatch('hl.dsp.focus({ window = "' + overview.focusAfterClose + '" })')
            overview.focusAfterClose = ""
        }
    }

    // SUPER+Q в открытом обзоре приходит сюда (binds.lua → IPC closeSelected):
    // активным в Hyprland всё это время остаётся окно, которое было в фокусе
    // до открытия, и обычный window.close() закрыл бы его, а не выбранное.
    // Ничего не выбрано — ничего не закрываем. Обзор уже закрывается (слой
    // ещё доигрывает анимацию) — обычное закрытие активного окна.
    // Карточка закрытого окна гаснет, остальные доезжают на новые места.
    function closeSelected() {
        if (!shown) {
            Hyprland.dispatch("hl.dsp.window.close()")
            return
        }
        var t = toplevelBy(selected)
        if (t && !dragAddr)
            Hyprland.dispatch('hl.dsp.window.close({ window = "' + addrArg(t.address) + '" })')
    }

    function goWorkspace(id) {
        workspaceState.remember(id)
        if (id !== wsId) Hyprland.dispatch("hl.dsp.focus({ workspace = " + id + " })")
    }

    // Направление последней смены стола: карточки нового стола въезжают с
    // той стороны, куда идёт переключение, старые уезжают в противоположную.
    //
    // Это тот же слайд, что у самого Hyprland (animations.lua: workspaces,
    // style slide, speed 4 = 400 мс, easeOutCubic 0.33,1,0.68,1 — это ровно
    // Easing.OutCubic): сдвиг на всю ширину экрана и без затухания, старый
    // стол целиком уезжает за край, новый въезжает вплотную за ним.
    readonly property int switchMs: 400
    readonly property int switchFadeMs: 300
    readonly property real switchShift: width

    // Направление смены стола в момент, когда карточка узнала, что её стол
    // сменился. Пересчёт раскладки и onWsIdChanged срабатывают от одного
    // сигнала в неопределённом порядке, поэтому сначала сравниваем wsId с
    // prevWs (раскладка уже новая, обработчик ещё не прошёл), потом флаг.
    // 0 — это не смена стола.
    function switchDirNow() {
        if (prevWs > 0 && wsId > 0 && wsId !== prevWs) return wsId > prevWs ? 1 : -1
        return switching ? switchDir : 0
    }
    property int prevWs: -1
    property int switchDir: 1
    property bool switching: false
    onWsIdChanged: {
        if (pendingRemoval >= 0) {
            if (wsId === removalTarget) Qt.callLater(finishRemoval)
            else cancelRemoval()
        }
        if (prevWs > 0 && wsId > 0 && wsId !== prevWs) {
            switchDir = wsId > prevWs ? 1 : -1
            switching = true
            switchingReset.restart()
        }
        prevWs = wsId
        // Hyprland при смене стола отдал фокус окну нового стола — забираем
        // клавиатуру обратно, история фокуса при этом уже правильная.
        if (shown) grabKeyboard()
    }
    Timer { id: switchingReset; interval: 120; onTriggered: overview.switching = false }

    function firstFreeWorkspace() { return workspaceState.nextId() }

    function createWorkspace() {
        if (!canCreateTrailing || stripGeometryLocked) return
        var id = firstFreeWorkspace()
        if (id > 0) workspaceState.remember(id)
    }

    function toplevelBy(address) {
        if (!address) return null
        var vals = Hyprland.toplevels.values
        for (var i = 0; i < vals.length; i++) if (vals[i].address === address) return vals[i]
        return null
    }

    function lerp(a, b, p) { return a + (b - a) * p }

    // ---- Перетаскивание окна на другой стол --------------------------------
    // dragAddr — окно, которое сейчас в руке; dropWs — плитка под курсором:
    // id существующего или вставляемого стола, 0 — крайний «+»,
    // specialId — спецстол, -1 — мимо
    // (свой стол тоже мимо).
    // landingWs — стол, в который карточка улетает после отпускания: его
    // плитка держит подсветку, пока карточка не долетит.
    property string dragAddr: ""
    property int dropWs: -1
    property int landingWs: -1

    function lockStripGeometry() {
        if (stripGeometryLocked) return
        lockedThumbW = thumbW
        lockedStripX = strip.x
        lockedTrailingVisible = canCreateTrailing
        stripGeometryLocked = true
    }
    function releaseStripGeometry() {
        if (!dragAddr && landingWs === -1) stripGeometryLocked = false
    }
    onDragAddrChanged: releaseStripGeometry()
    onLandingWsChanged: releaseStripGeometry()

    function cancelDrag() {
        dragAddr = ""
        dropWs = -1
    }

    // Попадание считается по курсору, а не по карточке, и арифметикой по
    // сетке полосы: пока кнопка зажата, мышь захвачена карточкой, и hover
    // плиток не обновляется. Зона «+» в пропуске имеет приоритет над
    // краями соседних плиток. Остальные зазоры делятся пополам.
    // Спецстол стоит за разделителем, его плитка проверяется отдельно
    // и возвращает specialId.
    function dropTargetAt(px, py) {
        if (py < strip.y - 16 || py > strip.y + thumbHEff + labelH + 16) return -1
        var sx = px - strip.x - specialTile.x
        if (sx >= -thumbSpacing / 2 && sx < thumbW + thumbSpacing / 2) return specialId
        var n = workspaceList.length
        var pitch = thumbW + thumbSpacing
        var x = px - strip.x
        if (py >= strip.y && py < strip.y + thumbHEff && x >= -thumbSpacing) {
            var gapIndex = Math.floor(x / pitch)
            if (x - gapIndex * pitch >= thumbW) {
                var gapId = gapWorkspaceAfter(gapIndex)
                if (gapId > 0 && gapId !== wsId) return gapId
            }
        }
        var rel = x + thumbSpacing / 2
        if (rel < 0 || rel >= pitch * (n + (trailingSlotVisible ? 1 : 0))) return -1
        var i = Math.floor(rel / pitch)
        if (i === n) return canCreateTrailing ? 0 : -1
        return workspaceList[i].id === wsId ? -1 : workspaceList[i].id
    }

    function hasWorkspace(id) {
        for (var i = 0; i < workspaceList.length; i++) if (workspaceList[i].id === id) return true
        return false
    }

    // Центр плитки стола id. Стола, которого ещё нет (бросили на «+», а
    // Hyprland не успел его создать), — центр плитки «+»: когда стол
    // появится, точка сама переедет на его плитку.
    function tileCenter(id) {
        if (id === specialId)
            return { x: strip.x + specialTile.x + thumbW / 2, y: strip.y + thumbHEff / 2 }
        var n = workspaceList.length, i = n
        for (var j = 0; j < n; j++) if (workspaceList[j].id === id) { i = j; break }
        return { x: strip.x + i * (thumbW + thumbSpacing) + thumbW / 2, y: strip.y + thumbHEff / 2 }
    }

    // Перенос без перехода (follow = false): обзор остаётся на этом столе.
    function moveToWorkspace(address, id) {
        var w = id === specialId ? '"special"' : id
        Hyprland.dispatch('hl.dsp.window.move({ workspace = ' + w + ', follow = false, window = "' + addrArg(address) + '" })')
    }

    // ---- Открытие / закрытие ----------------------------------------------
    // Одна кривая на обе стороны — easeOut темы (0.25, 0.75, 0.25, 1), та же,
    // что у смены обоев и unlock-reveal. Длительность пропорциональна
    // оставшемуся пути, поэтому повторное нажатие посреди анимации
    // разворачивает её с текущего места, а не перезапускает.
    //
    // Анимацию двигает не NumberAnimation, а свой счётчик кадров. Qt берёт
    // время анимации по часам в момент тика, а тики приходят не точно в такт
    // кадрам экрана: на открытие выходило 4-7 кадров с двойным шагом
    // (17-25 мс пути за один кадр) и пара повторов — глаз читает это как
    // «60 fps» при честных 120 кадрах на экране. Здесь каждый кадр двигает
    // анимацию ровно на один интервал обновления экрана (frameMs, медиана по
    // реальным frameSwapped, поэтому и 60 Гц после SUPER+H считается верно),
    // а настоящий пропуск кадра догоняется целым числом интервалов.
    property real animFrom: 0
    property real animTo: 0
    property real animDur: 1
    property real animT: 0
    property real animLast: 0

    function ease(x) {
        // cubic-bezier(0.25, 0.75, 0.25, 1): x(t) решается бисекцией.
        // Концы точные: бисекция дала бы 0.9999999, и закрытие застряло бы на
        // progress = 1e-7 — невидимый слой поверх всего экрана.
        if (x <= 0) return 0
        if (x >= 1) return 1
        var lo = 0, hi = 1, t = x
        for (var i = 0; i < 24; i++) {
            t = (lo + hi) / 2
            var bx = 0.75 * (1 - t) * (1 - t) * t + 0.75 * (1 - t) * t * t + t * t * t
            if (bx < x) lo = t
            else hi = t
        }
        return 2.25 * (1 - t) * (1 - t) * t + 3 * (1 - t) * t * t + t * t * t
    }

    property bool animating: false

    // Один шаг анимации на один показанный кадр. Пропущенный кадр (интервал
    // больше 1.5 обычного) догоняется целым числом интервалов, чтобы
    // анимация не замедлялась.
    function advance(now) {
        var steps = animLast > 0
            ? Math.max(1, Math.min(4, Math.round((now - animLast) / frameMs)))
            : 1
        animLast = now
        animT += steps * frameMs
        var f = Math.min(1, animT / animDur)
        if (f >= 1) {
            progress = animTo
            animating = false
        } else {
            progress = animFrom + (animTo - animFrom) * ease(f)
        }
    }

    // Страховка: если кадры почему-то перестали приходить (слой не
    // перерисовывается), анимация всё равно доходит до конца по таймеру —
    // слой, застрявший на экране, перекрыл бы весь рабочий стол.
    Timer {
        interval: 50
        repeat: true
        running: overview.animating
        onTriggered: {
            var now = Date.now()
            if (now - overview.animLast > 45) overview.advance(now)
        }
    }

    function runProgress() {
        animFrom = progress
        animTo = shown ? 1 : 0
        animDur = Math.max(1, (shown ? 420 : 340) * Math.abs(animTo - animFrom))
        animT = 0
        animLast = 0
        animating = animFrom !== animTo
        // Первый шаг сразу: он вызывает перерисовку, а дальше анимацию
        // двигают сигналы frameSwapped.
        if (animating) advance(Date.now())
    }

    // Интервал обновления экрана по последним интервалам между кадрами,
    // без простоев и пропусков.
    property real frameMs: 1000 / 120
    property real lastSwap: 0
    property var swapDeltas: []
    Connections {
        target: backdrop.Window.window
        function onFrameSwapped() {
            var now = Date.now()
            var d = now - overview.lastSwap
            overview.lastSwap = now
            if (overview.animating) overview.advance(now)
            if (d < 4 || d > 40) return
            var arr = overview.swapDeltas.concat([d]).slice(-16)
            overview.swapDeltas = arr
            if (arr.length >= 3) {
                // Date.now() целочисленный: медиана 120 Гц — это 8, а не 8.33.
                // Среднее по интервалам около медианы даёт точное значение.
                var sorted = arr.slice().sort(function(p, q) { return p - q })
                var med = sorted[sorted.length >> 1], sum = 0, n = 0
                for (var i = 0; i < arr.length; i++)
                    if (arr[i] > med * 0.6 && arr[i] < med * 1.5) { sum += arr[i]; n++ }
                overview.frameMs = n > 0 ? sum / n : med
            }
        }
    }

    // Первый кадр свежего слоя приходит через ~60 мс после map, а первый
    // кадр, где впервые видны размытый фон, тени и миниатюры, рисуется
    // ~45 мс вместо 8 (компиляция шейдеров, буферы MultiEffect и захватов).
    // Если в этот момент уже идёт анимация, её часы этот кадр «проглатывают»
    // и движение дёргается на старте — ровно там, где глаз внимательнее всего.
    //
    // Поэтому при открытии с нуля progress держится на 0 (карточки лежат
    // ровно поверх настоящих окон, этого не видно), а всё тяжёлое рисуется
    // с прозрачностью warmup — достаточной, чтобы Qt его отрисовал, и
    // невидимой глазу. Анимация стартует после трёх настоящих кадров на
    // экране (frameSwapped), когда дорогой кадр уже позади. Таймер —
    // страховка: невидимый слой с эксклюзивным фокусом клавиатуры не должен
    // зависнуть никогда.
    property bool pendingStart: false
    readonly property real warmup: pendingStart ? 0.004 : 0
    property int startSwaps: 0
    onPendingStartChanged: startSwaps = 0
    Connections {
        target: backdrop.Window.window
        function onFrameSwapped() {
            if (!overview.pendingStart) return
            if (++overview.startSwaps >= 3) {
                overview.pendingStart = false
                overview.runProgress()
            }
        }
    }
    // Во время прогрева каждый кадр меняет невидимый пиксель: слой
    // коммитит новый буфер на каждом vblank, и Hyprland, который без
    // повреждений не перерисовывает, входит в ритм 120 Гц до начала движения.
    // Без этого первый кадр анимации после простоя пропускал vblank: второй
    // кадр движения повторялся, третий делал двойной шаг (видно на записи
    // экрана с 120 fps).
    property int warmTick: 0
    FrameAnimation {
        running: overview.pendingStart
        onTriggered: overview.warmTick++
    }
    Rectangle {
        width: 1
        height: 1
        color: "#ffffff"
        visible: overview.pendingStart
        opacity: overview.warmTick % 2 ? 0.004 : 0.005
    }
    Timer {
        interval: 300
        running: overview.pendingStart
        onTriggered: {
            overview.pendingStart = false
            overview.runProgress()
        }
    }

    function beginOpen() {
        var fresh = progress === 0 && !animating
        // Монитор выбирается до того, как слой станет видимым (shown),
        // иначе первая поверхность создалась бы на другом экране.
        if (fresh) monPinned = pickMonitor()
        selected = ""
        pointerOrigin = null
        pointerMoved = false
        cancelDrag()
        landingWs = -1
        prevWs = wsId
        refreshGeometry()
        specialProbe.running = true
        wallFile.reload()
        grabKeyboard()
        shown = true
        if (fresh) pendingStart = true
        else runProgress()
    }

    function beginClose() {
        cancelRemoval()
        kbRelease.stop()
        kbMode = WlrKeyboardFocus.None
        shown = false
        pendingStart = false
        cancelDrag()
        runProgress()
    }

    onOpenChanged: open ? beginOpen() : beginClose()
    // Loader асинхронный: если обзор позвали раньше, чем он загрузился
    // (свайп сразу после входа), onOpenChanged для начального значения не
    // придёт — без этого слой не открылся бы вовсе.
    Component.onCompleted: if (open) beginOpen()

    // Quickshell сам ведёт мониторы и столы по событиям Hyprland. Звать
    // refreshMonitors/refreshWorkspaces нельзя: если вызвать их, пока он
    // ещё читает начальное состояние (свайп сразу после входа), focusedMonitor
    // и activeWorkspace остаются пустыми до перезапуска процесса —
    // воспроизведено на quickshell-git 0.3.1. Поэтому обновляется только
    // геометрия окон, и только после того, как начальное состояние пришло.
    readonly property bool hyprReady: Hyprland.monitors.values.length > 0 && Hyprland.focusedMonitor !== null
    onHyprReadyChanged: if (hyprReady && visible) refreshGeometry()
    function refreshGeometry() {
        if (hyprReady) Hyprland.refreshToplevels()
    }

    // lastIpcObject (координаты окон) не обновляется сам — только по
    // refreshToplevels. Освежаем его на каждое событие окна или стола,
    // в том числе пока обзор закрыт: к моменту открытия геометрия уже
    // свежая, и карточки стартуют ровно с окон.
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            var n = event.name
            if (n === "openwindow" || n === "closewindow" || n === "movewindow" || n === "movewindowv2"
                    || n === "changefloatingmode" || n === "fullscreen" || n === "workspace" || n === "workspacev2"
                    || n === "togglegroup" || n === "pin")
                refreshTimer.restart()
            // activespecial>>ИМЯ,МОНИТОР; при закрытии имя пустое.
            if (n === "activespecial") {
                var d = String(event.data), c = d.lastIndexOf(",")
                if (!overview.mon || d.slice(c + 1) === overview.mon.name)
                    overview.specialOpen = d.slice(0, c) === "special:special"
            }
        }
    }
    Timer {
        id: refreshTimer
        interval: 60
        onTriggered: overview.refreshGeometry()
    }

    // Обои для фона и миниатюр: путь лежит в ~/.cache/wal/wal и меняется
    // при каждой смене обоев.
    FileView {
        id: wallFile
        path: root.cachePath + "/wal/wal"
        watchChanges: true
        onFileChanged: reload()
    }
    readonly property string wallPath: {
        var p = (wallFile.text() || "").trim()
        return p ? "file://" + p : ""
    }

    // ---- Фон ---------------------------------------------------------------
    // При открытии размытые обои непрозрачны уже к 45% пути: настоящие окна
    // под ними пропадают раньше, чем карточки успевают от них отъехать. При
    // закрытии наоборот — фон держится, пока карточки не сядут на места
    // (последние 15%), и только потом растворяется: сначала посадка, потом
    // проявление, без двоения.
    Item {
        id: backdrop
        anchors.fill: parent
        opacity: Math.max(overview.warmup, Math.min(1, overview.progress / (overview.shown ? 0.45 : 0.15)))

        Rectangle { anchors.fill: parent; color: "#000000" }
        Image {
            id: wallImg
            anchors.fill: parent
            source: overview.wallPath
            sourceSize.width: 1280
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: false
        }
        MultiEffect {
            anchors.fill: parent
            source: wallImg
            visible: wallImg.status === Image.Ready
            blurEnabled: true
            blur: 1.0
            blurMax: 64
            saturation: 0.15
        }
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(root.glassTint.r, root.glassTint.g, root.glassTint.b, 0.42)
        }

        // Клик в пустоту закрывает обзор, как в macOS.
        MouseArea {
            id: bgMa
            anchors.fill: parent
            hoverEnabled: true
            onPositionChanged: function(mouse) { overview.notePointer(bgMa, mouse.x, mouse.y, null) }
            onClicked: root.overviewOpen = false
        }
    }

    // ---- Клавиатура --------------------------------------------------------
    Item {
        anchors.fill: parent
        focus: overview.shown
        Keys.onPressed: function(event) {
            var k = event.key
            if (k === Qt.Key_Escape) {
                // Esc посреди перетаскивания отменяет только его, как в macOS.
                if (overview.dragAddr) overview.cancelDrag()
                else root.overviewOpen = false
            } else if (overview.dragAddr) {
                // Пока окно в руке, клавиатура не переключает и не выбирает.
            } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
                var t = overview.toplevelBy(overview.selected)
                if (t) overview.activate(t)
                else root.overviewOpen = false
            } else if (k === Qt.Key_Tab) {
                overview.step(1)
            } else if (k === Qt.Key_Backtab) {
                overview.step(-1)
            } else if (k === Qt.Key_Right) {
                overview.moveSpatial(1, 0)
            } else if (k === Qt.Key_Left) {
                overview.moveSpatial(-1, 0)
            } else if (k === Qt.Key_Down) {
                overview.moveSpatial(0, 1)
            } else if (k === Qt.Key_Up) {
                overview.moveSpatial(0, -1)
            } else if (k >= Qt.Key_1 && k <= Qt.Key_9) {
                overview.goWorkspace(k - Qt.Key_0)
                overview.selected = ""
            } else if (k === Qt.Key_0) {
                overview.goWorkspace(10)
                overview.selected = ""
            } else if (k === Qt.Key_S) {
                overview.openSpecial()
            } else {
                return
            }
            event.accepted = true
        }
    }

    // ---- Карточки окон -----------------------------------------------------
    // Repeater идёт по всем окнам Hyprland, а не по отфильтрованному массиву:
    // делегат (и его захват экрана) живёт, пока живо окно, и не пересоздаётся
    // при каждом пересчёте раскладки — иначе превью мигали бы.
    //
    // Карточка всегда имеет размер своего места в сетке, а полёт из настоящего
    // окна — это x/y плюс scale. Анимировать width/height нельзя: каждая
    // ClippingRectangle рендерится через offscreen-текстуру своего размера, и
    // на каждом кадре она пересоздавалась бы для каждого окна.
    Repeater {
        model: Hyprland.toplevels

        delegate: Item {
            id: card
            required property var modelData
            readonly property var t: modelData
            readonly property var slot: overview.layout.map[t.address]
            readonly property bool shown: slot !== undefined
            // Последняя позиция в сетке нужна карточке, которая уходит со
            // сцены при смене стола: она уезжает и гаснет от своего места.
            property var lastSlot: null
            readonly property var real: overview.realRect(t)
            readonly property var target: slot || lastSlot || real
            readonly property real p: overview.progress
            // Масштаб, при котором карточка совпадает с настоящим окном.
            readonly property real k0: real.w / Math.max(1, target.w)
            readonly property bool settled: overview.shown && overview.progress >= 1
            readonly property bool hot: shown && settled && phase === "" && overview.selected === t.address

            // Смена стола внутри обзора: слайд на ширину экрана в сторону
            // переключения. Пока карточка едет (sliding), она непрозрачна и
            // держит свой кадр, даже если окно уже не на этом столе.
            // Быстрый свайп назад подхватывает уезжающую карточку с того
            // места, где она сейчас, а не возвращает её из-за края.
            property real shift: 0
            property bool sliding: false
            onShownChanged: {
                shiftAnim.stop()
                if (shown && phase === "") dropAlpha = 1
                if (!shown && dropWait.running) { dropWait.stop(); finishDrop() }
                var dir = overview.switchDirNow()
                if (!settled || dir === 0) { shift = 0; sliding = false; return }
                var w = overview.switchShift
                shiftAnim.from = !shown ? shift : sliding && shift * dir > 0 ? shift : w * dir
                shiftAnim.to = shown ? 0 : -w * dir
                sliding = true
                shiftAnim.start()
            }
            NumberAnimation { id: shiftAnim; target: card; property: "shift"; duration: overview.switchMs; easing.type: Easing.OutCubic
                onFinished: card.sliding = false }

            // Перестановка в открытом обзоре (окно закрылось, уехало на
            // другой стол, появилось новое): карточка не прыгает на новое
            // место, а доезжает до него. FLIP — смещение и масштаб от старого
            // места к новому, гаснущие до нуля; размер карточки при этом
            // сразу новый, анимируется только scale.
            property real flipX: 0
            property real flipY: 0
            property real flipK: 1
            property real flip: 0
            NumberAnimation { id: flipAnim; target: card; property: "flip"; from: 1; to: 0; duration: 300; easing.type: Easing.OutCubic }
            onSlotChanged: {
                if (slot && lastSlot && settled && phase === "" && presence === 1 && !overview.switching) {
                    var vx = lastSlot.x + flipX * flip
                    var vy = lastSlot.y + flipY * flip
                    var vw = lastSlot.w * overview.lerp(1, flipK, flip)
                    if (Math.abs(vx - slot.x) + Math.abs(vy - slot.y) + Math.abs(vw - slot.w) > 0.5) {
                        flipX = vx - slot.x
                        flipY = vy - slot.y
                        flipK = vw / Math.max(1, slot.w)
                        flipAnim.restart()
                    }
                }
                if (slot) lastSlot = slot
            }

            // ---- Перетаскивание ----
            // phase: "" — в сетке, "drag" — в руке, "drop" — летит в плитку
            // стола, "return" — возвращается на место. dm смешивает обычное
            // положение (0) со свободным (1): во все стороны переход плавный,
            // и закрытие обзора посреди возврата тоже не рвёт движение.
            property string phase: ""
            readonly property bool dragOwner: overview.dragAddr === t.address
            property real dm: 0
            property real ptrX: 0           // точка хвата, координаты слоя
            property real ptrY: 0
            property real gx: 0             // точка хвата, доли карточки
            property real gy: 0
            property real fs: 1             // масштаб в руке
            Behavior on fs {
                enabled: card.phase === "drag"
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            // В руке карточка не больше двух плиток; над плиткой — размером
            // с плитку, чтобы было видно, куда она ляжет.
            readonly property real fsWant: {
                var f = overview.dropWs !== -1 ? 0.92 : 1.8
                return Math.min(1, f * overview.thumbW / Math.max(1, width), f * overview.thumbHEff / Math.max(1, height))
            }
            onFsWantChanged: if (phase === "drag") fs = fsWant
            onDragOwnerChanged: if (!dragOwner && phase === "drag") startReturn()

            NumberAnimation { id: dmAnim; target: card; property: "dm"; easing.type: Easing.OutCubic
                onFinished: if (card.phase === "return") card.phase = "" }

            function beginDrag(sx, sy, x, y) {
                overview.lockStripGeometry()
                var l = card.mapFromItem(null, sx, sy)
                gx = Math.max(0, Math.min(1, l.x / Math.max(1, width)))
                gy = Math.max(0, Math.min(1, l.y / Math.max(1, height)))
                ptrX = x
                ptrY = y
                flipAnim.stop()
                flip = 0
                fs = card.scale
                phase = "drag"
                overview.selected = ""
                overview.dragAddr = t.address
                overview.dropWs = overview.dropTargetAt(x, y)
                fs = fsWant
                dmAnim.stop()
                dmAnim.to = 1
                dmAnim.duration = 160
                dmAnim.start()
            }

            function dragTo(x, y) {
                ptrX = x
                ptrY = y
                overview.dropWs = overview.dropTargetAt(x, y)
            }

            function startReturn() {
                phase = "return"
                dmAnim.stop()
                dmAnim.to = 0
                dmAnim.duration = 320
                dmAnim.start()
            }

            function endDrag() {
                var id = overview.dropTargetAt(ptrX, ptrY)
                if (id === -1) { startReturn(); overview.cancelDrag(); return }
                if (id === 0) id = overview.firstFreeWorkspace()
                if (id <= 0 && id !== overview.specialId) { startReturn(); overview.cancelDrag(); return }
                relX = ptrX; relY = ptrY; relGx = gx; relGy = gy; relS = fs
                dropM = 0
                dropId = id
                phase = "drop"
                overview.landingWs = id
                if (id > 0) workspaceState.remember(id)
                overview.cancelDrag()
                overview.moveToWorkspace(t.address, id)
                dmAnim.stop()
                dropAnim.restart()
            }

            // Полёт в плитку: точка хвата съезжает к центру карточки, центр —
            // к центру плитки, карточка сжимается до размера миниатюры окна
            // на плитке и гаснет на второй половине пути.
            property int dropId: -1
            property real relX: 0
            property real relY: 0
            property real relGx: 0
            property real relGy: 0
            property real relS: 1
            property real dropM: 0
            property real dropAlpha: 1
            readonly property var dropPt: phase === "drop" ? overview.tileCenter(dropId) : null
            readonly property real dropS: Math.min(real.w * overview.thumbW / Math.max(1, overview.width),
                                                   overview.thumbW * 0.8) / Math.max(1, width)
            ParallelAnimation {
                id: dropAnim
                NumberAnimation { target: card; property: "dropM"; to: 1; duration: 340; easing.type: Easing.InOutCubic }
                NumberAnimation { target: card; property: "dm"; to: 1; duration: 120; easing.type: Easing.OutCubic }
                SequentialAnimation {
                    PauseAnimation { duration: 140 }
                    NumberAnimation { target: card; property: "dropAlpha"; to: 0; duration: 200; easing.type: Easing.InCubic }
                }
                onFinished: {
                    // Окно ещё числится здесь — ждём событие Hyprland; не
                    // пришло (перенос не удался) — карточка проявится на месте.
                    if (card.shown) dropWait.restart()
                    else card.finishDrop()
                }
            }
            Timer { id: dropWait; interval: 400; onTriggered: card.finishDrop() }
            NumberAnimation { id: alphaAnim; target: card; property: "dropAlpha"; to: 1; duration: 200; easing.type: Easing.OutCubic }

            Component.onDestruction: {
                if (phase === "drop" && overview.landingWs === dropId) overview.landingWs = -1
                if (phase === "drag") overview.cancelDrag()
            }

            function finishDrop() {
                if (overview.landingWs === dropId) overview.landingWs = -1
                dm = 0
                phase = ""
                if (shown) alphaAnim.restart()
            }

            readonly property real freeX: phase === "drop" ? overview.lerp(relX, dropPt.x, dropM) : ptrX
            readonly property real freeY: phase === "drop" ? overview.lerp(relY, dropPt.y, dropM) : ptrY
            readonly property real freeGx: phase === "drop" ? overview.lerp(relGx, 0.5, dropM) : gx
            readonly property real freeGy: phase === "drop" ? overview.lerp(relGy, 0.5, dropM) : gy
            readonly property real freeS: phase === "drop" ? overview.lerp(relS, dropS, dropM) : fs

            // Обычное положение: полёт из настоящего окна в слот (progress),
            // сдвиг при смене стола и FLIP-доводка при перестановке.
            // Закрытие посреди слайда: остаток сдвига гаснет вместе с p, иначе
            // карточка доехала бы до окна позже, чем закончится закрытие.
            readonly property real baseX: overview.lerp(real.x, target.x + flipX * flip, p) + shift * (overview.shown ? 1 : p)
            readonly property real baseY: overview.lerp(real.y, target.y + flipY * flip, p)
            readonly property real baseS: overview.lerp(k0, overview.lerp(1, flipK, flip), p)
            // Итоговый масштаб на экране (по нему считаются тень и радиус).
            readonly property real s: overview.lerp(baseS, freeS, dm)

            x: overview.lerp(baseX, freeX - freeGx * width * freeS, dm)
            y: overview.lerp(baseY, freeY - freeGy * height * freeS, dm)
            width: target.w
            height: target.h
            transformOrigin: Item.TopLeft
            scale: s
            visible: overview.active && opacity > 0
            // presence — есть ли окно на этом столе (с плавным появлением),
            // dropAlpha — гашение в конце полёта в плитку. Окно уезжает с
            // этого стола сразу после отпускания, но карточка гаснет только
            // своим dropAlpha, иначе она пропала бы на полпути.
            property real presence: shown || phase === "drop" ? 1 : 0
            Behavior on presence {
                enabled: card.settled
                NumberAnimation { duration: overview.switching ? overview.switchFadeMs : 200; easing.type: Easing.OutCubic }
            }
            opacity: (sliding && overview.shown ? 1 : presence) * dropAlpha
            z: phase !== "" ? 10 : hot ? 2 : 1

            RectangularShadow {
                anchors.fill: frame
                radius: frame.radius
                // В руке тень глубже: карточка «поднята» над остальными.
                blur: (36 + 12 * card.dm) / card.s
                offset.y: (10 + 6 * card.dm) / card.s
                color: Qt.rgba(0, 0, 0, Math.max(overview.warmup, 0.45 * Math.min(1, card.p * 2)))
            }

            ClippingRectangle {
                id: frame
                anchors.fill: parent
                // Радиус делится на scale, чтобы на экране он плавно шёл от
                // скругления окна Hyprland к скруглению карточки.
                radius: overview.lerp(overview.winRounding, overview.cardRounding, card.p) / card.s
                // Пока нет кадра, карточка прозрачна: в начале открытия под
                // ней ещё видно настоящее окно, и пустая заглушка не мелькает.
                color: shot.hasContent || card.p > 0.5 ? root.glassRaised : "transparent"

                ScreencopyView {
                    id: shot
                    anchors.fill: parent
                    // Захват только пока обзор на экране: буфер окна во весь
                    // размер — это ~15 МБ на окно.
                    captureSource: overview.active && (card.shown || card.sliding) ? card.t.wayland : null
                    live: overview.active && card.shown && card.settled
                    paintCursor: false
                }

                // Заглушка, если захват недоступен.
                IconImage {
                    anchors.centerIn: parent
                    visible: !shot.hasContent
                    opacity: Math.max(overview.warmup, card.p * 2 - 1)
                    implicitSize: Math.min(72, card.height * 0.35)
                    source: overview.iconFor(card.t)
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: frame.radius
                color: "transparent"
                border.width: 1
                border.color: root.hairline
                opacity: card.p
            }
            // Кольцо выделения: снаружи карточки, чтобы не закрывать содержимое.
            Rectangle {
                anchors.fill: parent
                anchors.margins: -4
                radius: frame.radius + 4
                color: "transparent"
                border.width: 3
                border.color: root.accent
                opacity: card.hot ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }

            // Иконка приложения на нижней кромке — видна всегда, чтобы
            // понять, что это за окно, не наводя мышь (как в macOS/GNOME).
            IconImage {
                id: appIcon
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height - implicitSize / 2
                implicitSize: 44
                source: overview.iconFor(card.t)
                opacity: Math.max(overview.warmup, card.p * 2 - 1)
            }

            // Подпись при наведении: заголовок окна под иконкой.
            Rectangle {
                id: caption
                anchors.horizontalCenter: parent.horizontalCenter
                y: appIcon.y + appIcon.implicitSize + 6
                width: Math.min(captionText.implicitWidth + 28, Math.max(card.width, 280))
                height: 28
                radius: 14
                color: root.glassBg
                border.width: 1
                border.color: root.hairline
                opacity: card.hot ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 140 } }

                // Тот же блик верхней кромки, что у панелей.
                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    gradient: Gradient {
                        GradientStop { position: 0.0;  color: Qt.rgba(1, 1, 1, 0.10) }
                        GradientStop { position: 0.45; color: Qt.rgba(1, 1, 1, 0.02) }
                        GradientStop { position: 1.0;  color: Qt.rgba(1, 1, 1, 0.0) }
                    }
                }
                Text {
                    id: captionText
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, caption.width - 28)
                    text: card.t.title || overview.nameFor(card.t)
                    color: root.label
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    font.family: root.uiFont
                    elide: Text.ElideRight
                }
            }

            // Клик — фокус окна и закрытие, как раньше. Сдвиг больше 8 px с
            // зажатой кнопкой — перетаскивание; клик после него не срабатывает.
            // Позиции берутся в координатах слоя: сама MouseArea едет и
            // сжимается вместе с карточкой.
            MouseArea {
                id: cardMa
                anchors.fill: parent
                enabled: card.shown && overview.shown && (overview.landingWs === -1 || card.phase === "drag")
                hoverEnabled: true
                preventStealing: true
                cursorShape: card.phase === "drag" ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                property real pressX: 0
                property real pressY: 0
                property bool armed: false
                property bool dragged: false
                onPressed: function(mouse) {
                    var q = cardMa.mapToItem(null, mouse.x, mouse.y)
                    pressX = q.x
                    pressY = q.y
                    armed = card.settled && card.phase === "" && !overview.switching
                    dragged = false
                }
                onPositionChanged: function(mouse) {
                    if (!pressed) { overview.notePointer(cardMa, mouse.x, mouse.y, card.t.address); return }
                    var q = cardMa.mapToItem(null, mouse.x, mouse.y)
                    if (card.phase === "drag") {
                        card.dragTo(q.x, q.y)
                    } else if (armed && Math.abs(q.x - pressX) + Math.abs(q.y - pressY) >= 8) {
                        armed = false
                        dragged = true
                        card.beginDrag(pressX, pressY, q.x, q.y)
                    }
                }
                onReleased: if (card.phase === "drag") card.endDrag()
                onCanceled: if (card.dragOwner) overview.cancelDrag()
                onExited: if (overview.pointerMoved && overview.selected === card.t.address) overview.selected = ""
                onClicked: if (!dragged) overview.activate(card.t)
            }
        }
    }

    // Пустой стол: пунктирный контур места под окна, без подписи — и так
    // понятно, что здесь пусто. Пропорции экрана, как у карточек и плиток.
    // При смене стола въезжает и уезжает тем же сдвигом, что и карточки.
    Item {
        id: emptyState
        readonly property bool empty: overview.layout.order.length === 0
        readonly property bool settled: overview.shown && overview.progress >= 1
        property real shift: 0
        property bool sliding: false
        property real presence: empty ? 1 : 0
        Behavior on presence {
            enabled: emptyState.settled
            NumberAnimation { duration: overview.switching ? overview.switchFadeMs : 200; easing.type: Easing.OutCubic }
        }
        onEmptyChanged: {
            emptyShift.stop()
            var dir = overview.switchDirNow()
            if (!settled || dir === 0) { shift = 0; sliding = false; return }
            var w = overview.switchShift
            emptyShift.from = !empty ? shift : sliding && shift * dir > 0 ? shift : w * dir
            emptyShift.to = empty ? 0 : -w * dir
            sliding = true
            emptyShift.start()
        }
        NumberAnimation { id: emptyShift; target: emptyState; property: "shift"; duration: overview.switchMs; easing.type: Easing.OutCubic
            onFinished: emptyState.sliding = false }

        width: Math.min(overview.area.w * 0.34, 560)
        height: width / overview.thumbAspect
        x: overview.area.x + (overview.area.w - width) / 2 + shift
        y: overview.area.y + (overview.area.h - height) / 2
        opacity: (sliding ? 1 : presence) * overview.progress
        visible: opacity > 0
        // Раскрывается вместе с открытием обзора, как карточки из окон.
        scale: 0.92 + 0.08 * overview.progress

        Rectangle {
            anchors.fill: parent
            radius: 18
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.06) }
                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.015) }
            }
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.labelTertiary
                strokeWidth: 1.5
                strokeStyle: ShapePath.DashLine
                // В толщинах линии: штрих 7.5 px, пробел 6 px.
                dashPattern: [5, 4]
                capStyle: ShapePath.RoundCap
                PathRectangle {
                    x: 0.75
                    y: 0.75
                    width: emptyState.width - 1.5
                    height: emptyState.height - 1.5
                    radius: 18
                }
            }
        }
        Text {
            anchors.centerIn: parent
            text: "󰹑"
            color: root.labelTertiary
            font.pixelSize: Math.round(emptyState.height * 0.2)
            font.family: root.glyphFont
        }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24
        opacity: overview.progress
        text: overview.dragAddr ? "Отпустите окно над нужным рабочим столом · Esc: отменить"
              : "Перетащите окно на стол или + · Наведите между номерами, чтобы добавить стол · Esc: закрыть"
        color: root.labelSecondary
        font.family: root.uiFont
        font.pixelSize: 14
    }

    // ---- Полоса рабочих столов --------------------------------------------
    // Промах мимо плитки (зазоры, поля вокруг полосы) не должен проваливаться
    // в фон и закрывать обзор.
    MouseArea {
        x: strip.x - 16
        y: strip.y - 16
        width: strip.width + 32
        height: strip.height + 16
        enabled: overview.shown
    }

    // Полоса — обёртка над рядом плиток: поверх ряда лежит кольцо текущего
    // стола, которое ездит между плитками.
    Item {
        id: strip
        x: overview.stripGeometryLocked ? overview.lockedStripX : (overview.width - width) / 2
        y: overview.stripTop - 36 * (1 - overview.progress)
        opacity: Math.max(overview.warmup, overview.progress)
        width: stripRow.width
        height: stripRow.height

        WorkspaceGap {
            x: -width
            width: overview.thumbSpacing
            height: overview.thumbHEff
            workspaceId: overview.gapWorkspaceAfter(-1)
            available: overview.shown && !overview.stripGeometryLocked
            dragging: overview.dragAddr !== ""
            dropActive: dragging && workspaceId === overview.dropWs
            background: root.glassTint
            borderColor: dropActive ? root.accent : root.hairline
            textColor: root.label
            fontFamily: root.uiFont
            onTriggered: overview.insertWorkspace(-1)
        }

        Row {
            id: stripRow
            spacing: overview.thumbSpacing

            Repeater {
                // ScriptModel сопоставляет столы по id: появление или исчезновение
                // одного стола не пересоздаёт остальные плитки и их захваты.
                model: ScriptModel {
                    values: overview.workspaceList
                    objectProp: "id"
                }

                delegate: Item {
                    id: wsItem
                    required property int index
                    required property var modelData
                    readonly property int workspaceId: modelData.id
                    readonly property var ws: modelData.workspace
                    readonly property bool current: workspaceId === overview.wsId
                    readonly property var apps: overview.appsOn(ws)
                    readonly property bool hovered: wsMa.containsMouse || removeMa.containsMouse
                    readonly property int gapId: overview.gapWorkspaceAfter(index)
                    // Сюда бросают окно (курсор над плиткой) или оно сюда летит.
                    readonly property bool dropHot: overview.dropWs === workspaceId || overview.landingWs === workspaceId
                    width: overview.thumbW
                    height: overview.thumbHEff + overview.labelH

                    Item {
                        id: thumbBox
                        width: overview.thumbW
                        height: overview.thumbHEff
                        // Подъём на 2 px вместо scale: масштаб размыл бы обводку и цифры.
                        y: (wsItem.hovered || wsItem.dropHot) && !wsItem.current ? -2 : 0
                        Behavior on y { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                        ClippingRectangle {
                            id: thumb
                            anchors.fill: parent
                            radius: 10
                            color: root.glassBg

                            Image {
                                anchors.fill: parent
                                source: overview.wallPath
                                sourceSize.width: 560
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                            }

                            // Мини-окна в их настоящем положении на столе.
                            Repeater {
                                model: wsItem.ws ? wsItem.ws.toplevels : null
                                delegate: ClippingRectangle {
                                    id: miniRect
                                    required property var modelData
                                    readonly property var r: overview.realRect(modelData)
                                    readonly property real k: overview.thumbW / Math.max(1, overview.width)
                                    visible: overview.belongs(modelData, wsItem.workspaceId)
                                    x: r.x * k
                                    y: r.y * k
                                    width: Math.max(4, r.w * k)
                                    height: Math.max(4, r.h * k)
                                    radius: 4
                                    color: root.glassRaised
                                    border.width: 1
                                    border.color: root.islandLine

                                    // Один кадр на открытие (live: false захватывает
                                    // сам при установке источника), без непрерывного
                                    // захвата десятка окон.
                                    ScreencopyView {
                                        id: mini
                                        anchors.fill: parent
                                        captureSource: overview.active && miniRect.visible ? miniRect.modelData.wayland : null
                                        live: false
                                    }
                                    IconImage {
                                        anchors.centerIn: parent
                                        visible: !mini.hasContent
                                        implicitSize: Math.min(parent.width, parent.height) * 0.5
                                        source: overview.iconFor(modelData)
                                    }
                                }
                            }

                            // Цель броска: плитка подкрашивается акцентом.
                            Rectangle {
                                anchors.fill: parent
                                color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.22)
                                opacity: wsItem.dropHot ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 140 } }
                            }
                        }

                        // Кольцо цели броска. Текущий стол отмечает общее кольцо
                        // полосы (curRing), которое переезжает между плитками.
                        Rectangle {
                            readonly property bool ring: wsItem.dropHot
                            anchors.fill: parent
                            anchors.margins: ring ? -4 : 0
                            radius: thumb.radius + (ring ? 4 : 0)
                            color: "transparent"
                            border.width: ring ? 3 : 1
                            border.color: ring ? root.accent
                                         : wsItem.hovered ? root.labelSecondary : root.hairline
                            Behavior on border.color { ColorAnimation { duration: 140 } }
                        }
                    }

                    // Номер стола и иконки его приложений — то, ради чего всё
                    // затевалось: видно, где что открыто, не переключаясь.
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: overview.thumbHEff + 10
                        height: overview.labelH - 10
                        spacing: 7

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: wsItem.workspaceId
                            color: wsItem.current ? root.label : root.labelSecondary
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                            font.family: root.uiFont
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: wsItem.apps.length === 0
                            text: "Пустой"
                            color: root.labelTertiary
                            font.pixelSize: 13
                            font.family: root.uiFont
                        }
                        Repeater {
                            // До четырёх приложений; если их больше — три и «+N».
                            model: wsItem.apps.length > 4 ? wsItem.apps.slice(0, 3) : wsItem.apps
                            delegate: IconImage {
                                required property var modelData
                                anchors.verticalCenter: parent.verticalCenter
                                implicitSize: 22
                                source: overview.iconFor(modelData)
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: wsItem.apps.length > 4
                            text: "+" + (wsItem.apps.length - 3)
                            color: root.labelSecondary
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            font.family: root.uiFont
                        }
                    }

                    // Вся колонка — плитка и подпись — одна цель для клика.
                    MouseArea {
                        id: wsMa
                        anchors.fill: parent
                        enabled: overview.shown
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (wsItem.current) root.overviewOpen = false
                            else overview.goWorkspace(wsItem.workspaceId)
                        }
                    }

                    WorkspaceGap {
                        x: parent.width
                        width: overview.thumbSpacing
                        height: overview.thumbHEff
                        workspaceId: wsItem.gapId
                        available: overview.shown && !overview.stripGeometryLocked
                        dragging: overview.dragAddr !== ""
                        dropActive: dragging && workspaceId === overview.dropWs
                        background: root.glassTint
                        borderColor: dropActive ? root.accent : root.hairline
                        textColor: root.label
                        fontFamily: root.uiFont
                        onTriggered: overview.insertWorkspace(wsItem.index)
                    }

                    Rectangle {
                        id: removeButton
                        x: parent.width - width - 4
                        y: thumbBox.y + 4
                        width: 28
                        height: 28
                        radius: width / 2
                        z: 2
                        visible: opacity > 0
                        opacity: wsItem.hovered && overview.canRemoveWorkspace(wsItem.workspaceId) ? 1 : 0
                        color: removeMa.containsMouse ? root.hoverBg : root.glassTint
                        border.width: 1
                        border.color: root.hairline
                        Behavior on opacity { NumberAnimation { duration: 100 } }
                        Accessible.role: Accessible.Button
                        Accessible.name: "Убрать пустой рабочий стол " + wsItem.workspaceId
                        Text {
                            anchors.centerIn: parent
                            text: "×"
                            color: root.label
                            font.family: root.uiFont
                            font.pixelSize: 22
                        }
                        MouseArea {
                            id: removeMa
                            anchors.fill: parent
                            enabled: overview.canRemoveWorkspace(wsItem.workspaceId)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: function(mouse) {
                                mouse.accepted = true
                                overview.removeWorkspace(wsItem.workspaceId)
                            }
                            onDoubleClicked: function(mouse) { mouse.accepted = true }
                        }
                    }
                }
            }

            // «Новый стол»: следующий номер после видимых столов.
            Item {
                id: newTile
                visible: overview.trailingSlotVisible
                // Бросок на «+»: подсветка держится, пока карточка летит, а стола
                // ещё нет — потом её перехватывает плитка нового стола.
                readonly property bool dropHot: overview.dropWs === 0
                    || (overview.landingWs > 0 && !overview.hasWorkspace(overview.landingWs))
                readonly property bool lit: newMa.containsMouse || dropHot
                width: overview.thumbW
                height: overview.thumbHEff + overview.labelH

                Rectangle {
                    width: overview.thumbW
                    height: overview.thumbHEff
                    y: newTile.lit ? -2 : 0
                    Behavior on y { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    radius: 10
                    color: newTile.dropHot ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.22)
                         : newMa.containsMouse ? root.hoverBg : root.glassRaised
                    border.width: 1
                    border.color: newTile.lit ? root.labelSecondary : root.islandLine
                    Behavior on color { ColorAnimation { duration: 140 } }
                    Text {
                        anchors.centerIn: parent
                        text: "+ " + overview.firstFreeWorkspace()
                        color: newTile.lit ? root.label : root.labelTertiary
                        font.pixelSize: 24
                        font.family: root.uiFont
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -4
                        radius: parent.radius + 4
                        color: "transparent"
                        border.width: 3
                        border.color: root.accent
                        opacity: newTile.dropHot ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 140 } }
                    }
                }
                MouseArea {
                    id: newMa
                    anchors.fill: parent
                    enabled: overview.shown && overview.canCreateTrailing && !overview.stripGeometryLocked
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: overview.createWorkspace()
                }
            }

            // Разделитель: дальше не стол из ряда, а спецстол поверх них.
            Item {
                width: overview.sepW
                height: overview.thumbHEff
                Rectangle {
                    anchors.centerIn: parent
                    width: 1
                    height: parent.height * 0.56
                    color: root.hairline
                }
            }

            // Спецстол (SUPER+S). Hyprland показывает его поверх затемнённого
            // стола, и плитка так же: обои притушены, мини-окна поверх.
            // Клик открывает его и закрывает обзор; на плитку можно бросить
            // карточку — окно уедет в спецстол.
            Item {
                id: specialTile
                readonly property var ws: overview.specialWs
                readonly property var apps: overview.appsOn(ws)
                readonly property bool dropHot: overview.dropWs === overview.specialId
                    || overview.landingWs === overview.specialId
                readonly property bool lit: spMa.containsMouse || dropHot
                width: overview.thumbW
                height: overview.thumbHEff + overview.labelH

                Item {
                    width: overview.thumbW
                    height: overview.thumbHEff
                    y: specialTile.lit && !overview.specialOpen ? -2 : 0
                    Behavior on y { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    ClippingRectangle {
                        id: spThumb
                        anchors.fill: parent
                        radius: 10
                        color: root.glassBg

                        Image {
                            anchors.fill: parent
                            source: overview.wallPath
                            sourceSize.width: 560
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                        Rectangle {
                            anchors.fill: parent
                            color: Qt.rgba(0, 0, 0, 0.4)
                        }

                        Repeater {
                            model: specialTile.ws ? specialTile.ws.toplevels : null
                            delegate: ClippingRectangle {
                                id: spMini
                                required property var modelData
                                readonly property var r: overview.realRect(modelData)
                                readonly property real k: overview.thumbW / Math.max(1, overview.width)
                                visible: overview.belongs(modelData, overview.specialId)
                                x: r.x * k
                                y: r.y * k
                                width: Math.max(4, r.w * k)
                                height: Math.max(4, r.h * k)
                                radius: 4
                                color: root.glassRaised
                                border.width: 1
                                border.color: root.islandLine

                                ScreencopyView {
                                    id: spShot
                                    anchors.fill: parent
                                    captureSource: overview.active && spMini.visible ? spMini.modelData.wayland : null
                                    live: false
                                }
                                IconImage {
                                    anchors.centerIn: parent
                                    visible: !spShot.hasContent
                                    implicitSize: Math.min(parent.width, parent.height) * 0.5
                                    source: overview.iconFor(spMini.modelData)
                                }
                            }
                        }

                        // Пустой спецстол — только знак, как у пустого стола.
                        Text {
                            anchors.centerIn: parent
                            visible: specialTile.apps.length === 0
                            text: overview.specialGlyph
                            color: specialTile.lit ? root.label : root.labelTertiary
                            font.pixelSize: 26
                            font.family: root.glyphFont
                            Behavior on color { ColorAnimation { duration: 140 } }
                        }

                        Rectangle {
                            anchors.fill: parent
                            color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.22)
                            opacity: specialTile.dropHot ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 140 } }
                        }
                    }

                    // Кольцо: спецстол сейчас открыт на экране или сюда бросают окно.
                    Rectangle {
                        readonly property bool ring: overview.specialOpen || specialTile.dropHot
                        anchors.fill: parent
                        anchors.margins: ring ? -4 : 0
                        radius: spThumb.radius + (ring ? 4 : 0)
                        color: "transparent"
                        border.width: ring ? 3 : 1
                        border.color: ring ? root.accent
                                     : spMa.containsMouse ? root.labelSecondary : root.hairline
                        Behavior on border.color { ColorAnimation { duration: 140 } }
                    }
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: overview.thumbHEff + 10
                    height: overview.labelH - 10
                    spacing: 7

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: overview.specialGlyph
                        color: overview.specialOpen ? root.label : root.labelSecondary
                        font.pixelSize: 16
                        font.family: root.glyphFont
                    }
                    Repeater {
                        model: specialTile.apps.length > 4 ? specialTile.apps.slice(0, 3) : specialTile.apps
                        delegate: IconImage {
                            required property var modelData
                            anchors.verticalCenter: parent.verticalCenter
                            implicitSize: 22
                            source: overview.iconFor(modelData)
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: specialTile.apps.length > 4
                        text: "+" + (specialTile.apps.length - 3)
                        color: root.labelSecondary
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        font.family: root.uiFont
                    }
                }

                MouseArea {
                    id: spMa
                    anchors.fill: parent
                    enabled: overview.shown
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: overview.openSpecial()
                }
            }
        }

        // Кольцо текущего стола — одно на всю полосу: при смене стола оно
        // переезжает на новую плитку в темпе карточек (switchMs). Пока обзор
        // открывается, встаёт на место сразу, без проезда.
        Rectangle {
            id: curRing
            readonly property int idx: {
                var l = overview.workspaceList
                for (var i = 0; i < l.length; i++) if (l[i].id === overview.wsId) return i
                return -1
            }
            visible: idx >= 0
            x: idx * (overview.thumbW + overview.thumbSpacing) - 4
            y: -4
            width: overview.thumbW + 8
            height: overview.thumbHEff + 8
            radius: 14
            color: "transparent"
            border.width: 3
            border.color: root.accent
            Behavior on x {
                enabled: overview.shown && overview.progress >= 1
                NumberAnimation { duration: overview.switchMs; easing.type: Easing.OutCubic }
            }
        }
    }
}
