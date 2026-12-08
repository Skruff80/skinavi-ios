#!/usr/bin/env python3
"""Baut data/tours.json aus swisstopo und SLF Daten.

1. Skitourenrouten der Ebene ch.swisstopo-karto.skitouren (swisstopo, OGD) in den Gebieten AREAS
2. Alle ~SAMPLE m eine Stichprobe entlang der Route
3. Hangneigung und Exposition aus Höhenwerten im Abstand +-D m (Höhendienst api3.geo.admin.ch)
   Die swisstopo Routenlinie ist schematisch. Ab LATERAL_FROM Grad wird die Neigung zusätzlich
   LATERAL m links und rechts der Linie gemessen. Ist die Linie steiler als beide Seiten, gilt der
   Median der drei Werte (die Spur kann daneben durch). Sonst bleibt der Wert der Linie, damit Grate
   nicht steiler werden und gleichmässig steile Hänge steil bleiben.
4. SLF Warnregion pro Tour aus den Regionsumrissen des Bulletins (aws.slf.ch, CC BY 4.0)

Aufruf: python3 tools/build_tour_data.py  (Cache in tools/.cache/heights.json)
"""
import json, math, os, re, sys, time, urllib.request
from concurrent.futures import ThreadPoolExecutor

# Gebiete: Abfragefenster (LV95) und optionaler Filter (alle Punkte der Tour müssen darin liegen)
AREAS = [
    {"name": "Stoos und Fronalpstock", "query": (2686000, 1199000, 2697000, 1207000), "keep": None},
    {"name": "Mythen", "query": (2691000, 1204500, 2703300, 1218000), "keep": (2691000, 1204500, 2703300, 1218000)},
    # Muotathal: nur Touren, die in Muotathal, im Bisistal, auf der Glattalp oder bei Fruttli beginnen oder enden
    {"name": "Muotathal", "query": (2696000, 1192000, 2716000, 1207000), "keep": None,
     "match": r"Muotat|Bisistal|Schwarzenbach|Glattalp|Fruttli"},
]
REGIONS_URL = "https://aws.slf.ch/api/bulletin/caaml/de/geojson"
SAMPLE, D = 60.0, 20.0
LATERAL, LATERAL_FROM = 25.0, 25.0
API = "https://api3.geo.admin.ch/rest/services"
HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, ".cache", "heights.json")
OUT = os.path.join(HERE, "..", "data", "tours.json")

def get(url):
    with urllib.request.urlopen(url, timeout=60) as r:
        return json.load(r)

def lv95_to_wgs84(e, n):
    """Näherungsformel swisstopo (Genauigkeit ~1 m)."""
    y, x = (e - 2600000) / 1e6, (n - 1200000) / 1e6
    lon = 2.6779094 + 4.728982 * y + 0.791484 * y * x + 0.1306 * y * x * x - 0.0436 * y ** 3
    lat = 16.9023892 + 3.238272 * x - 0.270978 * y * y - 0.002528 * x * x - 0.0447 * y * y * x - 0.0140 * x ** 3
    return round(lon * 100 / 36, 6), round(lat * 100 / 36, 6)

ASPECTS = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]  # SLF / CAAML Codes

def fetch_heights(cache, points):
    todo = [p for p in points if f"{p[0]},{p[1]}" not in cache]
    print(len(points), "Höhenpunkte,", len(todo), "neu", file=sys.stderr)

    def h(p):
        # Bei Verbindungsfehlern bis zu fünf Versuche mit Pause
        for attempt in range(5):
            try:
                return p, float(get(f"{API}/height?easting={p[0]}&northing={p[1]}&sr=2056")["height"])
            except Exception:
                if attempt == 4:
                    raise
                time.sleep(2 * (attempt + 1))
    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    with ThreadPoolExecutor(6) as ex:
        for i, (p, v) in enumerate(ex.map(h, todo)):
            cache[f"{p[0]},{p[1]}"] = v
            if i % 1000 == 0:
                print(" ", i, file=sys.stderr)
                json.dump(cache, open(CACHE, "w"))  # Zwischenstand sichern
    json.dump(cache, open(CACHE, "w"))


def load_regions():
    """SLF Warnregionen als {regionID: {name, polys}} (WGS84)."""
    regions = {}
    for ft in get(REGIONS_URL)["features"]:
        g = ft["geometry"]
        polys = [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]
        for r in ft["properties"]["regions"]:
            regions.setdefault(r["regionID"], {"name": r["name"], "polys": []})["polys"].extend(polys)
    return regions

def region_at(regions, lon, lat):
    def inside(poly):
        c = False
        for ring in poly:
            for (x1, y1), (x2, y2) in zip(ring, ring[1:]):
                if (y1 > lat) != (y2 > lat) and lon < (x2 - x1) * (lat - y1) / (y2 - y1) + x1:
                    c = not c
        return c
    for rid, r in regions.items():
        if any(inside(p) for p in r["polys"]):
            return rid
    return None

