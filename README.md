# Plasma Solar Monitor

A lightweight KDE Plasma 6 widget for InfluxDB 3 solar power monitoring. Native QML, no web engine, daemon, or extra collector. Version 0.1.1 is an initial implementation; validate on the target Plasma session before relying on the readings.

## Features

- Solar AC production, directly measured house load, and signed grid power (positive import, negative export).
- 1-minute history, Today / Last 6 hours / Last 24 hours; hover to inspect values.
- Today's production from daily inverter counters.
- 10-second live polling (average of the last 30 seconds), 60-second history and energy polling, bounded requests; stale / partial / offline states.
- Configurable source mappings and Grafana link; explicit demo mode for offline UI testing.
- A missing constituent sensor is unknown, not zero: partial sums are not shown and missing graph buckets break the line.

## Install (Plasma 6)

```sh
git clone https://github.com/NattakritJ/plasma-solar-monitor.git
cd plasma-solar-monitor
kpackagetool6 --type Plasma/Applet --install package
```

Right-click desktop → Enter Edit Mode → Add Widgets → Solar Monitor. Right-click the widget → Configure Solar Monitor. Enable Demo mode to check layout before connecting to InfluxDB.

For upgrades:

```sh
git pull
kpackagetool6 --type Plasma/Applet --upgrade package
```

Remove/re-add the widget or restart the Plasma shell if a cached QML component remains loaded. To uninstall:

```sh
kpackagetool6 --type Plasma/Applet --remove io.github.nattakritj.plasma-solar-monitor
```

## Configuration

Set the server base URL (HTTP or HTTPS, optional port, no API path), database, and optional bearer token in the widget settings. No host or credential is committed. This app uses `GET /api/v3/query_sql` with URL-encoded parameters and `format: json` (POST JSON for unusually long queries) and sends a maximum of three concurrent read queries. Use a narrowly scoped read-only token if supported by your InfluxDB version or a restricted read-only gateway. Plasma stores the token in its local configuration in plaintext, not KWallet. HTTPS is strongly recommended; only use HTTP on a trusted network. Do not expose the database to the public internet.

Each mapping is a semicolon-separated list of `table:column` pairs; identifiers are quoted and validated. Power is W; daily production counters are kWh. Grid must be signed (import positive). Today uses the desktop's local calendar timezone.

Default mappings are based on the [existing solar Grafana dashboard](https://github.com/NattakritJ/solar-grafana/blob/master/solar-pv-monitor.json):

| Series | Mapping |
| --- | --- |
| Solar | `east_microinverter_power:power;west_microinverter_power:power` |
| House load | `235_floor_1:power;235_floor_2:power;236_floor_1:power` |
| Grid | `grid:power` |
| Daily kWh | `East Microinverter:today_production_sensor;West Microinverter:today_production_sensor;West Microinverter 2:today_production_sensor` |

**Three-inverter validation:** The old Grafana Power Profile uses two AC aggregate tables, whereas its daily energy query includes three raw inverter tables. We cannot establish from the dashboard alone whether the west AC aggregate includes both west inverters. Confirm on the real database. If it does not, use three independent AC sources instead. A possible raw mapping, only after validating the columns, units, sign and AC measurement semantics, is:

```
East Microinverter:power_sensor;West Microinverter:power_sensor;West Microinverter 2:power_sensor
```

Never combine a summed aggregate with one of its already-included constituents. For missing nighttime telemetry, the widget intentionally displays gaps instead of assuming zero. The daily counter metric requires all configured energy sources to return a value; blank energy mapping disables the metric. Daily counters are aggregated by max within the local day, not estimated from DC power.

## Validation

```sh
node tests/model.test.cjs
```

On the target machine, check the following manually:

- [ ] Demo mode renders and resizes correctly in Plasma 6, including the configured fractional display scale.
- [ ] Real server responds to SQL API with a restricted credential.
- [ ] Match solar, load and grid with Grafana over the same time window; verify the third inverter is included exactly once.
- [ ] Confirm W/kW conversion, daily kWh, time zone, negative grid export, and data gaps.
- [ ] Disconnect the network: cached values are marked stale, and reconnect restores live readings.
- [ ] Open Grafana and check Today/6h/24h and hover.
- [ ] Observe plasmashell CPU/RAM usage and rendering on the desktop.

Development: `plasmawindowed io.github.nattakritj.plasma-solar-monitor` (if installed) launches a standalone preview. The QML runtime and live database are not verified by the JavaScript unit tests.

Reference: [KDE Plasma widget docs](https://develop.kde.org/docs/plasma/widget/setup/) and [InfluxDB 3 SQL HTTP API](https://docs.influxdata.com/influxdb3/core/query-data/execute-queries/influxdb-v3-api/).

## Troubleshooting HTTP errors

Version 0.1.1 displays the server's error message and logs changed errors in the Plasma journal (configured token redacted). Check locally with:

```sh
journalctl --user -b --no-pager | grep -F '[Solar Monitor]' | tail -20
```

A 400 may indicate a malformed request or a SQL/schema error; the error text is needed to distinguish them. Never paste your token in a public issue.
