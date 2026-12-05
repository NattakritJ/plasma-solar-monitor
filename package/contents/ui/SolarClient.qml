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
    // The owner enables polling only while its full view is in use.
    property bool pollingEnabled: true
    property bool needsReset: true
    property bool awaitingLive: false
    property bool awaitingEnergy: false
    readonly property bool canPoll: ready && pollingEnabled && configured && !configError && !needsReset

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
        (!pollingEnabled || awaitingLive || liveError !== "" || clock - lastLive > Math.max(45000, intervalMs * 2 + 20000) ||
         (live.sampleTime > 0 && clock - live.sampleTime > 45000 + intervalMs))
    readonly property bool energyStale: !demoMode && lastEnergy > 0 &&
        (!pollingEnabled || awaitingEnergy || energyError !== "" || clock - lastEnergy > 150000)
    readonly property string status: !configured ? "SETUP" :
        !pollingEnabled ? "PAUSED" : configError ? "CONFIG ERROR" :
        demoMode ? "DEMO" :
        awaitingLive ? (lastLive ? "REFRESHING" : "CONNECTING") :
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
        awaitingLive = false
        awaitingEnergy = false
        liveError = ""
        energyError = ""
    }
    function scheduleReset() {
        needsReset = true
        if (!ready) return
        // Invalidate requests for a previous endpoint or mapping immediately.
        cancelAll()
        if (pollingEnabled) resetTimer.restart()
        else resetTimer.stop()
    }
    function resumePolling() {
        if (!canPoll) return
        clock = Date.now()
        nextLiveAttempt = 0
        liveError = ""
        energyError = ""
        awaitingLive = true
        awaitingEnergy = true
        refreshLive()
        refreshEnergy()
    }
    function handlePollingChange() {
        if (!ready) return
        if (!pollingEnabled) {
            resetTimer.stop()
            cancelAll()
            return
        }
        // Reopening never waits for the configured polling interval.
        if (needsReset) {
            resetTimer.stop()
            reset()
        } else resumePolling()
    }
    onPollingEnabledChanged: handlePollingChange()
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
        if (!canPoll) return
        nextLiveAttempt = 0
        if (!resetTimer.running) refreshLive()
    }
    function reset() {
        if (!ready || !pollingEnabled) return
        cancelAll()
        clear()
        configError = ""
        needsReset = false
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
        resumePolling()
    }
    function setError(kind, message) {
        let previous = kind === "live" ? liveError : energyError
        if (message && message !== previous)
            console.warn("[Solar Monitor] " + kind + ": " + message)
        if (kind === "live") {
            awaitingLive = false
            liveError = message
            nextLiveAttempt = message ? Date.now() + Math.max(5000, intervalMs) : 0
        } else {
            awaitingEnergy = false
            energyError = message
        }
    }
    function query(kind, sql, callback) {
        if (!canPoll || pending[kind]) return
        let xhr = new XMLHttpRequest()
        let item = {xhr: xhr, deadline: Date.now() + 20000}
        pending[kind] = item
        xhr.onreadystatechange = function() {
            if (!canPoll || xhr.readyState !== XMLHttpRequest.DONE || pending[kind] !== item) return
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
        if (!canPoll) return
        clock = Date.now()
        for (let kind of Object.keys(pending)) {
            if (clock > pending[kind].deadline) {
                abortKind(kind)
                setError(kind, "Request timed out")
            }
        }
    }
    function refreshLive() {
        if (!canPoll || resetTimer.running || pending.live || !groups.solar.length) return
        clock = Date.now()
        if (clock < nextLiveAttempt) return
        if (demoMode) {
            live = Model.demoPoint(clock, groups.solar, inverterLabels, barMaxWatts)
            lastLive = clock
            awaitingLive = false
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
        if (!canPoll || resetTimer.running || !groups.solar.length) return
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
            awaitingEnergy = false
            return
        }
        if (!groups.energy.length) {
            awaitingEnergy = false
            return
        }
        query("energy", Model.buildSql(groups.energy, "energy", start, now), function(rows) {
            if (dayKey(Date.now()) !== key) return
            todayEnergy = Model.energyValue(rows, groups.energy, start, now)
            lastEnergy = Date.now()
        })
    }
    function refreshAll() {
        if (!canPoll) return
        expire()
        nextLiveAttempt = 0
        refreshLive()
        refreshEnergy()
    }
    Timer { id: resetTimer; interval: 300; onTriggered: client.reset() }
    Timer {
        interval: client.intervalMs
        repeat: true
        running: client.canPoll
        onTriggered: client.refreshLive()
    }
    Timer {
        interval: 1000
        repeat: true
        running: client.canPoll && !client.demoMode
        onTriggered: {
            client.expire()
            if (client.energyDay !== client.dayKey(client.clock)) client.refreshEnergy()
        }
    }
    Timer {
        interval: 60000
        repeat: true
        running: client.canPoll
        onTriggered: client.refreshEnergy()
    }
    Component.onCompleted: { ready = true; scheduleReset() }
    Component.onDestruction: cancelAll()
}
