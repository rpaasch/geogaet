"""Gør Plonkadonk klar til et offentligt TestFlight-link.

Opretter (eller genbruger) en ekstern testergruppe med offentligt link, udfylder
oplysningerne til Apples beta-gennemgang, tilføjer det nyeste build til gruppen
og sender det til gennemgang. Kan køres igen og igen – den springer over, hvad
der allerede er gjort.

Miljøvariabler: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY (indholdet af .p8-filen).
Skriver det offentlige link til filen testflight_link.txt.
"""

import os
import sys
import time

import jwt
import requests

BUNDLE_ID = "dk.rpaasch.geogaet"
GROUP_NAME = "Offentlig"
CONTACT = {
    "contactFirstName": "Rasmus",
    "contactLastName": "Paasch",
    "contactEmail": "rp@netdot.dk",
    "contactPhone": "+45 23 60 40 85",
}
DESCRIPTIONS = {
    "da": "Plonkadonk er et lille gættespil med Street View. Kig dig omkring, "
    "sæt nålen på kortet og se, hvor tæt du kom. Spil alene, med venner "
    "eller på skift.",
    "en-US": "Plonkadonk is a small Street View guessing game. Look around, drop "
    "the pin on the map and see how close you got. Play alone, with friends "
    "or take turns.",
}
WHAT_TO_TEST = {
    "da": "Spil et par runder alene og med venner. Fortæl, hvis noget ser "
    "forkert ud, eller hvis Street View ikke indlæses.",
    "en-US": "Play a few rounds alone and with friends. Let us know if anything "
    "looks wrong or if Street View doesn't load.",
}
REVIEW_NOTES = (
    "Plonkadonk is a casual geography guessing game using Google Street View. "
    "No account or login is needed: tap 'Spil alene' (Play alone) to start a "
    "round, look around, open the map and place a pin to guess."
)

API = "https://api.appstoreconnect.apple.com"


def token() -> str:
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
        os.environ["ASC_KEY"],
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"},
    )


S = requests.Session()


def call(method: str, path: str, ok=(200, 201, 204), **kw):
    S.headers["Authorization"] = f"Bearer {token()}"
    r = S.request(method, API + path, timeout=60, **kw)
    if r.status_code not in ok:
        print(f"{method} {path} -> {r.status_code}: {r.text[:800]}")
        return None
    return r.json() if r.content else {}


def must(res, what):
    if res is None:
        sys.exit(f"Fejl: {what}")
    return res


