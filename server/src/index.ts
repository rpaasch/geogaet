// GeoGæt-server: Cloudflare Worker + Durable Objects.
//
//  POST /api/rooms            {region}          -> {code}      (spil med venner / alene)
//  GET  /ws/room/:code?name=                    -> WebSocket   (deltag i et rum)
//  GET  /ws/turn/:code?token=                   -> WebSocket   (live-besked, når et spil med venner ændrer sig)
//  GET  /ws/quick?name=&region=                 -> WebSocket   (find tilfældige modspillere)
//
// Serveren vælger stederne via Street View Metadata (gratis) og regner point ud,
// så alle spillere i et rum ser de samme panoramaer, og facit først sendes efter gæt.

import { DurableObject } from "cloudflare:workers";

export interface Env {
  ROOM: DurableObjectNamespace<Room>;
  LOBBY: DurableObjectNamespace<Lobby>;
  TURN: DurableObjectNamespace<Turn>;
  USER: DurableObjectNamespace<User>;
  AUTH: DurableObjectNamespace<Auth>;
  CHAT: DurableObjectNamespace<Chat>;
  /// Firebase-tjenestekontoens JSON (secret) – til notifikationer.
  FCM_SERVICE_ACCOUNT?: string;
  /// E-mail, som anmeldte chatbeskeder sendes til (secret).
  REPORT_TO?: string;
  EMAIL: { send(message: Record<string, unknown>): Promise<{ messageId: string }> };
  MAPS_API_KEY: string;
}

// ---------------------------------------------------------------- regioner

type Box = [latMin: number, latMax: number, lngMin: number, lngMax: number, weight: number];

interface Region {
  name: string;
  boxes: Box[];
  radius: number; // meter – hvor langt fra det tilfældige punkt der må søges efter panorama
  scaleKm: number; // pointskala: 5000 * e^(-afstand/scaleKm)
  areas?: LoadedArea[]; // kun for egne områder (kommuner/postnumre)
  circle?: Circle; // kun for "hvor som helst": en cirkel om et valgt sted
}

// ---------------------------------------------------------------- hvor som helst (et sted + en radius)

interface Circle {
  lat: number;
  lng: number;
  km: number; // radius
}

const CIRCLE_KM = [1, 3, 10, 30, 100, 300];

/** Et tilfældigt punkt jævnt fordelt i cirklen. */
function pickInCircle(c: Circle): { lat: number; lng: number; radius: number } {
  const d = c.km * Math.sqrt(Math.random());
  const a = Math.random() * 2 * Math.PI;
  const lat = c.lat + (d / 111.32) * Math.cos(a);
  const lng = c.lng + (d / (111.32 * Math.max(0.05, Math.cos((c.lat * Math.PI) / 180)))) * Math.sin(a);
  // Søgeradius efter cirklens størrelse: 150 m i en lille by, op til 20 km i en stor cirkel.
  const radius = Math.round(Math.min(20000, Math.max(150, c.km * 100)));
  return { lat, lng, radius };
}

function circleBbox(c: Circle): [number, number, number, number] {
  const dLat = c.km / 111.32;
  const dLng = c.km / (111.32 * Math.max(0.05, Math.cos((c.lat * Math.PI) / 180)));
  return [c.lng - dLng, Math.max(-85, c.lat - dLat), c.lng + dLng, Math.min(85, c.lat + dLat)];
}

/** Stedsøgning til "hvor som helst" (OpenStreetMap Nominatim). */
async function searchPlaces(q: string, lang: string): Promise<unknown[]> {
  const url =
    "https://nominatim.openstreetmap.org/search?format=jsonv2&limit=8&addressdetails=0" +
    `&accept-language=${encodeURIComponent(lang)}&q=${encodeURIComponent(q)}`;
  const res = await fetch(url, {
    headers: { "user-agent": "Plonkadonk/1.0 (+https://plonkadonk.netdot.dk)" },
    cf: { cacheTtl: 86400, cacheEverything: true },
  });
  if (!res.ok) throw new Error(`Nominatim ${res.status}`);
  const rows = (await res.json()) as {
    name?: string;
    display_name: string;
    lat: string;
    lon: string;
    boundingbox?: string[];
  }[];
  const seen = new Set<string>();
  const out = [];
  for (const r of rows) {
    const parts = r.display_name.split(", ");
    const name = r.name || parts[0];
    const detail = parts.slice(1).join(", ");
    const key = `${name}|${detail}`;
    if (seen.has(key)) continue;
    seen.add(key);
    // Foreslået radius ud fra stedets størrelse.
    let km = 10;
    if (r.boundingbox) {
      const [s1, n1, w1, e1] = r.boundingbox.map(Number);
      const diag = distanceKm(s1, w1, n1, e1);
      km = Math.max(10, CIRCLE_KM.find((k) => k * 2 >= diag * 0.8) ?? 300);
    }
    out.push({ name, detail, lat: Number(r.lat), lng: Number(r.lon), km });
  }
  return out;
}

// ---------------------------------------------------------------- egne områder (kommuner og postnumre)

// Grænserne ligger i repoet (server/data/areas) og hentes kun, når de bruges.
const AREA_BASE = "https://raw.githubusercontent.com/rpaasch/geogaet/main/server/data/areas/";
const MAX_AREAS = 10;

const SITE_BASE = "https://raw.githubusercontent.com/rpaasch/geogaet/main/site/";
const SITE_TYPES: Record<string, string> = {
  html: "text/html; charset=utf-8",
  png: "image/png",
  jpg: "image/jpeg",
  svg: "image/svg+xml",
  woff2: "font/woff2",
};

/** Serverer hjemmesidens filer fra repoet (kun kendte filtyper). */
async function serveSite(path: string): Promise<Response | null> {
  const file = path === "/" ? "index.html" : path.slice(1);
  if (!/^(index\.html|(img|fonts)\/[a-z0-9-]+\.(png|jpg|svg|woff2))$/.test(file)) return null;
  const ext = file.split(".").pop() ?? "";
  const ttl = ext === "html" ? 300 : 86400;
  const res = await fetch(SITE_BASE + file, { cf: { cacheTtl: ttl, cacheEverything: true } });
  if (!res.ok) return null;
  return new Response(res.body, {
    headers: { "content-type": SITE_TYPES[ext], "cache-control": `public, max-age=${ttl}` },
  });
}

interface AreaInfo {
  id: string; // k0350 = kommune, p4060 = postnummer
  t: "k" | "p";
  n: string; // navn, fx "Lejre Kommune" eller "4060 Kirke Såby"
  c: string;
  b: [number, number, number, number]; // bbox: minLng, minLat, maxLng, maxLat
  a: number; // areal i km²
}

interface LoadedArea extends AreaInfo {
  polys: number[][][][]; // polygon → ring → punkt → [lng, lat]
}

async function fetchCachedJson<T>(url: string): Promise<T> {
  const res = await fetch(url, { cf: { cacheTtl: 86400, cacheEverything: true } });
  if (!res.ok) throw new Error(`HTTP ${res.status} for ${url}`);
  return (await res.json()) as T;
}

const loadIndex = () => fetchCachedJson<AreaInfo[]>(AREA_BASE + "index.json");

function insideRing(lng: number, lat: number, ring: number[][]): boolean {
  let inside = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [xi, yi] = ring[i];
    const [xj, yj] = ring[j];
    if (yi > lat !== yj > lat && lng < ((xj - xi) * (lat - yi)) / (yj - yi) + xi) inside = !inside;
  }
  return inside;
}

function insideArea(lng: number, lat: number, area: LoadedArea): boolean {
  const [x1, y1, x2, y2] = area.b;
  if (lng < x1 || lng > x2 || lat < y1 || lat > y2) return false;
  // Lige-ulige-regel over alle ringe: huller (indre ringe) trækkes automatisk fra.
  let inside = false;
  for (const poly of area.polys) for (const ring of poly) if (insideRing(lng, lat, ring)) inside = !inside;
  return inside;
}

function unionBbox(areas: AreaInfo[]): [number, number, number, number] {
  return [
    Math.min(...areas.map((a) => a.b[0])),
    Math.min(...areas.map((a) => a.b[1])),
    Math.max(...areas.map((a) => a.b[2])),
    Math.max(...areas.map((a) => a.b[3])),
  ];
}

function areasName(areas: AreaInfo[]): string {
  const names = areas.map((a) => a.n);
  return names.length <= 2 ? names.join(" og ") : `${names.slice(0, 2).join(", ")} +${names.length - 2}`;
}

/** Pointskala efter områdets størrelse: en kommune ≈ 4–8 km, et postnummer ≈ 1–3 km.
 *  Et gæt, der rammer skalaen ved siden af, giver ca. 1.800 point. */
function areasScaleKm(areas: AreaInfo[]): number {
  const [x1, y1, x2, y2] = unionBbox(areas);
  return Math.max(0.5, Math.round((distanceKm(y1, x1, y2, x2) / 6) * 10) / 10);
}

function pickInAreas(areas: LoadedArea[]): { lat: number; lng: number; radius: number; area: LoadedArea } | null {
  const total = areas.reduce((s, a) => s + a.a, 0);
  let r = Math.random() * total;
  let area = areas[0];
  for (const a of areas) {
    r -= a.a;
    if (r <= 0) {
      area = a;
      break;
    }
  }
  const [x1, y1, x2, y2] = area.b;
  for (let i = 0; i < 300; i++) {
    const lng = x1 + Math.random() * (x2 - x1);
    const lat = y1 + Math.random() * (y2 - y1);
    if (insideArea(lng, lat, area)) {
      // Søgeradius efter områdets størrelse: små bydele 150 m, store kommuner op til 2 km.
      const radius = Math.round(Math.min(2000, Math.max(150, Math.sqrt(area.a) * 250)));
      return { lat, lng, radius, area };
    }
  }
  return null;
}

const REGIONS: Record<string, Region> = {
  dk: {
    name: "Danmark",
    boxes: [
      [54.8, 57.6, 8.2, 10.6, 3], // Jylland og Fyn
      [54.6, 56.1, 10.9, 12.6, 2], // Sjælland, Lolland, Falster, Møn
      [55.0, 55.3, 14.7, 15.15, 0.3], // Bornholm
    ],
    radius: 5000,
    scaleKm: 25,
  },
  uk: {
    name: "Storbritannien",
    boxes: [
      [50.2, 52.9, -5.6, 1.7, 4], // Sydengland og Wales
      [52.9, 55.0, -4.5, 0.3, 3], // Nordengland
      [55.0, 58.5, -6.0, -1.8, 2], // Skotland
      [54.0, 55.2, -8.1, -5.5, 0.6], // Nordirland
    ],
    radius: 8000,
    scaleKm: 80,
  },
  eu: {
    name: "Europa",
    boxes: [
      [54.6, 57.6, 8.2, 12.6, 1], // Danmark
      [55.4, 63.0, 11.5, 18.5, 2], // Sverige
      [58.0, 63.5, 5.5, 11.5, 1.5], // Norge
      [60.0, 64.5, 21.5, 29.5, 1.5], // Finland
      [47.5, 54.8, 6.0, 14.8, 3], // Tyskland
      [51.3, 53.4, 4.0, 6.9, 1], // Holland
      [43.5, 50.8, -1.5, 7.5, 3], // Frankrig
      [37.5, 43.5, -8.8, -0.5, 2.5], // Spanien og Portugal
      [38.5, 46.5, 7.5, 16.0, 2.5], // Italien
      [50.2, 54.5, 14.5, 23.5, 2], // Polen
      [46.5, 51.0, 12.5, 22.0, 2], // Tjekkiet, Østrig, Ungarn, Slovakiet
      [50.2, 55.0, -5.6, 1.7, 2], // England og Wales
      [51.5, 54.3, -10.0, -6.0, 1], // Irland
      [37.0, 41.5, 20.5, 24.5, 1], // Grækenland
      [44.0, 48.0, 22.0, 28.0, 1], // Rumænien
      [54.0, 59.5, 21.0, 28.0, 1], // Baltikum
    ],
    radius: 20000,
    scaleKm: 300,
  },
  cities: {
    name: "Storbyer",
    boxes: [
      [55.626, 55.726, 12.498, 12.638, 1], // København
      [59.279, 59.379, 17.999, 18.139, 1], // Stockholm
      [59.863, 59.963, 10.682, 10.822, 1], // Oslo
      [60.120, 60.220, 24.868, 25.008, 1], // Helsinki
      [51.457, 51.557, -0.198, -0.058, 1], // London
      [48.807, 48.907, 2.282, 2.422, 1], // Paris
      [52.470, 52.570, 13.335, 13.475, 1], // Berlin
      [52.320, 52.420, 4.825, 4.965, 1], // Amsterdam
      [40.367, 40.467, -3.774, -3.634, 1], // Madrid
      [41.340, 41.440, 2.100, 2.240, 1], // Barcelona
      [41.853, 41.953, 12.426, 12.566, 1], // Rom
      [38.672, 38.772, -9.209, -9.069, 1], // Lissabon
      [48.158, 48.258, 16.303, 16.443, 1], // Wien
      [50.026, 50.126, 14.368, 14.508, 1], // Prag
      [47.448, 47.548, 18.970, 19.110, 1], // Budapest
      [52.180, 52.280, 20.942, 21.082, 1], // Warszawa
      [37.934, 38.034, 23.658, 23.798, 1], // Athen
      [40.965, 41.065, 28.909, 29.049, 1], // Istanbul
      [53.300, 53.400, -6.330, -6.190, 1], // Dublin
      [55.903, 56.003, -3.259, -3.119, 1], // Edinburgh
      [40.680, 40.780, -74.060, -73.920, 1], // New York
      [34.002, 34.102, -118.314, -118.174, 1], // Los Angeles
      [41.828, 41.928, -87.700, -87.560, 1], // Chicago
      [37.725, 37.825, -122.489, -122.349, 1], // San Francisco
      [25.712, 25.812, -80.262, -80.122, 1], // Miami
      [43.603, 43.703, -79.453, -79.313, 1], // Toronto
      [45.452, 45.552, -73.637, -73.497, 1], // Montréal
      [19.383, 19.483, -99.203, -99.063, 1], // Mexico City
      [-23.601, -23.501, -46.703, -46.563, 1], // São Paulo
      [-22.957, -22.857, -43.243, -43.103, 1], // Rio de Janeiro
      [-34.654, -34.554, -58.452, -58.312, 1], // Buenos Aires
      [-33.499, -33.399, -70.739, -70.599, 1], // Santiago
      [4.661, 4.761, -74.142, -74.002, 1], // Bogotá
      [-12.096, -11.996, -77.113, -76.973, 1], // Lima
      [35.626, 35.726, 139.580, 139.720, 1], // Tokyo
      [34.644, 34.744, 135.432, 135.572, 1], // Osaka
      [37.517, 37.617, 126.908, 127.048, 1], // Seoul
      [24.983, 25.083, 121.495, 121.635, 1], // Taipei
      [22.252, 22.352, 114.107, 114.247, 1], // Hong Kong
      [13.706, 13.806, 100.432, 100.572, 1], // Bangkok
      [1.302, 1.402, 103.750, 103.890, 1], // Singapore
      [3.089, 3.189, 101.617, 101.757, 1], // Kuala Lumpur
      [-6.258, -6.158, 106.776, 106.916, 1], // Jakarta
      [-33.919, -33.819, 151.139, 151.279, 1], // Sydney
      [-37.864, -37.764, 144.893, 145.033, 1], // Melbourne
      [-36.898, -36.798, 174.693, 174.833, 1], // Auckland
      [-33.975, -33.875, 18.354, 18.494, 1], // Cape Town
      [-26.254, -26.154, 27.977, 28.117, 1], // Johannesburg
      [32.035, 32.135, 34.711, 34.851, 1], // Tel Aviv
      [25.155, 25.255, 55.201, 55.341, 1], // Dubai
    ],
    radius: 800,
    scaleKm: 800,
  },
  world: {
    name: "Hele verden",
    boxes: [
      [36.0, 60.0, -9.0, 28.0, 8], // Europa
      [30.0, 48.0, -122.0, -75.0, 7], // USA
      [43.0, 52.0, -123.0, -65.0, 2], // Canada (syd)
      [16.0, 30.0, -110.0, -88.0, 2], // Mexico
      [-33.0, -5.0, -55.0, -35.0, 3], // Brasilien
      [-40.0, -23.0, -72.0, -58.0, 2], // Argentina og Chile
      [-6.0, 10.0, -80.0, -70.0, 1], // Colombia og Ecuador
      [31.0, 43.0, 130.0, 142.0, 2.5], // Japan
      [34.5, 38.0, 126.5, 129.5, 1], // Sydkorea
      [-38.0, -27.0, 115.0, 153.0, 3], // Australien (syd)
      [-46.0, -35.0, 168.0, 178.0, 1], // New Zealand
      [-34.5, -23.0, 18.0, 32.0, 2], // Sydafrika
      [6.0, 20.0, 98.0, 105.0, 1.5], // Thailand
      [-8.5, -6.0, 105.0, 115.0, 1], // Java
      [8.0, 30.0, 72.0, 88.0, 2], // Indien
      [36.0, 42.0, 26.0, 44.0, 1.5], // Tyrkiet
      [-1.5, 5.0, 33.0, 38.0, 0.7], // Kenya og Uganda
      [5.0, 11.0, -3.0, 2.0, 0.5], // Ghana
    ],
    radius: 50000,
    scaleKm: 1500,
  },
};

// Standard for "find tilfældige modspillere"; ved egne spil vælger værten selv.
const DEFAULT_ROUNDS = 5;
const DEFAULT_SECONDS = 90;
const ROUND_CHOICES = [3, 5, 10];
const SECONDS_CHOICES = [0, 30, 60, 90, 120]; // 0 = ingen tidsgrænse
const RESULT_SECONDS = 10;
const MAX_PLAYERS = 8;

// ---------------------------------------------------------------- hjælpere

interface Location {
  panoId: string;
  lat: number;
  lng: number;
}

function pickPoint(region: Region): [number, number] {
  const total = region.boxes.reduce((s, b) => s + b[4], 0);
  let r = Math.random() * total;
  let box = region.boxes[0];
  for (const b of region.boxes) {
    r -= b[4];
    if (r <= 0) {
      box = b;
      break;
    }
  }
  const lat = box[0] + Math.random() * (box[1] - box[0]);
  const lng = box[2] + Math.random() * (box[3] - box[2]);
  return [lat, lng];
}

