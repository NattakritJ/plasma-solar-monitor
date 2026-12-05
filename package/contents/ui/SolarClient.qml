import QtQuick
import "Model.js" as Model

Item {
    id: client
    visible: false
    property string endpoint: ""
    property string database: ""
    property string token: ""
    property string productionSources: ""
    property string loadSources: ""
    property string gridSources: ""
    property string energySources: ""
    property string inverterLabels: ""
    property int barMaxWatts: 2250
    property int pollIntervalSeconds: 10
    readonly property int intervalMs: Model.clampInterval(pollIntervalSeconds) * 1000
    property bool demoMode: false

    property var live: ({solar: null, load: null, grid: null, inverters: [], sampleTime: 0})
    property var todayEnergy: null
    property int energyDay: 0
    property double lastLive: 0
    property double lastEnergy: 0
    property double nextLiveAttempt: 0
    property double clock: Date.now()
    property string liveError: ""
    property string energyError: ""
    property string configError: ""
    property bool configured: demoMode || endpoint.trim().length > 0
    property var pending: ({})
    property var groups: ({solar: [], load: [], grid: [], energy: []})
    property bool ready: false
    readonly property bool stale: !demoMode && lastLive > 0 &&
        (liveError !== "" || clock - lastLive > Math.max(45000, intervalMs * 2 + 20000) ||
         (live.sampleTime > 0 && clock - live.sampleTime > 45000 + intervalMs))
    readonly property bool energyStale: !demoMode && lastEnergy > 0 &&
        (energyError !== "" || clock - lastEnergy > 150000)
    readonly property string status: demoMode ? "DEMO" :
        !configured ? "SETUP" : configError ? "CONFIG ERROR" :
        stale ? "STALE" : liveError ? "OFFLINE" : !lastLive ? "CONNECTING" :
        (live.solar === null || live.load === null || live.grid === null) ? "PARTIAL" : "LIVE"

    function abortKind(kind) {
        let item = pending[kind]
        if (!item) return
        delete pending[kind]
        item.xhr.abort()
    }
    function cancelAll() {
        for (let kind of Object.keys(pending)) abortKind(kind)
    }
    function clear() {
        live = ({solar: null, load: null, grid: null, inverters: [], sampleTime: 0})
        todayEnergy = null
        energyDay = 0
        lastLive = 0
        lastEnergy = 0
        nextLiveAttempt = 0
        liveError = ""
        energyError = ""
    }
    function scheduleReset() { if (ready) resetTimer.restart() }
    onEndpointChanged: scheduleReset()
    onDatabaseChanged: scheduleReset()
    onTokenChanged: scheduleReset()
    onProductionSourcesChanged: scheduleReset()
    onLoadSourcesChanged: scheduleReset()
    onGridSourcesChanged: scheduleReset()
    onEnergySourcesChanged: scheduleReset()
    onInverterLabelsChanged: scheduleReset()
    onDemoModeChanged: scheduleReset()
    onBarMaxWattsChanged: { if (demoMode) scheduleReset() }
    onIntervalMsChanged: {
        if (!ready) return
        nextLiveAttempt = 0
        if (!resetTimer.running) refreshLive()
    }
    function reset() {
        cancelAll()
        clear()
        configError = ""
        if (!configured) return
        if (!demoMode &&
            (!/^https?:\/\/(?:\[[0-9a-fA-F:]+\]|[A-Za-z0-9.-]+)(?::[0-9]{1,5})?\/?$/.test(endpoint.trim()) || !database.trim())) {
            configError = "Enter a valid HTTP(S) server URL and database"
            return
        }
        try {
            groups = ({solar: Model.mapping(productionSources, "p", false),
                       load: demoMode ? [] : Model.mapping(loadSources, "l", false),
                       grid: demoMode ? [] : Model.mapping(gridSources, "g", false),
                       energy: demoMode ? [] : Model.mapping(energySources, "e", true)})
            live = ({solar: null, load: null, grid: null,
                     inverters: Model.inverterRows(groups.solar, inverterLabels, {}, {}),
                     sampleTime: 0})
        } catch (e) { configError = String(e.message); return }
        refreshLive()
        refreshEnergy()
    }
    function setError(kind, message) {
        let previous = kind === "live" ? liveError : energyError
        if (message && message !== previous)
            console.warn("[Solar Monitor] " + kind + ": " + message)
        if (kind === "live") {
            liveError = message
            nextLiveAttempt = message ? Date.now() + Math.max(5000, intervalMs) : 0
        } else energyError = message
    }
    function query(kind, sql, callback) {
        if (pending[kind]) return
        let xhr = new XMLHttpRequest()
        let item = {xhr: xhr, deadline: Date.now() + 20000}
        pending[kind] = item
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE || pending[kind] !== item) return
            delete pending[kind]
            if (xhr.status < 200 || xhr.status >= 300) {
                setError(kind, Model.httpError(xhr.status, xhr.responseText, xhr.statusText, token.trim()))
                return
            }
            try {
                let rows = Model.decode(JSON.parse(xhr.responseText))
                callback(rows)
                setError(kind, "")
            } catch (e) { setError(kind, "Invalid query response") }
        }
        try {
            let spec = Model.requestSpec(endpoint, database, sql)
            xhr.open(spec.method, spec.url)
            xhr.setRequestHeader("Accept", "application/json")
            xhr.setRequestHeader("Cache-Control", "no-cache")
            if (token.trim()) xhr.setRequestHeader("Authorization", "Bearer " + token.trim())
            if (spec.method === "POST") {
                xhr.setRequestHeader("Content-Type", "application/json")
                xhr.send(spec.body)
            } else xhr.send()
        } catch (e) {
            abortKind(kind)
            setError(kind, "Request failed")
        }
    }
    function expire() {
        clock = Date.now()
        for (let kind of Object.keys(pending)) {
            if (clock > pending[kind].deadline) {
                abortKind(kind)
                setError(kind, "Request timed out")
            }
        }
    }
    function refreshLive() {
        clock = Date.now()
        if (!configured || configError || resetTimer.running || pending.live ||
                clock < nextLiveAttempt || !groups.solar.length) return
        if (demoMode) {
            live = Model.demoPoint(clock, groups.solar, inverterLabels, barMaxWatts)
            lastLive = clock
            return
        }
        let sources = groups.solar.concat(groups.load, groups.grid)
        query("live", Model.buildSql(sources, "live", 0, 0), function(rows) {
            live = Model.liveValues(rows, groups, Date.now(), inverterLabels)
            lastLive = Date.now()
        })
    }
    function dayKey(ms) {
        let d = new Date(ms)
        return d.getFullYear()*10000 + (d.getMonth()+1)*100 + d.getDate()
    }
    function refreshEnergy() {
        if (!configured || configError || resetTimer.running || !groups.solar.length) return
        let now = Date.now()
        let start = Model.midnight(now)
        let key = dayKey(now)
        if (energyDay !== key) {
            todayEnergy = null
            lastEnergy = 0
            energyDay = key
            abortKind("energy")
        }
        if (demoMode) {
            todayEnergy = Model.demoEnergy(now, groups.solar, barMaxWatts)
            lastEnergy = now
            return
        }
        if (!groups.energy.length) return
        query("energy", Model.buildSql(groups.energy, "energy", start, now), function(rows) {
            if (dayKey(Date.now()) !== key) return
            todayEnergy = Model.energyValue(rows, groups.energy, start, now)
            lastEnergy = Date.now()
        })
    }
    function refreshAll() {
        expire()
        nextLiveAttempt = 0
        refreshLive()
        refreshEnergy()
    }
    Timer { id: resetTimer; interval: 300; onTriggered: client.reset() }
    Timer {
        interval: client.intervalMs
        repeat: true
        running: client.ready && client.configured && !client.configError
        onTriggered: client.refreshLive()
    }
    Timer {
        interval: 1000
        repeat: true
        running: client.ready && client.configured && !client.demoMode && !client.configError
        onTriggered: {
            client.expire()
            if (client.energyDay !== client.dayKey(client.clock)) client.refreshEnergy()
        }
    }
    Timer {
        interval: 60000
        repeat: true
        running: client.ready && client.configured && !client.configError
        onTriggered: client.refreshEnergy()
    }
    Component.onCompleted: { ready = true; scheduleReset() }
    Component.onDestruction: cancelAll()
}
