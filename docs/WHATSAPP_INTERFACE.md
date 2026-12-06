# WhatsApp Cloud API Command Interface

Inbound commands + replies via the **official Meta WhatsApp Cloud API**. Same command grammar as SMS ([SMS_INTERFACE.md](SMS_INTERFACE.md)). Proactive state-change alerts stay on Telegram.

## Prerequisites checklist

Complete these before expecting end-to-end replies.

### Meta Business / Cloud API

1. Create a [Meta Business Portfolio](https://business.facebook.com/) if you do not have one.
2. Create a Meta Developer app → add the **WhatsApp** product (provisions a test WABA + test number).
3. For production: add a **dedicated** business phone number (not a personal WhatsApp account on that SIM).
4. Create a permanent **System User** token with `whatsapp_business_messaging` (and management if needed).
5. Copy from WhatsApp → API setup:
   - Access token → `WHATSAPP_TOKEN`
   - Phone number ID → `WHATSAPP_PHONE_NUMBER_ID`
   - App secret (App settings) → `WHATSAPP_APP_SECRET`
6. Choose an arbitrary verify string → `WHATSAPP_VERIFY_TOKEN` (same value in Meta webhook config and server env).
7. Allowlist your personal numbers for commands (same as SMS): `+40740244845`, `+40745218721`.

### Public HTTPS webhook (required)

Meta rejects self-signed certificates and cannot reach `http://192.168.2.4:…` on the LAN.

Recommended: **Cloudflare Tunnel** from a hostname you control → local bridge only (do **not** expose Node-RED `:1880`):

```text
https://<your-host>/webhook/whatsapp  →  http://127.0.0.1:8787/webhook/whatsapp
```

In Meta → WhatsApp → Configuration → Webhook:

| Field | Value |
|-------|--------|
| Callback URL | `https://<your-host>/webhook/whatsapp` |
| Verify token | same as `WHATSAPP_VERIFY_TOKEN` |
| Subscribe | `messages` |

### Server env

On the automation host (`/opt/dell_server_management/config/.env` or `EnvironmentFile`):

```bash
WHATSAPP_TOKEN=
WHATSAPP_PHONE_NUMBER_ID=
WHATSAPP_VERIFY_TOKEN=
WHATSAPP_APP_SECRET=
WHATSAPP_GRAPH_VERSION=v21.0
WHATSAPP_HTTP_HOST=127.0.0.1
WHATSAPP_HTTP_PORT=8787
MQTT_BROKER_HOST=127.0.0.1
MQTT_BROKER_PORT=1883
```

Install / enable:

```bash
sudo ./install_whatsapp_bridge_service.sh
systemctl status whatsapp-cloud-bridge.service
```

Deploy Node-RED flows (after 514/515):

```bash
node nodered/live-connection/scripts/deploy-flow-515.mjs
node nodered/live-connection/scripts/deploy-flow-516.mjs
```

## Architecture

1. User texts the business WhatsApp number.
2. Meta POSTs to the public HTTPS webhook → `whatsapp-cloud-bridge` on `192.168.2.4`.
3. Bridge publishes `whatsapp/command/received`.
4. Flow **516** authorizes (SMS allowlist), normalizes the command, publishes `sms/command/dispatch` with `channel: "whatsapp"`.
5. Flow **515** runs the domain handler and publishes `sms/command/reply` (preserves `channel`).
6. Flow **516** routes `channel=whatsapp` replies to `whatsapp/command/send`.
7. Bridge sends a session text message via Graph API (valid inside the **24-hour** customer-care window after the user message).

```text
User → Meta Cloud API → Bridge webhook → MQTT → NR 516 → NR 515
                                                      ↓
User ← Meta Cloud API ← Bridge Graph send ← MQTT ← NR 516
```

## Commands

Same as [SMS_INTERFACE.md](SMS_INTERFACE.md): `HELP`, `STATUS`, `GATE_OPEN`, `ENERGY_STATUS`, etc. Optional leading `/`. Underscores and spaces are equivalent.

## MQTT topics

| Topic | Direction | Payload |
|-------|-----------|---------|
| `whatsapp/command/received` | Bridge → 516 | `{ from, text, timestamp, message_id }` |
| `whatsapp/command/send` | 516 → Bridge | `{ to, text }` |
| `whatsapp/bridge/status` | Bridge → subscribers | liveness JSON (~30 s) |
| `sms/command/dispatch` | 516 → 515 | `{ from, command, args, originalText, channel: "whatsapp" }` |
| `sms/command/reply` | 515 → 514/516 | `{ to, text, channel }` |

## Constraints

- Session replies only (no proactive alerts / templates in this phase).
- Dedicated Cloud API number cannot remain a personal WhatsApp account.
- Unauthorized numbers are ignored (same allowlist as SMS Dashboard → Allowed phones).

## Troubleshooting

| Symptom | Check |
|---------|--------|
| Webhook verify fails | Tunnel up; `WHATSAPP_VERIFY_TOKEN` matches Meta; bridge listening on `8787` |
| No inbound | Meta subscribed to `messages`; bridge journal; `mosquitto_sub -t 'whatsapp/command/received' -v` |
| Unauthorized | Number on SMS allowlist with country code |
| No reply | Still inside 24h window; `whatsapp/command/send` and Graph token; flow 516 deployed |
| SMS modem also replied | Deploy updated 514 (skips `channel=whatsapp`) and 515 (sets `channel`) |

**Version:** 1.0.0  
**Last Updated:** December 2026
