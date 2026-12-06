# MQTT Protocol Specification

This document defines the MQTT message format and protocol for the Dell T310 Management System.

## Overview

The system uses MQTT for remote commands, status updates, and telemetry. Most command/response payloads are **JSON**. Energy per-metric topics under `energy/victron/` and `energy/huawei/` use **plain-text scalars**; only `energy/victron/status` and `energy/huawei/status` are JSON snapshots.

A new ESP device adds its topic table here before it is called done. Status is `<domain>/<slug>/status` (JSON with `device`, `fw`, `ip`, `ota_port`, not retained, about every 30 s). Commands are `<domain>/<slug>/command/set`. The same payloads go to the Node-RED page and to `client/device_commands.py`. Broker `192.168.2.4:1883`, anonymous, QoS 1. Full checklist: [DEVICE_FIRMWARE_DEVELOPMENT.md](developer/DEVICE_FIRMWARE_DEVELOPMENT.md).

## Topics

### Command Topics (Client → Server)

| Topic | Purpose | QoS |
|-------|---------|-----|
| `dell/t310/command/boot` | Boot server | 1 |
| `dell/t310/command/shutdown` | Shutdown server | 1 |
| `dell/t310/command/status` | Request immediate status | 1 |
| `media/server/command/boot` | Boot media server (Tuya PCIe) | 1 |
| `media/server/command/shutdown` | Shutdown media server (SSH / Tuya force) | 1 |

### Status Topics (Server → Client)

| Topic | Purpose | QoS |
|-------|---------|-----|
| `dell/t310/status` | Server status updates | 1 |
| `dell/t310/response` | Command responses | 1 |
| `dell/t310/logs` | Log messages | 0 |
| `media/server/status` | Media server status | 1 |
| `media/server/health` | Healthchecks.io checks | 1 |
| `media/server/response` | Command responses | 1 |

### Automation host metrics (Domain: 900–999)

Published by `host-metrics-publisher.service` every ~15 s. See [HOST_METRICS.md](HOST_METRICS.md).

| Topic | Purpose | QoS |
|-------|---------|-----|
| `system/automation/status` | JSON snapshot (CPU, memory, load, disk `/` + `/data`) | 1 |
| `system/automation/cpu_pct` | CPU utilisation % | 1 |
| `system/automation/memory_pct` | Memory utilisation % | 1 |
| `system/automation/disk_root_pct` | Root filesystem `%` | 1 |
| `system/automation/disk_data_pct` | `/data` filesystem `%` | 1 |
| `system/automation/load1` | 1‑minute load average | 1 |

### Client PC Topics (Client ↔ Server)

| Topic | Purpose | QoS | Direction |
|-------|---------|-----|-----------|
| `clients/{client_id}/presence` | Client startup/shutdown notifications | 1 | Client → Server |
| `clients/{client_id}/heartbeat` | Client heartbeat messages | 1 | Client → Server |
| `clients/{client_id}/command/shutdown` | Client shutdown commands | 1 | Server → Client |
| `clients/{client_id}/response` | Client command responses | 1 | Client → Server |
| `automation/clients/status` | Automation status updates | 1 | Server → Server |

### SMS Gateway Topics (Domain: 500-599)

| Topic | Purpose | QoS | Direction |
|-------|---------|-----|-----------|
| `sms/gateway/command/send` | Send SMS command | 1 | Dashboard → Device |
| `sms/gateway/command/call` | Voice call, hang up, or 5-call alarm (`fw` ≥ 1.1.5) | 1 | Dashboard → Device |
| `sms/gateway/call/status` | Call progress (`state`, `to`, `attempt`, `times`, `alarm`, `detail`) | 1 | Device → Dashboard |
| `sms/gateway/status` | Fleet status JSON (`device`, `fw`, `ip`, `ota_port`, `wifi`, `mqtt`, `gsm`, `uptime_s`, `rssi`, `boot_count`, `timestamp`) | 1 | Device → Dashboard |
| `sms/gateway/status/timestamp` | Last status update (ISO8601) | 1 | Device → Dashboard |
| `sms/gateway/receive/from` | Phone number of received SMS | 1 | Device → Dashboard |
| `sms/gateway/receive/text` | Text content of received SMS | 1 | Device → Dashboard |
| `sms/gateway/receive/timestamp` | Timestamp when SMS was received | 1 | Device → Dashboard |
| `sms/gateway/send/response` | Send operation result | 1 | Device → Dashboard |
| `sms/gateway/send/timestamp` | Timestamp when SMS was sent | 1 | Device → Dashboard |
| `sms/gateway/ota/status` | OTA update status (`device`, `fw`, `state`, `detail`) | 1 | Device → Dashboard |
| `sms/gateway/ota/progress` | OTA update progress (`device`, `progress`, `total`, `percent`) | 1 | Device → Dashboard |
| `sms/gateway/watchdog/enroll` | Enroll or update a monitored device (`name`, optional `interval` s, default 60) | 1 | Device → SMS gateway |
| `sms/gateway/watchdog/delete` | Remove a monitored device (`name`) | 1 | Client → SMS gateway |
| `sms/gateway/watchdog/heartbeat` | Heartbeat for an enrolled device (`name`) | 1 | Device → SMS gateway |
| `sms/gateway/watchdog/status` | JSON array of enrolled devices (`name`, `interval`, `online`, `age`) | 1 | SMS gateway → Dashboard |
| `sms/command/received` | Internal: new SMS for command processing | 1 | Node-RED 511 → 514 |
| `sms/command/dispatch` | Authorized command for domain handlers (`channel`: sms\|whatsapp) | 1 | Node-RED 514/516 → 515 |
| `sms/command/reply` | Reply text(s) from domain handlers (`channel` preserved) | 1 | Node-RED 515 → 514/516 |
| `whatsapp/command/received` | Inbound WhatsApp text from Cloud API bridge | 1 | Bridge → Node-RED 516 |
| `whatsapp/command/send` | Outbound WhatsApp session text | 1 | Node-RED 516 → Bridge |
| `whatsapp/bridge/status` | WhatsApp bridge liveness | 1 | Bridge → subscribers |
| `irrigation/command/area_a` | Lawn program control (`ON`/`pause`/`resume`/`skip`) | 1 | SMS 515 → irrigation bridge |
| `irrigation/command/area_b` | Flowers program control (same payloads) | 1 | SMS 515 → irrigation bridge |

**Device self-registration (required for new ESP firmware):** each device copies [`sms_watchdog_client.h`](../device/templates/platformio-esp32/include/sms_watchdog_client.h) and publishes enroll then heartbeat on MQTT connect and on its ~30 s status cadence. `name` is the fleet id. The status topic marks a device offline after **2 × interval** with no heartbeat. From gateway `fw` 1.1.4, SMS waits until the device has been offline for **10 minutes**, then at most one “lost” text per device every **30 minutes**, plus one “online” text only if that lost text was sent. A short flap does not text. The enroll list is RAM-only (max 10); same name + same interval is a silent no-op (`fw` ≥ 1.1.3) so periodic re-enroll recovers after a gateway reboot without SMS spam. Full table drops new enrolls silently.

### 4-channel thyristor illumination (Domain: illumination/4ch-thyristor)

