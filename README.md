# Plasma Solar Monitor

A lightweight KDE Plasma 6 widget for InfluxDB 3 solar power monitoring. Native QML, no web engine, daemon, or extra collector. Version 0.2.2 adds on-demand panel polling; validate on the target Plasma session before relying on the readings.

## Features

- Solar AC production, directly measured house load, and signed grid power (positive import, negative export).
- Current AC power per inverter, color-coded horizontal meters with a common configurable full-scale rating.
- Desktop full view and native sun icon in horizontal or vertical panels. Click the icon for the full popup; click outside to close it. Hover for a paused status or last update time; polling is active only while the panel popup is open.
- Today's production from daily inverter counters.
- Configurable 1–60 second live polling (default 10 s). Latest non-null samples within 45 seconds; daily energy polls every 60 s. One live request at a time, 20 s timeout, and a minimum 5 s retry delay after live errors.
- Configurable source mappings and Grafana link; explicit demo mode for offline UI testing.
- A missing constituent sensor is unknown, not zero: partial sums are not shown; available individual meters remain visible.

## Install (Plasma 6)

```sh
git clone https://github.com/NattakritJ/plasma-solar-monitor.git
cd plasma-solar-monitor
kpackagetool6 --type Plasma/Applet --install package
```

Right-click desktop → Enter Edit Mode → Add Widgets → Solar Monitor. Right-click the widget → Configure Solar Monitor. Enable Demo mode to check layout before connecting to InfluxDB.

### Panel mode

Enter Edit Mode on the panel, then choose Add Widgets and place Solar Monitor in the panel. It uses Plasma's built-in compact representation (the `weather-clear` sun icon) and native popup. Click to open the same inverter meters, click again or outside to close; hover to see whether the widget is paused and when it was last updated. On the desktop it remains a full-size widget. Try dragging your existing widget from desktop to panel in edit mode to keep its configuration; if that is not supported by your Plasma layout, add it to the panel and configure the new instance before removing the desktop copy. Avoid leaving duplicate instances if you only need one: each has its own polling client.

**On-demand polling (v0.2.2):** The panel icon does not poll while the popup is closed (including after Plasma dismisses it on focus loss). All repeating timers stop, outstanding client-side HTTP requests are aborted, and delayed responses are ignored. Opening immediately refreshes live power and today's energy, then resumes the configured live interval and 60-second energy interval. Cached readings are marked refreshing until new results arrive; the closed tooltip shows the last update timestamp, not live values. Hovering alone never starts polling. Settings changed while closed are applied when the popup is next opened. A desktop instance remains active at its configured interval. Aborting an HTTP request cannot guarantee that InfluxDB stops a query already executing on the server.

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

Set the server base URL (HTTP or HTTPS, optional port, no API path), database, and optional bearer token in the widget settings. No host or credential is committed. This app uses `GET /api/v3/query_sql` with URL-encoded parameters and `format: json` (POST JSON for unusually long queries) and sends a maximum of two concurrent read queries. Use a narrowly scoped read-only token if supported by your InfluxDB version or a restricted read-only gateway. Plasma stores the token in its local configuration in plaintext, not KWallet. HTTPS is strongly recommended; only use HTTP on a trusted network. Do not expose the database to the public internet.

Each mapping is a semicolon-separated list of `table:column` pairs; identifiers are quoted and validated. Each solar mapping produces exactly one bar and contributes to the total once. Power is W; daily production counters are kWh. Grid must be signed (import positive). Today uses the desktop's local calendar timezone.

Defaults match the live InfluxDB schema confirmed on 2026-12-05:

| Setting | Default |
| --- | --- |
| Solar | `east_microinverter_power:power;west_microinverter_power:power;west2_microinverter_power:power` |
| House load | `load_235_floor_1:power;load_235_floor_2:power;load_236_floor_1:power` |
| Grid | `grid:power` |
| Daily kWh | `east_microinverter:today_production_sensor;west_microinverter:today_production_sensor;west_microinverter_2:today_production_sensor` |
| Live interval | 10 seconds (range 1–60) |
| Full bar | 2250 W (range 100–100000) |
| Inverter labels | Automatic from table names; optional semicolon-separated overrides |

The bar scale is fixed at the configured full-bar wattage, not the largest current reading. Over-range values still show their actual watts. Missing or old samples show an em dash, not zero. A stale request retains the previous readings with a stale indicator.

Version 0.2.0 migrates the exact original v0.1 default source strings once; explicitly customized mappings are preserved. Users who intentionally use the old schema can restore their mappings in Settings after migration. For other systems, configure one independent AC source per inverter. Do not combine an aggregate and its constituents.

At a 1 s interval, one live SQL request reads the newest sample for each configured power source using InfluxDB's `selector_last` function; there is no historical chart query. If collectors write every 10 seconds, faster polling does not create new readings. Power sources can have different sample times; totals are sums of their latest available values, not synchronized snapshots. Daily counters are aggregated by max within the local day, not estimated from DC power. Blank energy mapping disables the metric.

## Validation

```sh
node tests/model.test.cjs
```

On the target machine, check the following manually:

- [ ] Demo mode renders and resizes correctly in Plasma 6, including the configured fractional display scale.
- [ ] Real server responds to SQL API with a restricted credential.
- [ ] Match solar, load and grid with Grafana over the same time window; verify the third inverter is included exactly once.
- [ ] Confirm W/kW conversion, daily kWh, time zone, negative grid export, zero and missing readings.
- [ ] Disconnect the network: cached values are marked stale, and reconnect restores live readings.
- [ ] Verify the three fixed-scale bars, custom labels, 1 s / 10 s refresh, and Grafana shortcut.
- [ ] Add to horizontal and vertical panels: check icon size, click-to-open, outside-click dismissal, paused hover tooltip, immediate update on reopen, and no requests while closed. Close during a request, reopen quickly, and check that desktop full view still works.
- [ ] Observe plasmashell CPU/RAM usage and rendering on the desktop.

Development: `plasmawindowed io.github.nattakritj.plasma-solar-monitor` (if installed) launches a standalone preview. The QML runtime and live database are not verified by the JavaScript unit tests.

Reference: [KDE Plasma widget docs](https://develop.kde.org/docs/plasma/widget/setup/) and [InfluxDB 3 SQL HTTP API](https://docs.influxdata.com/influxdb3/core/query-data/execute-queries/influxdb-v3-api/).

## Troubleshooting HTTP errors

The widget displays the server's error message and logs changed errors in the Plasma journal (configured token redacted). Check locally with:

```sh
journalctl --user -b --no-pager | grep -F '[Solar Monitor]' | tail -20
```

A 400 may indicate a malformed request or a SQL/schema error; the error text is needed to distinguish them. Never paste your token in a public issue.
