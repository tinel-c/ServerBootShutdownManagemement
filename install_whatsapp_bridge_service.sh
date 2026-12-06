#!/bin/bash
#
# Install / update the WhatsApp Cloud API MQTT bridge.
#   sudo ./install_whatsapp_bridge_service.sh
#
# Requires WHATSAPP_* secrets in /opt/dell_server_management/config/.env
# (see docs/WHATSAPP_INTERFACE.md).
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="${INSTALL_DIR:-/opt/dell_server_management}"
if [[ ! -f "$INSTALL_DIR/scripts/whatsapp/whatsapp_cloud_bridge.py" ]]; then
  INSTALL_DIR="$REPO_ROOT"
fi

UNIT_SRC="$REPO_ROOT/systemd/whatsapp-cloud-bridge.service"
UNIT_DST="/etc/systemd/system/whatsapp-cloud-bridge.service"
ENV_FILE="$INSTALL_DIR/config/.env"

[[ "$(id -u)" -eq 0 ]] || { echo "Run as root (sudo)" >&2; exit 1; }
[[ -f "$UNIT_SRC" ]] || { echo "Missing $UNIT_SRC" >&2; exit 1; }
[[ -f "$INSTALL_DIR/scripts/whatsapp/whatsapp_cloud_bridge.py" ]] || {
  echo "Missing bridge script under $INSTALL_DIR" >&2
  exit 1
}

required=(WHATSAPP_TOKEN WHATSAPP_PHONE_NUMBER_ID WHATSAPP_VERIFY_TOKEN WHATSAPP_APP_SECRET)
missing=()
env_value() {
  local key="$1"
  [[ -f "$ENV_FILE" ]] || return 0
  # Prefer last assignment; strip quotes. Avoid sourcing (.env may contain shell-unsafe tokens).
  local line
  line="$(grep -E "^${key}=" "$ENV_FILE" | tail -n1 || true)"
  [[ -n "$line" ]] || return 0
  local val="${line#*=}"
  val="${val%$'\r'}"
  if [[ "$val" == \"*\" ]]; then val="${val:1:-1}"; fi
  if [[ "$val" == \'*\' ]]; then val="${val:1:-1}"; fi
  printf '%s' "$val"
}
for key in "${required[@]}"; do
  if [[ -z "$(env_value "$key")" ]]; then
    missing+=("$key")
  fi
done
if ((${#missing[@]})); then
  echo "Missing required env in $ENV_FILE: ${missing[*]}" >&2
  echo "See docs/WHATSAPP_INTERFACE.md" >&2
  exit 1
fi

cp -f "$UNIT_SRC" "$UNIT_DST"
sed -i "s|/opt/dell_server_management|${INSTALL_DIR}|g" "$UNIT_DST"

systemctl daemon-reload
systemctl enable whatsapp-cloud-bridge.service
systemctl restart whatsapp-cloud-bridge.service
systemctl --no-pager --full status whatsapp-cloud-bridge.service | head -20

echo "OK — whatsapp-cloud-bridge.service installed"
echo "  Webhook: http://127.0.0.1:${WHATSAPP_HTTP_PORT:-8787}/webhook/whatsapp"
echo "  Point Cloudflare Tunnel (or equivalent) at that path — see docs/WHATSAPP_INTERFACE.md"
echo "  MQTT: whatsapp/command/received, whatsapp/command/send, whatsapp/bridge/status"
