#!/usr/bin/env python3
"""Validate WhatsApp .env and probe Graph API (no secrets printed)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

import requests
from dotenv import load_dotenv
import os

ROOT = Path(__file__).resolve().parents[2]
ENV = ROOT / "config" / ".env"
load_dotenv(ENV, override=True)

required = [
    "WHATSAPP_TOKEN",
    "WHATSAPP_PHONE_NUMBER_ID",
    "WHATSAPP_VERIFY_TOKEN",
    "WHATSAPP_APP_SECRET",
]
optional = [
    "WHATSAPP_GRAPH_VERSION",
    "WHATSAPP_HTTP_HOST",
    "WHATSAPP_HTTP_PORT",
    "MQTT_BROKER_HOST",
    "MQTT_BROKER_PORT",
]

print(f"env_file={ENV} exists={ENV.is_file()}")
missing = []
for key in required:
    val = (os.environ.get(key) or "").strip()
    ok = bool(val)
    if not ok:
        missing.append(key)
    print(f"{key}: set={ok} len={len(val)}")
for key in optional:
    val = (os.environ.get(key) or "").strip()
    print(f"{key}: {val if val else 'EMPTY'}")

if missing:
    print("FAIL missing:", ", ".join(missing))
    sys.exit(1)

token = os.environ["WHATSAPP_TOKEN"].strip()
phone_id = os.environ["WHATSAPP_PHONE_NUMBER_ID"].strip()
version = (os.environ.get("WHATSAPP_GRAPH_VERSION") or "v21.0").strip()

url = f"https://graph.facebook.com/{version}/{phone_id}"
resp = requests.get(
    url,
    headers={"Authorization": f"Bearer {token}"},
    params={"fields": "id,display_phone_number,verified_name,quality_rating"},
    timeout=30,
)
print(f"graph_status={resp.status_code}")
try:
    data = resp.json()
except Exception:
    data = {"raw": resp.text[:200]}
# Never dump token; phone display is fine
print("graph_body=", json.dumps(data, indent=2)[:800])
sys.exit(0 if resp.status_code == 200 else 2)