async function tryLocation(region: Region, key: string): Promise<Location | null> {
  let lat: number, lng: number, radius: number;
  if (region.areas) {
    const pick = pickInAreas(region.areas);
    if (!pick) return null;
    ({ lat, lng, radius } = pick);
  } else if (region.circle) {
    ({ lat, lng, radius } = pickInCircle(region.circle));
  } else {
    [lat, lng] = pickPoint(region);
    radius = region.radius;
  }
  const url =
    `https://maps.googleapis.com/maps/api/streetview/metadata` +
    `?location=${lat.toFixed(6)},${lng.toFixed(6)}&radius=${radius}&source=outdoor&key=${key}`;
  try {
    const res = await fetch(url);
    const data = (await res.json()) as {
      status: string;
      pano_id?: string;
      location?: { lat: number; lng: number };
      copyright?: string;
    };
    if (data.status !== "OK" || !data.pano_id || !data.location) return null;
    // Kun Googles egne billeder – brugeruploadede fotosfærer er ofte indendørs.
    if (data.copyright && !data.copyright.includes("Google")) return null;
    // Ved egne områder skal panoramaet også ligge inden for et af dem.
    if (region.areas && !region.areas.some((a) => insideArea(data.location!.lng, data.location!.lat, a))) {
      return null;
    }
    const c = region.circle;
    if (c && distanceKm(c.lat, c.lng, data.location.lat, data.location.lng) > c.km) return null;
    return { panoId: data.pano_id, lat: data.location.lat, lng: data.location.lng };
  } catch {
    return null;
  }
}

async function findLocations(region: Region, key: string, count: number, budget = 45): Promise<Location[]> {
  const found: Location[] = [];
  // Højst `budget` opslag i bølger á 5 (gratisplanen tillader 50 subrequests pr. kald).
  for (let wave = 0; wave < Math.floor(budget / 5) && found.length < count; wave++) {
    const results = await Promise.all(Array.from({ length: 5 }, () => tryLocation(region, key)));
    for (const loc of results) {
      if (!loc || found.length >= count) continue;
      const tooClose = found.some((f) => distanceKm(f.lat, f.lng, loc.lat, loc.lng) < region.scaleKm / 5);
      if (!tooClose) found.push(loc);
    }
  }
  return found;
}

function distanceKm(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const rad = Math.PI / 180;
  const dLat = (lat2 - lat1) * rad;
  const dLng = (lng2 - lng1) * rad;
  const a =
    Math.sin(dLat / 2) ** 2 + Math.cos(lat1 * rad) * Math.cos(lat2 * rad) * Math.sin(dLng / 2) ** 2;
  return 6371 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function points(km: number, region: Region): number {
  if (km < 0.025) return 5000; // under 25 m: fuld pot, som i GeoGuessr
  return Math.round(5000 * Math.exp(-km / region.scaleKm));
}

const CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
function newCode(length = 5): string {
  let s = "";
  for (let i = 0; i < length; i++) s += CODE_ALPHABET[Math.floor(Math.random() * CODE_ALPHABET.length)];
  return s;
}

function cleanName(raw: string | null): string {
  const n = (raw ?? "").trim().slice(0, 20);
  return n || "Anonym";
}

/** Tjekker en spillers id og hemmelighed. Returnerer id'et, hvis de passer. */
async function verifiedUser(env: Env, user: unknown): Promise<string | null> {
  const u = user as { id?: unknown; secret?: unknown } | null | undefined;
  const id = String(u?.id ?? "").toUpperCase();
  if (!/^[A-Z0-9]{7}$/.test(id)) return null;
  const ok = await env.USER.get(env.USER.idFromName(id)).checkSecret(String(u?.secret ?? ""));
  return ok ? id : null;
}

/** Gør spillere, der har spillet sammen, til venner begge veje. */
async function befriend(env: Env, ids: string[]) {
  const unique = [...new Set(ids)];
  await Promise.all(
    unique.flatMap((a) =>
      unique.filter((b) => b !== a).map((b) => env.USER.get(env.USER.idFromName(a)).linkFriend(b)),
    ),
  );
}

function json(data: unknown, status = 200): Response {
  // Fejl, som appen får at se, skrives i loggen (Workers Logs), så de kan findes igen.
  const err = (data as { error?: unknown } | null)?.error;
  if (err) console.log(JSON.stringify({ fejl: err, status }));
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "access-control-allow-origin": "*" },
  });
}

type GameConfig = Omit<RoomConfig, "code" | "quick" | "expected">;

/// Læser region, områder, runder og tid fra en forespørgsel.
async function buildGameConfig(raw: unknown): Promise<GameConfig | { error: string }> {
  const body = (raw ?? {}) as {
    region?: string;
    areas?: unknown;
    place?: { name?: unknown; lat?: unknown; lng?: unknown; km?: unknown };
    rounds?: number;
    seconds?: number;
  };
  const rounds = ROUND_CHOICES.includes(body.rounds ?? -1) ? body.rounds! : DEFAULT_ROUNDS;
  const seconds = SECONDS_CHOICES.includes(body.seconds ?? -1) ? body.seconds! : DEFAULT_SECONDS;
  if (body.region === "custom") {
    const ids = Array.isArray(body.areas)
      ? [...new Set(body.areas.filter((x): x is string => typeof x === "string" && /^[kp]\d{3,4}$/.test(x)))]
      : [];
    if (ids.length === 0 || ids.length > MAX_AREAS) return { error: `Vælg mellem 1 og ${MAX_AREAS} områder.` };
    const index = await loadIndex();
    const chosen = ids.map((id) => index.find((a) => a.id === id)).filter((a): a is AreaInfo => !!a);
    if (chosen.length !== ids.length) return { error: "Ukendt område." };
    return {
      region: "custom",
      areas: ids,
      regionName: areasName(chosen),
      scaleKm: areasScaleKm(chosen),
      bbox: unionBbox(chosen),
      rounds,
      seconds,
    };
  }
  if (body.region === "point") {
    const p = body.place ?? {};
    const lat = Number(p.lat);
    const lng = Number(p.lng);
    const km = Number(p.km);
    const name = String(p.name ?? "").trim().slice(0, 40);
    if (!isFinite(lat) || !isFinite(lng) || Math.abs(lat) > 85 || Math.abs(lng) > 180 || !name) {
      return { error: "Vælg et sted." };
    }
    if (!CIRCLE_KM.includes(km)) return { error: "Ukendt radius." };
    const circle = { lat, lng, km };
    return {
      region: "point",
      regionName: name,
      circle,
      scaleKm: Math.max(0.5, Math.round((km / 2.1) * 10) / 10),
      bbox: circleBbox(circle),
      rounds,
      seconds,
    };
  }
  const region = body.region && REGIONS[body.region] ? body.region : "dk";
  return { region, regionName: REGIONS[region].name, rounds, seconds };
}

/// Slår regionen op – for egne områder hentes grænserne.
async function resolveRegionFor(cfg: GameConfig): Promise<Region> {
  if (cfg.region === "point" && cfg.circle) {
    return { name: cfg.regionName, boxes: [], radius: 0, scaleKm: cfg.scaleKm ?? 5, circle: cfg.circle };
  }
  if (cfg.region !== "custom") return REGIONS[cfg.region];
  const index = await loadIndex();
  const areas = await Promise.all(
    (cfg.areas ?? []).map(async (id) => {
      const info = index.find((a) => a.id === id);
      if (!info) throw new Error(`Ukendt område ${id}`);
      const data = await fetchCachedJson<{ p: number[][][][] }>(AREA_BASE + id + ".json");
      return { ...info, polys: data.p };
    }),
  );
  return { name: cfg.regionName, boxes: [], radius: 0, scaleKm: cfg.scaleKm ?? 5, areas };
}

async function createRoom(env: Env, cfg: Omit<RoomConfig, "code">): Promise<string> {
  for (let i = 0; i < 5; i++) {
    // Seks tegn ligesom spil på skift – og koden må ikke være brugt af et af dem.
    const code = newCode(6);
    if (await env.TURN.get(env.TURN.idFromName(code)).exists()) continue;
    const stub = env.ROOM.get(env.ROOM.idFromName(code));
    const ok = await stub.init({ ...cfg, code });
    if (ok) return code;
  }
  throw new Error("Kunne ikke oprette rum");
}

// ---------------------------------------------------------------- Worker

// ---------------------------------------------------------------- notifikationer

/// En telefons adresse til notifikationer (Firebase Cloud Messaging).
interface PushToken {
  token: string;
  platform: string;
  lang: string;
  at: number;
}

/// Tekst på dansk og engelsk – modtagerens telefon bestemmer.
type PushText = { da: { title: string; body: string }; en: { title: string; body: string } };

let fcmAuth: { token: string; exp: number; project: string } | null = null;

function b64url(data: ArrayBuffer | string): string {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : new Uint8Array(data);
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/// Adgangsbillet til FCM, lavet af tjenestekontoen (gyldig en time, genbruges).
async function fcmAccess(env: Env): Promise<{ token: string; project: string } | null> {
  if (!env.FCM_SERVICE_ACCOUNT) return null;
  if (fcmAuth && fcmAuth.exp > Date.now() + 120_000) return fcmAuth;
  const sa = JSON.parse(env.FCM_SERVICE_ACCOUNT) as { client_email: string; private_key: string; project_id: string };
  const now = Math.floor(Date.now() / 1000);
  const head = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = b64url(
    JSON.stringify({
      iss: sa.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    }),
  );
  const pem = sa.private_key.replace(/-----[A-Z ]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${head}.${claim}`));
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${head}.${claim}.${b64url(sig)}`,
    }),
  });
  if (!res.ok) {
    console.log(JSON.stringify({ fejl: "fcm-login", status: res.status }));
    return null;
  }
  const j = (await res.json()) as { access_token: string; expires_in: number };
  fcmAuth = { token: j.access_token, exp: Date.now() + j.expires_in * 1000, project: sa.project_id };
  return fcmAuth;
}

/// Sender en notifikation til alle en brugers telefoner. Fejler stille.
/// [badge]: det, der venter på modtageren ("game:KODE" eller "chat:NØGLE").
/// Det tælles med i det røde tal på app-ikonet.
async function sendPush(env: Env, uid: string, text: PushText, data: Record<string, string>, badge?: string) {
  try {
    const user = env.USER.get(env.USER.idFromName(uid));
    const count = badge ? await user.attend(badge, true) : undefined;
    const auth = await fcmAccess(env);
    if (!auth) return;
    const tokens = await user.pushTokens();
    for (const t of tokens) {
      const txt = t.lang === "en" ? text.en : text.da;
      const res = await fetch(`https://fcm.googleapis.com/v1/projects/${auth.project}/messages:send`, {
        method: "POST",
        headers: { authorization: `Bearer ${auth.token}`, "content-type": "application/json" },
        body: JSON.stringify({
          message: {
            token: t.token,
            notification: txt,
            data,
            android: {
              priority: "high",
              notification: {
                sound: "default",
                tag: data.code ?? "plonkadonk",
                ...(count !== undefined ? { notification_count: count } : {}),
              },
            },
            apns: {
              payload: {
                aps: {
                  sound: "default",
                  "thread-id": data.code ?? "plonkadonk",
                  ...(count !== undefined ? { badge: count } : {}),
                },
              },
            },
          },
        }),
      });
      if (res.status === 404 || res.status === 400) {
        // Appen er slettet, eller adressen er udløbet: glem den.
        const body = await res.text();
        if (/UNREGISTERED|registration token|INVALID_ARGUMENT/i.test(body)) await user.removePushToken(t.token);
      } else if (!res.ok) {
        console.log(JSON.stringify({ fejl: "fcm-send", status: res.status }));
      }
    }
  } catch (e) {
    console.log(JSON.stringify({ fejl: "push", kode: String(e).slice(0, 200) }));
  }
}

const VERSIONS_URL = "https://github.com/rpaasch/geogaet/releases/download/versioner/versions.json";

/** Nyeste udgivne version pr. platform, med link til, hvor den hentes. */
async function latestVersions(): Promise<Record<string, { version: string; build: number; url: string }>> {
  const links: Record<string, string> = {
    ios: "https://plonkadonk.netdot.dk/iphone",
    android: "https://plonkadonk.netdot.dk/android",
  };
  try {
    const res = await fetch(VERSIONS_URL, { cf: { cacheTtl: 600, cacheEverything: true } });
    if (!res.ok) return {};
    const data = (await res.json()) as Record<string, unknown>;
    const out: Record<string, { version: string; build: number; url: string }> = {};
    for (const [platform, url] of Object.entries(links)) {
      const v = data[platform];
      const b = data[`${platform}_build`];
      if (typeof v === "string" && /^\d+\.\d+\.\d+$/.test(v))
        out[platform] = { version: v, build: typeof b === "number" ? b : 0, url };
    }
    return out;
  } catch {
    return {};
  }
}

/// Tilfældige indstillinger til "Udfordr igen": et af de store områder eller en dansk kommune.
type RematchRequest = {
  region: string;
  areas?: string[];
  place?: { name: string; lat: number; lng: number; km: number };
  rounds: number;
};

async function randomGameRequest(): Promise<RematchRequest> {
  const rounds = Math.random() < 0.7 ? 5 : 3;
  if (Math.random() < 0.55) {
    const big = ["dk", "uk", "eu", "cities", "world"].filter((r) => REGIONS[r]);
    return { region: big[Math.floor(Math.random() * big.length)], rounds };
  }
  // Christiansø er for lille til Street View.
  const kommuner = (await loadIndex()).filter((a) => a.id.startsWith("k") && a.id !== "k0411");
  const k = kommuner[Math.floor(Math.random() * kommuner.length)];
  return { region: "custom", areas: [k.id], rounds };
}

