#!/usr/bin/env python3
"""Merge WHATSAPP_* keys from local config/.env into remote server .env via SSH."""
from __future__ import annotations

import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LOCAL_ENV = ROOT / "config" / ".env"
REMOTE_ENV = "/opt/dell_server_management/config/.env"
KEYS = [
    "WHATSAPP_TOKEN",
    "WHATSAPP_PHONE_NUMBER_ID",
    "WHATSAPP_VERIFY_TOKEN",
    "WHATSAPP_APP_SECRET",
    "WHATSAPP_GRAPH_VERSION",
    "WHATSAPP_HTTP_HOST",
    "WHATSAPP_HTTP_PORT",
]
SSH_KEY = Path(os.environ["USERPROFILE"]) / ".ssh" / "serverside_192_168_2_4_ed25519"
HOST = "tinel@192.168.2.4"


def load_keys(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        s = line.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        if k in KEYS:
            out[k] = v.strip()
    return out


def ssh(cmd: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [
            "ssh",
            "-o",
            "BatchMode=yes",
            "-i",
            str(SSH_KEY),
            HOST,
            cmd,
        ],
        check=False,
        capture_output=True,
        text=True,
    )


def main() -> int:
    if not LOCAL_ENV.is_file():
        print("missing local .env", file=sys.stderr)
        return 1
    vals = load_keys(LOCAL_ENV)
    missing = [k for k in KEYS[:4] if not vals.get(k)]
    if missing:
        print("missing local keys:", ", ".join(missing), file=sys.stderr)
        return 1

    # Defaults for host bind on server
    vals.setdefault("WHATSAPP_GRAPH_VERSION", "v21.0")
    vals["WHATSAPP_HTTP_HOST"] = "127.0.0.1"
    vals.setdefault("WHATSAPP_HTTP_PORT", "8787")

    # Fetch remote .env
    r = ssh(f"sudo -n cat {REMOTE_ENV}")
    if r.returncode != 0:
        print("cannot read remote .env:", r.stderr.strip(), file=sys.stderr)
        return 1
    remote_lines = r.stdout.splitlines()
    present = set()
    new_lines: list[str] = []
    for line in remote_lines:
        if "=" in line and not line.lstrip().startswith("#"):
            k = line.split("=", 1)[0].strip()
            if k in vals:
                new_lines.append(f"{k}={vals[k]}")
                present.add(k)
                continue
        new_lines.append(line)
    for k in KEYS:
        if k not in present:
            new_lines.append(f"{k}={vals[k]}")

    with tempfile.NamedTemporaryFile("w", encoding="utf-8", delete=False, newline="\n") as tmp:
        tmp.write("\n".join(new_lines).rstrip() + "\n")
        tmp_path = tmp.name

    # Upload to /tmp then install with sudo
    remote_tmp = f"/tmp/wa_env_{os.getpid()}.env"
    scp = subprocess.run(
        [
            "scp",
            "-o",
            "BatchMode=yes",
            "-i",
            str(SSH_KEY),
            tmp_path,
            f"{HOST}:{remote_tmp}",
        ],
        capture_output=True,
        text=True,
    )
    Path(tmp_path).unlink(missing_ok=True)
    if scp.returncode != 0:
        print("scp failed:", scp.stderr.strip(), file=sys.stderr)
        return 1

    install = ssh(
        f"sudo -n cp {remote_tmp} {REMOTE_ENV} && sudo -n chmod 600 {REMOTE_ENV} && rm -f {remote_tmp}"
    )
    if install.returncode != 0:
        print("install failed:", install.stderr.strip(), file=sys.stderr)
        return 1

    print("OK synced WHATSAPP_* into remote .env (values not printed)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
