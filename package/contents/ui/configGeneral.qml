import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    property alias cfg_endpoint: endpoint.text
    property alias cfg_database: database.text
    property alias cfg_token: token.text
    property alias cfg_productionSources: production.text
    property alias cfg_loadSources: load.text
    property alias cfg_gridSources: grid.text
    property alias cfg_energySources: energy.text
    property alias cfg_grafanaUrl: grafana.text
    property alias cfg_demoMode: demo.checked
    property alias cfg_pollIntervalSeconds: pollInterval.value
    property alias cfg_barMaxWatts: barMax.value
    property alias cfg_inverterLabels: inverterLabels.text

    QQC.CheckBox {
        id: demo
        Kirigami.FormData.label: i18n("Preview:")
        text: i18n("Use simulated data (no network requests)")
    }
    QQC.TextField {
        id: endpoint
        Kirigami.FormData.label: i18n("InfluxDB URL:")
        placeholderText: "https://influx.example.net:8181"
        enabled: !demo.checked
    }
    QQC.TextField {
        id: database
        Kirigami.FormData.label: i18n("Database:")
        enabled: !demo.checked
    }
    QQC.TextField {
        id: token
        Kirigami.FormData.label: i18n("Bearer token:")
        echoMode: TextInput.Password
        enabled: !demo.checked
        placeholderText: i18n("Optional for unauthenticated gateway")
    }
    QQC.Label {
        text: i18n("Token is stored in local Plasma configuration, not KWallet. Prefer a read-only credential or a restricted gateway; use HTTPS outside a trusted LAN.")
        wrapMode: Text.WordWrap
        Layout.preferredWidth: 380
    }
    QQC.SpinBox {
        id: pollInterval
        Kirigami.FormData.label: i18n("Live interval (seconds):")
        from: 1
        to: 60
        editable: true
    }
    QQC.Label {
        text: i18n("1 second queries the latest recorded sample. Actual freshness depends on the collectors. Slow requests never overlap.")
        wrapMode: Text.WordWrap
        Layout.preferredWidth: 380
    }
    QQC.SpinBox {
        id: barMax
        Kirigami.FormData.label: i18n("Full bar (watts):")
        from: 100
        to: 100000
        stepSize: 100
        editable: true
    }
    QQC.TextField {
        id: inverterLabels
        Kirigami.FormData.label: i18n("Inverter labels:")
        placeholderText: i18n("Automatic, or East;West;West 2")
    }
    QQC.TextField {
        id: production
        Kirigami.FormData.label: i18n("Inverter / solar sources:")
        enabled: !demo.checked
    }
    QQC.TextField {
        id: load
        Kirigami.FormData.label: i18n("Load sources:")
        enabled: !demo.checked
    }
    QQC.TextField {
        id: grid
        Kirigami.FormData.label: i18n("Grid sources:")
        enabled: !demo.checked
    }
    QQC.TextField {
        id: energy
        Kirigami.FormData.label: i18n("Daily energy sources:")
        enabled: !demo.checked
    }
    QQC.Label {
        text: i18n("Use one table:column pair per inverter, separated by semicolons. Each entry gets a bar and contributes once to Solar. Power must be watts; grid positive = import, negative = export. Daily counters must be kWh. Do not mix aggregate and individual inverter measurements.")
        wrapMode: Text.WordWrap
        Layout.preferredWidth: 380
    }
    QQC.TextField {
        id: grafana
        Kirigami.FormData.label: i18n("Grafana dashboard:")
        placeholderText: "https://grafana.example.net/d/..."
    }
}