/// Opretter et spil på skift (evt. med venner, der får en invitation).
async function createTurn(
  env: Env,
  ctx: ExecutionContext,
  body: { name?: string; user?: { id?: string; secret?: string }; friends?: unknown } & Record<string, unknown>,
): Promise<Response> {
  const built = await buildGameConfig(body);
  if ("error" in built) return json({ error: built.error }, 400);

  const creator = await verifiedUser(env, body.user);
  // Venner, der skal med fra start. De får spillet på deres liste uden kode.
  let invited: { id: string; name: string }[] = [];
  if (Array.isArray(body.friends) && body.friends.length > 0) {
    const uid = creator ?? "";
    if (!uid) return json({ error: "Ukendt bruger." }, 400);
    const me = await env.USER.get(env.USER.idFromName(uid)).profile(String(body.user?.secret ?? ""));
    if ("error" in me) return json(me, 400);
    const ids = [...new Set(body.friends.map(String))].slice(0, MAX_PLAYERS - 1);
    invited = me.friends.filter((f) => ids.includes(f.id));
    if (invited.length !== ids.length) return json({ error: "Kun venner kan inviteres." }, 400);
  }

  for (let i = 0; i < 5; i++) {
    const code = newCode(6);
    if (await env.ROOM.get(env.ROOM.idFromName(code)).exists()) continue;
    const res = await env.TURN.get(env.TURN.idFromName(code)).create(
      { ...built, code },
      cleanName(body.name ?? null),
      invited.map((f) => f.name),
      creator ?? undefined,
      invited.map((f) => f.id),
    );
    if (!res) continue;
    if ("error" in res) return json(res, 400);
    const { others, ...mine } = res;
    await Promise.all([
      ...invited.map((f, k) =>
        env.USER.get(env.USER.idFromName(f.id)).addGame({ code, playerId: others[k].playerId, token: others[k].token }),
      ),
      ...(creator
        ? [env.USER.get(env.USER.idFromName(creator)).addGame({ code, playerId: mine.playerId, token: mine.token })]
        : []),
    ]);
    // De inviterede venner får en notifikation.
    const who = cleanName(body.name ?? null);
    for (const f of invited) {
      ctx.waitUntil(
        sendPush(
          env,
          f.id,
          body.rematch === true
            ? {
                da: { title: `${who} udfordrer dig igen`, body: `Et nyt spil: ${built.regionName}. Spil nu eller når det passer dig.` },
                en: { title: `${who} challenges you again`, body: `A new game: ${built.regionName}. Play now or whenever suits you.` },
              }
            : {
                da: { title: `${who} vil spille med dig`, body: `Et nyt spil i Plonkadonk venter. Spil nu eller når det passer dig.` },
                en: { title: `${who} wants to play with you`, body: `A new Plonkadonk game is waiting. Play now or whenever suits you.` },
              },
          { code, type: "invite" },
          `game:${code}`,
        ),
      );
    }
    return json(mine);
  }
  return json({ error: "Kunne ikke oprette spillet." }, 500);
}

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);

    // Hjemmesiden på plonkadonk.netdot.dk – filerne ligger i repoets site/-mappe.
    if (url.hostname === "plonkadonk.netdot.dk" && request.method === "GET") {
      // Login-linket fra mailen: åbn appen.
      const login = url.pathname.match(/^\/l\/([0-9a-f]{32})\/([0-9a-f]{32})\/?$/);
      if (login) {
        return new Response(loginPage(`plonkadonk://login/${login[1]}/${login[2]}`, url.searchParams.has("en")), {
          headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store", "referrer-policy": "no-referrer" },
        });
      }
      // Invitationslink: /k/KODE viser en side med koden og links til appen.
      const invite = url.pathname.match(/^\/k\/([A-Za-z0-9]{5,6})\/?$/);
      if (invite) {
        const res = await fetch(SITE_BASE + "invite.html", { cf: { cacheTtl: 300, cacheEverything: true } });
        if (res.ok) {
          const code = invite[1].toUpperCase();
          // Forhåndsvisningen i Beskeder/Messenger: hvem inviterer, og hvor spilles der?
          let title = "Spil Plonkadonk med mig!";
          let desc = "Se et billede fra et sted i verden, og gæt hvor det er.";
          try {
            const g =
              (await env.TURN.get(env.TURN.idFromName(code)).summary()) ??
              (await env.ROOM.get(env.ROOM.idFromName(code)).summary());
            if (g && g.open) {
              const host = g.host ? String(g.host) : "";
              title = host ? `${host} udfordrer dig i Plonkadonk` : "Du er udfordret i Plonkadonk";
              desc = `Hvor godt kender du ${g.regionName}? ${g.rounds} runder.`;
            } else if (g) {
              title = "Spillet er allerede i gang";
              desc = "Hent Plonkadonk og start dit eget spil.";
            }
          } catch {}
          const esc = (t: string) =>
            t.replace(/&/g, "&amp;").replace(/"/g, "&quot;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
          const html = (await res.text())
            .replaceAll("{{KODE}}", code)
            .replaceAll("{{OG_TITLE}}", esc(title))
            .replaceAll("{{OG_DESC}}", esc(desc));
          return new Response(html, {
            headers: { "content-type": "text/html; charset=utf-8", "cache-control": "public, max-age=60" },
          });
        }
      }
      const site = await serveSite(url.pathname);
      if (site) return site;
    }
    // Kort link til det offentlige TestFlight-link (iPhone).
    if (url.pathname === "/iphone" || url.pathname === "/ios") {
      return Response.redirect("https://testflight.apple.com/join/26atYEr1", 302);
    }
    // Kort link til nyeste Android-app.
    if (url.pathname === "/android" || url.pathname === "/apk") {
      return Response.redirect(
        "https://github.com/rpaasch/geogaet/releases/download/nyeste/plonkadonk.apk",
        302,
      );
    }
    // Nyeste version pr. platform – appen viser en lille besked, når der er en nyere.
    // Tallene skrives af GitHub-workflowet "Versioner" (iOS: først når Apple har godkendt).
    if (url.pathname === "/api/version") {
      return new Response(JSON.stringify(await latestVersions()), {
        headers: {
          "content-type": "application/json; charset=utf-8",
          "cache-control": "public, max-age=600",
          "access-control-allow-origin": "*",
        },
      });
    }
    if (url.pathname === "/" || url.pathname === "/health") {
      return json({ ok: true, app: "geogaet", regions: Object.keys(REGIONS) });
    }

    // Hvad er en kode? Appen har ét kodefelt til både samtidige spil og spil på skift.
    const codeMatch = url.pathname.match(/^\/api\/codes\/([A-Za-z0-9]{4,8})$/);
    if (codeMatch) {
      const code = codeMatch[1].toUpperCase();
      // Med et kort resumé, så invitationssiden kan vise, hvad man siger ja til.
      const turn = await env.TURN.get(env.TURN.idFromName(code)).summary();
      if (turn) return json({ code, kind: "turn", ...turn });
      const room = await env.ROOM.get(env.ROOM.idFromName(code)).summary();
      if (room) return json({ code, kind: "room", ...room });
      return json({ error: "Ukendt spilkode." });
    }
    // Log ind med e-mail: send en mail med link og kode.
    if (url.pathname === "/api/auth/start" && request.method === "POST") {
      const body = (await request.json().catch(() => ({}))) as { email?: unknown; user?: unknown; lang?: unknown };
      const en = body.lang === "en";
      const email = normalizeEmail(body.email);
      if (!email) return json({ error: en ? "That doesn't look like an email address." : "Det ligner ikke en e-mailadresse." }, 400);
      const key = await emailKey(email);
      const claim = (await verifiedUser(env, body.user)) ?? undefined;
      const r = await env.AUTH.get(env.AUTH.idFromName(key)).start(email, key, claim, en);
      return json(r, "error" in r ? 429 : 200);
    }
    // … og tjek koden (fra appen) eller linket (key + token).
    if (url.pathname === "/api/auth/verify" && request.method === "POST") {
      const body = (await request.json().catch(() => ({}))) as {
        email?: unknown;
        code?: unknown;
        key?: unknown;
        token?: unknown;
        user?: unknown;
        name?: unknown;
        lang?: unknown;
      };
      const en = body.lang === "en";
      let key: string;
      let email: string | null;
      if (typeof body.key === "string" && /^[0-9a-f]{32}$/.test(body.key)) {
        key = body.key;
        email = await env.AUTH.get(env.AUTH.idFromName(key)).emailFor();
      } else {
        email = normalizeEmail(body.email);
        key = email ? await emailKey(email) : "";
      }
      if (!email) return json({ error: en ? "Ask for a new email." : "Bed om en ny mail." }, 400);
      const r = await env.AUTH.get(env.AUTH.idFromName(key)).verify(
        email,
        {
          code: typeof body.code === "string" ? body.code : undefined,
          token: typeof body.token === "string" ? body.token : undefined,
        },
        await verifiedUser(env, body.user),
        cleanName(typeof body.name === "string" ? body.name : null),
        en,
      );
      return json(r, "error" in r ? 400 : 200);
    }
    if (url.pathname === "/api/places/check") {
      // Er der Street View nok inden for cirklen? (Højst 3 fund, højst 15 opslag.)
      const lat = Number(url.searchParams.get("lat"));
      const lng = Number(url.searchParams.get("lng"));
      const km = Number(url.searchParams.get("km"));
      if (!isFinite(lat) || !isFinite(lng) || Math.abs(lat) > 85 || !CIRCLE_KM.includes(km)) {
        return json({ error: "Vælg et sted." }, 400);
      }
      const circle = { lat, lng, km };
      const region: Region = { name: "", boxes: [], radius: 0, scaleKm: Math.max(0.5, km / 2.1), circle };
      const found = await findLocations(region, env.MAPS_API_KEY, 3, 15);
      return json({ found: found.length });
    }
    if (url.pathname === "/api/places") {
      // Stedsøgning til "hvor som helst".
      const q = (url.searchParams.get("q") ?? "").trim().slice(0, 80);
      if (q.length < 2) return json([]);
      const lang = url.searchParams.get("lang") === "en" ? "en" : "da,en";
      try {
        return json(await searchPlaces(q, lang));
      } catch {
        return json({ error: "Stedsøgningen virker ikke lige nu. Prøv igen." }, 502);
      }
    }
    if (url.pathname === "/api/areas") {
      // Liste over kommuner og postnumre til områdevælgeren i appen.
      const index = await loadIndex();
      return new Response(JSON.stringify(index.map(({ id, t, n }) => ({ id, t, n }))), {
        headers: {
          "content-type": "application/json; charset=utf-8",
          "cache-control": "public, max-age=86400",
          "access-control-allow-origin": "*",
        },
      });
    }

    if (url.pathname === "/api/rooms" && request.method === "POST") {
      const built = await buildGameConfig(await request.json().catch(() => ({})));
      if ("error" in built) return json({ error: built.error }, 400);
      const code = await createRoom(env, { ...built, quick: false, expected: 0 });
      return json({ code });
    }

    // ---- spil på skift (hver sin telefon, hver sin tur)
    if (url.pathname === "/api/turns" && request.method === "POST") {
      return createTurn(env, ctx, (await request.json().catch(() => ({}))) as Record<string, unknown>);
    }

    // ---- brugere og venner
    if (url.pathname === "/api/users" && request.method === "POST") {
      const body = (await request.json().catch(() => ({}))) as { name?: string; test?: boolean };
      for (let i = 0; i < 5; i++) {
        const id = newCode(7);
        const res = await env.USER.get(env.USER.idFromName(id)).init(id, cleanName(body.name ?? null), body.test === true);
        if (res) return json(res);
      }
      return json({ error: "Kunne ikke oprette bruger." }, 500);
    }
    // ---- billeder i chatten. Login og venner står i headers, så hemmeligheden
    // ikke havner i adresser og logs.
    const imgMatch = url.pathname.match(/^\/api\/chats\/image(?:\/([0-9a-f]{32}))?$/);
    if (imgMatch && (request.method === "POST" || request.method === "GET")) {
      const uid = String(request.headers.get("x-user-id") ?? "").toUpperCase();
      if (!/^[A-Z0-9]{7}$/.test(uid)) return json({ error: "Ukendt bruger." }, 400);
      const me = await env.USER.get(env.USER.idFromName(uid)).chatIdentity(String(request.headers.get("x-user-secret") ?? ""));
      if (!me) return json({ error: "Ukendt bruger." }, 400);
      const others = [
        ...new Set(
          String(request.headers.get("x-with") ?? "")
            .split(",")
            .map((x) => x.trim().toUpperCase())
            .filter((x) => /^[A-Z0-9]{7}$/.test(x) && x !== uid),
        ),
      ].slice(0, MAX_PLAYERS - 1);
      if (others.length === 0) return json({ error: "Vælg en ven." }, 400);
      if (!others.every((o) => me.friends.includes(o))) return json({ error: "Kun venner kan chatte." }, 400);
      const members = [uid, ...others];
      const stub = chatStub(env, members);
      if (request.method === "GET") {
        if (!imgMatch[1]) return json({ error: "Ikke fundet" }, 404);
        const img = await stub.image(members, uid, imgMatch[1]);
        if (!img) return json({ error: "Billedet findes ikke længere." }, 404);
        return new Response(img.bytes, {
          headers: { "content-type": img.type, "cache-control": "private, max-age=31536000, immutable" },
        });
      }
      const len = Number(request.headers.get("content-length") ?? 0);
      if (len > CHAT_IMAGE_MAX) return json({ error: "Billedet er for stort." }, 413);
      const bytes = await request.arrayBuffer();
      const game = String(request.headers.get("x-game") ?? "").toUpperCase();
      return json(
        await stub.postImage(
          members,
          uid,
          me.name,
          bytes,
          Number(request.headers.get("x-w")),
          Number(request.headers.get("x-h")),
          /^[A-Z0-9]{6}$/.test(game) ? game : undefined,
        ),
      );
    }

    // ---- chat mellem venner (lever videre fra spil til spil)
    const chatMatch = url.pathname.match(/^\/api\/chats(\/send|\/report)?$/);
    if (chatMatch && request.method === "POST") {
      const body = (await request.json().catch(() => ({}))) as Record<string, unknown>;
      const u = body.user as { id?: unknown; secret?: unknown } | undefined;
      const uid = String(u?.id ?? "").toUpperCase();
      if (!/^[A-Z0-9]{7}$/.test(uid)) return json({ error: "Ukendt bruger." }, 400);
      const me = await env.USER.get(env.USER.idFromName(uid)).chatIdentity(String(u?.secret ?? ""));
      if (!me) return json({ error: "Ukendt bruger." }, 400);
      const others = Array.isArray(body.with)
        ? [...new Set(body.with.map((x) => String(x).toUpperCase()))].filter((x) => x !== uid).slice(0, MAX_PLAYERS - 1)
        : [];
      if (others.length === 0) return json({ error: "Vælg en ven." }, 400);
      // Man kan kun skrive med sine venner.
      if (!others.every((o) => me.friends.includes(o))) return json({ error: "Kun venner kan chatte." }, 400);
      const members = [uid, ...others];
      const stub = chatStub(env, members);
      if (chatMatch[1] === "/send") {
        return json(await stub.post(members, uid, me.name, String(body.text ?? ""), undefined, Number(body.replyTo) || undefined));
      }
      if (chatMatch[1] === "/report") return json(await stub.report(members, uid, me.name, Number(body.id)));
      return json(await stub.read(members, uid));
    }

    const userMatch = url.pathname.match(/^\/api\/users\/([A-Za-z0-9]{7})\/(me|friends|unfriend|games|push|block|chats)$/);
    if (userMatch && request.method === "POST") {
      const stub = env.USER.get(env.USER.idFromName(userMatch[1].toUpperCase()));
      const body = (await request.json().catch(() => ({}))) as Record<string, unknown>;
      const secret = String(body.secret ?? "");
      if (userMatch[2] === "chats") return json(await stub.chatList(secret));
      if (userMatch[2] === "block") {
        const uid = String(body.uid ?? "").toUpperCase();
        if (!/^[A-Z0-9]{7}$/.test(uid)) return json({ error: "Ukendt spiller." }, 400);
        return json(await stub.setBlocked(secret, uid, body.block !== false));
      }
      if (userMatch[2] === "push") {
        const token = String(body.token ?? "");
        if (!token || token.length > 4096) return json({ error: "Ugyldig adresse." }, 400);
        return json(
          body.remove === true
            ? await stub.forgetPushToken(secret, token)
            : await stub.setPushToken(secret, {
                token,
                platform: String(body.platform ?? "").slice(0, 10),
                lang: body.lang === "en" ? "en" : "da",
              }),
        );
      }
      if (userMatch[2] === "me") {
        return json(await stub.profile(secret, typeof body.name === "string" ? cleanName(body.name) : undefined));
      }
      if (userMatch[2] === "friends") {
        const code = String(body.code ?? "").toUpperCase().replace(/[^A-Z0-9]/g, "");
        if (code.length !== 7) return json({ error: "En vennekode har 7 tegn." });
        if (code === userMatch[1].toUpperCase()) return json({ error: "Det er din egen kode." });
        const friend = env.USER.get(env.USER.idFromName(code));
        const fname = await friend.publicName();
        if (fname === null) return json({ error: "Ingen med den vennekode." });
        const res = await stub.addFriend(secret, code);
        if ("error" in res) return json(res);
        await friend.linkFriend(userMatch[1].toUpperCase());
        return json(await stub.profile(secret));
      }
      // Gemmer et spil på skift hos spilleren, så det kan gendannes på en ny telefon.
      if (userMatch[2] === "games") {
        const code = String(body.code ?? "").toUpperCase();
        const playerId = String(body.playerId ?? "");
        const token = String(body.token ?? "");
        if (!/^[A-Z0-9]{6}$/.test(code) || !/^\d{1,2}$/.test(playerId) || !/^[0-9a-f]{32}$/.test(token)) {
          return json({ error: "Ugyldigt spil." });
        }
        return json(await stub.addOwnGame(secret, { code, playerId, token }));
      }
      if (userMatch[2] === "unfriend") {
        const fid = String(body.friendId ?? "");
        const res = await stub.removeFriend(secret, fid);
        if ("error" in res) return json(res);
        if (/^[A-Z0-9]{7}$/.test(fid)) await env.USER.get(env.USER.idFromName(fid)).unlinkFriend(userMatch[1].toUpperCase());
        return json(await stub.profile(secret));
      }
    }
    const turnMatch = url.pathname.match(/^\/api\/turns\/([A-Za-z0-9]{6})(\/join|\/guess|\/leave|\/react|\/chat|\/report|\/rematch)?$/);
    if (turnMatch) {
      const stub = env.TURN.get(env.TURN.idFromName(turnMatch[1].toUpperCase()));
      if (request.method === "GET") {
        return json(await stub.view(url.searchParams.get("token") ?? ""));
      }
      const body = (await request.json().catch(() => ({}))) as Record<string, unknown>;
      if (turnMatch[2] === "/join" && request.method === "POST") {
        const uid = await verifiedUser(env, body.user);
        const res = await stub.join(cleanName(body.name as string), uid ?? undefined);
        if ("error" in res) return json(res);
        const { uids, ...mine } = res;
        if (uid) {
          // Man bliver venner med dem, man spiller med.
          await befriend(env, uids);
          await env.USER.get(env.USER.idFromName(uid)).addGame({ code: mine.code, playerId: mine.playerId, token: mine.token });
        }
        return json(mine);
      }
      if (turnMatch[2] === "/leave" && request.method === "POST") {
        const res = await stub.leave(String(body.token ?? ""));
        if ("error" in res) return json(res);
        // Spillet fjernes fra ens profil, så det ikke kommer tilbage ved gendannelse.
        for (const uid of res.uids) await env.USER.get(env.USER.idFromName(uid)).removeGame(turnMatch[1].toUpperCase());
        return json({ ok: true, deleted: res.deleted });
      }
      if (turnMatch[2] === "/rematch" && request.method === "POST") {
        // Et nyt spil med de samme venner – tilfældigt eller samme sted igen.
        const info = await stub.rematchInfo(String(body.token ?? ""));
        if ("error" in info) return json(info, 400);
        const req = body.random === true ? await randomGameRequest() : info.same;
        return createTurn(env, ctx, {
          ...req,
          name: info.name,
          user: body.user as { id?: string; secret?: string },
          friends: info.others,
          rematch: true,
        });
      }
      if (turnMatch[2] === "/chat" && request.method === "POST") {
        return json(await stub.chat(String(body.token ?? ""), String(body.text ?? ""), Number(body.replyTo) || undefined));
      }
      if (turnMatch[2] === "/report" && request.method === "POST") {
        return json(await stub.report(String(body.token ?? ""), Number(body.id)));
      }
      if (turnMatch[2] === "/react" && request.method === "POST") {
        return json(await stub.react(String(body.token ?? ""), String(body.r ?? "")));
      }
      if (turnMatch[2] === "/guess" && request.method === "POST") {
        return json(
          await stub.guess(String(body.token ?? ""), Number(body.round), Number(body.lat), Number(body.lng)),
        );
      }
      return json({ error: "Ikke fundet" }, 404);
    }

    // Forsiden live: ?u=<egen vennekode>. Hemmeligheden kommer i første besked.
    if (url.pathname === "/ws/me") {
      if (request.headers.get("Upgrade") !== "websocket") return new Response("Forventede WebSocket", { status: 426 });
      const uid = String(url.searchParams.get("u") ?? "").toUpperCase();
      if (!/^[A-Z0-9]{7}$/.test(uid)) return json({ error: "Ukendt bruger." }, 400);
      return env.USER.get(env.USER.idFromName(uid)).fetch(request);
    }

    // Chatten live: ?u=<egen vennekode>&with=<venner>. Hemmeligheden kommer i
    // forbindelsens første besked, ikke i adressen.
    if (url.pathname === "/ws/chat") {
      if (request.headers.get("Upgrade") !== "websocket") return new Response("Forventede WebSocket", { status: 426 });
      const uid = String(url.searchParams.get("u") ?? "").toUpperCase();
      const others = [
        ...new Set(
          String(url.searchParams.get("with") ?? "")
            .split(",")
            .map((x) => x.trim().toUpperCase())
            .filter((x) => /^[A-Z0-9]{7}$/.test(x) && x !== uid),
        ),
      ].slice(0, MAX_PLAYERS - 1);
      if (!/^[A-Z0-9]{7}$/.test(uid) || others.length === 0) return json({ error: "Ukendt bruger." }, 400);
      const members = [uid, ...others];
      const fwd = new URL(request.url);
      fwd.search = `?u=${uid}&m=${chatKey(members)}`;
      return chatStub(env, members).fetch(new Request(fwd, request));
    }
    const turnWs = url.pathname.match(/^\/ws\/turn\/([A-Za-z0-9]{6})$/);
    if (turnWs) {
      if (request.headers.get("Upgrade") !== "websocket") return new Response("Forventede WebSocket", { status: 426 });
      return env.TURN.get(env.TURN.idFromName(turnWs[1].toUpperCase())).fetch(request);
    }

    const roomMatch = url.pathname.match(/^\/ws\/room\/([A-Za-z0-9]{4,8})$/);
    if (roomMatch) {
      if (request.headers.get("Upgrade") !== "websocket") return new Response("Forventede WebSocket", { status: 426 });
      const code = roomMatch[1].toUpperCase();
      return env.ROOM.get(env.ROOM.idFromName(code)).fetch(request);
    }

    if (url.pathname === "/ws/quick") {
      if (request.headers.get("Upgrade") !== "websocket") return new Response("Forventede WebSocket", { status: 426 });
      return env.LOBBY.get(env.LOBBY.idFromName("lobby")).fetch(request);
    }

    return json({ error: "Ikke fundet" }, 404);
  },
} satisfies ExportedHandler<Env>;

