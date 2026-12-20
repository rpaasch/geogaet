# Plonkadonk

<img src="assets/icon/plonkadonk_1024.png" width="128" alt="Plonk, Plonkadonks maskot">

Plonkadonk er et spil, hvor du gætter, hvor i verden du står, ud fra Google Street View: alene, med venner via en spilkode eller mod tilfældige modspillere.

- **Regioner:** Danmark, UK, Europa og hele verden
- **5 runder á 90 sekunder.** Jo tættere dit gæt er på, jo flere point (max 5.000 pr. runde)
- **App:** Flutter (iOS + Android) med en lille native bro til Street View (`GMSPanoramaView` / `StreetViewPanoramaView`)
- **Server:** Cloudflare Worker med Durable Objects (`server/`). Den står for rum, matchmaking og finder steder via Street View Metadata

## Opsætning

| Secret (GitHub → Settings → Secrets → Actions) | Bruges til |
|---|---|
| `MAPS_API_KEY_IOS` | Google-nøgle kun til *Maps SDK for iOS*, låst til Bundle ID `dk.rpaasch.geogaet` |
| `MAPS_API_KEY_ANDROID` | Google-nøgle kun til *Maps SDK for Android*, låst til pakkenavn + SHA-1 |
| `ANDROID_KEYSTORE_BASE64` | Release-keystore (`.jks`) som base64 |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore-adgangskode |
| `ANDROID_KEY_ALIAS` *(valgfri)* | Standard `geogaet` |
| `APPLE_TEAM_ID` *(valgfri)* | Team ID – standard er `XY6GZ256WA` |
| `APP_STORE_CONNECT_KEY_ID` | Key ID på en App Store Connect API-nøgle (rolle: *Admin*) |
| `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID fra samme side |
| `APP_STORE_CONNECT_API_KEY` | Hele indholdet af `.p8`-filen |
| `CLOUDFLARE_API_TOKEN` *(valgfri)* | Automatisk deploy af serveren, når `server/` ændres |
| `CLOUDFLARE_ACCOUNT_ID` *(valgfri)* | Samme |

Serveren har sin **egen** nøgle (kun *Street View Static API*) som Worker-secret `MAPS_API_KEY`. Den kommer aldrig ind i en app. Det sker automatisk, hvis Cloudflare-tokenet er sat op. Ellers skal den lægges ind under *Workers → geogaet → Settings → Variables and Secrets*.

## Builds

GitHub Actions bygger ved hvert push til `main`:

- **Android:** `geogaet.apk` lægges på udgivelsen [*nyeste*](../../releases/tag/nyeste)
- **iOS:** arkiveres, signeres automatisk i skyen via App Store Connect-nøglen og uploades til **TestFlight**. Uden Apple-nøglerne laves kun et usigneret kontrol-build.

## Lokalt

```bash
flutter run --dart-define=MAPS_API_KEY=...          # iOS
MAPS_API_KEY=... flutter run                         # Android

cd server && npm install && npx wrangler dev         # server på :8787
flutter run --dart-define=GAME_SERVER=http://localhost:8787
```

## Protokol (WebSocket, JSON)

Klient → server: `start`, `guess {lat,lng}`, `ping`
Server → klient: `welcome`, `room`, `loading`, `round {panoId,…}`, `guessed`, `roundResult {truth,guesses}`, `final {standings}`, `error`

## Områdedata

`server/data/areas/` indeholder forenklede grænser for kommuner og postnumre (bygget med `server/scripts/build_areas.py`).
Kilder: kommunegrænser fra DAGI og postnumre (uden havområder) fra DAWA, begge © Klimadatastyrelsen, CC BY 4.0
– via [blackplague/geojson-danish-municipalities](https://github.com/blackplague/geojson-danish-municipalities) og [mortenscheel/postnumre-geojson-clipped](https://github.com/mortenscheel/postnumre-geojson-clipped).


## Maskotten

Plonk er et buttet lille gråt æsel med en kortnål, tegnet i kode (`lib/mascot.dart`). App-ikonet renderes med `flutter test --update-goldens --tags screens --run-skipped test/screens/icon_render_test.dart`.

Lavet med ❤️ i Dyssegård.
