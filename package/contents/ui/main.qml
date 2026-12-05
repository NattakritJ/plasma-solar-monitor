import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC
import org.kde.kirigami as Kirigami
import "Model.js" as Model

PlasmoidItem {
    id: root
    readonly property var cfg: Plasmoid.configuration
    // Use the shell's native compact icon and popup in either panel orientation.
    // Desktop keeps the existing full-size widget.
    readonly property bool inPanel: Plasmoid.formFactor === PlasmaCore.Types.Horizontal ||
                                    Plasmoid.formFactor === PlasmaCore.Types.Vertical
    preferredRepresentation: inPanel ? compactRepresentation : fullRepresentation
    Plasmoid.icon: "weather-clear"
    hideOnWindowDeactivate: true
    toolTipMainText: i18n("Solar Monitor")
    toolTipTextFormat: Text.PlainText
    toolTipSubText: !source.configured ? i18n("Configure Solar Monitor") :
        root.inPanel && !root.expanded ?
            (source.lastLive && !source.needsReset ?
                i18n("Paused · last updated %1. Click to refresh.", Qt.formatDateTime(new Date(source.lastLive), "dd/MM HH:mm:ss")) :
                i18n("Paused · click to refresh")) :
        source.configError ? i18n("Check connection and sources") :
        i18n("%1 · Solar: %2", source.status, root.kw(source.live.solar)) +
        "\n" + i18n("House load: %1", root.kw(source.live.load)) +
        "\n" + (Model.numeric(source.live.grid) && source.live.grid < 0 ?
            i18n("Grid export: %1", root.kw(Math.abs(source.live.grid))) :
            i18n("Grid import: %1", root.kw(source.live.grid))) +
        "\n" + i18n("Today: %1", root.energy(source.todayEnergy))
    Plasmoid.backgroundHints: PlasmaCore.Types.StandardBackground | PlasmaCore.Types.ConfigurableBackground
    property color solarColor: "#33bd78"
    property color loadColor: "#61a8fa"
    property color gridColor: "#e7a33e"

    Component.onCompleted: {
        // Migrate only the exact v0.1 defaults, once; preserve customized mappings.
        if (cfg.mappingVersion < 1) {
            cfg.productionSources = Model.migrateMapping("productionSources", cfg.productionSources)
            cfg.loadSources = Model.migrateMapping("loadSources", cfg.loadSources)
            cfg.energySources = Model.migrateMapping("energySources", cfg.energySources)
            cfg.mappingVersion = 1
        }
    }
    function inverterColor(index) {
        const palette = ["#ff9b39", "#5796eb", "#b478d8", "#4ebc99", "#e36e8f", "#d5c45e"]
        return palette[index % palette.length]
    }
    function kw(value) {
        return typeof value === "number" && isFinite(value) ? (value/1000).toFixed(2) + " kW" : "—"
    }
    function energy(value) {
        return typeof value === "number" && isFinite(value) ? value.toFixed(2) + " kWh" : "—"
    }
    function grafanaValid() {
        return /^https?:\/\/[^\s]+$/i.test(cfg.grafanaUrl)
    }

    SolarClient {
        id: source
        // Plasma closes expanded on popup deactivation; do not track child focus.
        pollingEnabled: !root.inPanel || root.expanded
        endpoint: root.cfg.endpoint
        database: root.cfg.database
        token: root.cfg.token
        productionSources: root.cfg.productionSources
        loadSources: root.cfg.loadSources
        gridSources: root.cfg.gridSources
        energySources: root.cfg.energySources
        demoMode: root.cfg.demoMode
        pollIntervalSeconds: root.cfg.pollIntervalSeconds
        barMaxWatts: root.cfg.barMaxWatts
        inverterLabels: root.cfg.inverterLabels
    }

    fullRepresentation: ColumnLayout {
        Layout.minimumWidth: 300
        Layout.minimumHeight: 170 + Math.max(1, Math.min(12, source.live.inverters.length)) * 27
        Layout.preferredWidth: 450
        Layout.preferredHeight: 205 + Math.max(3, source.live.inverters.length) * 33
        spacing: 7

        RowLayout {
            Kirigami.Icon {
                source: "weather-clear"
                Layout.preferredWidth: 22
                Layout.preferredHeight: 22
            }
            PC.Label {
                text: i18n("Solar Monitor")
                font.weight: Font.DemiBold
                font.pointSize: 12
                Layout.fillWidth: true
            }
            PC.Label {
                text: source.status
                color: source.status === "LIVE" ? root.solarColor :
                    source.status === "DEMO" ? root.loadColor : root.gridColor
                font.pointSize: 9
                font.weight: Font.DemiBold
            }
            PC.ToolButton {
                icon.name: "view-refresh"
                Accessible.name: i18n("Refresh")
                onClicked: source.refreshAll()
            }
            PC.ToolButton {
                icon.name: "document-open"
                Accessible.name: i18n("Open Grafana")
                visible: root.grafanaValid()
                onClicked: Qt.openUrlExternally(root.cfg.grafanaUrl)
            }
        }
        RowLayout {
            spacing: 8
            Metric { Layout.fillWidth: true; caption: i18n("Solar"); reading: root.kw(source.live.solar); accent: root.solarColor }
            Metric { Layout.fillWidth: true; caption: i18n("House load"); reading: root.kw(source.live.load); accent: root.loadColor }
            Metric {
                Layout.fillWidth: true
                caption: source.live.grid !== null && source.live.grid < 0 ? i18n("Grid export") : i18n("Grid import")
                reading: root.kw(source.live.grid === null ? null : Math.abs(source.live.grid))
                accent: root.gridColor
            }
        }
        RowLayout {
            PC.Label {
                text: i18n("Current AC Power")
                font.weight: Font.DemiBold
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            PC.Label {
                text: i18n("0–%1 W", Model.clampBarMax(root.cfg.barMaxWatts))
                opacity: 0.65
                font.pointSize: 9
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 6
            Repeater {
                model: source.live.inverters
                delegate: RowLayout {
                    id: meter
                    required property var modelData
                    required property int index
                    readonly property color accent: root.inverterColor(index)
                    readonly property bool hasValue: Model.numeric(modelData.value)
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 21
                    spacing: 8
                    PC.Label {
                        text: meter.modelData.name
                        Layout.preferredWidth: Math.min(85, Math.max(43, meter.width * 0.19))
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignRight
                    }
                    Rectangle {
                        id: track
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.maximumHeight: 32
                        Layout.minimumHeight: 16
                        radius: 4
                        color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.10)
                        clip: true
                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: parent.width * Model.fraction(meter.modelData.value, root.cfg.barMaxWatts)
                            radius: 4
                            color: meter.accent
                            opacity: source.stale ? 0.45 : 1
                        }
                    }
                    PC.Label {
                        text: meter.hasValue ? Math.round(meter.modelData.value) + " W" : "—"
                        color: meter.hasValue ? meter.accent : Kirigami.Theme.textColor
                        opacity: source.stale ? 0.6 : 1
                        font.weight: Font.DemiBold
                        font.pointSize: 12
                        Layout.preferredWidth: Math.max(65, Math.min(100, meter.width * 0.23))
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }
            PC.Label {
                visible: source.live.inverters.length === 0
                text: i18n("Configure inverter sources to display power")
                Layout.fillWidth: true
                Layout.fillHeight: true
                wrapMode: Text.WordWrap
                verticalAlignment: Text.AlignVCenter
                opacity: 0.7
            }
        }
        RowLayout {
            PC.Label {
                text: i18n("Today: %1", root.energy(source.todayEnergy))
                font.weight: Font.DemiBold
                opacity: source.energyStale || source.energyError ? 0.55 : 1
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            PC.Label {
                text: i18n("Refresh: %1 s", Model.clampInterval(root.cfg.pollIntervalSeconds))
                opacity: 0.65
                font.pointSize: 9
            }
        }
        PC.Label {
            Layout.fillWidth: true
            font.pointSize: 9
            wrapMode: Text.WrapAnywhere
            maximumLineCount: 3
            elide: Text.ElideRight
            text: !source.configured ? i18n("Right-click → Configure Solar Monitor") :
                source.configError ? source.configError :
                source.demoMode ? i18n("Simulated data — not connected") :
                source.awaitingLive ? i18n("Refreshing…") :
                source.liveError ? i18n("Live: %1", source.liveError) :
                source.energyError ? i18n("Energy: %1", source.energyError) :
                source.stale ? i18n("Cached readings are stale") :
                source.status === "PARTIAL" ? i18n("Some sources have no recent sample") :
                source.energyStale ? i18n("Daily energy is stale") :
                source.lastLive ? i18n("Updated %1", Qt.formatTime(new Date(source.lastLive),"HH:mm:ss")) :
                i18n("Connecting…")
            opacity: 0.75
        }
    }
}
