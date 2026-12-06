#!/usr/bin/env python3
"""Local Meta webhook verification smoke test."""
from __future__ import annotations

import os
import sys
from pathlib import Path
from urllib.parse import urlencode

import requests
from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[2]
load_dotenv(ROOT / "config" / ".env", override=True)

verify = (os.environ.get("WHATSAPP_VERIFY_TOKEN") or "").strip()
host = (os.environ.get("WHATSAPP_HTTP_HOST") or "127.0.0.1").strip()
port = (os.environ.get("WHATSAPP_HTTP_PORT") or "8787").strip()
if not verify:
    print("FAIL no WHATSAPP_VERIFY_TOKEN")
    sys.exit(1)

qs = urlencode(
    {
        "hub.mode": "subscribe",
        "hub.verify_token": verify,
        "hub.challenge": "test_challenge_12345",
    }
)
url = f"http://{host}:{port}/webhook/whatsapp?{qs}"
resp = requests.get(url, timeout=10)
print(f"status={resp.status_code}")
print(f"body={resp.text!r}")
bad = requests.get(
    f"http://{host}:{port}/webhook/whatsapp?"
    + urlencode(
        {
            "hub.mode": "subscribe",
            "hub.verify_token": "wrong-token",
            "hub.challenge": "x",
        }
    ),
    timeout=10,
)
print(f"bad_token_status={bad.status_code}")
ok = resp.status_code == 200 and resp.text == "test_challenge_12345" and bad.status_code == 403
print("RESULT=", "PASS" if ok else "FAIL")
sys.exit(0 if ok else 2)