// ---------------------------------------------------------------- Lobby (matchmaking)

interface Waiting {
  ws: WebSocket;
  name: string;
  region: string; // det område, spilleren selv valgte
}

/// Alle, der leder efter tilfældige modspillere, står i én fælles kø – med så
/// få spillere giver én kø pr. område for lange ventetider. Spillet foregår i
/// det område, den første i køen valgte.
const QUEUE = "alle";

export class Lobby extends DurableObject<Env> {
  private queues = new Map<string, Waiting[]>();
  private timers = new Map<string, ReturnType<typeof setTimeout>>();

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    const region = REGIONS[url.searchParams.get("region") ?? ""] ? url.searchParams.get("region")! : "dk";
    const name = cleanName(url.searchParams.get("name"));

    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    server.accept();

    const entry: Waiting = { ws: server, name, region };
    const queue = this.queues.get(QUEUE) ?? [];
    queue.push(entry);
    this.queues.set(QUEUE, queue);

    server.addEventListener("close", () => this.remove(QUEUE, entry));
    server.addEventListener("error", () => this.remove(QUEUE, entry));

    this.broadcastQueue(QUEUE);
    this.maybeMatch(QUEUE);

    return new Response(null, { status: 101, webSocket: client });
  }

  private remove(region: string, entry: Waiting) {
    const queue = (this.queues.get(region) ?? []).filter((w) => w !== entry);
    this.queues.set(region, queue);
    if (queue.length < 2) {
      const t = this.timers.get(region);
      if (t) clearTimeout(t);
      this.timers.delete(region);
    }
    this.broadcastQueue(region);
  }

  private broadcastQueue(region: string) {
    const queue = this.queues.get(region) ?? [];
    // Området er det, den første i køen valgte – det er dér, man kommer til at spille.
    const first = queue[0]?.region ?? "dk";
    for (const w of queue) {
      try {
        w.ws.send(JSON.stringify({ type: "queue", waiting: queue.length, region: REGIONS[first].name }));
      } catch {}
    }
  }

  private maybeMatch(region: string) {
    const queue = this.queues.get(region) ?? [];
    if (queue.length >= MAX_PLAYERS) {
      void this.match(region);
      return;
    }
    // Når to venter, gives andre 5 sekunder til at nå med i samme spil.
    if (queue.length >= 2 && !this.timers.has(region)) {
      this.timers.set(
        region,
        setTimeout(() => {
          this.timers.delete(region);
          void this.match(region);
        }, 5000),
      );
    }
  }

  private async match(region: string) {
    const queue = this.queues.get(region) ?? [];
    const group = queue.splice(0, MAX_PLAYERS);
    this.queues.set(region, queue);
    if (group.length < 2) {
      queue.unshift(...group);
      return;
    }
    const chosen = group[0].region;
    const code = await createRoom(this.env, {
      region: chosen,
      regionName: REGIONS[chosen].name,
      quick: true,
      expected: group.length,
      rounds: DEFAULT_ROUNDS,
      seconds: DEFAULT_SECONDS,
    });
    for (const w of group) {
      try {
        w.ws.send(JSON.stringify({ type: "matched", code }));
        w.ws.close(1000, "matched");
      } catch {}
    }
    if (queue.length >= 2) this.maybeMatch(region);
  }
}

// ---------------------------------------------------------------- Room (et spil)

interface Player {
  id: string;
  name: string;
  score: number;
  ws: WebSocket | null;
  left?: boolean;
  /// Nyere apps går selv videre med en "klar"-knap.
  manual?: boolean;
  /// Spillerens profil (vennekode), hvis appen har sendt den.
  uid?: string;
}

/// Venter man på "klar" fra flere spillere, går det alligevel videre efter så lang tid.
const READY_FALLBACK_SECONDS = 120;

interface Guess {
  lat: number;
  lng: number;
  km: number;
  points: number;
}

interface RoomConfig {
  code: string;
  region: string; // dk | uk | eu | world | custom
  regionName: string;
  areas?: string[]; // ved custom: id'er på kommuner/postnumre
  scaleKm?: number; // ved custom: pointskala efter områdets størrelse
  bbox?: [number, number, number, number]; // ved custom/point: så appens kort kan zoome dertil
  circle?: Circle; // ved point: stedet og radius
  quick: boolean;
  expected: number;
  rounds: number;
  seconds: number; // 0 = ingen tidsgrænse
}

type Phase = "lobby" | "loading" | "round" | "result" | "final";

export class Room extends DurableObject<Env> {
  private config: RoomConfig | null = null;
  private players = new Map<string, Player>();
  private hostId: string | null = null;
  private phase: Phase = "lobby";
  private locations: Location[] = [];
  private region: Region | null = null;
  private roundIndex = -1;
  private guesses = new Map<string, Guess>();
  private deadline = 0;
  private timer: ReturnType<typeof setTimeout> | null = null;
  private autoStartTimer: ReturnType<typeof setTimeout> | null = null;
  private nextId = 1;
  private lastResult: Record<string, unknown> | null = null;
  private ready = new Set<string>();

  async exists(): Promise<boolean> {
    return !!(this.config ?? (await this.ctx.storage.get<RoomConfig>("config")));
  }

  async summary() {
    const c = this.config ?? (await this.ctx.storage.get<RoomConfig>("config")) ?? null;
    if (!c) return null;
    const host = this.hostId ? this.players.get(this.hostId)?.name : undefined;
    return {
      regionName: c.regionName ?? REGIONS[c.region]?.name ?? "",
      rounds: c.rounds,
      seconds: c.seconds,
      host: host ?? null,
      players: [...this.players.values()].filter((p) => p.ws).length,
      open: this.phase === "lobby",
    };
  }

  async init(config: RoomConfig): Promise<boolean> {
    const existing = await this.ctx.storage.get<RoomConfig>("config");
    if (existing) return false; // koden er allerede i brug
    this.config = config;
    await this.ctx.storage.put("config", this.config);
    return true;
  }

  async fetch(request: Request): Promise<Response> {
    if (!this.config) this.config = (await this.ctx.storage.get<RoomConfig>("config")) ?? null;

    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    server.accept();

    const fail = (message: string) => {
      server.send(JSON.stringify({ type: "error", message }));
      server.close(1000, "error");
      return new Response(null, { status: 101, webSocket: client });
    };

    if (!this.config) return fail("Ukendt spilkode.");

    // Genopret forbindelsen for en spiller, der mistede den (fx mobilnet, der faldt ud).
    const pid = new URL(request.url).searchParams.get("pid");
    const back = pid ? this.players.get(pid) : undefined;
    if (back && this.phase !== "lobby") {
      const old = back.ws;
      back.ws = server;
      try {
        old?.close(1000, "erstattet");
      } catch {}
      this.attach(back, server);
      server.send(JSON.stringify({ type: "welcome", playerId: back.id }));
      this.broadcastRoom();
      this.sendState(back);
      return new Response(null, { status: 101, webSocket: client });
    }

    if (this.phase !== "lobby") return fail("Spillet er allerede i gang.");
    if (this.connectedCount() >= MAX_PLAYERS) return fail("Spillet er fuldt.");

    const name = cleanName(new URL(request.url).searchParams.get("name"));
    const player: Player = {
      id: String(this.nextId++),
      name,
      score: 0,
      ws: server,
      manual: new URL(request.url).searchParams.get("manual") === "1",
    };
    this.players.set(player.id, player);
    if (!this.hostId || !this.players.get(this.hostId)?.ws) this.hostId = player.id;

    this.attach(player, server);

    server.send(JSON.stringify({ type: "welcome", playerId: player.id }));
    this.broadcastRoom();

    if (this.config.quick) {
      if (this.connectedCount() >= this.config.expected) {
        void this.start();
      } else if (!this.autoStartTimer) {
        // Hvis en modspiller falder fra under matchmaking, starter vi alligevel.
        this.autoStartTimer = setTimeout(() => void this.start(), 10000);
      }
    }

    return new Response(null, { status: 101, webSocket: client });
  }

  private attach(player: Player, ws: WebSocket) {
    ws.addEventListener("message", (event) => {
      if (player.ws === ws) this.onMessage(player, event.data);
    });
    // Kun den aktuelle forbindelse tæller – en gammel, erstattet forbindelse ignoreres.
    const onGone = () => {
      if (player.ws === ws) this.onLeave(player);
    };
    ws.addEventListener("close", onGone);
    ws.addEventListener("error", onGone);
  }

  /// Sender spillets aktuelle tilstand til en spiller, der lige er kommet tilbage.
  private sendState(p: Player) {
    if (this.phase === "loading") {
      this.send(p, { type: "loading" });
    } else if (this.phase === "round") {
      const loc = this.locations[this.roundIndex];
      const left = this.deadline ? Math.max(1, Math.ceil((this.deadline - Date.now()) / 1000)) : 0;
      this.send(p, {
        type: "round",
        index: this.roundIndex,
        total: this.locations.length,
        panoId: loc.panoId,
        deadline: this.deadline,
        seconds: left,
        guessed: this.guesses.has(p.id),
        resumed: true,
      });
      this.send(p, { type: "guessed", playerId: "", count: this.guesses.size });
    } else if (this.phase === "result" && this.lastResult) {
      this.send(p, this.lastResult);
      const connected = [...this.players.values()].filter((q) => q.ws);
      this.send(p, {
        type: "ready",
        count: connected.filter((q) => this.ready.has(q.id)).length,
        total: connected.length,
        you: this.ready.has(p.id),
      });
    } else if (this.phase === "final") {
      this.send(p, {
        type: "final",
        standings: [...this.players.values()]
          .map((q) => ({ playerId: q.id, name: q.name, total: q.score }))
          .sort((a, b) => b.total - a.total),
      });
    }
  }

  private broadcastReady() {
    const connected = [...this.players.values()].filter((p) => p.ws);
    const count = connected.filter((p) => this.ready.has(p.id)).length;
    this.broadcast({ type: "ready", count, total: connected.length });
    if (connected.length > 0 && count >= connected.length) {
      this.clearTimers();
      this.nextRound();
    }
  }

  private connectedCount(): number {
    let n = 0;
    for (const p of this.players.values()) if (p.ws) n++;
    return n;
  }

  private send(p: Player, msg: unknown) {
    if (!p.ws) return;
    try {
      p.ws.send(JSON.stringify(msg));
    } catch {}
  }

  private broadcast(msg: unknown) {
    for (const p of this.players.values()) this.send(p, msg);
  }

  private broadcastRoom() {
    this.broadcast({
      type: "room",
      code: this.config!.code,
      region: this.config!.region,
      regionName: this.config!.regionName ?? REGIONS[this.config!.region]?.name ?? "",
      bbox: this.config!.bbox ?? null,
      quick: this.config!.quick,
      hostId: this.hostId,
      phase: this.phase,
      rounds: this.config!.rounds,
      seconds: this.config!.seconds,
      players: [...this.players.values()].map((p) => ({
        id: p.id,
        name: p.name,
        score: p.score,
        connected: !!p.ws,
      })),
    });
  }

  private onMessage(player: Player, data: unknown) {
    let msg: { type?: string; lat?: number; lng?: number; user?: unknown };
    try {
      msg = JSON.parse(typeof data === "string" ? data : "");
    } catch {
      return;
    }
    if (msg.type === "start" && player.id === this.hostId && this.phase === "lobby") {
      void this.start();
    } else if (msg.type === "guess") {
      this.onGuess(player, msg.lat, msg.lng);
    } else if (msg.type === "ready") {
      if (this.phase !== "result") return;
      this.ready.add(player.id);
      this.broadcastReady();
    } else if (msg.type === "leave") {
      player.left = true;
      try {
        player.ws?.close(1000, "forladt");
      } catch {}
      this.onLeave(player);
    } else if (msg.type === "ping") {
      this.send(player, { type: "pong" });
    } else if (msg.type === "hello" && !this.config?.quick) {
      // Spillere i et spil med kode bliver venner. Ikke ved tilfældige modstandere.
      void verifiedUser(this.env, msg.user).then((uid) => {
        if (!uid) return;
        player.uid = uid;
        if (this.phase !== "lobby") void this.befriendPlayers();
      });
    }
  }

  private onLeave(player: Player) {
    if (!player.ws) return;
    player.ws = null;
    if (this.phase === "lobby") {
      this.players.delete(player.id);
      if (this.hostId === player.id) {
        const next = [...this.players.values()].find((p) => p.ws);
        this.hostId = next?.id ?? null;
      }
    }
    if (this.connectedCount() === 0) {
      // Ingen er forbundet lige nu. Spillet venter – spilleren kan komme tilbage.
      if (this.phase === "lobby" || [...this.players.values()].every((p) => p.left)) this.clearTimers();
      return;
    }
    this.broadcastRoom();
    if (this.phase === "round" && this.allGuessed()) this.endRound();
    if (this.phase === "result" && this.ready.size > 0) this.broadcastReady();
  }

  private clearTimers() {
    if (this.timer) clearTimeout(this.timer);
    if (this.autoStartTimer) clearTimeout(this.autoStartTimer);
    this.timer = null;
    this.autoStartTimer = null;
  }

  private resolveRegion(): Promise<Region> {
    return resolveRegionFor(this.config!);
  }

  private async befriendPlayers() {
    if (this.config?.quick) return;
    const uids = [...this.players.values()].map((p) => p.uid).filter((u): u is string => !!u);
    if (uids.length >= 2) await befriend(this.env, uids);
  }

  private async start() {
    if (this.phase !== "lobby" || this.connectedCount() === 0) return;
    void this.befriendPlayers();
    this.clearTimers();
    this.phase = "loading";
    this.broadcastRoom();
    this.broadcast({ type: "loading" });

    let region: Region;
    let budget = 45;
    try {
      region = await this.resolveRegion();
      if (region.areas) budget -= 1 + region.areas.length; // opslag af grænserne tæller også med
    } catch {
      this.broadcast({ type: "error", message: "Kunne ikke hente områdets grænser. Prøv igen." });
      this.phase = "lobby";
      this.broadcastRoom();
      return;
    }
    this.region = region;
    this.locations = await findLocations(region, this.env.MAPS_API_KEY, this.config!.rounds, budget);
    if (this.locations.length === 0) {
      this.broadcast({ type: "error", message: "Kunne ikke finde Street View-steder. Prøv igen." });
      this.phase = "lobby";
      this.broadcastRoom();
      return;
    }
    this.nextRound();
  }

  private nextRound() {
    if (this.phase === "round" || this.phase === "final") return;
    this.roundIndex++;
    if (this.roundIndex >= this.locations.length) {
      void this.finish();
      return;
    }
    this.phase = "round";
    this.guesses.clear();
    const seconds = this.config!.seconds;
    this.deadline = seconds > 0 ? Date.now() + seconds * 1000 : 0;
    const loc = this.locations[this.roundIndex];
    this.broadcast({
      type: "round",
      index: this.roundIndex,
      total: this.locations.length,
      panoId: loc.panoId,
      deadline: this.deadline,
      seconds,
    });
    // Uden tidsgrænse slutter runden, når alle har gættet.
    if (seconds > 0) this.timer = setTimeout(() => this.endRound(), seconds * 1000 + 500);
  }

  private allGuessed(): boolean {
    let any = false;
    for (const p of this.players.values()) {
      if (!p.ws) continue;
      any = true;
      if (!this.guesses.has(p.id)) return false;
    }
    return any;
  }

  private onGuess(player: Player, lat: unknown, lng: unknown) {
    if (this.phase !== "round" || this.guesses.has(player.id)) return;
    if (typeof lat !== "number" || typeof lng !== "number" || Math.abs(lat) > 90 || Math.abs(lng) > 180) return;
    const loc = this.locations[this.roundIndex];
    const km = distanceKm(lat, lng, loc.lat, loc.lng);
    const pts = points(km, this.region!);
    this.guesses.set(player.id, { lat, lng, km, points: pts });
    player.score += pts;
    if (player.uid) this.ctx.waitUntil(this.env.USER.get(this.env.USER.idFromName(player.uid)).touchPlayed());
    this.broadcast({ type: "guessed", playerId: player.id, count: this.guesses.size });
    if (this.allGuessed()) this.endRound();
  }

  private endRound() {
    if (this.phase !== "round") return;
    if (this.timer) clearTimeout(this.timer);
    this.phase = "result";
    const loc = this.locations[this.roundIndex];
    const isLast = this.roundIndex >= this.locations.length - 1;
    this.lastResult = {
      type: "roundResult",
      index: this.roundIndex,
      total: this.locations.length,
      truth: { lat: loc.lat, lng: loc.lng },
      next: 0,
      isLast,
      guesses: [...this.players.values()]
        .map((p) => {
          const g = this.guesses.get(p.id);
          return {
            playerId: p.id,
            name: p.name,
            lat: g?.lat ?? null,
            lng: g?.lng ?? null,
            km: g ? Math.round(g.km * 10) / 10 : null,
            points: g?.points ?? 0,
            total: p.score,
          };
        })
        .sort((a, b) => b.points - a.points),
    };
    // Nye apps: man trykker selv videre. Gamle apps: videre efter få sekunder.
    this.ready.clear();
    const connected = [...this.players.values()].filter((p) => p.ws);
    const manual = connected.length > 0 && connected.every((p) => p.manual);
    const wait = manual ? (connected.length > 1 ? READY_FALLBACK_SECONDS : 0) : RESULT_SECONDS;
    this.lastResult.next = wait ? Date.now() + wait * 1000 : null;
    this.lastResult.manual = manual;
    this.broadcast(this.lastResult);
    if (wait) this.timer = setTimeout(() => this.nextRound(), wait * 1000);
  }

