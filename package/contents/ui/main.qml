import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root
    readonly property var cfg: Plasmoid.configuration
    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.StandardBackground | PlasmaCore.Types.ConfigurableBackground
    property color solarColor: "#33bd78"
    property color loadColor: "#61a8fa"
    property color gridColor: "#e7a33e"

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
        endpoint: root.cfg.endpoint
        database: root.cfg.database
        token: root.cfg.token
        productionSources: root.cfg.productionSources
        loadSources: root.cfg.loadSources
        gridSources: root.cfg.gridSources
        energySources: root.cfg.energySources
        demoMode: root.cfg.demoMode
        historyHours: root.cfg.historyHours === 6 || root.cfg.historyHours === 24 ? root.cfg.historyHours : 0
    }

    fullRepresentation: ColumnLayout {
        Layout.minimumWidth: 300
        Layout.minimumHeight: 245
        Layout.preferredWidth: 450
        Layout.preferredHeight: 335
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
            PC.ComboBox {
                model: [i18n("Today"), i18n("Last 6 hours"), i18n("Last 24 hours")]
                currentIndex: source.historyHours === 6 ? 1 : source.historyHours === 24 ? 2 : 0
                onActivated: function(index) { root.cfg.historyHours = [0,6,24][index] }
                Layout.preferredWidth: 132
            }
            Item { Layout.fillWidth: true }
            PC.Label {
                text: i18n("Today: %1", root.energy(source.todayEnergy))
                font.weight: Font.DemiBold
                opacity: source.energyError ? 0.6 : 1
                elide: Text.ElideRight
                Layout.maximumWidth: parent.width-135
            }
        }
        PowerChart {
            id: graph
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 75
            points: source.points
            startTime: source.rangeStart
            endTime: source.rangeEnd
            solarColor: root.solarColor
            loadColor: root.loadColor
            gridColor: root.gridColor
            opacity: source.graphStale ? 0.55 : 1
        }
        PC.Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            font.pointSize: 9
            elide: Text.ElideRight
            text: graph.hovered ? Qt.formatTime(new Date(graph.hovered.time), "HH:mm") +
                "  •  " + root.kw(graph.hovered.solar) + "  /  " + root.kw(graph.hovered.load) + "  /  " + root.kw(graph.hovered.grid) :
                i18n("Solar / Load / Grid  •  1-minute averages")
            opacity: 0.8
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
                source.liveError ? i18n("Live: %1", source.liveError) :
                source.historyError ? i18n("Chart: %1", source.historyError) :
                source.energyError ? i18n("Energy: %1", source.energyError) :
                source.graphStale ? i18n("Chart data is stale") :
                source.lastLive ? i18n("Updated %1 · missing data shown as gaps", Qt.formatTime(new Date(source.lastLive),"HH:mm:ss")) :
                i18n("Connecting…")
            opacity: 0.75
        }
    }
}