def main():
    app = must(call("GET", "/v1/apps", params={"filter[bundleId]": BUNDLE_ID}), "find appen")["data"][0]
    app_id = app["id"]
    print("App:", app["attributes"]["name"], app_id)

    # Appens navn i App Store Connect (kan fejle, hvis det ikke kan redigeres – det er ok).
    infos = call("GET", f"/v1/apps/{app_id}/appInfos") or {"data": []}
    for info in infos["data"]:
        locs = call("GET", f"/v1/appInfos/{info['id']}/appInfoLocalizations") or {"data": []}
        for loc in locs["data"]:
            if loc["attributes"].get("name") != "Plonkadonk":
                call("PATCH", f"/v1/appInfoLocalizations/{loc['id']}", json={
                    "data": {"type": "appInfoLocalizations", "id": loc["id"], "attributes": {"name": "Plonkadonk"}}})

    # Oplysninger til beta-gennemgangen.
    detail = must(call("GET", f"/v1/apps/{app_id}/betaAppReviewDetail"), "hent review-oplysninger")["data"]
    must(call("PATCH", f"/v1/betaAppReviewDetails/{detail['id']}", json={"data": {
        "type": "betaAppReviewDetails", "id": detail["id"],
        "attributes": {**CONTACT, "demoAccountRequired": False, "notes": REVIEW_NOTES}}}), "gem review-oplysninger")

    # Beskrivelse og feedback-mail pr. sprog.
    existing = {l["attributes"]["locale"]: l["id"] for l in
                must(call("GET", f"/v1/apps/{app_id}/betaAppLocalizations"), "hent beskrivelser")["data"]}
    for locale, text in DESCRIPTIONS.items():
        attrs = {"description": text, "feedbackEmail": CONTACT["contactEmail"]}
        if locale in existing:
            call("PATCH", f"/v1/betaAppLocalizations/{existing[locale]}", json={"data": {
                "type": "betaAppLocalizations", "id": existing[locale], "attributes": attrs}})
        else:
            call("POST", "/v1/betaAppLocalizations", json={"data": {
                "type": "betaAppLocalizations", "attributes": {**attrs, "locale": locale},
                "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})

    # Gruppen med offentligt link.
    groups = must(call("GET", f"/v1/apps/{app_id}/betaGroups"), "hent grupper")["data"]
    group = next((g for g in groups if g["attributes"]["name"] == GROUP_NAME), None)
    if not group:
        group = must(call("POST", "/v1/betaGroups", json={"data": {
            "type": "betaGroups",
            "attributes": {"name": GROUP_NAME, "publicLinkEnabled": True, "publicLinkLimitEnabled": False,
                           "feedbackEnabled": True},
            "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}}), "opret gruppe")["data"]
    elif not group["attributes"].get("publicLinkEnabled"):
        group = must(call("PATCH", f"/v1/betaGroups/{group['id']}", json={"data": {
            "type": "betaGroups", "id": group["id"],
            "attributes": {"publicLinkEnabled": True, "publicLinkLimitEnabled": False}}}), "slå link til")["data"]
    gid = group["id"]
    print("Gruppe:", gid)

    # Nyeste færdigbehandlede build (vent op til 30 min, hvis det lige er uploadet).
    build = None
    for _ in range(60):
        builds = must(call("GET", "/v1/builds", params={
            "filter[app]": app_id, "sort": "-uploadedDate", "limit": 1}), "hent builds")["data"]
        if builds and builds[0]["attributes"]["processingState"] == "VALID":
            build = builds[0]
            break
        print("Venter på, at Apple er færdig med buildet …")
        time.sleep(30)
    if not build:
        sys.exit("Intet færdigt build fundet.")
    bid = build["id"]
    print("Build:", build["attributes"]["version"], bid)

    if build["attributes"].get("usesNonExemptEncryption") is None:
        call("PATCH", f"/v1/builds/{bid}", json={"data": {
            "type": "builds", "id": bid, "attributes": {"usesNonExemptEncryption": False}}})

    have = {l["attributes"]["locale"]: l["id"] for l in
            (call("GET", f"/v1/builds/{bid}/betaBuildLocalizations") or {"data": []})["data"]}
    for locale, text in WHAT_TO_TEST.items():
        if locale in have:
            call("PATCH", f"/v1/betaBuildLocalizations/{have[locale]}", json={"data": {
                "type": "betaBuildLocalizations", "id": have[locale], "attributes": {"whatsNew": text}}})
        else:
            call("POST", "/v1/betaBuildLocalizations", json={"data": {
                "type": "betaBuildLocalizations", "attributes": {"locale": locale, "whatsNew": text},
                "relationships": {"build": {"data": {"type": "builds", "id": bid}}}}})

    call("POST", f"/v1/betaGroups/{gid}/relationships/builds",
         json={"data": [{"type": "builds", "id": bid}]})

    sub = call("POST", "/v1/betaAppReviewSubmissions", ok=(201, 409, 422), json={"data": {
        "type": "betaAppReviewSubmissions",
        "relationships": {"build": {"data": {"type": "builds", "id": bid}}}}})
    state = call("GET", f"/v1/builds/{bid}/betaAppReviewSubmission") or {}
    print("Gennemgang:", (state.get("data") or {}).get("attributes", {}).get("betaReviewState"))

    # Status for de seneste builds' gennemgang (til fejlfinding).
    recent = call("GET", "/v1/builds", params={"filter[app]": app_id, "sort": "-uploadedDate", "limit": 5,
                                                "include": "betaAppReviewSubmission"}) or {}
    subs = {i["id"]: i["attributes"].get("betaReviewState") for i in recent.get("included", [])}
    for b in recent.get("data", []):
        rel = (b.get("relationships", {}).get("betaAppReviewSubmission", {}) or {}).get("data") or {}
        print("  build", b["attributes"]["version"], b["attributes"].get("processingState"),
              "gennemgang:", subs.get(rel.get("id"), "-"))

    group = must(call("GET", f"/v1/betaGroups/{gid}"), "hent gruppe")["data"]
    link = group["attributes"].get("publicLink") or ""
    print("Offentligt link:", link)
    with open("testflight_link.txt", "w") as f:
        f.write(link)


if __name__ == "__main__":
    main()
