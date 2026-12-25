"""Skriver versions.json med den nyeste version, folk kan hente, pr. platform.

iOS: den nyeste version, som Apple har godkendt til TestFlight (beta-gennemgang).
Android: versionen i filen android-version.txt, som "Byg apps" lægger på
udgivelsen "nyeste" sammen med APK'en (gives som argument).

Appen spørger serveren (/api/version), som læser filen fra udgivelsen "versioner".

Brug: python ops/app_versions.py [android-version.txt]
"""

import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(__file__))
from testflight_public import BUNDLE_ID, call  # noqa: E402

SEMVER = re.compile(r"^\d+\.\d+\.\d+$")


def ios_version():
    """(version, build) for det nyeste build, Apple har godkendt."""
    apps = (call("GET", "/v1/apps", params={"filter[bundleId]": BUNDLE_ID}) or {}).get("data") or []
    if not apps:
        return None
    res = call("GET", "/v1/builds", params={
        "filter[app]": apps[0]["id"], "sort": "-uploadedDate", "limit": 20,
        "include": "betaAppReviewSubmission,preReleaseVersion"}) or {}
    included = {(i["type"], i["id"]): i["attributes"] for i in res.get("included", [])}
    for b in res.get("data", []):
        rel = b.get("relationships", {})
        sub = (rel.get("betaAppReviewSubmission", {}) or {}).get("data") or {}
        pre = (rel.get("preReleaseVersion", {}) or {}).get("data") or {}
        state = included.get(("betaAppReviewSubmissions", sub.get("id")), {}).get("betaReviewState")
        version = included.get(("preReleaseVersions", pre.get("id")), {}).get("version")
        if state == "APPROVED" and version and SEMVER.match(version):
            build = b.get("attributes", {}).get("version", "")
            return version, int(build) if str(build).isdigit() else 0
    return None


def android_version(path):
    """(version, build) fra android-version.txt (linje 1: version, linje 2: build)."""
    try:
        lines = open(path).read().split()
    except OSError:
        return None
    if not lines or not SEMVER.match(lines[0]):
        return None
    build = int(lines[1]) if len(lines) > 1 and lines[1].isdigit() else 0
    return lines[0], build


def main():
    # "ios"/"android" er versionen (som ældre servere læser), "*_build" buildet.
    out = {}
    ios = ios_version()
    if ios:
        out["ios"], out["ios_build"] = ios
    if len(sys.argv) > 1:
        android = android_version(sys.argv[1])
        if android:
            out["android"], out["android_build"] = android
    print("Versioner:", out)
    with open("versions.json", "w") as f:
        json.dump(out, f, sort_keys=True)


if __name__ == "__main__":
    main()