Published by the ESP32 firmware [PlatformIO_esp32-4ch-thyristor-board-illumination](https://github.com/tinel-c/PlatformIO_esp32-4ch-thyristor-board-illumination). The board is a zero-cross on/off switch (MOC3063 + BT137S), not a dimmer. Channels boot off. Commands are not retained, and the firmware does not restore a previous state. OTA forces every channel off before the write. See the device [README](../device/PlatformIO_esp32-4ch-thyristor-board-illumination/README.md) and the fleet tool [device_fleet.py](../scripts/status/device_fleet.py).

| Setting | Value |
|---------|--------|
| Client id | `PlatformIO_esp32-4ch-thyristor-board-illumination` |
| DHCP / ArduinoOTA hostname | `esp32-4ch-thyristor` |
| Broker | `192.168.2.4:1883`, anonymous |
| QoS | 1 |
| Retain | no |
| OTA port | 3232 |

| Topic | Direction | Payload |
|-------|-----------|---------|
| `illumination/4ch-thyristor/status` | Device → subscribers | JSON snapshot: `device`, `fw`, `outputs_enabled`, `ip`, `ota_port`, `channels` (`id` 1–4, `state` `on`\|`off`), `uptime_s`, `rssi` |
| `illumination/4ch-thyristor/command/set` | Client → device | `{"channel":1,"state":"on"\|"off"}`. `{"channel":0,"state":"off"}` turns every channel off |
| `illumination/4ch-thyristor/ota/status` | Device → subscribers | `{"device","fw","state":"started\|completed\|error","detail"}` |
| `illumination/4ch-thyristor/ota/progress` | Device → subscribers | `{"device","progress","total","percent"}` |

GPIO map (confirmed): RY1=IO32, RY2=IO25, RY3=IO27, RY4=IO12, status LED=IO5. With that map, `outputs_enabled` is true. `ip` and `ota_port` feed [scripts/status/device_fleet.py](../scripts/status/device_fleet.py) for automatic post-build OTA (fw ≥ 0.2.2 binds ArduinoOTA after STA has an IP; Windows fleet flash may fall back to espota on `192.168.2.4`).

**SMS watchdog (`fw` ≥ 0.2.3):** on MQTT connect and every status publish, the board calls `smsWatchdogRegister` with name `PlatformIO_esp32-4ch-thyristor-board-illumination` and interval 60 s (topics under `sms/gateway/watchdog/*` above).

Node-RED page: `/dashboard/illumination` from [nodered/flows/330-4ch-thyristor-illumination.json](../nodered/flows/330-4ch-thyristor-illumination.json). Deploy with `node nodered/live-connection/scripts/deploy-flow-330.mjs`.

The blue LED on IO5 is the Wi-Fi indicator (`fw` ≥ 0.2.7), not a channel lamp. It is lit when the pin is low. Associated: lit, with an 80 ms dark wink every 2 s. Joining: 100 ms blink for 3 s after `WiFi.begin`. Down: 500 ms blink. Failure (no SSID, connect failed, or link lost): two short flashes every 1.2 s. New ESP devices copy [device/templates/platformio-esp32/include/wifi_status_led.h](../device/templates/platformio-esp32/include/wifi_status_led.h).

### Main gate (Domain: gate/main and MainGate)

The ESP8266 firmware [PlatformIO_ESP8266_Main_Entry](https://github.com/tinel-c/PlatformIO_ESP8266_Main_Entry) keeps the existing `MainGate/CMD/*` and `MainGate/STAT/*` relay topics. From `fw` 1.0.0 it also publishes a fleet snapshot and accepts ArduinoOTA.

| Setting | Value |
|---------|--------|
| Client id | `PlatformIO_ESP8266_Main_Entry` |
| DHCP / ArduinoOTA hostname | `esp8266-main-gate` |
| OTA port | 8266 |
| Status LED | GPIO2, lit when low |

| Topic | Direction | Payload |
|-------|-----------|---------|
| `gate/main/status` | Device → fleet | JSON: `device`, `fw`, `ip`, `ota_port` (not retained) |
| `MainGate/CMD/Relay3` | Dashboard → device | `ON` / `OFF` gate pulse. Unchanged |
| `MainGate/STAT/reccurentStatusRelay4` | Device → Node-RED | `ON` / `OFF`. Still the Node-RED liveness topic |

`flash` is true. Later updates are `pio run -e esp12e` when `gate/main/status` has a fresh `ip`. OTA start forces Relay 3 off. Mains-off mode drops Wi-Fi, so OTA runs only while mains is on.

### Victron Energy Topics (Domain: energy/victron)

Published by **`victron-mqtt-publisher.service`** on the automation server (`scripts/victron_mqtt_publisher.py`). The service polls the Cerbo GX via **Modbus TCP** every **10 seconds** (configurable) and publishes to the central MQTT broker.

| Setting | Default | Config |
|---------|---------|--------|
| Topic prefix | `energy/victron` | `VICTRON_MQTT_PREFIX` in [device/victron-multiplus-ii/config/.env](../device/victron-multiplus-ii/config/.env) |
| Poll interval | `10` s | `VICTRON_MODBUS_POLL_INTERVAL` |
| QoS | `1` | `VICTRON_MQTT_QOS` |
| Broker | root `config/.env` | `MQTT_BROKER_HOST`, `MQTT_BROKER_PORT`, credentials |

**Direction:** Server → subscribers (Node-RED, dashboards, automations). Messages are **not retained**.

#### Per-metric topics (always published)

| Topic | Payload type | Unit | Description |
|-------|--------------|------|-------------|
| `energy/victron/battery/voltage` | number | V | Battery voltage (system register 840) |
| `energy/victron/battery/soc` | integer | % | State of charge (register 843) |
| `energy/victron/battery/power` | signed integer | W | Battery power; positive = charging (register 842) |
| `energy/victron/grid/power_l1` | signed integer | W | Grid L1 power; positive = import, negative = export (register 820) |
| `energy/victron/pv/dc_power` | integer | W | PV DC power (register 850) |
| `energy/victron/pv/dc_current` | number | A | PV DC current (register 851) |
| `energy/victron/pv/ac_output_l1` | integer | W | AC-coupled PV on inverter output L1 (register 808) |
| `energy/victron/pv/ac_grid_l1` | integer | W | AC-coupled PV on grid L1 (register 811) |
| `energy/victron/load/consumption_l1` | integer | W | AC consumption L1 (register 817) |
| `energy/victron/load/output_l1` | signed integer | W | VE.Bus AC output L1 power (register 878) |
| `energy/victron/load/input_l1` | signed integer | W | VE.Bus AC input L1 power (register 872) |
| `energy/victron/inverter/ac_in_voltage_l1` | number | V | AC input voltage L1 (VE.Bus register 3) |
| `energy/victron/inverter/ac_in_power_l1` | signed integer | W | AC input power L1 (VE.Bus register 12) |
| `energy/victron/inverter/ac_out_power_l1` | signed integer | W | AC output power L1 (VE.Bus register 23) |
| `energy/victron/inverter/dc_voltage` | number | V | DC voltage (VE.Bus register 26) |
| `energy/victron/inverter/state` | string | — | Human-readable inverter state (e.g. `Passthru`, `Inverting`) |
| `energy/victron/inverter/state_code` | integer | — | Raw VE.Bus state code (register 31) |
| `energy/victron/inverter/grid_lost` | boolean | — | `True` when grid lost alarm active (register 64 = 2) |

Per-metric payloads are **plain text** (not JSON): numbers as decimal strings, booleans as `True`/`False`.

#### Aggregate snapshot

| Topic | Purpose | QoS |
|-------|---------|-----|
| `energy/victron/status` | Full JSON snapshot of all metrics below | 1 |

#### Optional topics (when hardware is detected or configured)

Published only when an MPPT solar charger is found on Modbus (auto-scan or `VICTRON_SOLARCHARGER_UNIT_ID`):

| Topic | Payload type | Unit | Description |
|-------|--------------|------|-------------|
| `energy/victron/solar/pv_voltage` | number | V | MPPT PV voltage |
| `energy/victron/solar/charge_current` | number | A | Charge current |
| `energy/victron/solar/pv_power` | number | W | PV power |
| `energy/victron/solar/yield_today` | number | kWh | Yield today |
| `energy/victron/solar/state` | string | — | Charger state (e.g. `Bulk`, `Float`) |

Published only when `VICTRON_PVINVERTER_UNIT_ID` is set in device config:

| Topic | Payload type | Unit | Description |
|-------|--------------|------|-------------|
| `energy/victron/pvinverter/ac_power_l1` | integer | W | Grid-tie PV AC power L1 |
| `energy/victron/pvinverter/ac_voltage_l1` | number | V | AC voltage L1 |
| `energy/victron/pvinverter/ac_current_l1` | number | A | AC current L1 |
| `energy/victron/pvinverter/position` | string | — | Meter position (`AC input 1`, `AC output`, `AC input 2`) |

#### Automation topics (PV headroom — every poll)

Computed as **`headroom_w = pv_power_w − consumption_l1_w`**. PV power uses the grid-tie PV inverter register when configured (`VICTRON_PVINVERTER_UNIT_ID`); otherwise system PV (AC output, AC grid, DC, or MPPT).

| Topic | Payload type | Description |
|-------|--------------|-------------|
| `energy/victron/automation/pv_power_w` | integer | PV production used in the calculation (W) |
| `energy/victron/automation/consumption_l1_w` | integer | AC consumption L1 (W) |
| `energy/victron/automation/headroom_w` | signed integer | Surplus (+) or deficit (−); **positive → discretionary loads OK** |
| `energy/victron/automation/can_add_load` | boolean | `True` when `headroom_w > VICTRON_AUTOMATION_MIN_HEADROOM_W` (default 0) |
| `energy/victron/automation/pv_source` | string | Register used for PV (e.g. `pv.ac_output_l1`, `pvinverter.ac_power_l1`) |
| `energy/victron/automation/discretionary_load/state` | JSON (retained) | Dashboard/automation state: `{ "enabled": bool, "action", "source", "updated_at", "headroom_w" }` |

The `automation` object is also included in `energy/victron/status`.

#### Discretionary load commands (Node-RED dashboard → automation)

Published when the Energy dashboard **Start** / **Stop discretionary** buttons are used (flow **811**). Downstream automations (e.g. relay control, AC contactor) should subscribe to these topics.

| Topic | Payload | Description |
|-------|---------|-------------|
| `energy/victron/command/discretionary/start` | JSON | `{ "action": "start", "source": "nodered", "timestamp": "ISO8601", "enabled": true }` |
| `energy/victron/command/discretionary/stop` | JSON | `{ "action": "stop", "source": "nodered", "timestamp": "ISO8601", "enabled": false }` |

**Start** is only enabled in the UI when `can_add_load` is true; **Stop** is always available.

#### Solar forecast topics (Open-Meteo — Lunca Cetătui, Iași)

Published by **`victron-solar-forecast-publisher.service`** (default every **30 min**). Location: `VICTRON_FORECAST_LAT/LON` (default 47.0966, 27.5632).

| Topic | Format | Description |
|-------|--------|-------------|
| `energy/victron/forecast/solar/current` | JSON | Current shortwave/direct/diffuse irradiance (W/m²), `is_day` |
| `energy/victron/forecast/solar/hourly` | JSON | Next 48 h hourly irradiance series |
| `energy/victron/forecast/solar/daily` | JSON | Daily radiation sum (MJ/m² and kWh/m²) + sunshine duration |
| `energy/victron/forecast/solar/radiation_wm2` | number | Current shortwave radiation (W/m²) |
| `energy/victron/forecast/solar/today_sum_kwh_m2` | number | Forecast total today (kWh/m²) |
| `energy/victron/forecast/solar/is_day` | boolean | Daylight flag at forecast location |

See [device/victron-multiplus-ii/README.md](../device/victron-multiplus-ii/README.md) for Cerbo GX setup, Modbus Unit IDs, and deployment.

**Node-RED dashboard:** import `nodered/flows/800-energy-base-config.json` and `811-victron-energy-status.json`. See [ENERGY_NODE_RED.md](../ENERGY_NODE_RED.md).

### Huawei Energy Topics (Domain: energy/huawei)

Published by **`huawei-mqtt-publisher.service`** on the automation server. Polls the SUN2000 via **Modbus TCP** over USB WiFi → inverter AP (`192.168.200.1:6607`, unit ID `0`) every **10 seconds** (configurable).

| Setting | Default | Config |
|---------|---------|--------|
| Topic prefix | `energy/huawei` | `HUAWEI_MQTT_PREFIX` in [device/huawei-inverter/config/.env](../device/huawei-inverter/config/.env) |
| Poll interval | `10` s | `HUAWEI_MODBUS_POLL_INTERVAL` |
| QoS | `1` | `HUAWEI_MQTT_QOS` |
| Broker | root `config/.env` | `MQTT_BROKER_HOST`, `MQTT_BROKER_PORT`, credentials |

**Direction:** Server → subscribers (Node-RED **821**, Telegram **822**, watchdog **90**). Messages are **not retained** (except none by default).

#### Per-metric topics

| Topic | Payload type | Unit | Description |
|-------|--------------|------|-------------|
| `energy/huawei/device/model` | string | — | Inverter model (e.g. `SUN2000-6KTL-L1`) |
| `energy/huawei/device/serial` | string | — | Serial number |
| `energy/huawei/device/rated_power_w` | integer | W | Rated power |
| `energy/huawei/pv/string1_voltage` | number | V | PV string 1 voltage |
| `energy/huawei/pv/string1_current` | number | A | PV string 1 current |
| `energy/huawei/pv/string2_voltage` | number | V | PV string 2 voltage |
| `energy/huawei/pv/string2_current` | number | A | PV string 2 current |
| `energy/huawei/pv/input_power` | integer | W | DC input power |
| `energy/huawei/inverter/active_power` | integer | W | AC active power |
| `energy/huawei/inverter/grid_frequency` | number | Hz | Grid frequency |
| `energy/huawei/inverter/daily_yield` | number | kWh | Daily yield |

Per-metric payloads are **plain text** scalars (not JSON).

#### Aggregate snapshot

| Topic | Purpose | QoS |
|-------|---------|-----|
| `energy/huawei/status` | Full JSON snapshot (`device`, `pv`, `inverter`, `timestamp`, `source`) | 1 |

See [device/huawei-inverter/README.md](../device/huawei-inverter/README.md) for WiFi AP setup and Modbus probe.

**Node-RED:** import `821-huawei-energy-status.json`, `822-huawei-energy-telegram.json`. Telegram: `/huawei_status`, `/huawei_help`.

### Energy Consumers Topics (Domain: energy/consumers)

Published by **`energy-consumers-publisher.service`** on the automation server.

| Type | Data path |
|------|-----------|
| `tuya_meter` | Poll **tinytuya** every `poll_interval_s` (default 30 s). Credentials from `config/tuya_devices.json`. |
| `tasmota_meter` | Subscribe to `tele/<tasmota_topic>/SENSOR`, `stat/<topic>/POWER`, `tele/<topic>/LWT`; no Tuya credentials. |

Registry: [device/energy-consumers/config/consumers_registry.yaml](../device/energy-consumers/config/consumers_registry.yaml). See [docs/ENERGY_CONSUMER_ADD.md](ENERGY_CONSUMER_ADD.md).

| Setting | Default | Config |
|---------|---------|--------|
| Topic prefix | `energy/consumers/<id>` | `mqtt_prefix` in [device/energy-consumers/config/consumers_registry.yaml](../device/energy-consumers/config/consumers_registry.yaml) |
| Poll interval | `30` s | `poll_interval_s` per consumer |
| Registry | `consumers_registry.yaml` | See [docs/ENERGY_CONSUMER_ADD.md](ENERGY_CONSUMER_ADD.md) |

**Direction:** Server → subscribers (Node-RED **840**). Commands on `energy/consumers/<id>/command/switch` are publisher-subscribed.

#### Per-consumer topics

| Topic | Payload type | Retain | Description |
|-------|--------------|--------|-------------|
| `energy/consumers/<id>/status` | JSON | yes | Full snapshot: `power_w`, `energy_kwh`, `voltage_v`, `current_a`, `online`, `timestamp`, `source`, `extra` — see below |
| `energy/consumers/<id>/power_w` | number | no | Optional scalar watts |
| `energy/consumers/<id>/energy_kwh` | number | no | Optional cumulative kWh |
| `energy/consumers/<id>/response` | JSON | no | Switch command result |

#### Commands

| Topic | Direction | Payload |
|-------|-----------|---------|
| `energy/consumers/<id>/command/switch` | Client → publisher | `{"action":"on"\|"off"\|"toggle","source":"nodered"}` |

#### Status `extra` fields (when available)

| Field | Consumers | Description |
|-------|-----------|-------------|
| `switch_on` | Tuya, Tasmota | Relay state |
| `temperature_c` | Tongou breakers | Breaker temperature (°C) |
| `breaker_state`, `run_mode` | Tongou breakers | Breaker metadata |
| `phase_source` | Tongou (`tongou_cloud`), Tasmota (`tasmota_sensor`) | V/I/P data path |
| `energy_today`, `energy_yesterday` | Tasmota | Daily kWh from `ENERGY` |
| `energy_period` | Tasmota | Wh since last telemetry |
| `energy_factor`, `energy_apparentpower`, `energy_reactivepower` | Tasmota | Power quality |
| `energy_totalstarttime` | Tasmota | Meter cumulative start time |
| `tasmota_time`, `tasmota_topic` | Tasmota | Device timestamp and MQTT topic |

See [device/energy-consumers/README.md](../device/energy-consumers/README.md), [ENERGY_CONSUMER_ADD.md](ENERGY_CONSUMER_ADD.md), [TONGOU_BREAKER_DPS.md](TONGOU_BREAKER_DPS.md), and [devices/garden-power-hut/README.md](../device/energy-consumers/devices/garden-power-hut/README.md).

**Node-RED:** flow `840-energy-consumers.json` (generated). Regenerate: `node nodered/live-connection/scripts/generate-flow-840.mjs`. Deploy: `deploy-flow-840.mjs`.

### Grundfos SCALA1 Topics (Domain: water/grundfos/scala1) — **planned**

> **Status: planned** — topic layout and payloads below are the **target spec**. The publisher is scaffolding only until BLE GATT UUIDs are captured on site. See [GRUNDGOS_SCALA1.md](GRUNDGOS_SCALA1.md).

When enabled, published by **`grundfos-scala1-mqtt-publisher.service`** on the automation server. Polls the SCALA1 via **Bluetooth Low Energy** every **15 seconds** (configurable). Requires `SCALA1_BLE_ADDRESS` and GATT UUID mapping from [device/grundfos-scala1/docs/BLE_PROTOCOL.md](../device/grundfos-scala1/docs/BLE_PROTOCOL.md).

| Setting | Default | Config |
|---------|---------|--------|
| Topic prefix | `water/grundfos/scala1` | `SCALA1_MQTT_PREFIX` in [device/grundfos-scala1/config/.env](../device/grundfos-scala1/config/.env) |
| Poll interval | `15` s | `SCALA1_POLL_INTERVAL` |
| QoS | `1` | `SCALA1_MQTT_QOS` |
| Broker | root `config/.env` | `MQTT_BROKER_HOST`, `MQTT_BROKER_PORT`, credentials |

**Direction:** Server → subscribers (Node-RED **412**, Telegram **413**, watchdog **90**). Command topic `water/grundfos/scala1/command` is server-subscribed when BLE control is configured.

#### Per-metric topics

| Topic | Payload type | Unit | Description |
|-------|--------------|------|-------------|
| `water/grundfos/scala1/running` | boolean | — | Pump running (when decoded) |
| `water/grundfos/scala1/pressure_bar` | number | bar | Outlet pressure |
| `water/grundfos/scala1/flow_m3h` | number | m³/h | Flow rate |
| `water/grundfos/scala1/power_w` | integer | W | Motor power |
| `water/grundfos/scala1/alarm_code` | integer | — | Alarm code (0 = none) |
| `water/grundfos/scala1/mode` | string | — | Operating mode |
| `water/grundfos/scala1/device/model` | string | — | Model label |
| `water/grundfos/scala1/device/serial` | string | — | Serial number |

#### Aggregate snapshot

| Topic | Purpose | QoS |
|-------|---------|-----|
| `water/grundfos/scala1/status` | Full JSON snapshot | 1 |

#### Commands

| Topic | Direction | Payload |
|-------|-----------|---------|
| `water/grundfos/scala1/command` | Client → publisher | `{"action":"start"\|"stop"\|"reset_alarm"}` |
| `water/grundfos/scala1/response` | Publisher → client | `{"action":"...","success":true\|false,...}` |

See [device/grundfos-scala1/README.md](../device/grundfos-scala1/README.md).

**Node-RED:** import `412-grundfos-scala1-status.json`, `413-grundfos-scala1-telegram.json` (after `400-irrigation-base-config.json`). Telegram: `/scala1_status`, `/scala1_start`, `/scala1_stop`, `/scala1_help`.

---

## Message Schemas

### Boot Command

**Topic:** `dell/t310/command/boot`

**Schema:**
```json
{
  "action": "boot",
  "method": "wol|ipmi",
  "timestamp": "ISO8601 timestamp",
  "request_id": "unique identifier"
}
```

**Fields:**

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `action` | string | Yes | Must be "boot" |
| `method` | string | Yes | Boot method: "wol" or "ipmi" |
| `timestamp` | string | Yes | ISO8601 timestamp |
| `request_id` | string | Yes | Unique request identifier |

**Example:**
```json
{
  "action": "boot",
  "method": "wol",
  "timestamp": "2025-12-25T20:00:00+02:00",
  "request_id": "boot-20251225-001"
}
```

---

### Shutdown Command

**Topic:** `dell/t310/command/shutdown`

**Schema:**
```json
{
  "action": "shutdown",
  "type": "graceful|force",
  "timeout": 300,
  "timestamp": "ISO8601 timestamp",
  "request_id": "unique identifier"
}
```

**Fields:**

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `action` | string | Yes | Must be "shutdown" |
| `type` | string | Yes | Shutdown type: "graceful" or "force" |
| `timeout` | integer | No | Timeout in seconds (default: 300) |
| `timestamp` | string | Yes | ISO8601 timestamp |
| `request_id` | string | Yes | Unique request identifier |

**Example:**
```json
{
  "action": "shutdown",
  "type": "graceful",
  "timeout": 300,
  "timestamp": "2025-12-25T20:00:00+02:00",
  "request_id": "shutdown-20251225-001"
}
```

---

### Status Request

**Topic:** `dell/t310/command/status`

**Schema:**
```json
{
  "action": "status",
  "timestamp": "ISO8601 timestamp",
  "request_id": "unique identifier"
}
```

**Example:**
```json
{
  "action": "status",
  "timestamp": "2025-12-25T20:00:00+02:00",
  "request_id": "status-20251225-001"
}
```

---

### Status Update

**Topic:** `dell/t310/status`

**Schema:**
```json
{
  "timestamp": "ISO8601 timestamp",
  "server_name": "string",
  "server_state": "online|offline|booting|shutting_down|error",
  "power_status": "on|off",
  "uptime": 3600,
  "uptime_formatted": "1h 0m",
  "cpu_usage": 45.2,
  "memory_usage": 62.8,
  "memory_total_gb": 16.0,
  "memory_used_gb": 10.0,
  "disk_usage": 75.5,
  "disk_total_gb": 500.0,
  "disk_used_gb": 377.5,
  "temperature": 45
}
```

**Fields:**

| Field | Type | Description |
|-------|------|-------------|
| `timestamp` | string | ISO8601 timestamp of status |
| `server_name` | string | Server name |
| `server_state` | string | Current state: online, offline, booting, shutting_down, error |
| `power_status` | string | Power status: on or off |
| `uptime` | integer | Uptime in seconds (null if offline) |
| `uptime_formatted` | string | Human-readable uptime |
| `cpu_usage` | float | CPU usage percentage (null if offline) |
| `memory_usage` | float | Memory usage percentage (null if offline) |
| `memory_total_gb` | float | Total memory in GB |
| `memory_used_gb` | float | Used memory in GB |
| `disk_usage` | float | Disk usage percentage (null if offline) |
| `disk_total_gb` | float | Total disk space in GB |
| `disk_used_gb` | float | Used disk space in GB |
| `temperature` | integer | System temperature in Celsius (null if unavailable) |

**Example:**
```json
{
  "timestamp": "2025-12-25T20:00:00+02:00",
  "server_name": "Dell T310",
  "server_state": "online",
  "power_status": "on",
  "uptime": 86400,
  "uptime_formatted": "1d 0h 0m",
  "cpu_usage": 25.5,
  "memory_usage": 45.2,
  "memory_total_gb": 16.0,
  "memory_used_gb": 7.2,
  "disk_usage": 60.5,
  "disk_total_gb": 500.0,
  "disk_used_gb": 302.5,
  "temperature": 42
}
```

---

### Command Response

**Topic:** `dell/t310/response`

**Schema:**
```json
{
  "request_id": "string",
  "action": "boot|shutdown|status",
  "success": true,
  "message": "string",
  "timestamp": "ISO8601 timestamp"
}
```

**Fields:**

| Field | Type | Description |
|-------|------|-------------|
| `request_id` | string | Original request ID |
| `action` | string | Action that was performed |
| `success` | boolean | Whether action succeeded |
| `message` | string | Human-readable message |
| `timestamp` | string | ISO8601 timestamp of response |

**Example (Success):**
```json
{
  "request_id": "boot-20251225-001",
  "action": "boot",
  "success": true,
  "message": "Server boot initiated successfully via WOL",
  "timestamp": "2025-12-25T20:00:05+02:00"
}
```

**Example (Failure):**
```json
{
  "request_id": "shutdown-20251225-001",
  "action": "shutdown",
  "success": false,
  "message": "Failed to shutdown server via IPMI: Connection timeout",
  "timestamp": "2025-12-25T20:00:05+02:00"
}
```

---

### Client Presence Message

**Topic:** `clients/{client_id}/presence`

**Schema:**
```json
{
  "status": "online|offline",
  "hostname": "string",
  "client_id": "string",
  "timestamp": "ISO8601 timestamp",
  "ip_address": "string",
  "reason": "string (optional)"
}
```

**Fields:**

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `status` | string | Yes | Client status: "online" or "offline" |
| `hostname` | string | Yes | Windows hostname |
| `client_id` | string | Yes | Unique client identifier |
| `timestamp` | string | Yes | ISO8601 timestamp |
| `ip_address` | string | Yes | Client IP address |
| `reason` | string | No | Reason for offline (e.g., "connection_lost") |

**Example (Online):**
```json
{
  "status": "online",
  "hostname": "DESKTOP-ABC123",
  "client_id": "desktop-abc123",
  "timestamp": "2026-01-06T17:30:00+02:00",
  "ip_address": "192.168.1.50"
}
```

**Example (Offline):**
```json
{
  "status": "offline",
  "hostname": "DESKTOP-ABC123",
  "client_id": "desktop-abc123",
  "timestamp": "2026-01-06T18:30:00+02:00",
  "ip_address": "192.168.1.50"
}
```

---

### Client Heartbeat Message

**Topic:** `clients/{client_id}/heartbeat`

**Schema:**
```json
{
  "client_id": "string",
  "hostname": "string",
  "timestamp": "ISO8601 timestamp",
  "uptime": 3600
}
```

**Fields:**

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `client_id` | string | Yes | Unique client identifier |
| `hostname` | string | Yes | Windows hostname |
| `timestamp` | string | Yes | ISO8601 timestamp |
| `uptime` | integer | Yes | System uptime in seconds |

**Example:**
```json
{
  "client_id": "desktop-abc123",
  "hostname": "DESKTOP-ABC123",
  "timestamp": "2026-01-06T17:31:00+02:00",
  "uptime": 3600
}
```

---

### Client Shutdown Command

**Topic:** `clients/{client_id}/command/shutdown`

**Schema:**
```json
{
  "action": "shutdown",
  "type": "graceful|force",
  "timestamp": "ISO8601 timestamp",
  "request_id": "unique identifier"
}
```

**Fields:**

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `action` | string | Yes | Must be "shutdown" |
| `type` | string | Yes | Shutdown type: "graceful" or "force" |
| `timestamp` | string | Yes | ISO8601 timestamp |
| `request_id` | string | Yes | Unique request identifier |

**Example (Graceful):**
```json
{
  "action": "shutdown",
  "type": "graceful",
  "timestamp": "2026-01-09T15:30:00+02:00",
  "request_id": "shutdown-desktop-abc123-1736429400"
}
```

**Example (Force):**
```json
{
  "action": "shutdown",
  "type": "force",
  "timestamp": "2026-01-09T15:30:00+02:00",
  "request_id": "shutdown-desktop-abc123-1736429400"
}
```

**Behavior:**
- **Graceful**: Attempts to save all open applications before shutting down (30 second delay)
- **Force**: Immediate shutdown without saving (5 second delay)

---

### Client Shutdown Response

**Topic:** `clients/{client_id}/response`

**Schema:**
```json
{
  "request_id": "string",
  "action": "shutdown",
  "success": true,
  "message": "string",
  "timestamp": "ISO8601 timestamp",
  "client_id": "string",
  "hostname": "string"
}
```

**Fields:**

| Field | Type | Description |
|-------|------|-------------|
| `request_id` | string | Original request ID from shutdown command |
| `action` | string | Action performed ("shutdown") |
| `success` | boolean | Whether action succeeded |
| `message` | string | Human-readable status message |
| `timestamp` | string | ISO8601 timestamp of response |
| `client_id` | string | Client identifier |
| `hostname` | string | Windows hostname |

**Example (Acknowledged):**
```json
{
  "request_id": "shutdown-desktop-abc123-1736429400",
  "action": "shutdown",
  "success": true,
  "message": "Shutdown command acknowledged, will shutdown in 30 seconds",
  "timestamp": "2026-01-09T15:30:01+02:00",
  "client_id": "desktop-abc123",
  "hostname": "DESKTOP-ABC123"
}
```

---

## Tapo Camera Messages

ICMP health via `camera-ping-watchdog.service`. ONVIF/RTSP only on request.
Topic prefix: `CAMERA_N_MQTT_PREFIX` (default `garden/camera/{slug}`).

Setup: [TAPO_CAMERA.md](TAPO_CAMERA.md)

### Camera Health

**Topic:** `garden/camera/{slug}/health`

**Payload:** plain text — `online` or `offline` (retained). Published from **ICMP ping** (~60 s).

**Watchdog (flow 612):** Missing `online` for **3 minutes** → offline Telegram alert. Explicit `offline` alerts immediately.

**Example:**

```text
garden/camera/frontHouse/health online
```

---

### Camera Snapshot (on request)

**Topic:** `garden/camera/{slug}/snapshot`

Published **only** after `garden/camera/{slug}/command/snapshot` (or Watchdog **Capture**).

```json
{
  "timestamp": "ISO8601",
  "slug": "frontHouse",
  "camera_name": "Front House",
  "content_type": "image/jpeg",
  "image_url": "/camera-snapshots/frontHouse.jpg",
  "source": "on_request"
}
```

JPEG files: `data/camera-snapshots/`. Flow **613** serves `http://<host>:1880/camera-snapshots/{slug}.jpg`.

**Command topics:**

| Topic | Action |
|-------|--------|
| `garden/camera/{slug}/command/snapshot` | One ONVIF/RTSP JPEG |
| `garden/camera/{slug}/command/probe` | One ONVIF GetDeviceInformation |
| `garden/camera/{slug}/command/result` | JSON success/failure |

---

### Camera Event

**Topic:** `garden/camera/{slug}/event`

**Not produced** by `camera-ping-watchdog` (continuous ONVIF PullPoint removed). Schema retained for any future optional publisher:

```json
{
  "timestamp": "ISO8601 timestamp",
  "camera_name": "string",
  "event": "motion | person | unknown",
  "state": "active | inactive",
  "raw_topic": "string",
  "details": {}
}
```

**Fields:**

| Field | Type | Description |
|-------|------|-------------|
| `timestamp` | string | Event time (ISO8601) |
| `camera_name` | string | Display name from `CAMERA_N_NAME` |
| `event` | string | Detection type |
| `state` | string | `active` when motion/person starts; Node-RED alerts on active only |
| `raw_topic` | string | ONVIF topic (e.g. `RuleEngine/CellMotionDetector/Motion`) |
| `details` | object | ONVIF SimpleItem fields (`IsMotion`, `IsInside`, etc.) |

**Example (motion active):**

```json
{
  "timestamp": "2026-07-05T09:30:00",
  "camera_name": "Front Gate",
  "event": "motion",
  "state": "active",
  "raw_topic": "RuleEngine/CellMotionDetector/Motion",
  "details": { "IsMotion": "true" }
}
```

---

## SMS Gateway Messages

### Send SMS Command

**Topic:** `sms/gateway/command/send`

**Schema:**
```json
{
  "to": "string",
  "text": "string"
}
```

**Fields:**

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `to` | string | Yes | Phone number with country code (e.g., "+1234567890") |
| `text` | string | Yes | SMS message text (max 160 characters recommended) |

**Example:**
```json
{
  "to": "+1234567890",
  "text": "Server is online and running normally."
}
```

---

### SMS Send Response

**Topic:** `sms/gateway/send/response`

**Schema:**
```json
{
  "success": true,
  "to": "string",
  "timestamp": "ISO8601 timestamp"
}
```

**Fields:**

| Field | Type | Description |
|-------|------|-------------|
| `success` | boolean | Whether SMS was sent successfully |
| `to` | string | Phone number that received the SMS |
| `timestamp` | string | ISO8601 timestamp when SMS was sent |

**Example (Success):**
```json
{
  "success": true,
  "to": "+1234567890",
  "timestamp": "2026-01-25T17:00:00+00:00"
}
```

**Example (Failure):**
```json
{
  "success": false,
  "to": "+1234567890",
  "timestamp": "2026-01-25T17:00:00+00:00"
}
```

### Voice call (`fw` ≥ 1.1.5)

**Topic:** `sms/gateway/command/call`

```json
{ "action": "call", "to": "40740244845" }
```

| `action` | Behavior |
|----------|----------|
| `call` | Dial `to` and stay connected until `hangup`, or 60 s |
| `hangup` | Hang up now and cancel an alarm |
| `alarm` | Dial `to` five times. Each attempt rings about 15 s, then the modem hangs up |

`to` is digits. The gateway adds `+` if it is missing.

**Topic:** `sms/gateway/call/status`

```json
{ "state": "ringing", "to": "+40740244845", "attempt": 2, "times": 5, "alarm": true, "detail": "Ringing 2 of 5" }
```

`state` is `dialing`, `ringing`, `hungup`, or `error`.

---

### SMS Receive Messages

**Topic:** `sms/gateway/receive/from` and `sms/gateway/receive/text`

**Schema (from topic):**
```
Phone number string (e.g., "+1234567890")
```

**Schema (text topic):**
```
SMS message text string
```

**Note:** These are published as separate topics. The timestamp is published to `sms/gateway/receive/timestamp`.

### SMS Command Received (Internal Node-RED)

**Topic:** `sms/command/received`

**Schema:** JSON string with `messages`, `messageCount`, `latest` fields. Flow 511 publishes; Flow 514 subscribes for command processing.

### SMS Command Dispatch / Reply (Internal Node-RED)

**Topic:** `sms/command/dispatch` (514/516 → 515)

```json
{
  "from": "40740244845",
  "command": "energy_status",
  "args": [],
  "originalText": "ENERGY STATUS",
  "channel": "sms"
}
```

`channel` is `whatsapp` when dispatched from flow 516; omitted or `sms` from flow 514. Flow 515 defaults missing channel to `sms`.

**Topic:** `sms/command/reply` (515 → 514/516)

```json
{ "to": "40740244845", "text": "Victron SOC 84% ...", "channel": "sms" }
```

Flow 514 publishes `sms/gateway/command/send` for `channel` missing/`sms` (3 s delay, then 1 message per 5 s). Flow 516 publishes `whatsapp/command/send` when `channel` is `whatsapp`. Full command grammar: [SMS_INTERFACE.md](SMS_INTERFACE.md). WhatsApp setup: [WHATSAPP_INTERFACE.md](WHATSAPP_INTERFACE.md).

### WhatsApp Cloud API bridge

**Topics:** `whatsapp/command/received`, `whatsapp/command/send`, `whatsapp/bridge/status`

Bridge service `whatsapp-cloud-bridge.service` on the automation host. Inbound payload: `{ from, text, timestamp, message_id }`. Outbound: `{ to, text }`.

### Irrigation program bridge

**Topics:** `irrigation/command/area_a`, `irrigation/command/area_b`

**Payload:** string `ON` | `pause` | `resume` | `skip` (same as dashboard Start / Pause / Resume / Skip). Bridged into the sprinkler run-gate / timerctl nodes on the irrigation tab.

---

**Example Usage:**
```bash
# Monitor received SMS
mosquitto_sub -h localhost -t "sms/gateway/receive/+" -v
```

**Example Messages:**
- `sms/gateway/receive/from`: `"+1234567890"`
- `sms/gateway/receive/text`: `"Hello from phone!"`
- `sms/gateway/receive/timestamp`: `"2026-01-25T17:05:00+00:00"`

---

## Victron Energy Messages

Published by `victron-mqtt-publisher.service` every poll cycle (default **10 s**). Topic prefix defaults to `energy/victron`; override with `VICTRON_MQTT_PREFIX`.

### Status Snapshot

**Topic:** `energy/victron/status`

**Schema:**
```json
{
  "timestamp": "ISO8601 UTC timestamp",
  "source": "victron_modbus",
  "battery": {
    "voltage_v": 52.3,
    "soc_pct": 91,
    "power_w": -450
  },
  "grid": {
    "power_l1_w": 32
  },
  "pv": {
    "dc_power_w": 0,
    "dc_current_a": 0.0,
    "ac_output_l1_w": 3100,
    "ac_grid_l1_w": 0
  },
  "load": {
    "consumption_l1_w": 2163,
    "output_l1_w": 2200,
    "input_l1_w": 50
  },
  "inverter": {
    "ac_in_voltage_l1_v": 230.5,
    "ac_in_power_l1_w": 50,
    "ac_out_power_l1_w": 2150,
    "dc_voltage_v": 52.30,
    "state_code": 8,
    "state": "Passthru",
    "grid_lost": false
  },
  "solar_charger": null,
  "pv_inverter": null,
  "automation": {
    "pv_power_w": 3100,
    "pv_source": "pv.ac_output_l1",
    "consumption_l1_w": 2163,
    "headroom_w": 937,
    "can_add_load": true,
    "min_headroom_w": 0
  }
}
```

**Fields:**

| Field | Type | Description |
|-------|------|-------------|
| `timestamp` | string | UTC ISO8601 time of the poll |
| `source` | string | Always `"victron_modbus"` |
| `battery` | object | Voltage (V), SoC (%), power (W) |
| `grid` | object | Grid L1 power (W); signed — import positive, export negative |
| `pv` | object | DC and AC-coupled PV metrics (W / A) |
| `load` | object | Consumption and VE.Bus input/output power (W) |
| `inverter` | object | AC/DC electrical values, state name/code, grid-lost flag |
| `solar_charger` | object \| null | MPPT data when a solar charger is found; omitted from per-metric topics when null |
| `pv_inverter` | object \| null | Grid-tie inverter data when `VICTRON_PVINVERTER_UNIT_ID` is configured |
| `automation` | object | PV headroom for load automations (see below) |

**Inverter state codes** (register 31 → `inverter/state`):

| Code | State |
|------|-------|
| 0 | Off |
| 1 | Low Power |
| 2 | Fault |
| 3 | Bulk |
| 4 | Absorption |
| 5 | Float |
| 6 | Storage |
| 7 | Equalize |
| 8 | Passthru |
| 9 | Inverting |
| 10 | Power assist |
| 11 | Power supply |
| 252 | External control |

When `solar_charger` is present, the snapshot includes:

```json
"solar_charger": {
  "unit_id": 226,
  "pv_voltage_v": 48.50,
  "charge_current_a": 12.3,
  "pv_power_w": 580,
  "yield_today_kwh": 4.2,
  "state_code": 3,
  "state": "Bulk"
}
```

When `pv_inverter` is present:

```json
"pv_inverter": {
  "unit_id": 32,
  "ac_power_l1_w": 1500,
  "ac_voltage_l1_v": 230.0,
  "ac_current_l1_a": 6.5,
  "position": "AC output"
}
```

**Automation object** (in every `energy/victron/status` snapshot):

| Field | Type | Description |
|-------|------|-------------|
| `pv_power_w` | integer | PV production used (W) |
| `pv_source` | string | Modbus source (e.g. `pv.ac_output_l1`) |
| `consumption_l1_w` | integer | AC consumption L1 (W) |
| `headroom_w` | integer | `pv_power_w − consumption_l1_w`; positive = solar surplus |
| `can_add_load` | boolean | `true` when discretionary loads (e.g. AC) may run |
| `min_headroom_w` | integer | Threshold from `VICTRON_AUTOMATION_MIN_HEADROOM_W` |

### Per-Metric Payloads

Individual topics under `energy/victron/` publish **scalar plain-text** values (not JSON). Examples from a live poll:

```
energy/victron/battery/soc          91
energy/victron/battery/voltage      52.3
energy/victron/battery/power        -450
energy/victron/grid/power_l1        32
energy/victron/load/consumption_l1  2163
energy/victron/inverter/state       Passthru
energy/victron/inverter/grid_lost   False
```

**Monitor all Victron topics:**

```bash
mosquitto_sub -h localhost -t 'energy/victron/#' -v
```

**Subscribe to a single metric (Node-RED, scripts):**

```bash
mosquitto_sub -h 192.168.2.4 -t 'energy/victron/battery/soc' -v
```

---

## Huawei Energy Messages

Published by `huawei-mqtt-publisher.service` every poll cycle (default **10 s**). Topic prefix defaults to `energy/huawei`; override with `HUAWEI_MQTT_PREFIX`.

### Status Snapshot

**Topic:** `energy/huawei/status`

**Schema:**
```json
{
  "timestamp": "2026-07-04T17:30:00+00:00",
  "source": "huawei_modbus",
  "device_name": "huawei-inverter",
  "device": {
    "model": "SUN2000-6KTL-L1",
    "serial": "HV2310027721",
    "rated_power_w": 6000
  },
  "pv": {
    "string1_voltage_v": 312.5,
    "string1_current_a": 0.62,
    "string2_voltage_v": 0.0,
    "string2_current_a": 0.0,
    "input_power_w": 195
  },
  "inverter": {
    "active_power_w": 195,
    "grid_frequency_hz": 50.01,
    "daily_yield_kwh": 45.65
  }
}
```

**Fields:**

| Field | Type | Description |
|-------|------|-------------|
| `timestamp` | string | UTC ISO8601 time of the poll |
| `source` | string | Always `"huawei_modbus"` |
| `device_name` | string | Logical name from `HUAWEI_DEVICE_NAME` (default `huawei-inverter`) |
| `device` | object | Model, serial, rated power (W) |
| `pv` | object | String voltages (V), currents (A), DC input power (W) |
| `inverter` | object | AC active power (W), grid frequency (Hz), daily yield (kWh) |

**Sign conventions:**

- **Active power:** positive = export to grid / production; zero at night or when curtailed
- **String 2:** may read `0` when only one MPPT string is wired

### Per-Metric Payloads

Individual topics under `energy/huawei/` publish **scalar plain-text** values (not JSON). Examples from a live poll:

```
energy/huawei/device/model              SUN2000-6KTL-L1
energy/huawei/device/serial             HV2310027721
energy/huawei/device/rated_power_w      6000
energy/huawei/pv/input_power            195
energy/huawei/inverter/active_power     195
energy/huawei/inverter/grid_frequency   50.01
energy/huawei/inverter/daily_yield      45.65
```

**Monitor all Huawei topics:**

```bash
mosquitto_sub -h localhost -t 'energy/huawei/#' -v
```

**Subscribe to status snapshot (Node-RED flow 821, watchdog 90):**

```bash
mosquitto_sub -h 192.168.2.4 -t 'energy/huawei/status' -v
```

---

## Grundfos SCALA1 Messages — **planned**

> **Status: planned** — not active in production until on-site BLE setup. See [GRUNDGOS_SCALA1.md](GRUNDGOS_SCALA1.md).

When enabled, published by `grundfos-scala1-mqtt-publisher.service` every poll cycle (default **15 s**). Topic prefix defaults to `water/grundfos/scala1`; override with `SCALA1_MQTT_PREFIX`.

### Status Snapshot

**Topic:** `water/grundfos/scala1/status`

**Schema:**
```json
{
  "timestamp": "2026-07-04T18:00:00+00:00",
  "source": "grundfos_ble",
  "device_name": "scala1-booster",
  "running": true,
  "pressure_bar": 3.2,
  "flow_m3h": 2.1,
  "power_w": 450,
  "alarm_code": 0,
  "alarm_text": null,
  "mode": "constant_pressure",
  "device": {
    "model": "SCALA1 3-35",
    "serial": null
  },
  "raw": {
    "telemetry": "aabbcc..."
  }
}
```

**Fields:**

| Field | Type | Description |
|-------|------|-------------|
| `timestamp` | string | UTC ISO8601 time of the BLE poll |
| `source` | string | Always `"grundfos_ble"` |
| `device_name` | string | From `SCALA1_DEVICE_NAME` |
| `running` | boolean \| null | Run state (null until GATT mapping is configured) |
| `pressure_bar` | number \| null | Pressure in bar |
| `flow_m3h` | number \| null | Flow in m³/h |
| `power_w` | integer \| null | Electrical power (W) |
| `alarm_code` | integer \| null | Non-zero indicates active alarm |
| `alarm_text` | string \| null | Human-readable alarm (when decoded) |
| `mode` | string \| null | Pump mode |
| `raw` | object | Raw characteristic hex (discovery / debug) |

### Command Messages

**Topic:** `water/grundfos/scala1/command`

```json
{ "action": "start" }
```

Actions: `start`, `stop`, `reset_alarm` (require GATT write UUIDs in device `.env`).

**Response topic:** `water/grundfos/scala1/response`

```json
{
  "timestamp": "2026-07-04T18:01:00+00:00",
  "action": "start",
  "success": true
}
```

**Monitor all SCALA1 topics:**

```bash
mosquitto_sub -h 192.168.2.4 -t 'water/grundfos/scala1/#' -v
```

---

### Solar Forecast (Open-Meteo)

**Topic:** `energy/victron/forecast/solar/current`

**Schema:**
```json
{
  "timestamp": "2026-07-04T15:30:00+00:00",
  "source": "open-meteo",
  "attribution": "Weather data by Open-Meteo.com (CC BY 4.0)",
  "location": "Lunca Cetătui, Iași, RO",
  "latitude": 47.0966,
  "longitude": 27.5632,
  "timezone": "Europe/Bucharest",
  "time": "2026-07-04T18:30",
  "shortwave_radiation_wm2": 319.0,
  "direct_radiation_wm2": 213.0,
  "diffuse_radiation_wm2": 106.0,
  "is_day": true
}
```

**Topic:** `energy/victron/forecast/solar/hourly` — JSON with `hours[]` (48 entries by default).

**Topic:** `energy/victron/forecast/solar/daily` — JSON with `days[]` (`shortwave_radiation_sum_kwh_m2`, `sunshine_duration_s`).

**Scalars:** `radiation_wm2`, `today_sum_kwh_m2`, `is_day` for simple rule engines.

---

### SMS Gateway Status

**Topic:** `sms/gateway/status`

**Schema (`fw` ≥ 1.1.0):**
```json
{
  "device": "PlatformIO_esp32-sms-gateway",
  "fw": "1.1.0",
  "ip": "192.168.2.60",
  "ota_port": 3232,
  "wifi": "connected",
  "mqtt": "connected",
  "gsm": "initialized",
  "uptime_s": 12,
  "rssi": -61,
  "boot_count": 3,
  "timestamp": "2026-01-25T17:00:00+0000"
}
```

`device`, `fw`, `ip`, and `ota_port` are required by [scripts/status/device_fleet.py](../scripts/status/device_fleet.py). `wifi` and `mqtt` stay so the Node-RED dashboard can keep treating both `"connected"` as online. The ISO8601 clock is also published alone on `sms/gateway/status/timestamp`.

---

### SMS Gateway device watchdog

**Enroll** — `sms/gateway/watchdog/enroll` — `{"name":"<fleet id>","interval":60}`  
**Heartbeat** — `sms/gateway/watchdog/heartbeat` — `{"name":"<fleet id>"}`  
**Delete** — `sms/gateway/watchdog/delete` — `{"name":"<fleet id>"}`  
**Status** — `sms/gateway/watchdog/status` — JSON array, e.g. `[{"name":"…","interval":60,"online":true,"age":12}]`

Devices use [`sms_watchdog_client.h`](../device/templates/platformio-esp32/include/sms_watchdog_client.h). Gateway `fw` ≥ 1.1.3: re-enroll with the same interval is silent (no SMS). Interval changes still send an “updated” SMS. Gateway `fw` ≥ 1.1.4: connection-lost SMS only after 10 minutes offline, at most once per 30 minutes per device; the online SMS follows that alert only. Cap: 10 devices.

---

### SMS Gateway: WiFi / MQTT link recovery (firmware)

The ESP32 device keeps MQTT **in the same “connected” state as the user-visible WiFi link**:

- The firmware updates its internal WiFi-connected flag from **`WiFi.status()` on every main-loop pass**, not only on the slower periodic WiFi check. That way, when the stack **auto-reconnects** after a router or power outage, **MQTT reconnection runs immediately** instead of being skipped until a full device reboot.
- On each **MQTT** connect attempt, the firmware **closes the previous TCP session** (disconnect + stop on the `WiFiClient`) so a half-open socket from a long brownout does not block a new connection to the broker.
- **Emergency SMS** for MQTT exhaustion can still fire in repeated cycles; when the broker is back, the device recovers and may send a **“MQTT connection restored”** text only if that success follows **at least one failed connect** in the same recovery (not on a clean first connect at cold boot).

---

### OTA events (SMS gateway)

OTA listens on UDP/TCP port 3232 after Wi-Fi has an address. `sms/gateway/command/ota` is not subscribed.

**Topic:** `sms/gateway/ota/status`

```json
{"device":"PlatformIO_esp32-sms-gateway","fw":"1.1.0","state":"started","detail":"sketch"}
```

`state` is `started`, `completed`, or `error`.

**Topic:** `sms/gateway/ota/progress`

```json
{"device":"PlatformIO_esp32-sms-gateway","progress":524288,"total":1048576,"percent":50}
```

Progress is published about every 10 percent.

---

**Example (Acknowledged):**
```json
{
  "request_id": "shutdown-desktop-abc123-1736429400",
  "action": "shutdown",
  "success": true,
  "message": "Shutdown command acknowledged (graceful)",
  "timestamp": "2026-01-09T15:30:01+02:00",
  "client_id": "desktop-abc123",
  "hostname": "DESKTOP-ABC123"
}
```

**Example (Executing):**
```json
{
  "request_id": "shutdown-desktop-abc123-1736429400",
  "action": "shutdown",
  "success": true,
  "message": "Initiating graceful shutdown now",
  "timestamp": "2026-01-09T15:30:05+02:00",
  "client_id": "desktop-abc123",
  "hostname": "DESKTOP-ABC123"
}
```

**Example (Error):**
```json
{
  "request_id": "shutdown-desktop-abc123-1736429400",
  "action": "shutdown",
  "success": false,
  "message": "Failed to execute shutdown command",
  "timestamp": "2026-01-09T15:30:05+02:00",
  "client_id": "desktop-abc123",
  "hostname": "DESKTOP-ABC123"
}
```

---

## Usage Examples

### Python Client Example

```python
import paho.mqtt.client as mqtt
import json
from datetime import datetime

# MQTT settings
BROKER = "localhost"
PORT = 1883
USERNAME = "dell_t310"
PASSWORD = "your_password"

# Create client
client = mqtt.Client()
client.username_pw_set(USERNAME, PASSWORD)

# Connect to broker
client.connect(BROKER, PORT)

# Send boot command
boot_command = {
    "action": "boot",
    "method": "wol",
    "timestamp": datetime.now().isoformat(),
    "request_id": "boot-001"
}

client.publish("dell/t310/command/boot", json.dumps(boot_command))

# Subscribe to responses
def on_message(client, userdata, msg):
    response = json.loads(msg.payload)
    print(f"Response: {response}")

client.on_message = on_message
client.subscribe("dell/t310/response")
client.loop_forever()
```

### Command Line Examples

**Boot server:**
```bash
mosquitto_pub -h localhost -t "dell/t310/command/boot" \
  -u dell_t310 -P password \
  -m '{"action":"boot","method":"wol","timestamp":"2025-12-25T20:00:00+02:00","request_id":"boot-001"}'
```

**Shutdown server:**
```bash
mosquitto_pub -h localhost -t "dell/t310/command/shutdown" \
  -u dell_t310 -P password \
  -m '{"action":"shutdown","type":"graceful","timeout":300,"timestamp":"2025-12-25T20:00:00+02:00","request_id":"shutdown-001"}'
```

**Monitor status:**
```bash
mosquitto_sub -h localhost -t "dell/t310/status" \
  -u dell_t310 -P password -v
```

**Monitor responses:**
```bash
mosquitto_sub -h localhost -t "dell/t310/response" \
  -u dell_t310 -P password -v
```

**Monitor Victron energy metrics:**
```bash
mosquitto_sub -h localhost -t "energy/victron/#" -v
```

**Monitor Huawei solar metrics:**
```bash
mosquitto_sub -h localhost -t "energy/huawei/#" -v
```

---

## Error Handling

### Invalid Messages

If a message doesn't match the schema, the server will:
1. Log an error
2. Not execute the command
3. Not send a response (invalid messages are ignored)

### Command Failures

If a command fails to execute:
1. An error is logged
2. A response is sent with `success: false`
3. The `message` field contains error details

---

## Best Practices

1. **Always include request_id** - Use unique IDs for tracking
2. **Use ISO8601 timestamps** - Include timezone information
3. **Subscribe to responses** - Monitor command execution
4. **Handle timeouts** - Commands may take time to execute
5. **Use appropriate QoS** - QoS 1 for commands, QoS 0 for logs

---

## Version History

- **v1.3** (2026-07-04) - Huawei SUN2000 solar inverter (`energy/huawei/#`) via Modbus publisher
- **v1.2** (2026-07-04) - PV automation headroom topics + Open-Meteo solar forecast (Lunca Cetătui)
- **v1.1** (2026-07-04) - Victron Cerbo GX energy metrics (`energy/victron/#`) via Modbus publisher
- **v1.0** (2025-12-25) - Initial protocol specification

---

For implementation details, see [DEVELOPMENT_GUIDE.md](../DEVELOPMENT_GUIDE.md).
