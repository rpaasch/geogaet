"""Laver --dart-define'er til Firebase ud fra GitHub-secrets (aldrig i repoet).

Læser GOOGLE_SERVICES_JSON (Android) og GOOGLE_SERVICE_INFO_PLIST (iOS) fra
miljøet og skriver FB_DEFINES til $GITHUB_ENV. Værdierne maskeres i loggen.
Mangler en secret, bygges appen bare uden notifikationer på den platform.
"""

import json
import os
import plistlib

defs = {}
android = os.environ.get("GOOGLE_SERVICES_JSON", "").strip()
ios = os.environ.get("GOOGLE_SERVICE_INFO_PLIST", "").strip()

if android:
    j = json.loads(android)
    client = next(
        c for c in j["client"]
        if c["client_info"]["android_client_info"]["package_name"] == "dk.rpaasch.geogaet"
    )
    defs["FB_API_KEY_ANDROID"] = client["api_key"][0]["current_key"]
    defs["FB_APP_ID_ANDROID"] = client["client_info"]["mobilesdk_app_id"]
    defs["FB_SENDER_ID"] = j["project_info"]["project_number"]
    defs["FB_PROJECT_ID"] = j["project_info"]["project_id"]
if ios:
    p = plistlib.loads(ios.encode())
    assert p["BUNDLE_ID"] == "dk.rpaasch.geogaet", "GoogleService-Info.plist er til en anden app"
    defs["FB_API_KEY_IOS"] = p["API_KEY"]
    defs["FB_APP_ID_IOS"] = p["GOOGLE_APP_ID"]
    defs.setdefault("FB_SENDER_ID", p["GCM_SENDER_ID"])
    defs.setdefault("FB_PROJECT_ID", p["PROJECT_ID"])

for v in defs.values():
    print(f"::add-mask::{v}")
print("Android-notifikationer:", "ja" if android else "NEJ (GOOGLE_SERVICES_JSON mangler)")
print("iPhone-notifikationer:", "ja" if ios else "NEJ (GOOGLE_SERVICE_INFO_PLIST mangler)")
line = " ".join(f"--dart-define={k}={v}" for k, v in defs.items())
with open(os.environ["GITHUB_ENV"], "a") as f:
    f.write(f"FB_DEFINES={line}\n")
