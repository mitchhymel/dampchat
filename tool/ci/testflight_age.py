#!/usr/bin/env python3
"""Checks how old the newest TestFlight build of dampchat is.

TestFlight builds expire 90 days after upload, and then testers can't open
the app until a new build arrives. The "TestFlight refresh" workflow runs
this once a day on a cheap Linux runner; only when the newest build is
MAX_AGE_DAYS old (or older, or there is none) does it start the expensive
macOS build.

Reads the App Store Connect API key from the same secrets the upload uses:
APP_STORE_CONNECT_KEY_ID, APP_STORE_CONNECT_ISSUER_ID and
APP_STORE_CONNECT_KEY_BASE64 (the .p8, base64). Writes due=true|false,
age_days= and build= to $GITHUB_OUTPUT, and a line to the run summary.

Standard library only, plus the openssl command for the ES256 signature,
so the check job installs nothing.
"""
import base64
import datetime as dt
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE_ID = os.environ.get("BUNDLE_ID", "com.dampchat.dampchat")


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(sig: bytes) -> bytes:
    """openssl gives an ECDSA signature as DER; JWT wants r || s, 32 bytes each."""
    if sig[0] != 0x30:
        raise ValueError("not a DER sequence")
    i = 2 if sig[1] < 0x80 else 2 + (sig[1] & 0x7F)
    parts = []
    for _ in range(2):
        if sig[i] != 0x02:
            raise ValueError("not a DER integer")
        n = sig[i + 1]
        value = sig[i + 2 : i + 2 + n].lstrip(b"\x00")
        parts.append(value.rjust(32, b"\x00"))
        i += 2 + n
    return b"".join(parts)


def make_token(key_id: str, issuer: str, key_pem: bytes) -> str:
    now = int(time.time())
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    # Apple refuses tokens that live longer than 20 minutes.
    payload = {"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}
    signing_input = (
        b64url(json.dumps(header, separators=(",", ":")).encode())
        + "."
        + b64url(json.dumps(payload, separators=(",", ":")).encode())
    )
    with tempfile.NamedTemporaryFile(suffix=".p8") as key_file:
        key_file.write(key_pem)
        key_file.flush()
        der = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", key_file.name],
            input=signing_input.encode(),
            capture_output=True,
            check=True,
        ).stdout
    return signing_input + "." + b64url(der_to_raw(der))


def get(path: str, params: dict, token: str) -> dict:
    url = f"{API}/{path}?{urllib.parse.urlencode(params)}"
    request = urllib.request.Request(url, headers={"Authorization": f"Bearer {token}"})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as e:
        body = e.read().decode(errors="replace")[:500]
        sys.exit(f"::error::App Store Connect API {e.code} for {path}: {body}")


def output(**values) -> None:
    lines = "".join(f"{k}={v}\n" for k, v in values.items())
    path = os.environ.get("GITHUB_OUTPUT")
    if path:
        with open(path, "a") as f:
            f.write(lines)
    else:
        sys.stdout.write(lines)


def summary(text: str) -> None:
    print(text)
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if path:
        with open(path, "a") as f:
            f.write(text + "\n")


def main() -> None:
    key_id = os.environ.get("APP_STORE_CONNECT_KEY_ID", "")
    issuer = os.environ.get("APP_STORE_CONNECT_ISSUER_ID", "")
    key_b64 = os.environ.get("APP_STORE_CONNECT_KEY_BASE64", "")
    if not (key_id and issuer and key_b64):
        sys.exit(
            "::error::App Store Connect API key not set (APP_STORE_CONNECT_KEY_ID, "
            "APP_STORE_CONNECT_ISSUER_ID, APP_STORE_CONNECT_KEY_BASE64). See docs/releases.md#ios."
        )
    max_age = float(os.environ.get("MAX_AGE_DAYS") or 80)
    token = make_token(key_id, issuer, base64.b64decode(key_b64))

    apps = get("apps", {"filter[bundleId]": BUNDLE_ID, "fields[apps]": "bundleId"}, token)
    if not apps.get("data"):
        sys.exit(f"::error::No app with bundle ID {BUNDLE_ID} in App Store Connect.")
    app_id = apps["data"][0]["id"]

    # Newest upload that worked or is still processing. A build still
    # processing counts, so a run started right after an upload doesn't
    # build a second one. Failed/invalid uploads don't count.
    builds = get(
        "builds",
        {
            "filter[app]": app_id,
            "filter[processingState]": "PROCESSING,VALID",
            "sort": "-uploadedDate",
            "limit": "1",
            "fields[builds]": "version,uploadedDate,expirationDate,expired,processingState",
        },
        token,
    )
    if not builds.get("data"):
        summary("No TestFlight builds found: a new one is due.")
        output(due="true", age_days="", build="")
        return

    attrs = builds["data"][0]["attributes"]
    uploaded = dt.datetime.fromisoformat(attrs["uploadedDate"].replace("Z", "+00:00"))
    age = (dt.datetime.now(dt.timezone.utc) - uploaded).total_seconds() / 86400
    due = age >= max_age or bool(attrs.get("expired"))
    expires = (attrs.get("expirationDate") or "")[:10] or "unknown"
    summary(
        f"Newest TestFlight build {attrs.get('version')} "
        f"({attrs.get('processingState', '').lower()}) was uploaded "
        f"{uploaded:%Y-%m-%d}, {age:.1f} days ago; it expires {expires}. "
        + (
            f"That's at least {max_age:g} days: a new build is due."
            if due
            else f"A new build is due at {max_age:g} days, in {max_age - age:.1f} days."
        )
    )
    output(due=str(due).lower(), age_days=f"{age:.1f}", build=attrs.get("version", ""))


if __name__ == "__main__":
    main()
