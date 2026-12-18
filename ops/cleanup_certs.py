"""Rydder op i udviklercertifikater, som GitHub Actions har oprettet.

Rører kun certifikater med visningsnavnet "Created via API" (dem, xcodebuild
opretter på CI-maskiner). Certifikater lavet i Xcode på en Mac bliver stående.

Tilstand styres af ops/cleanup-certs.mode: "list" (standard) eller "revoke".
"""
import os
import sys
import time

import jwt
import requests

KEY_ID = os.environ["ASC_KEY_ID"]
ISSUER = os.environ["ASC_ISSUER_ID"]
KEY = os.environ["ASC_KEY"]
MODE = open("ops/cleanup-certs.mode").read().strip() if os.path.exists("ops/cleanup-certs.mode") else "list"

token = jwt.encode(
    {"iss": ISSUER, "iat": int(time.time()), "exp": int(time.time()) + 600, "aud": "appstoreconnect-v1"},
    KEY,
    algorithm="ES256",
    headers={"kid": KEY_ID, "typ": "JWT"},
)
h = {"Authorization": f"Bearer {token}"}
api = "https://api.appstoreconnect.apple.com/v1"

r = requests.get(f"{api}/certificates", headers=h, params={"limit": 200})
r.raise_for_status()
certs = r.json()["data"]

ci, other = [], []
for c in certs:
    a = c["attributes"]
    row = f'{a.get("certificateType", "?"):<22} {a.get("displayName") or "":<20} udløber {str(a.get("expirationDate"))[:10]}  {a.get("name")}'
    is_ci = a.get("displayName") == "Created via API" and "DEVELOPMENT" in (a.get("certificateType") or "")
    (ci if is_ci else other).append((c["id"], row))

print(f"Tilstand: {MODE}\n")
print(f"Oprettet af GitHub Actions ({len(ci)}) – {'tilbagekaldes' if MODE == 'revoke' else 'ville blive tilbagekaldt'}:")
for _, row in ci:
    print("  ", row)
print(f"\nBliver stående ({len(other)}):")
for _, row in other:
    print("  ", row)

if MODE == "revoke":
    print()
    for cid, row in ci:
        d = requests.delete(f"{api}/certificates/{cid}", headers=h)
        print("Tilbagekaldt" if d.status_code == 204 else f"FEJL {d.status_code}", row)
        if d.status_code != 204:
            sys.exit(1)
