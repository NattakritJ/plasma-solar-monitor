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
    QQC.TextField {
        id: production
        Kirigami.FormData.label: i18n("Solar sources:")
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
        text: i18n("Use table:column pairs separated by semicolons. Power must be watts; grid positive = import, negative = export. Daily counters must be kWh. Do not mix aggregate and individual inverter measurements.")
        wrapMode: Text.WordWrap
    }
    QQC.TextField {
        id: grafana
        Kirigami.FormData.label: i18n("Grafana dashboard:")
        placeholderText: "https://grafana.example.net/d/..."
    }
}
