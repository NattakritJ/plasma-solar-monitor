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
    property bool demoMode: false
    property int historyHours: 0

    property var live: ({solar: null, load: null, grid: null, sampleTime: 0})
    property var points: []
    property var todayEnergy: null
    property int energyDay: 0 // calendar date encoded as YYYYMMDD
    property double rangeStart: 0
    property double rangeEnd: 0
    property double lastLive: 0
    property double lastHistory: 0
    property double clock: Date.now()
    property string liveError: ""
    property string historyError: ""
    property string energyError: ""
    property string configError: ""
    property bool configured: demoMode || endpoint.trim().length > 0
    property var pending: ({})
    property var groups: ({solar: [], load: [], grid: [], energy: []})
    property bool ready: false
    readonly property bool stale: !demoMode && lastLive > 0 &&
                                  (liveError !== "" || clock - lastLive > 45000 ||
                                   (live.sampleTime > 0 && clock - live.sampleTime > 45000))
    readonly property bool graphStale: !demoMode && lastHistory > 0 &&
                                       (historyError !== "" || clock - lastHistory > 150000)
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
        live = ({solar: null, load: null, grid: null, sampleTime: 0})
        points = []
        todayEnergy = null
        energyDay = 0
        rangeStart = 0
        rangeEnd = 0
        lastLive = 0
        lastHistory = 0
        liveError = ""
        historyError = ""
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
    onDemoModeChanged: scheduleReset()
    onHistoryHoursChanged: {
        if (!ready) return
        abortKind("history")
        points = []
        rangeStart = 0
        rangeEnd = 0
        lastHistory = 0
        historyError = ""
        refreshHistory()
    }
    function reset() {
        cancelAll()
        clear()
        configError = ""
        if (!configured) return
        if (!demoMode) {
            if (!/^https?:\/\/(?:\[[0-9a-fA-F:]+\]|[A-Za-z0-9.-]+)(?::[0-9]{1,5})?\/?$/.test(endpoint.trim()) || !database.trim()) {
                configError = "Enter a valid HTTP(S) server URL and database"
                return
            }
            try {
                groups = ({solar: Model.mapping(productionSources, "p", false),
                           load: Model.mapping(loadSources, "l", false),
                           grid: Model.mapping(gridSources, "g", false),
                           energy: Model.mapping(energySources, "e", true)})
            } catch (e) { configError = String(e.message); return }
        }
        refreshLive()
        refreshHistory()
        refreshEnergy()
    }
    function setError(kind, message) {
        let previous = kind === "live" ? liveError : kind === "history" ? historyError : energyError
        if (message && message !== previous)
            console.warn("[Solar Monitor] " + kind + ": " + message)
        if (kind === "live") liveError = message
        else if (kind === "history") historyError = message
        else energyError = message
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
            if (token.trim()) xhr.setRequestHeader("Authorization", "Bearer " + token.trim())
            if (spec.method === "POST") {
                xhr.setRequestHeader("Content-Type", "application/json")
                xhr.send(spec.body)
            } else {
                xhr.send()
            }
        } catch (e) {
            abortKind(kind)
            setError(kind, "Request failed")
        }
    }
    function expire() {
        for (let kind of Object.keys(pending)) {
            if (Date.now() > pending[kind].deadline) {
                abortKind(kind)
                setError(kind, "Request timed out")
            }
        }
    }
    function powerSources() { return groups.solar.concat(groups.load, groups.grid) }
    function refreshLive() {
        clock = Date.now()
        if (!configured || configError || resetTimer.running) return
        if (demoMode) {
            let v = Model.demoPoint(clock)
            v.sampleTime = clock
            live = v
            lastLive = clock
            return
        }
        query("live", Model.buildSql(powerSources(), "live", 0, 0), function(rows) {
            live = Model.liveValues(rows, groups, Date.now())
            lastLive = Date.now()
        })
    }
    function refreshHistory() {
        if (!configured || configError || resetTimer.running || pending.history) return
        let range = Model.makeRange(historyHours, Date.now())
        if (demoMode) {
            rangeStart = range.start
            rangeEnd = range.end
            points = Model.demoHistory(range)
            lastHistory = Date.now()
            return
        }
        query("history", Model.buildSql(powerSources(), "history", range.start, range.end), function(rows) {
            rangeStart = range.start
            rangeEnd = range.end
            points = Model.historyValues(rows, groups, range)
            lastHistory = Date.now()
        })
    }
    function dayKey(ms) {
        let d = new Date(ms)
        return d.getFullYear()*10000 + (d.getMonth()+1)*100 + d.getDate()
    }
    function refreshEnergy() {
        if (!configured || configError || resetTimer.running) return
        let now = Date.now()
        let start = Model.midnight(now)
        let key = dayKey(now)
        if (energyDay !== key) {
            todayEnergy = null
            energyDay = key
            abortKind("energy")
        }
        if (demoMode) {
            todayEnergy = Model.demoHistory({start: start, end: now}).reduce(function(sum,p){return sum+p.solar/60000},0)
            return
        }
        if (!groups.energy.length) return
        query("energy", Model.buildSql(groups.energy, "energy", start, now), function(rows) {
            if (dayKey(Date.now()) !== key) return
            todayEnergy = Model.energyValue(rows, groups.energy, start, now)
        })
    }
    function refreshAll() {
        expire()
        refreshLive()
        refreshHistory()
        refreshEnergy()
    }
    Timer { id: resetTimer; interval: 300; onTriggered: client.reset() }
    Timer {
        interval: 10000
        repeat: true
        running: client.ready && client.configured
        onTriggered: {
            client.expire()
            client.refreshLive()
            if (client.energyDay !== client.dayKey(Date.now())) client.refreshEnergy()
        }
    }
    Timer {
        interval: 60000
        repeat: true
        running: client.ready && client.configured
        onTriggered: { client.refreshHistory(); client.refreshEnergy() }
    }
    Component.onCompleted: { ready = true; scheduleReset() }
    Component.onDestruction: cancelAll()
}