def main():
    feats, seen = [], set()
    for area in AREAS:
        e0, n0, e1, n1 = area["query"]
        q = (f"{API}/api/MapServer/identify?geometryType=esriGeometryEnvelope&geometry={e0},{n0},{e1},{n1}"
             f"&imageDisplay=1000,1000,96&mapExtent={e0},{n0},{e1},{n1}&tolerance=0"
             f"&layers=all:ch.swisstopo-karto.skitouren&sr=2056&geometryFormat=geojson&returnGeometry=true&lang=de")
        keep = area["keep"]
        for f in get(q)["results"]:
            if not f["properties"].get("target_name") or f["id"] in seen:
                continue
            g = f["geometry"]
            lines = g["coordinates"] if g["type"] == "MultiLineString" else [g["coordinates"]]
            if area.get("match") and not re.search(area["match"], f["properties"].get("name_de") or ""):
                continue
            if keep is None or all(keep[0] <= c[0] <= keep[2] and keep[1] <= c[1] <= keep[3] for l in lines for c in l):
                seen.add(f["id"])
                feats.append((area["name"], f))
    print(len(feats), "benannte Touren", file=sys.stderr)
    regions = load_regions()

    tours = []
    for area, f in feats:
        g = f["geometry"]
        lines = g["coordinates"] if g["type"] == "MultiLineString" else [g["coordinates"]]
        parts = []
        for line in lines:
            pts, acc = [], 0.0
            for a, b in zip(line, line[1:]):
                seg = math.dist(a[:2], b[:2])
                t = (SAMPLE - acc) if pts else 0.0
                while t <= seg:
                    pts.append((a[0] + (b[0] - a[0]) * t / seg, a[1] + (b[1] - a[1]) * t / seg) if seg else tuple(a[:2]))
                    t += SAMPLE
                acc = (acc + seg) % SAMPLE if pts else 0.0
            pts.append(tuple(line[-1][:2]))
            parts.append([(round(x, 1), round(y, 1)) for x, y in pts])
        tours.append((area, f, parts))

    need = set()
    for _, _, parts in tours:
        for part in parts:
            for x, y in part:
                for dx, dy in ((0, 0), (D, 0), (-D, 0), (0, D), (0, -D)):
                    need.add((round(x + dx, 1), round(y + dy, 1)))
    cache = json.load(open(CACHE)) if os.path.exists(CACHE) else {}
    fetch_heights(cache, need)
    H = lambda x, y: cache[f"{round(x, 1)},{round(y, 1)}"]

    def slope_aspect(x, y):
        dzdx = (H(x + D, y) - H(x - D, y)) / (2 * D)
        dzdy = (H(x, y + D) - H(x, y - D)) / (2 * D)
        slope = math.degrees(math.atan(math.hypot(dzdx, dzdy)))
        az = (math.degrees(math.atan2(-dzdx, -dzdy)) + 360) % 360
        return slope, az

    # Seitliche Messpunkte für steile Stellen
    lateral = {}
    need2 = set()
    for _, _, parts in tours:
        for part in parts:
            for i, (x, y) in enumerate(part):
                if slope_aspect(x, y)[0] < LATERAL_FROM:
                    continue
                a, b = part[max(0, i - 1)], part[min(len(part) - 1, i + 1)]
                dx, dy = b[0] - a[0], b[1] - a[1]
                norm = math.hypot(dx, dy) or 1
                px, py = -dy / norm * LATERAL, dx / norm * LATERAL
                pts = [(round(x + px, 1), round(y + py, 1)), (round(x - px, 1), round(y - py, 1))]
                lateral[(x, y)] = pts
                for qx, qy in pts:
                    for ox, oy in ((D, 0), (-D, 0), (0, D), (0, -D)):
                        need2.add((round(qx + ox, 1), round(qy + oy, 1)))
    fetch_heights(cache, need2)

    out = []
    for area, f, parts in tours:
        p = f["properties"]
        samples = []
        for part in parts:
            seg = []
            for x, y in part:
                # Exposition = Richtung, in die der Hang abfällt (Azimut, Norden = 0)
                route_slope, az = slope_aspect(x, y)
                slope = route_slope
                if (x, y) in lateral:
                    # Nur korrigieren, wenn die Linie steiler ist als beide Seiten (Linie schneidet eine Kante).
                    # Auf Graten (Seiten steiler) und in gleichmässig steilen Hängen bleibt der Wert der Linie.
                    slope = min(route_slope, sorted([route_slope] + [slope_aspect(qx, qy)[0] for qx, qy in lateral[(x, y)]])[1])
                lon, lat = lv95_to_wgs84(x, y)
                seg.append({"lon": lon, "lat": lat, "e": x, "n": y, "h": round(H(x, y)), "slope": round(slope, 1),
                            "slopeLine": round(route_slope, 1),
                            "aspect": ASPECTS[int((az + 22.5) // 45) % 8] if slope >= 5 else None})
            samples.append(seg)
        votes = {}
        for seg in samples:
            for smp in seg:
                rid = region_at(regions, smp["lon"], smp["lat"])
                if rid:
                    votes[rid] = votes.get(rid, 0) + 1
        region = max(votes, key=votes.get) if votes else None
        out.append({
            "id": f["id"].strip("{}"), "area": area, "regionID": region, "regionName": regions.get(region, {}).get("name"),
            "summit": p["target_name"], "summitAltitude": p["target_altitude"],
            "name": p.get("name_de") or p.get("name"), "difficulty": p.get("difficulty_de"),
            "ascentTime": p.get("ascent_time_label"), "ascent": int(p["ascent_altitude"]) if p.get("ascent_altitude") else None,
            "descent": int(p["descent_altitude"]) if p.get("descent_altitude") else None,
            "sacUrl": p.get("url_sac_de"), "parts": samples,
        })
    out.sort(key=lambda t: (t["area"], t["summit"], t["name"]))
    meta = {"source": "Skitourenrouten und Höhenmodell: ©swisstopo (OGD); Warnregionen: SLF (CC BY 4.0); Tourenbeschreibung: SAC Tourenportal",
            "areas": [a["name"] for a in AREAS],
            "sampleSpacingM": SAMPLE, "slopeBaselineM": 2 * D, "lateralOffsetM": LATERAL, "lateralFromDeg": LATERAL_FROM}
    json.dump({"meta": meta, "tours": out}, open(OUT, "w"), ensure_ascii=False, separators=(",", ":"))
    print("geschrieben:", OUT, file=sys.stderr)

if __name__ == "__main__":
    main()