  private async finish() {
    this.phase = "final";
    this.clearTimers();
    // Kun spil med venner tæller på scoretavlen – ikke spil mod fremmede.
    if (!this.config?.quick) {
      try {
        await recordResults(
          this.env,
          [...this.players.values()].map((p) => ({
            uid: p.uid,
            total: p.score,
            rounds: this.config?.rounds ?? this.locations.length,
          })),
        );
      } catch {}
    }
    this.broadcast({
      type: "final",
      standings: [...this.players.values()]
        .map((p) => ({ playerId: p.id, name: p.name, total: p.score }))
        .sort((a, b) => b.total - a.total),
    });
    // Rummet ryddes, så koden kan genbruges senere.
    void this.ctx.storage.deleteAll();
  }
}

// ---------------------------------------------------------------- scoretavle med venner

/// Gemmer resultatet af et spil med venner hos hver spiller med en profil:
/// samlet pointtal, antal spil og sejre, og indbyrdes sejre/nederlag.
async function recordResults(env: Env, players: { uid?: string; total: number; rounds: number }[]) {
  if (players.length < 2) return;
  const best = Math.max(...players.map((p) => p.total));
  await Promise.all(
    players
      .filter((p) => p.uid)
      .map((p) =>
        env.USER.get(env.USER.idFromName(p.uid!)).recordGame({
          points: p.total,
          rounds: p.rounds,
          won: p.total === best,
          opponents: players
            .filter((o) => o.uid && o.uid !== p.uid)
            .map((o) => ({
              id: o.uid!,
              outcome: p.total > o.total ? "w" : p.total < o.total ? "l" : "d",
            })),
        }),
      ),
  );
}

// ---------------------------------------------------------------- spil på skift

interface TurnPlayer {
  id: string;
  name: string;
  token: string;
  /// Spillerens profil (vennekode), hvis appen sendte den.
  uid?: string;
  /// Har givet op – de andre spiller videre uden.
  left?: boolean;
}

interface TurnGame {
  code: string;
  cfg: GameConfig;
  locations: Location[];
  players: TurnPlayer[];
  guesses: Record<string, Guess>[]; // pr. runde: spiller-id → gæt
  updated: number;
  /// Resultatet er lagt på scoretavlen.
  recorded?: boolean;
  /// Spillere, der har fået en notifikation og ikke har kigget siden
  /// (så de højst får én pr. spil, indtil de åbner det).
  pushed?: string[];
  /// Hurtige reaktioner (faste emojis – ingen fri tekst), nyeste sidst.
  reactions?: Reaction[];
  /// Spillets chat (nyeste sidst, højst 100 beskeder).
  chat?: ChatMessage[];
  /// Anmeldelser sendt fra dette spil (tidspunkter) – mod misbrug af knappen.
  reports?: number[];
}

interface ChatMessage {
  id: number;
  from: string;
  text: string;
  at: number;
}

/// Ord, der ikke må stå i chatten (dansk og engelsk). Bliver til stjerner.
/// Bevidst kort: det er et groft filter – anmeld og bloker tager resten.
const BAD_WORDS = [
  "fuck", "fucking", "fucker", "shit", "cunt", "bitch", "nigger", "nigga", "faggot", "retard",
  "kusse", "fisse", "luder", "bøsserøv", "neger", "perker", "spasser", "mongol", "idiot", "hore",
  "pikhoved", "lort", "kneppe", "knep", "røvhul", "svans", "pik",
];

/// Tal og tegn, der bruges i stedet for bogstaver ("l0rt", "$hit").
const LEET: Record<string, string> = { "0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "@": "a", "$": "s" };

/// Ét tegn, som filteret ser det: små bogstaver uden streger og prikker ("Fū" → "fu").
function plainChar(c: string): string {
  const l = c.normalize("NFD").replace(/\p{M}+/gu, "").toLowerCase();
  return LEET[l] ?? l;
}

/// Samme bogstav flere gange i træk tæller som ét ("fuuuck" → "fuck").
const squeeze = (w: string) => w.replace(/(.)\1+/gu, "$1");

const BAD_SQUEEZED = new Set(BAD_WORDS.map((w) => squeeze([...w].map(plainChar).join(""))));

/// Mønstre for de grimme ord – også med gentagne bogstaver og bogstaver med mellemrum ("f u c k").
const BAD_LIST = [...BAD_SQUEEZED];
const BAD_PATTERNS = BAD_LIST.map((w) => {
  const letters = [...w].map((c) => c.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "+");
  const sep = "[\\s.\\-_*·,/|+~]+";
  // "f*ck": bogstaver efter det første må være skiftet ud med stjerner.
  const starred = letters[0] + letters.slice(1).map((l) => `(?:${l}|\\*+)`).join("");
  return new RegExp(`(?<!\\p{L})(?:${starred}|${letters.join(sep)})(?![\\p{L}*])`, "giu");
});

/// Grimme ord i [text] bliver til stjerner. [hit] fortæller, om der var nogen.
function censorChat(text: string): { text: string; hit: boolean; words: string[] } {
  let plain = "";
  const from: number[] = [];
  let at = 0;
  for (const c of text) {
    const p = plainChar(c);
    for (let i = 0; i < p.length; i++) from.push(at);
    plain += p;
    at += c.length;
  }
  const hide = new Array<boolean>(text.length).fill(false);
  let hit = false;
  const words: string[] = [];
  for (const [n, re] of BAD_PATTERNS.entries()) {
    re.lastIndex = 0;
    for (const m of plain.matchAll(re)) {
      hit = true;
      words.push(BAD_LIST[n]);
      const start = from[m.index!];
      const end = m.index! + m[0].length < from.length ? from[m.index! + m[0].length] : text.length;
      for (let i = start; i < end; i++) hide[i] = true;
    }
  }
  if (!hit) return { text, hit, words };
  let out = "";
  at = 0;
  for (const c of text) {
    out += hide[at] && /[\p{L}\p{N}@$]/u.test(c) ? "*" : c;
    at += c.length;
  }
  return { text: out, hit, words };
}

/// Bogstaverne i en kort besked ("L", "o.", "RT") – eller null, hvis den ikke er kort.
function shortLetters(m: { text: string; image?: unknown; bot?: boolean }): string | null {
  if (m.image || m.bot) return null;
  const l = [...m.text].map(plainChar).join("").replace(/[^\p{L}]/gu, "");
  return l.length >= 1 && l.length <= 3 && m.text.length <= 8 ? l : null;
}

/// Grimme ord stavet over flere beskeder ("L", "O", "R", "T"): id'erne på de beskeder.
/// [found] får ordene med (som filteret ser dem).
function spelledAcross(
  messages: { id: number; from: string; text: string; at: number; image?: unknown; bot?: boolean }[],
  found?: { word: string; count: number; last: number }[],
): Set<number> {
  const hits = new Set<number>();
  for (let i = 0; i < messages.length; i++) {
    let word = "";
    for (let j = i; j < messages.length && j < i + 12; j++) {
      const m = messages[j];
      if (m.from !== messages[i].from || (j > i && m.at - messages[j - 1].at > 180_000)) break;
      const l = shortLetters(m);
      if (l === null) break;
      word += l;
      if (j > i && BAD_SQUEEZED.has(squeeze(word))) {
        for (let k = i; k <= j; k++) hits.add(messages[k].id);
        found?.push({ word: squeeze(word), count: j - i + 1, last: messages[j].id });
      }
    }
  }
  return hits;
}

/// Plonks svar, når nogen skriver grimt. Svaret tager udgangspunkt i ordet.
/// {n}: afsenderens navn, {w}: ordet med stjerner ("F***"), {k}: antal beskeder.
const PLONK_BY_KIND: Record<string, string[]> = {
  sex: [
    "{w}? Uha, {n}. Det her er et kortspil, ikke et motel.",
    "Rolig nu, {n}. Gem lidenskaben til næste runde.",
    "Så fræk, {n}. Jeg rødmer helt bag stjernerne.",
  ],
  poop: [
    "{w}? Det skal du ikke putte i munden, {n}.",
    "Uha, {n}. Skal jeg finde en klud?",
    "{w}? Gem det til toiletpausen, {n}.",
  ],
  dick: [
    "{w}? {n} dog! Der sidder folk og spiser.",
    "{w}? Den pakker vi lige væk igen, {n}.",
    "Uha, {n}. Den slags tager vi ikke frem i chatten.",
  ],
  pussy: [
    "{w}? {n}! Hold dig til landkortet.",
    "Uha, {n}. Det ord holder vi under dynen.",
  ],
  whore: [
    "{w}? Det ord fik lige et rødt kort, {n}.",
    "Hov, {n}. Vi taler pænt om hinanden – og grimt om hinandens gæt.",
  ],
  ass: [
    "{w}? Bagdelen holder vi i bukserne, {n}.",
    "{w}? Det ord fik lige et spark bagi, {n}.",
  ],
  dumb: [
    "{w}? Ingen er dumme her, {n}. Nogle gætter bare … kreativt.",
    "Hov, {n}. Vi driller gættene, ikke hinanden.",
  ],
  slur: ["Nej, {n}. Den slags ord er ikke sjove. Lad være."],
};
const PLONK_KIND: Record<string, string> = {};
for (const [kind, words] of Object.entries({
  sex: ["fuck", "fucking", "fucker", "kneppe", "knep"],
  poop: ["shit", "lort"],
  dick: ["pik", "pikhoved", "svans"],
  pussy: ["kusse", "fisse", "cunt"],
  whore: ["bitch", "luder", "hore"],
  ass: ["røvhul"],
  dumb: ["idiot", "spasser", "mongol", "retard"],
  slur: ["nigger", "nigga", "faggot", "neger", "perker", "bøsserøv"],
})) {
  for (const w of words) PLONK_KIND[squeeze([...w].map(plainChar).join(""))] = kind;
}
const PLONK_SPELLED = [
  "{w}. Fint stavet, {n}! Desværre stadig ikke tilladt.",
  "{w} over {k} beskeder? Godt forsøgt, {n}. Jeg kan også stave.",
  "Bogstav for bogstav, {n}? Snedigt. Men nej.",
  "{k} beskeder for ét ord? Den flid kunne du bruge på at gætte, {n}.",
];

/// Plonks svar på [word] fra [name].
function plonkLine(word: string, name: string, spelled: number): string {
  const kind = PLONK_KIND[word] ?? "dumb";
  const first = (word[0] ?? "").toUpperCase();
  const stars = spelled
    ? [first, ...Array(Math.max(0, word.length - 1)).fill("*")].join("-")
    : first + "*".repeat(Math.max(0, word.length - 1));
  const lines = kind === "slur" || !spelled ? PLONK_BY_KIND[kind] : PLONK_SPELLED;
  return pick(lines)
    .replaceAll("{n}", name.trim().split(/\s+/)[0] || "du")
    .replaceAll("{w}", stars)
    .replaceAll("{k}", String(spelled));
}
const pick = (a: string[]) => a[Math.floor(Math.random() * a.length)];

interface Reaction {
  id: number;
  from: string;
  round: number;
  r: ReactionKind;
  at: number;
}

/// De faste reaktioner. Der kan ikke skrives fri tekst, så intet at holde opsyn med.
const REACTIONS = {
  clap: { emoji: "👏", da: "Godt gået!", en: "Well done!" },
  haha: { emoji: "😂", da: "Haha!", en: "Haha!" },
  wow: { emoji: "😮", da: "Wow!", en: "Wow!" },
  lucky: { emoji: "🍀", da: "Heldig!", en: "Lucky!" },
  close: { emoji: "🔥", da: "Tæt på!", en: "So close!" },
  ouch: { emoji: "🫣", da: "Av!", en: "Ouch!" },
} as const;
type ReactionKind = keyof typeof REACTIONS;

/// Et spil på skift slettes efter 7 dage uden aktivitet.
const TURN_TTL_MS = 7 * 24 * 3600 * 1000;

function newToken(): string {
  const b = new Uint8Array(16);
  crypto.getRandomValues(b);
  return [...b].map((x) => x.toString(16).padStart(2, "0")).join("");
}

/// Ét spil, hvor man spiller de samme steder på skift – hver gang det passer.
/// En runde åbner først, når alle har gættet den forrige.
export class Turn extends DurableObject<Env> {
  private game: TurnGame | null = null;

  private async load(): Promise<TurnGame | null> {
    if (!this.game) {
      let g = (await this.ctx.storage.get<TurnGame>("game")) ?? null;
      // Ældre spil havde 30 dage – de udløber nu også efter 7 dages stilhed.
      if (g && Date.now() - g.updated > TURN_TTL_MS) {
        await this.ctx.storage.deleteAll();
        g = null;
      }
      this.game = g;
    }
    return this.game;
  }

  private async save() {
    this.game!.updated = Date.now();
    await this.ctx.storage.put("game", this.game!);
    await this.ctx.storage.setAlarm(Date.now() + TURN_TTL_MS);
    this.notify();
    // Forsiden hos alle i spillet opdateres med det samme.
    for (const p of this.game!.players) {
      if (p.uid) this.ctx.waitUntil(this.env.USER.get(this.env.USER.idFromName(p.uid)).live({ type: "turn", code: this.game!.code }));
    }
  }

  // ---- live: dem, der har spillet åbent, får besked med det samme
  // (Hibernation-API'et: forbindelserne koster intet, mens der er stille).

  /// Notifikation til [to] – dog ikke til dem, der har spillet åbent, har givet
  /// op eller allerede har fået én, de ikke har kigget på ([final] går igennem).
  private push(to: TurnPlayer[], text: PushText, type: string, final = false) {
    const g = this.game!;
    const here = new Set(this.here());
    const pushed = new Set(g.pushed ?? []);
    const targets = to.filter((p) => p.uid && !p.left && !here.has(p.id) && (final || !pushed.has(p.id)));
    if (targets.length === 0) return;
    if (!final) {
      g.pushed = [...pushed, ...targets.map((p) => p.id)];
      this.ctx.waitUntil(this.ctx.storage.put("game", g));
    }
    // "Din tur" tæller med i det røde tal på app-ikonet, til man har gættet.
    const badge = type === "turn" ? `game:${g.code}` : undefined;
    for (const p of targets) this.ctx.waitUntil(sendPush(this.env, p.uid!, text, { code: g.code, type }, badge));
  }

  /// Efter et gæt: er spillet slut, får alle resultatet; ellers får de, der nu
  /// skal gætte, besked om, at det er deres tur.
  private pushAfterGuess(g: TurnGame, guesser: TurnPlayer) {
    const others = g.players.filter((p) => p.id !== guesser.id);
    const current = this.current(g);
    if (current >= g.locations.length) {
      const total = (p: TurnPlayer) => g.guesses.reduce((sum, r) => sum + (r[p.id]?.points ?? 0), 0);
      const winner = [...g.players].filter((p) => !p.left).sort((a, b) => total(b) - total(a))[0];
      this.push(
        others,
        {
          da: { title: "Spillet er slut", body: `${winner?.name ?? ""} vandt. Se, hvor I alle gættede.` },
          en: { title: "The game is over", body: `${winner?.name ?? ""} won. See where everyone guessed.` },
        },
        "finished",
        true,
      );
      return;
    }
    const due = others.filter((p) => !g.guesses[current]?.[p.id]);
    this.push(
      due,
      {
        da: { title: "Din tur i Plonkadonk", body: `${guesser.name} har gættet. Nu er det din tur i runde ${current + 1}.` },
        en: { title: "Your turn in Plonkadonk", body: `${guesser.name} has guessed. It's your turn in round ${current + 1}.` },
      },
      "turn",
    );
  }

  /// Spillere, der har spillet åbent lige nu.
  private here(except?: WebSocket): string[] {
    const ids = new Set<string>();
    for (const ws of this.ctx.getWebSockets()) {
      if (ws === except || ws.readyState !== WebSocket.OPEN) continue;
      for (const tag of this.ctx.getTags(ws)) ids.add(tag);
    }
    return [...ids];
  }

  /// "Noget er ændret – hent spillet igen" til alle, der har det åbent.
  private notify(except?: WebSocket) {
    const msg = JSON.stringify({ type: "update", here: this.here(except) });
    for (const ws of this.ctx.getWebSockets()) {
      if (ws === except) continue;
      try {
        ws.send(msg);
      } catch {}
    }
  }

  async fetch(request: Request): Promise<Response> {
    if (request.headers.get("Upgrade") !== "websocket") return new Response("Forventede WebSocket", { status: 426 });
    const g = await this.load();
    const token = new URL(request.url).searchParams.get("token") ?? "";
    const me = g?.players.find((p) => p.token === token);
    if (!g || !me) return new Response("Ukendt spil", { status: 404 });
    const pair = new WebSocketPair();
    this.ctx.acceptWebSocket(pair[1], [me.id]);
    if (g.pushed?.includes(me.id)) {
      g.pushed = g.pushed.filter((id) => id !== me.id);
      await this.ctx.storage.put("game", g);
    }
    this.notify();
    return new Response(null, { status: 101, webSocket: pair[0] });
  }

  async webSocketMessage(ws: WebSocket, message: string | ArrayBuffer) {
    // Appen sender "ping" for at holde forbindelsen i live.
    if (message === "ping") ws.send(JSON.stringify({ type: "pong" }));
  }

  async webSocketClose(ws: WebSocket) {
    this.notify(ws);
  }

  async webSocketError(ws: WebSocket) {
    this.notify(ws);
  }

  async alarm() {
    await this.ctx.storage.deleteAll();
    this.game = null;
  }

  /// Første runde, hvor nogen mangler at gætte. Kræver mindst to spillere for at komme videre.
  private current(g: TurnGame): number {
    const active = g.players.filter((p) => !p.left);
    // Har nogen givet op, så der kun er én tilbage, er spillet slut.
    if (active.length < 2 && active.length < g.players.length) return g.locations.length;
    for (let r = 0; r < g.locations.length; r++) {
      if (active.length < 2) return r;
      if (active.some((p) => !g.guesses[r]?.[p.id])) return r;
    }
    return g.locations.length;
  }

  /// Giv op: man forlader spillet, og de andre spiller videre. Er man alene,
  /// slettes spillet helt.
  async leave(token: string) {
    const g = await this.load();
    if (!g) return { deleted: true, uids: [] as string[] };
    const me = g.players.find((p) => p.token === token);
    if (!me) return { error: "Du er ikke med i dette spil." };
    if (g.players.length === 1) {
      await this.ctx.storage.deleteAll();
      this.game = null;
      return { deleted: true, uids: me.uid ? [me.uid] : [] };
    }
    me.left = true;
    if (me.uid) this.ctx.waitUntil(this.env.USER.get(this.env.USER.idFromName(me.uid)).attend(`game:${g.code}`, false));
    await this.recordIfDone(g);
    await this.save();
    return { deleted: false, uids: me.uid ? [me.uid] : [] };
  }

  async exists(): Promise<boolean> {
    return !!(await this.load());
  }

  async summary() {
    const g = await this.load();
    if (!g) return null;
    return {
      regionName: g.cfg.regionName ?? REGIONS[g.cfg.region]?.name ?? "",
      rounds: g.locations.length,
      seconds: 0,
      host: g.players[0]?.name ?? null,
      players: g.players.length,
      open: this.current(g) < g.locations.length && g.players.length < MAX_PLAYERS,
    };
  }

  async create(
    cfg: GameConfig & { code: string },
    name: string,
    otherNames: string[] = [],
    uid?: string,
    otherUids: string[] = [],
  ) {
    if (await this.load()) return null; // koden er optaget
    let region: Region;
    let budget = 45;
    try {
      region = await resolveRegionFor(cfg);
      if (region.areas) budget -= 1 + region.areas.length;
    } catch {
      return { error: "Kunne ikke hente områdets grænser. Prøv igen." };
    }
    const locations = await findLocations(region, this.env.MAPS_API_KEY, cfg.rounds, budget);
    if (locations.length === 0) return { error: "Kunne ikke finde Street View-steder. Prøv igen." };
    const { code, ...rest } = cfg;
    const me: TurnPlayer = { id: "1", name, token: newToken(), uid };
    const others: TurnPlayer[] = otherNames.map((n, i) => ({
      id: String(i + 2),
      name: n,
      token: newToken(),
      uid: otherUids[i],
    }));
    this.game = {
      code,
      cfg: rest,
      locations,
      players: [me, ...others],
      guesses: locations.map(() => ({})),
      updated: Date.now(),
    };
    await this.save();
    return {
      code,
      playerId: me.id,
      token: me.token,
      others: others.map((o) => ({ playerId: o.id, token: o.token })),
    };
  }

  async join(name: string, uid?: string) {
    const g = await this.load();
    if (!g) return { error: "Ukendt spilkode." };
    // Nye kan komme med, så længe spillet ikke er slut (det er "spil, når det
    // passer dig"). De andre venter så på, at de nye indhenter dem.
    if (this.current(g) >= g.locations.length) return { error: "Spillet er allerede slut." };
    if (g.players.length >= MAX_PLAYERS) return { error: "Spillet er fuldt." };
    const p: TurnPlayer = { id: String(g.players.length + 1), name, token: newToken(), uid };
    g.players.push(p);
    await this.save();
    // Den, der startede spillet, får besked om, at en ny er med.
    this.push(
      g.players.filter((q) => q.id === "1"),
      {
        da: { title: `${name} er med i dit spil`, body: "Åbn spillet – er I der begge, spiller I sammen." },
        en: { title: `${name} joined your game`, body: "Open the game – if you're both there, you play together." },
      },
      "joined",
    );
    // De andre spilleres profiler, så I kan blive venner.
    const uids = g.players.map((q) => q.uid).filter((u): u is string => !!u);
    return { code: g.code, playerId: p.id, token: p.token, uids };
  }

  async view(token: string) {
    const g = await this.load();
    if (!g) return { error: "Spillet findes ikke længere." };
    const me = g.players.find((p) => p.token === token);
    if (!me) return { error: "Du er ikke med i dette spil." };
    if (g.pushed?.includes(me.id)) {
      // Har kigget: næste ændring må give en ny notifikation.
      g.pushed = g.pushed.filter((id) => id !== me.id);
      await this.ctx.storage.put("game", g);
    }
    const current = this.current(g);
    const total = g.locations.length;
    const myTurn = current < total && !g.guesses[current]?.[me.id];
    const region = resolveName(g);
    return {
      code: g.code,
      region: g.cfg.region,
      regionName: region,
      bbox: g.cfg.bbox ?? null,
      rounds: total,
      seconds: g.cfg.seconds,
      current,
      finished: current >= total,
      me: me.id,
      myTurn,
      // Panoramaet udleveres kun til den, der skal gætte nu.
      panoId: myTurn ? g.locations[current].panoId : null,
      updated: g.updated,
      // Spillere, der har spillet åbent lige nu.
      here: this.here(),
      // Chatten – uden beskeder fra dem, man har blokeret.
      chat: await this.chatFor(g, me),
      chatWith: me.uid ? (this.chatMembers(g)?.filter((u) => u !== me.uid) ?? null) : null,
      // De seneste hurtige reaktioner (nyeste sidst).
      reactions: (g.reactions ?? []).slice(-10).map((x) => ({
        id: x.id,
        from: x.from,
        name: g.players.find((p) => p.id === x.from)?.name ?? "",
        round: x.round,
        r: x.r,
      })),
      players: g.players.map((p) => ({
        id: p.id,
        name: p.name,
        // Vennekoden (til at blokere i chatten); kun hvis spilleren har en profil.
        uid: p.uid ?? null,
        total: g.guesses.reduce((sum, r) => sum + (r[p.id]?.points ?? 0), 0),
        done: current >= total || !!p.left || !!g.guesses[current]?.[p.id],
        left: !!p.left,
      })),
      // Runder, man selv har gættet: facit og alles gæt indtil videre.
      history: g.locations
        .map((loc, i) => ({ loc, i }))
        .filter(({ i }) => !!g.guesses[i]?.[me.id])
        .map(({ loc, i }) => ({
          index: i,
          truth: { lat: loc.lat, lng: loc.lng },
          complete: i < current,
          guesses: g.players
            .filter((p) => g.guesses[i][p.id])
            .map((p) => {
              const x = g.guesses[i][p.id];
              return {
                playerId: p.id,
                name: p.name,
                lat: x.lat,
                lng: x.lng,
                km: Math.round(x.km * 10) / 10,
                points: x.points,
              };
            })
            .sort((a, b) => b.points - a.points),
        })),
    };
  }

  async guess(token: string, round: number, lat: number, lng: number) {
    const g = await this.load();
    if (!g) return { error: "Spillet findes ikke længere." };
    const me = g.players.find((p) => p.token === token);
    if (!me) return { error: "Du er ikke med i dette spil." };
    if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180)
      return { error: "Ugyldigt gæt." };
    if (round !== this.current(g) || g.guesses[round]?.[me.id]) return this.view(token); // allerede gættet
    const loc = g.locations[round];
    const km = distanceKm(lat, lng, loc.lat, loc.lng);
    const scale = g.cfg.scaleKm ?? REGIONS[g.cfg.region]?.scaleKm ?? 5;
    g.guesses[round][me.id] = { lat, lng, km, points: points(km, { scaleKm: scale } as Region) };
    await this.recordIfDone(g);
    await this.save();
    this.pushAfterGuess(g, me);
    if (me.uid) {
      const u = this.env.USER.get(this.env.USER.idFromName(me.uid));
      this.ctx.waitUntil(u.touchPlayed());
      // Man har spillet sin tur: den røde markering forsvinder.
      this.ctx.waitUntil(u.attend(`game:${g.code}`, false));
    }
    return this.view(token);
  }

  /// Det, der skal til for at starte et nyt spil med de samme: navn, vennerne og indstillingerne.
  async rematchInfo(
    token: string,
  ): Promise<{ error: string } | { name: string; others: string[]; same: RematchRequest }> {
    const g = await this.load();
    if (!g) return { error: "Spillet findes ikke længere." };
    const me = g.players.find((p) => p.token === token);
    if (!me) return { error: "Du er ikke med i dette spil." };
    const others = [...new Set(g.players.filter((p) => p.id !== me.id && p.uid && p.uid !== me.uid).map((p) => p.uid!))];
    if (others.length === 0) return { error: "Der er ingen venner at udfordre." };
    const c = g.cfg;
    const same: RematchRequest =
      c.region === "custom"
        ? { region: "custom", areas: c.areas, rounds: g.locations.length }
        : c.region === "point" && c.circle
          ? { region: "point", place: { name: c.regionName, ...c.circle }, rounds: g.locations.length }
          : { region: c.region, rounds: g.locations.length };
    return { name: me.name, others, same };
  }

  /// Gruppens profil-id'er, hvis alle i spillet har en profil. Så deler spillet chat
  /// med vennerne – den samme chat, som lever videre fra spil til spil.
  private chatMembers(g: TurnGame): string[] | null {
    const uids = g.players.map((p) => p.uid);
    if (uids.some((u) => !u)) return null;
    const set = [...new Set(uids as string[])];
    return set.length >= 2 ? set : null;
  }

  /// Chatten, som [me] ser den: de seneste beskeder, minus blokerede.
  private async chatFor(g: TurnGame, me: TurnPlayer) {
    const members = this.chatMembers(g);
    if (!members || !me.uid) return [];
    try {
      const r = await chatStub(this.env, members).read(members, me.uid);
      return "error" in r ? [] : r.messages;
    } catch {
      return [];
    }
  }

  /// En chatbesked fra [token] til vennerne i spillet.
  async chat(token: string, text: string, replyTo?: number) {
    const g = await this.load();
    if (!g) return { error: "Spillet findes ikke længere." };
    const me = g.players.find((p) => p.token === token);
    if (!me) return { error: "Du er ikke med i dette spil." };
    const members = this.chatMembers(g);
    if (!members || !me.uid) return { error: "Chatten kræver, at alle i spillet har en profil." };
    const r = await chatStub(this.env, members).post(members, me.uid, me.name, text, g.code, replyTo);
    if ("error" in r) return r;
    this.notify();
    return this.view(token);
  }

  /// Anmeld en besked: den sendes til Plonkadonks e-mail.
  async report(token: string, messageId: number) {
    const g = await this.load();
    if (!g) return { error: "Spillet findes ikke længere." };
    const me = g.players.find((p) => p.token === token);
    if (!me) return { error: "Du er ikke med i dette spil." };
    const members = this.chatMembers(g);
    if (!members || !me.uid) return { error: "Beskeden findes ikke længere." };
    return chatStub(this.env, members).report(members, me.uid, me.name, messageId);
  }

  /// En hurtig reaktion fra [token]. Højst 3 pr. spiller pr. runde og ikke
  /// oftere end hvert 3. sekund, så ingen kan spamme de andre.
  async react(token: string, kind: string) {
    const g = await this.load();
    if (!g) return { error: "Spillet findes ikke længere." };
    const me = g.players.find((p) => p.token === token);
    if (!me) return { error: "Du er ikke med i dette spil." };
    if (!(kind in REACTIONS)) return { error: "Ukendt reaktion." };
    const r = kind as ReactionKind;
    const list = (g.reactions ??= []);
    const round = Math.min(this.current(g), g.locations.length - 1);
    const mine = list.filter((x) => x.from === me.id);
    const last = mine[mine.length - 1];
    if (last && Date.now() - last.at < 3000) return this.view(token);
    if (mine.filter((x) => x.round === round).length >= 3) return this.view(token);
    list.push({ id: (list[list.length - 1]?.id ?? 0) + 1, from: me.id, round, r, at: Date.now() });
    g.reactions = list.slice(-30);
    await this.save();
    const info = REACTIONS[r];
    this.push(
      g.players.filter((p) => p.id !== me.id),
      {
        da: { title: `${me.name} ${info.emoji}`, body: `${info.da} – i jeres spil i Plonkadonk.` },
        en: { title: `${me.name} ${info.emoji}`, body: `${info.en} – in your Plonkadonk game.` },
      },
      "reaction",
    );
    return this.view(token);
  }

  /// Når spillet er slut første gang, kommer resultatet på scoretavlen.
  private async recordIfDone(g: TurnGame) {
    if (g.recorded || this.current(g) < g.locations.length) return;
    g.recorded = true;
    // Spillet er slut: ingen venter længere på nogen.
    for (const p of g.players) {
      if (p.uid) this.ctx.waitUntil(this.env.USER.get(this.env.USER.idFromName(p.uid)).attend(`game:${g.code}`, false));
    }
    try {
      await recordResults(
        this.env,
        g.players.map((p) => ({
          uid: p.uid,
          total: g.guesses.reduce((sum, r) => sum + (r[p.id]?.points ?? 0), 0),
          // Runder, spilleren faktisk har spillet (færre, hvis man gav op).
          rounds: g.guesses.filter((r) => r[p.id]).length,
        })),
      );
    } catch {}
  }
}

