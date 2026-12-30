#!/usr/bin/env python3
"""Offline PRO-code generator for the mod — run this yourself, on your own computer.

No server, no account, no payment: this just produces a string the app checks against a
secret baked into its own code (tools/gen_pro_code.py <-> ModPro.swift). Anyone who has
this script can mint their own codes, so treat it as a shared cheat code, not real access
control.

Usage:
    python3 gen_pro_code.py week
    python3 gen_pro_code.py 2weeks
    python3 gen_pro_code.py month
    python3 gen_pro_code.py year
    python3 gen_pro_code.py forever
    python3 gen_pro_code.py custom 45      # 45 days from today
"""
import base64
import hashlib
import hmac
import sys
import time

SECRET = b"TGMOD-ROKSTAR-LOCAL-KEY-V1"  # must match ModPro.swift exactly
FOREVER_MARKER = 0xFFFFFFFF

DURATIONS = {
    "week": 7,
    "2weeks": 14,
    "month": 30,
    "year": 365,
}


def make_code(expiry_day: int) -> str:
    payload = expiry_day.to_bytes(4, "big")
    tag = hmac.new(SECRET, payload, hashlib.sha256).digest()[:4]
    raw = base64.b32encode(payload + tag).rstrip(b"=").decode()
    return "-".join(raw[i:i + 4] for i in range(0, len(raw), 4))


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)
    kind = sys.argv[1]
    if kind == "forever":
        expiry_day = FOREVER_MARKER
    elif kind == "custom":
        if len(sys.argv) != 3:
            sys.exit("usage: gen_pro_code.py custom <days>")
        expiry_day = int(time.time() // 86400) + int(sys.argv[2])
    elif kind in DURATIONS:
        expiry_day = int(time.time() // 86400) + DURATIONS[kind]
    else:
        sys.exit(f"Unknown duration '{kind}'. See --help.")
    print(make_code(expiry_day))


if __name__ == "__main__":
    main()
