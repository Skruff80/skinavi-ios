#!/usr/bin/env python3
"""Baut data/tours-stoos.json aus swisstopo Daten (OGD, Quelle: swisstopo).

1. Skitourenrouten der Ebene ch.swisstopo-karto.skitouren im Gebiet Stoos / Fronalpstock
2. Alle ~SAMPLE m eine Stichprobe entlang der Route
3. Hangneigung und Exposition aus Höhenwerten im Abstand +-D m (Höhendienst api3.geo.admin.ch)

Aufruf: python3 tools/build_tour_data.py  (Cache in tools/.cache/heights.json)
"""
import json, math, os, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor

BBOX = (2686000, 1199000, 2697000, 1207000)  # LV95, Stoos, Fronalpstock, Riemenstalden, Muotathal
SAMPLE, D = 60.0, 20.0
API = "https://api3.geo.admin.ch/rest/services"
HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, ".cache", "heights.json")
OUT = os.path.join(HERE, "..", "data", "tours-stoos.json")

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

def main():
    e0, n0, e1, n1 = BBOX
    q = (f"{API}/api/MapServer/identify?geometryType=esriGeometryEnvelope&geometry={e0},{n0},{e1},{n1}"
         f"&imageDisplay=1000,1000,96&mapExtent={e0},{n0},{e1},{n1}&tolerance=0"
         f"&layers=all:ch.swisstopo-karto.skitouren&sr=2056&geometryFormat=geojson&returnGeometry=true&lang=de")
    feats = [f for f in get(q)["results"] if f["properties"].get("target_name")]
    print(len(feats), "benannte Touren", file=sys.stderr)

    tours = []
    for f in feats:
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
        tours.append((f, parts))

    need = set()
    for _, parts in tours:
        for part in parts:
            for x, y in part:
                for dx, dy in ((0, 0), (D, 0), (-D, 0), (0, D), (0, -D)):
                    need.add((round(x + dx, 1), round(y + dy, 1)))
    cache = json.load(open(CACHE)) if os.path.exists(CACHE) else {}
    todo = [p for p in need if f"{p[0]},{p[1]}" not in cache]
    print(len(need), "Höhenpunkte,", len(todo), "neu", file=sys.stderr)

    def h(p):
        return p, float(get(f"{API}/height?easting={p[0]}&northing={p[1]}&sr=2056")["height"])
    with ThreadPoolExecutor(6) as ex:
        for i, (p, v) in enumerate(ex.map(h, todo)):
            cache[f"{p[0]},{p[1]}"] = v
            if i % 500 == 0:
                print(" ", i, file=sys.stderr)
    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    json.dump(cache, open(CACHE, "w"))
    H = lambda x, y: cache[f"{round(x, 1)},{round(y, 1)}"]

    out = []
    for f, parts in tours:
        p = f["properties"]
        samples = []
        for part in parts:
            seg = []
            for x, y in part:
                dzdx = (H(x + D, y) - H(x - D, y)) / (2 * D)
                dzdy = (H(x, y + D) - H(x, y - D)) / (2 * D)
                slope = math.degrees(math.atan(math.hypot(dzdx, dzdy)))
                # Exposition = Richtung, in die der Hang abfällt (Azimut, Norden = 0)
                az = (math.degrees(math.atan2(-dzdx, -dzdy)) + 360) % 360
                lon, lat = lv95_to_wgs84(x, y)
                seg.append({"lon": lon, "lat": lat, "e": x, "n": y, "h": round(H(x, y)), "slope": round(slope, 1),
                            "aspect": ASPECTS[int((az + 22.5) // 45) % 8] if slope >= 5 else None})
            samples.append(seg)
        out.append({
            "id": f["id"].strip("{}"), "summit": p["target_name"], "summitAltitude": p["target_altitude"],
            "name": p.get("name_de") or p.get("name"), "difficulty": p.get("difficulty_de"),
            "ascentTime": p.get("ascent_time_label"), "ascent": int(p["ascent_altitude"]) if p.get("ascent_altitude") else None,
            "descent": int(p["descent_altitude"]) if p.get("descent_altitude") else None,
            "sacUrl": p.get("url_sac_de"), "parts": samples,
        })
    out.sort(key=lambda t: (t["summit"], t["name"]))
    meta = {"source": "Skitourenrouten und Höhenmodell: ©swisstopo (OGD); Tourenbeschreibung: SAC Tourenportal",
            "sampleSpacingM": SAMPLE, "slopeBaselineM": 2 * D, "bboxLV95": BBOX}
    json.dump({"meta": meta, "tours": out}, open(OUT, "w"), ensure_ascii=False, separators=(",", ":"))
    print("geschrieben:", OUT, file=sys.stderr)

if __name__ == "__main__":
    main()
