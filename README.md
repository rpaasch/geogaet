# GeoGæt 🌍

Gæt hvor i verden du står, ud fra Google Street View: alene, med venner via en spilkode eller mod tilfældige modspillere.

- **Regioner:** Danmark, UK, Europa og hele verden
- **5 runder á 90 sekunder.** Jo tættere dit gæt er på, jo flere point (max 5.000 pr. runde)
- **App:** Flutter (iOS + Android) med en lille native bro til Street View (`GMSPanoramaView` / `StreetViewPanoramaView`)
- **Server:** Cloudflare Worker med Durable Objects (`server/`). Den står for rum, matchmaking og finder steder via Street View Metadata

## Opsætning

| Secret (GitHub → Settings → Secrets → Actions) | Bruges til |
|---|---|
| `MAPS_API_KEY` | Google Maps-nøgle med *Maps SDK for Android*, *Maps SDK for iOS* og *Street View Static API* |
| `CLOUDFLARE_API_TOKEN` *(valgfri)* | Automatisk deploy af serveren, når `server/` ændres |
| `CLOUDFLARE_ACCOUNT_ID` *(valgfri)* | Samme |

Serveren skal også have nøglen som Worker-secret `MAPS_API_KEY`. Det sker automatisk, hvis Cloudflare-tokenet er sat op. Ellers skal den lægges ind under *Workers → geogaet → Settings → Variables and Secrets*.

## Builds

GitHub Actions bygger ved hvert push til `main`:

- **Android:** `geogaet.apk` lægges på udgivelsen [*nyeste*](../../releases/tag/nyeste)
- **iOS:** en usigneret `.ipa` som artefakt. Den skal signeres, før den kan installeres. TestFlight er næste skridt.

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