function resolveName(g: TurnGame): string {
  return g.cfg.regionName ?? REGIONS[g.cfg.region]?.name ?? "";
}

// ---------------------------------------------------------------- brugere og venner

interface UserData {
  id: string;
  secret: string;
  name: string;
  friends: string[];
  games: { code: string; playerId: string; token: string }[]; // spil, andre har inviteret til
  /// Spil med venner: antal, sejre og point i alt.
  stats?: Stats;
  /// Hvornår man sidst gættede i et spil (ms) – vises for ens venner.
  lastPlayed?: number;
  /// Indbyrdes mod hver ven: sejre, nederlag, uafgjort.
  h2h?: Record<string, { w: number; l: number; d: number }>;
  /// E-mail, profilen kan hentes med på en ny telefon.
  email?: string;
  /// Telefoner, der skal have notifikationer (nyeste først, højst 5).
  push?: PushToken[];
  /// Profiler, hvis chatbeskeder man ikke vil se (højst 200).
  blocked?: string[];
  /// Det, der venter: "game:KODE" (din tur) og "chat:NØGLE" (ulæst), med tidspunkt.
  attention?: Record<string, number>;
  /// Samtalerne, man er med i: deltagerne og den seneste besked.
  chats?: Record<string, { members: string[]; last: ChatSummary }>;
  /// Oprettet af en automatisk test – slettes af sig selv efter 6 timer.
  test?: boolean;
}

interface Stats {
  games: number;
  wins: number;
  points: number;
  /// Runder i alt – så spil med 3, 5 og 10 runder kan sammenlignes.
  rounds?: number;
}

/// Én spiller med en fast vennekode (= id). Vennerne gemmes begge veje.
export class User extends DurableObject<Env> {
  private data: UserData | null = null;

  private async load(): Promise<UserData | null> {
    if (!this.data) this.data = (await this.ctx.storage.get<UserData>("user")) ?? null;
    return this.data;
  }

  private async save() {
    await this.ctx.storage.put("user", this.data!);
  }

  private async auth(secret: string): Promise<UserData | null> {
    const d = await this.load();
    return d && secret && d.secret === secret ? d : null;
  }

  // ---- live: appens forside får besked med det samme, når noget ændrer sig.
  // Hemmeligheden kommer i forbindelsens første besked ("hello").

  async fetch(request: Request): Promise<Response> {
    if (request.headers.get("Upgrade") !== "websocket") return new Response("Forventede WebSocket", { status: 426 });
    const pair = new WebSocketPair();
    this.ctx.acceptWebSocket(pair[1]);
    pair[1].serializeAttachment({ ok: false });
    return new Response(null, { status: 101, webSocket: pair[0] });
  }

  async webSocketMessage(ws: WebSocket, raw: string | ArrayBuffer) {
    if (raw === "ping") {
      ws.send('{"type":"pong"}');
      return;
    }
    let msg: { type?: string; secret?: string };
    try {
      msg = JSON.parse(typeof raw === "string" ? raw : "");
    } catch {
      return;
    }
    const a = ws.deserializeAttachment() as { ok: boolean } | null;
    if (msg.type === "hello" && !a?.ok) {
      if (!(await this.auth(String(msg.secret ?? "")))) {
        ws.close(1008, "ukendt");
        return;
      }
      ws.serializeAttachment({ ok: true });
      ws.send(JSON.stringify({ type: "ready" }));
    }
  }

  async webSocketClose() {}

  async webSocketError() {}

  /// Send [event] til appens åbne forbindelser (forsiden, samtalelisten).
  async live(event: Record<string, unknown>) {
    const text = JSON.stringify(event);
    for (const ws of this.ctx.getWebSockets()) {
      const a = ws.deserializeAttachment() as { ok: boolean } | null;
      if (!a?.ok) continue;
      try {
        ws.send(text);
      } catch {}
    }
  }

  async init(id: string, name: string, test = false) {
    if (await this.load()) return null;
    this.data = { id, secret: newToken(), name, friends: [], games: [], ...(test ? { test: true } : {}) };
    await this.save();
    // Automatiske tests (fx emulatoren på GitHub) rydder op efter sig selv.
    if (test) await this.ctx.storage.setAlarm(Date.now() + 6 * 3600_000);
    return { id, secret: this.data.secret };
  }

  async alarm() {
    const d = await this.load();
    if (d?.test) await this.wipe();
  }

  /// Til oprydning (kun via bindings på kontoen – ikke fra internettet):
  /// det, der skal til for at se, om profilen er en test.
  async adminInfo() {
    const d = await this.load();
    if (!d) return null;
    return {
      id: d.id,
      name: d.name,
      games: d.stats?.games ?? 0,
      lastPlayed: d.lastPlayed ?? null,
      email: !!d.email,
      friends: d.friends.length,
      invites: d.games.length,
      chats: Object.keys(d.chats ?? {}).length,
      test: !!d.test,
    };
  }

