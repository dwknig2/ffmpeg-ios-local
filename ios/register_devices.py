"""Register the iOS UDIDs requested by the signing workflow via Apple's API."""
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt

BASE = "https://api.appstoreconnect.apple.com/v1"
KEY_ID = os.environ["APP_STORE_CONNECT_KEY_ID"]
ISSUER_ID = os.environ["APP_STORE_CONNECT_ISSUER_ID"]
PRIVATE_KEY = os.environ["APP_STORE_CONNECT_PRIVATE_KEY"]
UDIDS = [v.strip() for v in os.environ["IOS_DEVICE_UDIDS"].replace("\n", ",").split(",") if v.strip()]
if not UDIDS:
    sys.exit("IOS_DEVICE_UDIDS is empty")


def token():
    return jwt.encode(
        {"iss": ISSUER_ID, "iat": int(time.time()), "exp": int(time.time()) + 900, "aud": "appstoreconnect-v1"},
        PRIVATE_KEY,
        algorithm="ES256",
        headers={"kid": KEY_ID, "typ": "JWT"},
    )


def request(method, path, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(
        BASE + path,
        data=data,
        method=method,
        headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        detail = error.read().decode("utf-8", "replace")
        raise RuntimeError(f"Apple Developer API {method} {path} failed ({error.code}): {detail}") from error


for index, udid in enumerate(dict.fromkeys(UDIDS), start=1):
    query = urllib.parse.urlencode({"filter[udid]": udid, "filter[platform]": "IOS", "limit": "200"})
    found = request("GET", "/devices?" + query).get("data", [])
    enabled = next((d for d in found if d.get("attributes", {}).get("status") == "ENABLED"), None)
    if enabled:
        print(f"Device {index} already registered and enabled")
        continue
    request("POST", "/devices", {"data": {"type": "devices", "attributes": {
        "name": f"Local Cut device {index}", "platform": "IOS", "udid": udid
    }}})
    print(f"Registered Local Cut device {index}")
