"""Henter TestFlight-feedback (kommentarer, skærmbilleder og nedbrud) til mappen feedback/.

Workflowet krypterer mappen, før den lægges op – feedback kan indeholde
testernes navne og e-mails, og repoet er offentligt.

Miljøvariabler: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY.
"""

import json
import os
import sys

import requests

sys.path.insert(0, os.path.dirname(__file__))
from testflight_public import BUNDLE_ID, call  # noqa: E402

OUT = "feedback"


def all_pages(path, params):
    items, included = [], []
    res = call("GET", path, params=params)
    while res:
        items += res.get("data", [])
        included += res.get("included", [])
        nxt = (res.get("links") or {}).get("next")
        if not nxt:
            break
        res = call("GET", nxt.replace("https://api.appstoreconnect.apple.com", ""))
    return items, included


def urls(obj):
    """Alle billed-URL'er i et objekt (Apple ændrer formatet af og til)."""
    if isinstance(obj, dict):
        for k, v in obj.items():
            if k in ("url", "templateUrl") and isinstance(v, str) and v.startswith("http"):
                w, h = obj.get("width", 1200), obj.get("height", 2600)
                yield v.replace("{w}", str(w)).replace("{h}", str(h)).replace("{f}", "png")
            else:
                yield from urls(v)
    elif isinstance(obj, list):
        for v in obj:
            yield from urls(v)


def main():
    os.makedirs(OUT, exist_ok=True)
    apps = (call("GET", "/v1/apps", params={"filter[bundleId]": BUNDLE_ID}) or {}).get("data") or []
    if not apps:
        sys.exit("Fandt ikke appen.")
    app_id = apps[0]["id"]
    params = {"limit": 50, "sort": "-createdDate", "include": "build,tester"}

    shots, inc1 = all_pages(f"/v1/apps/{app_id}/betaFeedbackScreenshotSubmissions", params)
    crashes, inc2 = all_pages(f"/v1/apps/{app_id}/betaFeedbackCrashSubmissions", params)
    print(f"Skærmbillede-feedback: {len(shots)}, nedbrud: {len(crashes)}")

    for s in shots:
        for n, u in enumerate(urls(s.get("attributes", {}))):
            r = requests.get(u, timeout=60)  # uden Apple-nøglen
            if r.ok:
                name = f"{OUT}/{s['id']}_{n}.png"
                open(name, "wb").write(r.content)
                s.setdefault("_files", []).append(os.path.basename(name))

    for c in crashes:
        log = call("GET", f"/v1/betaFeedbackCrashSubmissions/{c['id']}/crashLog") or {}
        text = ((log.get("data") or {}).get("attributes") or {}).get("logText")
        if text:
            name = f"{OUT}/{c['id']}_crash.txt"
            open(name, "w").write(text)
            c["_files"] = [os.path.basename(name)]

    with open(f"{OUT}/feedback.json", "w") as f:
        json.dump({"screenshots": shots, "crashes": crashes, "included": inc1 + inc2}, f,
                  ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
