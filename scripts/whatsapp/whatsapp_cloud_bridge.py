#!/usr/bin/env python3
"""
WhatsApp Cloud API ↔ MQTT bridge for automation command replies.

- GET  /webhook/whatsapp  — Meta hub.verify_token challenge
- POST /webhook/whatsapp  — inbound messages (X-Hub-Signature-256)
- MQTT whatsapp/command/send → Graph API session text
- MQTT whatsapp/bridge/status every ~30 s

Secrets from environment / config/.env (never commit tokens).
"""

from __future__ import annotations

import hashlib
import hmac
import json
import os
import signal
import sys
import threading
import time
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, Optional
from urllib.parse import parse_qs, urlparse

import requests

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "utils"))

from logger import get_logger  # noqa: E402
from mqtt_client import MQTTClientWrapper  # noqa: E402

logger = get_logger(__name__)

TOPIC_RECEIVED = "whatsapp/command/received"
TOPIC_SEND = "whatsapp/command/send"
TOPIC_STATUS = "whatsapp/bridge/status"
STATUS_INTERVAL_SEC = 30


def _load_dotenv() -> None:
    """Load /opt/.../config/.env or repo config/.env if present (does not override env)."""
    candidates = [
        Path("/opt/dell_server_management/config/.env"),
        Path(__file__).resolve().parents[2] / "config" / ".env",
    ]
    for path in candidates:
        if not path.is_file():
            continue
        try:
            from dotenv import load_dotenv

            load_dotenv(path, override=False)
            logger.info("Loaded env from %s", path)
            return
        except Exception as exc:  # noqa: BLE001
            logger.warning("Could not load %s: %s", path, exc)


def _utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _digits(phone: str) -> str:
    return "".join(c for c in str(phone or "") if c.isdigit())