  /// Slet profilen helt. Vennerne mister den fra deres liste. Profiler med
  /// e-mail slettes ikke (e-mailen peger på dem).
  async wipe(): Promise<boolean> {
    const d = await this.load();
    if (!d) return true;
    if (d.email) return false;
    for (const f of d.friends) {
      try {
        await this.env.USER.get(this.env.USER.idFromName(f)).unlinkFriend(d.id);
      } catch {}
    }
    await this.ctx.storage.deleteAlarm();
    await this.ctx.storage.deleteAll();
    this.data = null;
    return true;
  }

  async setPushToken(secret: string, t: { token: string; platform: string; lang: string }) {
    const d = await this.load();
    if (!d || d.secret !== secret) return { error: "Ukendt bruger." };
    d.push = [{ ...t, at: Date.now() }, ...(d.push ?? []).filter((p) => p.token !== t.token)].slice(0, 5);
    await this.save();
    return { ok: true };
  }

  async forgetPushToken(secret: string, token: string) {
    const d = await this.load();
    if (!d || d.secret !== secret) return { error: "Ukendt bruger." };
    await this.removePushToken(token);
    return { ok: true };
  }

  async removePushToken(token: string) {
    const d = await this.load();
    if (!d?.push) return;
    d.push = d.push.filter((p) => p.token !== token);
    await this.save();
  }

  async setBlocked(secret: string, uid: string, block: boolean) {
    const d = await this.load();
    if (!d || d.secret !== secret) return { error: "Ukendt bruger." };
    const list = (d.blocked ?? []).filter((u) => u !== uid);
    d.blocked = block ? [...list, uid].slice(-200) : list;
    await this.save();
    return { ok: true, blocked: d.blocked };
  }

  /// Sæt eller fjern noget, der venter på brugeren. Svarer med, hvor mange
  /// ting der venter (det røde tal på app-ikonet). Gamle ting (over 7 dage)
  /// glemmes, så tallet ikke hænger fast på slettede spil.
  async attend(key: string, on: boolean): Promise<number> {
    const d = await this.load();
    if (!d) return 0;
    const a = (d.attention ??= {});
    const before = JSON.stringify(a);
    const now = Date.now();
    for (const [k, at] of Object.entries(a)) if (now - at > TURN_TTL_MS) delete a[k];
    if (on) a[key] = now;
    else delete a[key];
    if (JSON.stringify(a) !== before) {
      await this.save();
      this.live({ type: "badge", count: Object.keys(a).length });
    }
    return Object.keys(a).length;
  }

  async blockedList(): Promise<string[]> {
    return (await this.load())?.blocked ?? [];
  }

  async pushTokens(): Promise<PushToken[]> {
    return (await this.load())?.push ?? [];
  }

  async checkSecret(secret: string): Promise<boolean> {
    return (await this.auth(secret)) !== null;
  }

  /// En ny besked i samtalen [key]. Højst 100 samtaler huskes.
  async noteChat(key: string, members: string[], last: ChatSummary) {
    const d = await this.load();
    if (!d) return;
    const chats = (d.chats ??= {});
    chats[key] = { members, last };
    this.live({ type: "chat", key, from: last.from });
    const keys = Object.keys(chats);
    if (keys.length > 100) {
      keys.sort((a, b) => chats[a].last.at - chats[b].last.at);
      for (const k of keys.slice(0, keys.length - 100)) delete chats[k];
    }
    await this.save();
  }

  /// Alle samtaler, nyeste først, med navnene på de andre. Venner, man har
  /// skrevet med, før listen fandtes, kommer med via deres chat.
  async chatList(secret: string) {
    const d = await this.auth(secret);
    if (!d) return { error: "Ukendt bruger." } as const;
    const chats = { ...(d.chats ?? {}) };
    await Promise.all(
      d.friends.map(async (f) => {
        const members = [d.id, f];
        const key = chatKey(members);
        if (chats[key]) return;
        const last = await chatStub(this.env, members).summary().catch(() => null);
        if (last) chats[key] = { members, last };
      }),
    );
    const names = new Map<string, string>();
    await Promise.all(
      [...new Set(Object.values(chats).flatMap((c) => c.members))]
        .filter((u) => u !== d.id)
        .map(async (u) => names.set(u, (await this.env.USER.get(this.env.USER.idFromName(u)).publicName()) ?? "?")),
    );
    const blocked = d.blocked ?? [];
    return {
      chats: Object.entries(chats)
        .map(([key, c]) => ({
          key,
          with: c.members.filter((m) => m !== d.id).map((m) => ({ id: m, name: names.get(m) ?? "?" })),
          last: blocked.includes(c.last.from) ? null : c.last,
          friends: c.members.every((m) => m === d.id || d.friends.includes(m)),
        }))
        .filter((c) => c.with.length > 0)
        .sort((a, b) => (b.last?.at ?? 0) - (a.last?.at ?? 0)),
    };
  }

  /// Navn og venner, hvis hemmeligheden passer (til chatten).
  async chatIdentity(secret: string): Promise<{ name: string; friends: string[] } | null> {
    const d = await this.auth(secret);
    return d ? { name: d.name, friends: d.friends } : null;
  }

  async publicName(): Promise<string | null> {
    return (await this.load())?.name ?? null;
  }

  /// Til e-mail-login: id og hemmelighed. Kaldes kun af Auth, aldrig udefra.
  async loginCredentials(): Promise<{ id: string; secret: string; name: string } | null> {
    const d = await this.load();
    return d ? { id: d.id, secret: d.secret, name: d.name } : null;
  }

  async setEmail(email: string) {
    const d = await this.load();
    if (!d) return;
    d.email = email;
    await this.save();
  }

  /// Navn og tal til vennernes scoretavle.
  async publicStats(): Promise<{ name: string; stats: Stats; lastPlayed: number | null } | null> {
    const d = await this.load();
    if (!d) return null;
    return { name: d.name, stats: d.stats ?? { games: 0, wins: 0, points: 0 }, lastPlayed: d.lastPlayed ?? null };
  }

  /// "Har lige spillet" – højst én skrivning i minuttet.
  async touchPlayed() {
    const d = await this.load();
    if (!d || (d.lastPlayed && Date.now() - d.lastPlayed < 60_000)) return;
    d.lastPlayed = Date.now();
    await this.save();
  }

  async recordGame(r: {
    points: number;
    rounds: number;
    won: boolean;
    opponents: { id: string; outcome: "w" | "l" | "d" }[];
  }) {
    const d = await this.load();
    if (!d) return;
    const s = (d.stats ??= { games: 0, wins: 0, points: 0, rounds: 0 });
    // Ældre tal havde ikke runder med – de regnes som spil á 5 runder.
    s.rounds = (s.rounds ?? s.games * 5) + Math.max(1, Math.round(r.rounds || 5));
    s.games += 1;
    s.points += Math.max(0, Math.round(r.points));
    if (r.won) s.wins += 1;
    const h = (d.h2h ??= {});
    for (const o of r.opponents) {
      const e = (h[o.id] ??= { w: 0, l: 0, d: 0 });
      e[o.outcome] += 1;
    }
    await this.save();
  }

  async profile(secret: string, newName?: string) {
    const d = await this.auth(secret);
    if (!d) return { error: "Ukendt bruger." } as const;
    if (newName && newName !== d.name) {
      d.name = newName;
      await this.save();
    }
    const friends = await Promise.all(
      d.friends.map(async (id) => {
        const pub = await this.env.USER.get(this.env.USER.idFromName(id)).publicStats();
        return {
          id,
          name: pub?.name ?? "?",
          stats: pub?.stats ?? { games: 0, wins: 0, points: 0 },
          h2h: d.h2h?.[id] ?? { w: 0, l: 0, d: 0 },
          lastPlayed: pub?.lastPlayed ?? null,
          chat: await chatStub(this.env, [d.id, id])
            .last()
            .catch(() => null),
        };
      }),
    );
    return {
      id: d.id,
      name: d.name,
      friends,
      games: d.games,
      stats: d.stats ?? { games: 0, wins: 0, points: 0 },
      email: d.email ?? null,
      /// Hvor mange ting der venter (tallet på app-ikonet).
      badge: Object.keys(d.attention ?? {}).length,
      // Dem, man har blokeret i chatten – med navn, så de kan vises på listen.
      blocked: await Promise.all(
        (d.blocked ?? []).map(async (id) => ({
          id,
          name: (await this.env.USER.get(this.env.USER.idFromName(id)).publicName()) ?? "?",
        })),
      ),
    };
  }

  async addFriend(secret: string, friendId: string) {
    const d = await this.auth(secret);
    if (!d) return { error: "Ukendt bruger." };
    if (d.friends.length >= 100) return { error: "Du har allerede mange venner!" };
    if (!d.friends.includes(friendId)) d.friends.push(friendId);
    await this.save();
    return { ok: true };
  }

  async removeFriend(secret: string, friendId: string) {
    const d = await this.auth(secret);
    if (!d) return { error: "Ukendt bruger." };
    d.friends = d.friends.filter((f) => f !== friendId);
    await this.save();
    return { ok: true };
  }

  async linkFriend(friendId: string) {
    const d = await this.load();
    if (!d || d.friends.includes(friendId)) return;
    d.friends.push(friendId);
    await this.save();
  }

  async unlinkFriend(friendId: string) {
    const d = await this.load();
    if (!d) return;
    d.friends = d.friends.filter((f) => f !== friendId);
    await this.save();
  }

  async addOwnGame(secret: string, ref: { code: string; playerId: string; token: string }) {
    const d = await this.auth(secret);
    if (!d) return { error: "Ukendt bruger." };
    d.games = [ref, ...d.games.filter((g) => g.code !== ref.code)].slice(0, 50);
    await this.save();
    return { ok: true };
  }

  async removeGame(code: string) {
    const d = await this.load();
    if (!d) return;
    d.games = d.games.filter((g) => g.code !== code);
    await this.save();
    this.live({ type: "turn", code });
  }

  async addGame(ref: { code: string; playerId: string; token: string }) {
    const d = await this.load();
    if (!d) return;
    d.games = [ref, ...d.games.filter((g) => g.code !== ref.code)].slice(0, 50);
    await this.save();
    this.live({ type: "turn", code: ref.code });
  }
}

// ---------------------------------------------------------------- log ind med e-mail

const LOGIN_TTL_MS = 15 * 60 * 1000;
const MAIL_FROM = { email: "plonk@plonkadonk.netdot.dk", name: "Plonk fra Plonkadonk" };

function normalizeEmail(raw: unknown): string | null {
  const e = String(raw ?? "").trim().toLowerCase();
  return e.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(e) ? e : null;
}

