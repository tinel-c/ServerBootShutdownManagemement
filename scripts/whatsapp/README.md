# WhatsApp Cloud API bridge

Thin HTTP webhook + MQTT bridge for Meta WhatsApp Cloud API command replies.

- Script: `whatsapp_cloud_bridge.py`
- Unit: `systemd/whatsapp-cloud-bridge.service`
- Install: `sudo ./install_whatsapp_bridge_service.sh` (from repo / `/opt/dell_server_management`)
- Docs: [docs/WHATSAPP_INTERFACE.md](../../docs/WHATSAPP_INTERFACE.md)

Node-RED ingress: flow `516-whatsapp-interface.json` → domain handlers in flow `515`.