class WhatsAppCloudBridge:
    """HTTP webhook + MQTT bridge for Meta WhatsApp Cloud API."""

    def __init__(self) -> None:
        _load_dotenv()
        self.token = os.environ.get("WHATSAPP_TOKEN", "").strip()
        self.phone_number_id = os.environ.get("WHATSAPP_PHONE_NUMBER_ID", "").strip()
        self.verify_token = os.environ.get("WHATSAPP_VERIFY_TOKEN", "").strip()
        self.app_secret = os.environ.get("WHATSAPP_APP_SECRET", "").strip()
        self.graph_version = os.environ.get("WHATSAPP_GRAPH_VERSION", "v21.0").strip()
        self.http_host = os.environ.get("WHATSAPP_HTTP_HOST", "127.0.0.1").strip()
        self.http_port = int(os.environ.get("WHATSAPP_HTTP_PORT", "8787"))
        self.mqtt_host = os.environ.get("MQTT_BROKER_HOST", "127.0.0.1").strip()
        self.mqtt_port = int(os.environ.get("MQTT_BROKER_PORT", "1883"))

        missing = [
            name
            for name, val in (
                ("WHATSAPP_TOKEN", self.token),
                ("WHATSAPP_PHONE_NUMBER_ID", self.phone_number_id),
                ("WHATSAPP_VERIFY_TOKEN", self.verify_token),
                ("WHATSAPP_APP_SECRET", self.app_secret),
            )
            if not val
        ]
        if missing:
            raise SystemExit(
                "Missing required env: " + ", ".join(missing) + " (see docs/WHATSAPP_INTERFACE.md)"
            )

        self._stop = threading.Event()
        self._started_monotonic = time.monotonic()
        self._inbound_count = 0
        self._outbound_count = 0
        self._last_error: Optional[str] = None
        # Unique client id so a leftover laptop process cannot steal the session.
        self._mqtt = MQTTClientWrapper(
            broker_host=self.mqtt_host,
            broker_port=self.mqtt_port,
            client_id="whatsapp-cloud-bridge-server",
            qos=1,
        )
        self._httpd: Optional[ThreadingHTTPServer] = None

    def start(self) -> None:
        if not self._mqtt.connect():
            raise SystemExit("Failed to connect to MQTT broker")
        self._mqtt.subscribe(TOPIC_SEND, self._on_mqtt_send)
        logger.info(
            "MQTT connected to %s:%s; subscribed %s",
            self.mqtt_host,
            self.mqtt_port,
            TOPIC_SEND,
        )

        handler = self._make_handler()
        self._httpd = ThreadingHTTPServer((self.http_host, self.http_port), handler)
        http_thread = threading.Thread(target=self._httpd.serve_forever, name="wa-http", daemon=True)
        http_thread.start()
        logger.info(
            "Webhook listening on http://%s:%s/webhook/whatsapp",
            self.http_host,
            self.http_port,
        )

        status_thread = threading.Thread(target=self._status_loop, name="wa-status", daemon=True)
        status_thread.start()

        signal.signal(signal.SIGINT, self._signal_stop)
        signal.signal(signal.SIGTERM, self._signal_stop)
        while not self._stop.is_set():
            self._stop.wait(1.0)
        self.stop()

    def stop(self) -> None:
        self._stop.set()
        if self._httpd is not None:
            self._httpd.shutdown()
            self._httpd.server_close()
        try:
            self._mqtt.disconnect()
        except Exception:  # noqa: BLE001
            pass
        logger.info("WhatsApp bridge stopped")

    def _signal_stop(self, _signum: int, _frame: Any) -> None:
        self._stop.set()

    def _status_loop(self) -> None:
        while not self._stop.wait(STATUS_INTERVAL_SEC):
            self._publish_status()

    def _publish_status(self) -> None:
        payload = {
            "device": "whatsapp-cloud-bridge",
            "ok": True,
            "uptime_s": int(time.monotonic() - self._started_monotonic),
            "inbound_count": self._inbound_count,
            "outbound_count": self._outbound_count,
            "last_error": self._last_error,
            "phone_number_id": self.phone_number_id,
            "timestamp": _utc_now(),
        }
        try:
            self._mqtt.publish(TOPIC_STATUS, payload, qos=1, retain=False)
        except Exception as exc:  # noqa: BLE001
            logger.warning("Status publish failed: %s", exc)

    def _on_mqtt_send(self, topic: str, payload: Any) -> None:
        try:
            if isinstance(payload, bytes):
                payload = payload.decode("utf-8", errors="replace")
            if isinstance(payload, str):
                payload = json.loads(payload)
            if not isinstance(payload, dict):
                logger.warning("Ignore send payload on %s: not an object", topic)
                return
            to = _digits(payload.get("to", ""))
            text = str(payload.get("text") or "").strip()
            if not to or not text:
                logger.warning("Ignore send: missing to/text")
                return
            self._graph_send_text(to, text)
        except Exception as exc:  # noqa: BLE001
            self._last_error = str(exc)
            logger.exception("MQTT send handler error: %s", exc)

    def _graph_send_text(self, to: str, text: str) -> None:
        url = (
            f"https://graph.facebook.com/{self.graph_version}/"
            f"{self.phone_number_id}/messages"
        )
        body = {
            "messaging_product": "whatsapp",
            "to": to,
            "type": "text",
            "text": {"preview_url": False, "body": text[:4096]},
        }
        headers = {
            "Authorization": f"Bearer {self.token}",
            "Content-Type": "application/json",
        }
        resp = requests.post(url, headers=headers, json=body, timeout=30)
        if resp.status_code >= 400:
            self._last_error = f"Graph {resp.status_code}: {resp.text[:300]}"
            logger.error("Graph send failed: %s", self._last_error)
            return
        self._outbound_count += 1
        self._last_error = None
        logger.info("Sent WhatsApp reply to %s (%s chars)", to, len(text))

    def verify_signature(self, body: bytes, signature_header: str) -> bool:
        if not signature_header or not signature_header.startswith("sha256="):
            return False
        expected = signature_header.split("=", 1)[1].strip()
        digest = hmac.new(
            self.app_secret.encode("utf-8"),
            body,
            hashlib.sha256,
        ).hexdigest()
        return hmac.compare_digest(digest, expected)

    def handle_verify(self, query: Dict[str, list]) -> tuple[int, bytes, str]:
        mode = (query.get("hub.mode") or [""])[0]
        token = (query.get("hub.verify_token") or [""])[0]
        challenge = (query.get("hub.challenge") or [""])[0]
        if mode == "subscribe" and token == self.verify_token and challenge:
            logger.info("Webhook verified by Meta")
            return 200, challenge.encode("utf-8"), "text/plain"
        logger.warning("Webhook verify failed (mode=%s token_ok=%s)", mode, token == self.verify_token)
        return 403, b"Forbidden", "text/plain"

    def handle_inbound(self, body: bytes) -> None:
        data = json.loads(body.decode("utf-8"))
        for entry in data.get("entry") or []:
            for change in entry.get("changes") or []:
                value = change.get("value") or {}
                for message in value.get("messages") or []:
                    if message.get("type") != "text":
                        continue
                    text_obj = message.get("text") or {}
                    text = str(text_obj.get("body") or "").strip()
                    from_phone = _digits(message.get("from", ""))
                    if not text or not from_phone:
                        continue
                    payload = {
                        "from": from_phone,
                        "text": text,
                        "timestamp": message.get("timestamp") or _utc_now(),
                        "message_id": message.get("id"),
                    }
                    self._mqtt.publish(TOPIC_RECEIVED, payload, qos=1, retain=False)
                    self._inbound_count += 1
                    logger.info("Inbound WhatsApp from %s: %s", from_phone, text[:80])

    def _make_handler(self):
        bridge = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: Any) -> None:
                logger.debug("HTTP " + fmt, *args)

            def do_GET(self) -> None:  # noqa: N802
                parsed = urlparse(self.path)
                if parsed.path.rstrip("/") != "/webhook/whatsapp":
                    self.send_error(404)
                    return
                query = parse_qs(parsed.query)
                status, body, ctype = bridge.handle_verify(query)
                self.send_response(status)
                self.send_header("Content-Type", ctype)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_POST(self) -> None:  # noqa: N802
                parsed = urlparse(self.path)
                if parsed.path.rstrip("/") != "/webhook/whatsapp":
                    self.send_error(404)
                    return
                length = int(self.headers.get("Content-Length") or 0)
                body = self.rfile.read(length) if length > 0 else b""
                sig = self.headers.get("X-Hub-Signature-256") or ""
                if not bridge.verify_signature(body, sig):
                    logger.warning("Rejected webhook: bad signature")
                    self.send_response(403)
                    self.end_headers()
                    return
                # Acknowledge quickly; process after
                self.send_response(200)
                self.send_header("Content-Type", "text/plain")
                self.send_header("Content-Length", "2")
                self.end_headers()
                self.wfile.write(b"OK")
                try:
                    bridge.handle_inbound(body)
                except Exception as exc:  # noqa: BLE001
                    bridge._last_error = str(exc)
                    logger.exception("Inbound processing failed: %s", exc)

        return Handler


def main() -> None:
    bridge = WhatsAppCloudBridge()
    bridge.start()


if __name__ == "__main__":
    main()