async function sha256Hex(text: string): Promise<string> {
  const h = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(h)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/// Nøglen til en e-mails Auth-objekt (og i login-linket): de første 32 tegn af hashen.
async function emailKey(email: string): Promise<string> {
  return (await sha256Hex("plonkadonk:" + email)).slice(0, 32);
}

function loginMail(code: string, link: string, en: boolean) {
  const subject = en ? `Your Plonkadonk code: ${code}` : `Din Plonkadonk-kode: ${code}`;
  const t = en
    ? {
        hi: "Hi from Plonk!",
        tap: "Tap the button on the phone with Plonkadonk to sign in:",
        btn: "Open Plonkadonk",
        or: "Or type this code in the app:",
        exp: "The link and the code work for 15 minutes. If you didn't ask for this, you can ignore this email.",
      }
    : {
        hi: "Hej fra Plonk!",
        tap: "Tryk på knappen på telefonen med Plonkadonk for at logge ind:",
        btn: "Åbn Plonkadonk",
        or: "Eller skriv denne kode i appen:",
        exp: "Linket og koden virker i 15 minutter. Har du ikke bedt om den, kan du bare se bort fra mailen.",
      };
  const html = `<!doctype html><html><body style="margin:0;background:#EFEDE4;font-family:-apple-system,Segoe UI,Helvetica,Arial,sans-serif;color:#14304F">
<div style="max-width:480px;margin:0 auto;padding:32px 24px">
<p style="font-size:20px;font-weight:700;margin:0 0 12px">${t.hi}</p>
<p style="font-size:16px;line-height:1.5;margin:0 0 20px">${t.tap}</p>
<p style="margin:0 0 28px"><a href="${link}" style="display:inline-block;background:#D2412F;color:#fff;text-decoration:none;font-weight:700;font-size:17px;padding:14px 28px;border-radius:999px">${t.btn}</a></p>
<p style="font-size:16px;margin:0 0 8px">${t.or}</p>
<p style="font-size:32px;font-weight:800;letter-spacing:6px;margin:0 0 28px">${code}</p>
<p style="font-size:14px;line-height:1.5;color:#4C6276;margin:0">${t.exp}</p>
</div></body></html>`;
  const text = `${t.hi}\n\n${t.tap}\n${link}\n\n${t.or} ${code}\n\n${t.exp}\n`;
  return { subject, html, text };
}

function loginPage(link: string, en: boolean): string {
  const t = en
    ? { title: "Sign in to Plonkadonk", btn: "Open Plonkadonk", note: "If the app doesn't open, type the code from the email in the app instead." }
    : { title: "Log ind i Plonkadonk", btn: "Åbn Plonkadonk", note: "Åbner appen ikke, så skriv koden fra mailen i appen i stedet." };
  return `<!doctype html><html lang="${en ? "en" : "da"}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex"><title>${t.title}</title>
<style>body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#EFEDE4;color:#14304F;font-family:-apple-system,Segoe UI,Helvetica,Arial,sans-serif;text-align:center}main{padding:32px 24px;max-width:420px}img{width:140px}h1{font-size:26px;margin:16px 0 24px}a{display:inline-block;background:#D2412F;color:#fff;text-decoration:none;font-weight:700;font-size:18px;padding:16px 32px;border-radius:999px}p{color:#4C6276;font-size:16px;line-height:1.5;margin-top:24px}</style></head>
<body><main><img src="/img/plonk.png" alt=""><h1>${t.title}</h1><a href="${link}">${t.btn}</a><p>${t.note}</p></main>
<script>location.href=${JSON.stringify(link)};</script></body></html>`;
}

interface AuthData {
  email: string;
  userId?: string;
  pending?: {
    codeHash: string;
    token: string;
    expires: number;
    attempts: number;
    /// Profilen på den telefon, der bad om mailen – knyttes til en ny e-mail.
    claimUser?: string;
  };
  sent: number[]; // tidspunkter for sendte mails (begrænsning)
}

/// Én e-mail: hvilken profil den hører til, og en ventende login-kode.
export class Auth extends DurableObject<Env> {
  private async load(email: string): Promise<AuthData> {
    return (await this.ctx.storage.get<AuthData>("auth")) ?? { email, sent: [] };
  }

  async start(email: string, key: string, claimUser: string | undefined, en: boolean) {
    const d = await this.load(email);
    const now = Date.now();
    d.sent = d.sent.filter((t) => now - t < 3600_000);
    if (d.sent.length && now - d.sent[d.sent.length - 1] < 45_000) {
      return { error: en ? "Wait a moment before asking for a new email." : "Vent lidt, før du beder om en ny mail." };
    }
    if (d.sent.length >= 5) {
      return { error: en ? "Too many emails. Try again in an hour." : "For mange mails. Prøv igen om en time." };
    }
    const code = String(100000 + (crypto.getRandomValues(new Uint32Array(1))[0] % 900000));
    const token = newToken();
    const mail = loginMail(code, `https://plonkadonk.netdot.dk/l/${key}/${token}${en ? "?en" : ""}`, en);
    try {
      await this.env.EMAIL.send({ to: email, from: MAIL_FROM, subject: mail.subject, html: mail.html, text: mail.text });
    } catch (e) {
      console.log(JSON.stringify({ fejl: "mail", kode: (e as { code?: string }).code ?? String(e) }));
      return { error: en ? "The email could not be sent. Try again later." : "Mailen kunne ikke sendes. Prøv igen senere." };
    }
    // Kun sendte mails tæller med i begrænsningen.
    d.pending = { codeHash: await sha256Hex(code), token, expires: now + LOGIN_TTL_MS, attempts: 0, claimUser };
    d.sent.push(now);
    await this.ctx.storage.put("auth", d);
    return { ok: true };
  }

  /// Tjek kode eller token. Lykkes det, gives profilens id og hemmelighed.
  async verify(email: string, proof: { code?: string; token?: string }, user: string | null, name: string, en: boolean) {
    const d = await this.load(email);
    const p = d.pending;
    const wrong = en ? "The code is wrong or too old. Ask for a new email." : "Koden er forkert eller for gammel. Bed om en ny mail.";
    if (!p || Date.now() > p.expires || p.attempts >= 5) return { error: wrong };
    const ok = proof.token
      ? proof.token === p.token
      : !!proof.code && (await sha256Hex(proof.code.replace(/\D/g, ""))) === p.codeHash;
    if (!ok) {
      p.attempts += 1;
      await this.ctx.storage.put("auth", d);
      return { error: wrong };
    }
    delete d.pending;
    // Kendt e-mail: den gamle profil. Ny e-mail: telefonens profil – eller en ny.
    let userId = d.userId;
    if (!userId) {
      userId = user ?? p.claimUser;
      if (!userId) {
        for (let i = 0; i < 5 && !userId; i++) {
          const id = newCode(7);
          if (await this.env.USER.get(this.env.USER.idFromName(id)).init(id, cleanName(name))) userId = id;
        }
        if (!userId) return { error: en ? "Something went wrong. Try again." : "Noget gik galt. Prøv igen." };
      }
      d.userId = userId;
      await this.env.USER.get(this.env.USER.idFromName(userId)).setEmail(email);
    }
    await this.ctx.storage.put("auth", d);
    const creds = await this.env.USER.get(this.env.USER.idFromName(userId)).loginCredentials();
    if (!creds) return { error: en ? "The profile no longer exists." : "Profilen findes ikke længere." };
    return { ...creds, email };
  }

  async emailFor(): Promise<string | null> {
    return (await this.ctx.storage.get<AuthData>("auth"))?.email ?? null;
  }
}

// ---------------------------------------------------------------- chat mellem venner

/// Nøglen til en chat: gruppens profil-id'er, sorteret. Samme venner = samme chat,
/// uanset hvilket spil de er i.
function chatKey(uids: string[]): string {
  return [...new Set(uids)].sort().join("-");
}

interface FriendChatMessage {
  id: number;
  /// Afsenderens profil-id.
  from: string;
  name: string;
  text: string;
  at: number;
  /// Et billede (gemt for sig selv under "img:<id>").
  image?: { id: string; w: number; h: number };
  /// Skrevet af Plonk (fx når nogen skriver grimt).
  bot?: boolean;
  /// Et svar på en tidligere besked (kopi af det vigtigste, så det kan vises).
  reply?: { id: number; from: string; name: string; text: string; image?: boolean };
}

/// Billeder i chatten: højst så store (efter appen har gjort dem mindre).
const CHAT_IMAGE_MAX = 1_500_000;

/// Er det en JPEG, PNG, HEIC eller WebP? Kun billeder må gemmes.
function imageType(b: Uint8Array): string | null {
  if (b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return "image/jpeg";
  if (b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) return "image/png";
  const tag = String.fromCharCode(...b.slice(4, 12));
  if (tag.startsWith("ftyphei") || tag.startsWith("ftypmif") || tag.startsWith("ftyphe")) return "image/heic";
  if (String.fromCharCode(...b.slice(0, 4)) === "RIFF" && String.fromCharCode(...b.slice(8, 12)) === "WEBP") return "image/webp";
  return null;
}

/// Den seneste besked i en samtale (til listen over samtaler).
interface ChatSummary {
  id: number;
  from: string;
  name: string;
  text: string;
  image: boolean;
  at: number;
}

interface ChatSocket {
  uid: string;
  members: string[];
  ok: boolean;
  name?: string;
  /// Dem, denne bruger har blokeret: deres "skriver …" vises ikke.
  blocked?: string[];
}

interface FriendChatData {
  members: string[];
  messages: FriendChatMessage[];
  /// Dem, der har fået en notifikation og ikke har læst siden (så de ikke får én pr. besked).
  pushed: string[];
  reports: number[];
}

/// Chatten mellem en gruppe venner. Den lever videre fra spil til spil.
export class Chat extends DurableObject<Env> {
  private data: FriendChatData | null = null;

  private async load(members: string[]): Promise<FriendChatData> {
    if (!this.data) {
      this.data = (await this.ctx.storage.get<FriendChatData>("chat")) ?? {
        members: [...new Set(members)].sort(),
        messages: [],
        pushed: [],
        reports: [],
      };
    }
    return this.data;
  }

  private async save() {
    await this.ctx.storage.put("chat", this.data!);
  }

  // ---- live-forbindelse: nye beskeder og "skriver …" med det samme.
  // Forbindelsen er først med, når den har sagt "hello" med sin hemmelighed –
  // så hemmeligheden ikke står i adressen.

  async fetch(request: Request): Promise<Response> {
    if (request.headers.get("Upgrade") !== "websocket") return new Response("Forventede WebSocket", { status: 426 });
    const url = new URL(request.url);
    const uid = String(url.searchParams.get("u") ?? "").toUpperCase();
    const members = String(url.searchParams.get("m") ?? "").split("-").filter((x) => /^[A-Z0-9]{7}$/.test(x));
    if (!/^[A-Z0-9]{7}$/.test(uid) || !members.includes(uid)) return new Response("Ukendt bruger", { status: 400 });
    const pair = new WebSocketPair();
    this.ctx.acceptWebSocket(pair[1]);
    pair[1].serializeAttachment({ uid, members, ok: false } satisfies ChatSocket);
    // Siger den ikke hello inden længe, lukkes den.
    await this.ctx.storage.setAlarm(Date.now() + 15_000);
    return new Response(null, { status: 101, webSocket: pair[0] });
  }

  async webSocketMessage(ws: WebSocket, raw: string | ArrayBuffer) {
    if (raw === "ping") {
      ws.send('{"type":"pong"}');
      return;
    }
    let msg: { type?: string; secret?: string };
    try {
      msg = JSON.parse(typeof raw === "string" ? raw : "");
    } catch {
      return;
    }
    const a = ws.deserializeAttachment() as ChatSocket | null;
    if (!a) return;
    if (msg.type === "hello" && !a.ok) {
      const me = await this.env.USER.get(this.env.USER.idFromName(a.uid)).chatIdentity(String(msg.secret ?? ""));
      const others = a.members.filter((m) => m !== a.uid);
      if (!me || others.length === 0 || !others.every((o) => me.friends.includes(o))) {
        ws.close(1008, "ukendt");
        return;
      }
      let blocked: string[] = [];
      try {
        blocked = await this.env.USER.get(this.env.USER.idFromName(a.uid)).blockedList();
      } catch {}
      ws.serializeAttachment({ ...a, ok: true, name: me.name, blocked } satisfies ChatSocket);
      // Er man i chatten, er man også på – ingen notifikation om det, man ser.
      const d = await this.load(a.members);
      this.ctx.waitUntil(this.env.USER.get(this.env.USER.idFromName(a.uid)).attend(`chat:${chatKey(d.members)}`, false));
      if (d.pushed.includes(a.uid)) {
        d.pushed = d.pushed.filter((u) => u !== a.uid);
        await this.save();
      }
      ws.send(JSON.stringify({ type: "ready" }));
      return;
    }
    if (!a.ok) return;
    if (msg.type === "typing" || msg.type === "stopped") {
      this.broadcast({ type: msg.type, from: a.uid, name: a.name ?? "" }, a.uid);
    }
  }

  async webSocketClose(ws: WebSocket) {
    const a = ws.deserializeAttachment() as ChatSocket | null;
    if (a?.ok) this.broadcast({ type: "stopped", from: a.uid, name: a.name ?? "" }, a.uid);
  }

  async webSocketError(ws: WebSocket) {
    await this.webSocketClose(ws);
  }

  async alarm() {
    for (const ws of this.ctx.getWebSockets()) {
      const a = ws.deserializeAttachment() as ChatSocket | null;
      if (!a?.ok) {
        try {
          ws.close(1008, "for langsom");
        } catch {}
      }
    }
  }

  /// Dem, der har chatten åben lige nu.
  private online(): Set<string> {
    const set = new Set<string>();
    for (const ws of this.ctx.getWebSockets()) {
      const a = ws.deserializeAttachment() as ChatSocket | null;
      if (a?.ok && ws.readyState === WebSocket.OPEN) set.add(a.uid);
    }
    return set;
  }

  private broadcast(msg: Record<string, unknown>, except?: string) {
    const text = JSON.stringify(msg);
    for (const ws of this.ctx.getWebSockets()) {
      const a = ws.deserializeAttachment() as ChatSocket | null;
      if (!a?.ok || a.uid === except) continue;
      const blocked = a.blocked?.includes(String(msg.from));
      if (msg.type !== "message" && blocked) continue;
      try {
        // Blokerede får kun at vide, at der er noget nyt – ikke selve beskeden.
        ws.send(blocked ? JSON.stringify({ type: "message", from: msg.from }) : text);
      } catch {}
    }
  }

  /// Beskederne, som [viewer] ser dem (minus dem fra blokerede). Nulstiller notifikationen.
  async read(members: string[], viewer: string) {
    const d = await this.load(members);
    if (!d.members.includes(viewer)) return { error: "Du er ikke med i denne chat." } as const;
    this.ctx.waitUntil(this.env.USER.get(this.env.USER.idFromName(viewer)).attend(`chat:${chatKey(d.members)}`, false));
    if (d.pushed.includes(viewer)) {
      d.pushed = d.pushed.filter((u) => u !== viewer);
      await this.save();
    }
    let blocked: string[] = [];
    if (d.messages.length) {
      try {
        blocked = await this.env.USER.get(this.env.USER.idFromName(viewer)).blockedList();
      } catch {}
    }
    return {
      key: chatKey(d.members),
      messages: this.tidy(d.messages.slice(-60)).filter((m) => !blocked.includes(m.from)),
    };
  }

  /// Gamle beskeder, som filteret ikke fangede dengang, vises med stjerner nu.
  private tidy(messages: FriendChatMessage[]): FriendChatMessage[] {
    const spelled = spelledAcross(messages);
    return messages.map((m) =>
      m.bot || m.image
        ? m
        : {
            ...m,
            text: spelled.has(m.id) ? m.text.replace(/[\p{L}\p{N}@$]/gu, "*") : censorChat(m.text).text,
            ...(m.reply
              ? {
                  reply: {
                    ...m.reply,
                    text: spelled.has(m.reply.id)
                      ? m.reply.text.replace(/[\p{L}\p{N}@$]/gu, "*")
                      : censorChat(m.reply.text).text,
                  },
                }
              : {}),
          },
    );
  }

  /// Seneste besked som opsummering (til listen over samtaler).
  async summary(): Promise<ChatSummary | null> {
    const d = (await this.ctx.storage.get<FriendChatData>("chat")) ?? null;
    const m = d?.messages[d.messages.length - 1];
    return m
      ? { id: m.id, from: m.from, name: m.name, text: m.bot ? m.text : censorChat(m.text).text, image: !!m.image, at: m.at }
      : null;
  }

  /// Seneste besked (til "ulæste" på vennelisten).
  async last(): Promise<{ id: number; from: string; at: number } | null> {
    const d = (await this.ctx.storage.get<FriendChatData>("chat")) ?? null;
    const m = d?.messages[d.messages.length - 1];
    return m ? { id: m.id, from: m.from, at: m.at } : null;
  }

  /// En besked fra [from]. Højst én pr. sekund og 30 pr. 10 minutter.
  async post(members: string[], from: string, name: string, text: string, game?: string, replyTo?: number) {
    const d = await this.load(members);
    if (!d.members.includes(from)) return { error: "Du er ikke med i denne chat." } as const;
    const raw = text.replace(/[\u0000-\u001f\u007f]+/g, " ").replace(/\s+/g, " ").trim().slice(0, 280);
    const { text: t, hit, words } = censorChat(raw);
    if (!t) return { error: "Skriv en besked." } as const;
    const wait = this.tooFast(d, from);
    if (wait) return { error: wait } as const;
    // Er ordet stavet over flere beskeder, bliver de alle til stjerner.
    const found: { word: string; count: number; last: number }[] = [];
    const spelled = spelledAcross([...d.messages, { id: -1, from, text: t, at: Date.now() }], found);
    if (spelled.size) {
      for (const m of d.messages) if (spelled.has(m.id)) m.text = m.text.replace(/[\p{L}\p{N}@$]/gu, "*");
    }
    const orig = replyTo ? d.messages.find((m) => m.id === replyTo) : undefined;
    const reply = orig
      ? {
          id: orig.id,
          from: orig.from,
          name: orig.name,
          text: (orig.bot ? orig.text : censorChat(orig.text).text).slice(0, 120),
          ...(orig.image ? { image: true } : {}),
        }
      : undefined;
    await this.add(d, from, name, spelled.has(-1) ? t.replace(/[\p{L}\p{N}@$]/gu, "*") : t, undefined, game, false, reply);
    // Plonk svarer kun på det, der lige er skrevet – ikke på gamle beskeder.
    const now = found.find((f) => f.last === -1);
    if (now) await this.plonk(d, plonkLine(now.word, name, now.count));
    else if (hit) await this.plonk(d, plonkLine(words[0], name, 0));
    return { ok: true } as const;
  }

  /// Et billede fra [from]. Højst 20 billeder pr. 10 minutter.
  async postImage(
    members: string[],
    from: string,
    name: string,
    bytes: ArrayBuffer,
    w: number,
    h: number,
    game?: string,
  ) {
    const d = await this.load(members);
    if (!d.members.includes(from)) return { error: "Du er ikke med i denne chat." } as const;
    const b = new Uint8Array(bytes);
    if (b.length === 0 || b.length > CHAT_IMAGE_MAX) return { error: "Billedet er for stort." } as const;
    if (!imageType(b)) return { error: "Det er ikke et billede." } as const;
    const wait = this.tooFast(d, from);
    if (wait) return { error: wait } as const;
    const now = Date.now();
    if (d.messages.filter((m) => m.from === from && m.image && now - m.at < 600_000).length >= 20) {
      return { error: "Du har sendt mange billeder. Vent lidt." } as const;
    }
    const id = newToken();
    await this.ctx.storage.put(`img:${id}`, bytes);
    const size = (v: number) => (Number.isFinite(v) && v > 0 && v < 20000 ? Math.round(v) : 0);
    await this.add(d, from, name, "", { id, w: size(w), h: size(h) }, game);
    return { ok: true } as const;
  }

  /// Billedet [id], hvis [viewer] er med i chatten.
  async image(members: string[], viewer: string, id: string): Promise<{ bytes: ArrayBuffer; type: string } | null> {
    const d = await this.load(members);
    if (!d.members.includes(viewer) || !/^[0-9a-f]{32}$/.test(id)) return null;
    const bytes = await this.ctx.storage.get<ArrayBuffer>(`img:${id}`);
    if (!bytes) return null;
    return { bytes, type: imageType(new Uint8Array(bytes)) ?? "application/octet-stream" };
  }

  /// Plonk svarer i chatten – dog højst hvert 20. sekund.
  private async plonk(d: FriendChatData, line: string) {
    const last = [...d.messages].reverse().find((m) => m.bot);
    if (last && Date.now() - last.at < 20_000) return;
    await this.add(d, "PLONK", "Plonk", line, undefined, undefined, true);
  }

  private tooFast(d: FriendChatData, from: string): string | null {
    const now = Date.now();
    const mine = d.messages.filter((m) => m.from === from && !m.bot);
    if (mine.length && now - mine[mine.length - 1].at < 1000) return "Vent et øjeblik.";
    if (mine.filter((m) => now - m.at < 600_000).length >= 30) return "Du har skrevet mange beskeder. Vent lidt.";
    return null;
  }

  private async add(
    d: FriendChatData,
    from: string,
    name: string,
    text: string,
    image: FriendChatMessage["image"],
    game?: string,
    bot = false,
    reply?: FriendChatMessage["reply"],
  ) {
    const now = Date.now();
    d.messages.push({
      id: (d.messages[d.messages.length - 1]?.id ?? 0) + 1,
      from,
      name,
      text,
      at: now,
      ...(image ? { image } : {}),
      ...(bot ? { bot: true } : {}),
      ...(reply ? { reply } : {}),
    });
    // Samtalen står på hver deltagers liste over samtaler.
    const latest: ChatSummary = { id: d.messages[d.messages.length - 1].id, from, name, text, image: !!image, at: now };
    for (const uid of d.members) {
      this.ctx.waitUntil(this.env.USER.get(this.env.USER.idFromName(uid)).noteChat(chatKey(d.members), d.members, latest));
    }
    // De ældste beskeder ryger – og deres billeder med.
    const dropped = d.messages.slice(0, Math.max(0, d.messages.length - 200));
    d.messages = d.messages.slice(-200);
    for (const m of dropped) if (m.image) await this.ctx.storage.delete(`img:${m.image.id}`);
    // Én notifikation, indtil modtageren har læst – ikke én pr. besked.
    const targets: string[] = [];
    const online = this.online();
    for (const uid of d.members) {
      // Plonks svar giver ingen notifikation.
      if (bot || uid === from || d.pushed.includes(uid) || online.has(uid)) continue;
      try {
        if ((await this.env.USER.get(this.env.USER.idFromName(uid)).blockedList()).includes(from)) continue;
      } catch {}
      targets.push(uid);
    }
    d.pushed = [...d.pushed, ...targets];
    await this.save();
    // De åbne chatter henter den nye besked med det samme.
    this.broadcast({ type: "message", from, m: d.messages[d.messages.length - 1] });
    const short = image ? "📷 Billede" : text.length > 100 ? text.slice(0, 99) + "…" : text;
    const key = chatKey(d.members);
    for (const uid of targets) {
      this.ctx.waitUntil(
        sendPush(
          this.env,
          uid,
          { da: { title: name, body: short }, en: { title: name, body: image ? "📷 Photo" : short } },
          { type: "chat", chat: key, name, ...(game ? { code: game } : {}) },
          `chat:${key}`,
        ),
      );
    }
  }

  /// Anmeld en besked: den sendes til Plonkadonks e-mail.
  async report(members: string[], viewer: string, viewerName: string, id: number) {
    const d = await this.load(members);
    if (!d.members.includes(viewer)) return { error: "Du er ikke med i denne chat." } as const;
    const msg = d.messages.find((m) => m.id === id);
    if (!msg) return { error: "Beskeden findes ikke længere." } as const;
    const now = Date.now();
    d.reports = d.reports.filter((t) => now - t < 3600_000);
    if (d.reports.length >= 10) return { ok: true } as const;
    d.reports.push(now);
    await this.save();
    const lines = [
      `Anmeldt besked i chatten ${chatKey(d.members)}`,
      ``,
      `Fra: ${msg.name} (profil ${msg.from})`,
      `Anmeldt af: ${viewerName} (profil ${viewer})`,
      `Tidspunkt: ${new Date(msg.at).toISOString()}`,
      ``,
      msg.image ? `Billede: vedhæftet` : `Besked:`,
      msg.text,
    ];
    const img = msg.image ? await this.ctx.storage.get<ArrayBuffer>(`img:${msg.image.id}`) : undefined;
    const attachments = img
      ? [{ filename: "billede.jpg", content: img, type: imageType(new Uint8Array(img)) ?? "image/jpeg", disposition: "attachment" as const }]
      : undefined;
    if (!this.env.REPORT_TO) {
      console.log(JSON.stringify({ fejl: "anmeldelse", kode: "REPORT_TO mangler" }));
      return { ok: true } as const;
    }
    try {
      await this.env.EMAIL.send({
        to: this.env.REPORT_TO,
        from: MAIL_FROM,
        subject: `Plonkadonk: anmeldt besked fra ${msg.name}`,
        text: lines.join("\n"),
        ...(attachments ? { attachments } : {}),
        html: `<pre style="font-family:inherit;white-space:pre-wrap">${lines.join("\n").replace(/&/g, "&amp;").replace(/</g, "&lt;")}</pre>`,
      });
    } catch (e) {
      console.log(JSON.stringify({ fejl: "anmeldelse", kode: String(e).slice(0, 200) }));
    }
    return { ok: true } as const;
  }
}

function chatStub(env: Env, members: string[]) {
  return env.CHAT.get(env.CHAT.idFromName(chatKey(members)));
}
