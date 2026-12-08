// node --test web/test   (gleiche Fixtures wie SkiNaviCore)
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as C from '../js/core.js';

const fx = (n) => JSON.parse(readFileSync(new URL(`../../SkiNaviCore/Tests/SkiNaviCoreTests/Fixtures/${n}`, import.meta.url)));
const now = new Date(1_796_731_000_000);
const calm = { gust: 20, snow72: 0, visibility: 20000, freezing: 1000 };

const tour = (slopes, aspect = 'NE', h = 2300) => C.prepareTour({
  id: 't', summit: 'Test', summitAltitude: h, name: 'Test',
  parts: [slopes.map((s, i) => ({ lon: 8.6, lat: 47 + i * 0.0005, e: 2691000, n: 1203000 + i * 60, h, slope: s, aspect }))],
});
const bulletin = (level, aspects = ['N', 'NE', 'E'], above = 2000, sub = null) => ({
  regionID: 'CH-1', regionName: 'Test', validFrom: new Date(now - 3600e3), validUntil: new Date(+now + 3600e3),
  ratings: [{ level, subdivision: sub, lower: null, upper: null }],
  problems: [{ type: 'wind_slab', aspects: new Set(aspects), lower: above, upper: null, comment: '' }],
});

test('parst das Bulletin Stoos', () => {
  const b = C.bulletinFor(fx('bulletin-stoos.json'), 'CH-2133');
  assert.equal(b.regionName, 'Stoos');
  assert.equal(C.maxRating(b).level, 1);
  assert.deepEqual([...C.coreAspects(b)].sort(), ['E', 'N', 'NE', 'NW', 'W']);
  assert.equal(C.coreLower(b), 1600);
  assert.ok(C.inCoreZone(b, 'NE', 1900));
  assert.ok(!C.inCoreZone(b, 'S', 1900));
  assert.ok(!C.inCoreZone(b, 'N', 1500));
});

test('Unterstufe und Höhenbänder', () => {
  const doc = { bulletins: [{ validTime: { startTime: '2026-12-07T16:00:00Z', endTime: '2026-12-08T16:00:00Z' },
    regions: [{ regionID: 'X', name: 'X' }],
    dangerRatings: [{ mainValue: 'considerable', elevation: { lowerBound: '2000' }, customData: { CH: { subdivision: 'plus' } } },
      { mainValue: 'moderate', elevation: { upperBound: '2000' } }],
    avalancheProblems: [{ problemType: 'wind_slab', aspects: ['N'], elevation: { lowerBound: 'treeline' } }] }] };
  const b = C.parseCAAML(doc)[0];
  assert.equal(C.ratingAt(b, 2400).level, 3);
  assert.equal(C.ratingAt(b, 2400).subdivision, 'plus');
  assert.equal(C.ratingAt(b, 1500).level, 2);
  assert.equal(b.problems[0].lower, null);
});

test('Neigungsgrenzen', () => {
  assert.equal(C.slopeLimit(1, true, null), 40);
  assert.equal(C.slopeLimit(2, true, null), 35);
  assert.equal(C.slopeLimit(3, false, null), 35);
  assert.equal(C.slopeLimit(3, true, 'plus'), 28);
  assert.equal(C.slopeLimit(5, false, null), 0);
});

test('steiler Hang in der Kernzone bei Stufe 2 ist rot', () => {
  const a = C.assess(tour([25, 36, 37, 36, 25]), bulletin(2), calm, now);
  assert.equal(a.verdict, C.AVOID);
  assert.match(a.reasons[0].text, /Kernzone/);
});

test('gleicher Hang ausserhalb der Kernzone ist gelb', () => {
  assert.equal(C.assess(tour([25, 38, 38, 38, 25], 'S'), bulletin(2), calm, now).verdict, C.CAUTION);
});

test('flache Tour ist grün', () => {
  assert.equal(C.assess(tour([15, 20, 22, 18]), bulletin(3), calm, now).verdict, C.GOOD);
});

test('einzelner Ausreisser wird geglättet', () => {
  assert.equal(C.assess(tour([20, 22, 60, 21, 20]), bulletin(2), calm, now).verdict, C.GOOD);
});

test('Sturm macht hohe Tour rot', () => {
  assert.equal(C.assess(tour([15, 20]), bulletin(1), { ...calm, gust: 90 }, now).verdict, C.AVOID);
});

test('warmer Südhang ist gelb', () => {
  const a = C.assess(tour([30, 31, 30], 'S'), bulletin(1), { gust: 10, snow72: 0, visibility: 30000, freezing: 3200 }, now);
  assert.equal(a.verdict, C.CAUTION);
  assert.ok(a.reasons.some((r) => r.text.includes('Nullgradgrenze')));
  assert.ok(a.reasons.some((r) => r.text.startsWith('Nassschnee möglich')));
});

test('abgelaufenes Bulletin warnt', () => {
  assert.equal(C.assess(tour([15]), bulletin(1), calm, new Date(+now + 86400e3)).verdict, C.CAUTION);
});

test('echte Stoos Touren mit echtem Bulletin', () => {
  const cat = fx('tours-stoos.json');
  const b = C.bulletinFor(fx('bulletin-stoos.json'), 'CH-2133');
  const at = new Date(+b.validFrom + 3600e3);
  assert.equal(cat.tours.length, 11);
  const huser = C.prepareTour(cat.tours.find((t) => t.summit === 'Huser Stock'));
  assert.equal(C.assess(huser, b, calm, at).verdict, C.GOOD);
  for (const t of cat.tours.map(C.prepareTour)) assert.equal(C.assess(t, b, calm, at).samples.length, t.samples.length);
});

test('Open Meteo Fenster', () => {
  const json = { hourly: {
    time: ['2026-12-07T05:00', '2026-12-07T17:00', '2026-12-08T06:00', '2026-12-08T09:00', '2026-12-08T12:00', '2026-12-08T19:00'],
    wind_gusts_10m: [10, 80, 30, 55, 40, 99], snowfall: [5, 7, 0, 1, 0, 20], visibility: [24000, 1000, 20000, 800, 15000, 100],
    freezing_level_height: [1500, 1400, 1800, 2100, 2600, 900] } };
  const w = C.condenseWeather(json, new Date('2026-12-08T06:00:00Z'), new Date('2026-12-08T13:00:00Z'));
  assert.deepEqual({ gust: w.gust, snow72: w.snow72, visibility: w.visibility, freezing: w.freezing }, { gust: 55, snow72: 12, visibility: 800, freezing: 2600 });
  assert.equal(w.hours.length, 3);
});

test('Position auf der Route und Warnung voraus', () => {
  const t = C.prepareTour(fx('tours-stoos.json').tours[0]);
  const s = t.samples[10];
  const p = C.locate(s.lat, s.lon, t);
  assert.equal(p.index, 10);
  assert.ok(!p.offRoute);
  assert.ok(C.locate(s.lat, s.lon + 0.2, t).offRoute);
  const a = { samples: t.samples.map((_, i) => ({ index: i, verdict: i === 12 ? C.AVOID : C.GOOD, slope: 38 })) };
  const w = C.upcomingWarning(10, t, a);
  assert.equal(w.sample.index, 12);
  assert.ok(w.distance > 80 && w.distance <= 150);
});

test('Tourendaten: jede Tour hat Gebiet und SLF Region', () => {
  const cat = JSON.parse(readFileSync(new URL('../../data/tours.json', import.meta.url)));
  assert.ok(cat.tours.length >= 26);
  assert.deepEqual(cat.meta.areas, ['Stoos und Fronalpstock', 'Mythen', 'Muotathal']);
  for (const t of cat.tours) {
    assert.ok(cat.meta.areas.includes(t.area), t.summit);
    assert.match(t.regionID, /^CH-\d{4}$/, t.summit);
    assert.ok(C.prepareTour(t).samples.length > 5);
  }
});

test('Tourenfenster heute und morgen', () => {
  const morning = new Date(2026, 11, 8, 9, 0);
  assert.equal(C.tourWindow(morning).start.getDate(), 8);
  assert.equal(C.tourWindow(morning, 1).start.getDate(), 9);
  assert.equal(C.tourWindow(new Date(2026, 11, 8, 15, 0)).dayOffset, 1);
});

test('Startzeit gegen Nassschnee', () => {
  const t = C.prepareTour({ id: 's', summit: 'S', summitAltitude: 1900, name: 'S', ascentTime: '02:00 h',
    parts: [[1500, 1650, 1800, 1900].map((h, i) => ({ lon: 8.6, lat: 47 + i * 0.0005, e: 0, n: i * 60, h, slope: h === 1800 ? 31 : 20, aspect: 'S' }))] });
  const hours = [5, 6, 7, 8, 9, 10, 11].map((utc, i) => ({ t: Date.UTC(2026, 11, 8, utc), z: 1400 + i * 100 }));
  const a = C.startAdvice(t, { freezingHours: hours });
  assert.equal(a.height, 1800);
  assert.equal(a.deadline.getTime(), Date.UTC(2026, 11, 8, 9)); // 10:00 Ortszeit
  assert.match(a.text, /Start spätestens 07:30/);
  assert.equal(a.verdict, C.GOOD);
  const early = C.startAdvice(t, { freezingHours: hours.map((x) => ({ ...x, z: 2500 })) });
  assert.equal(early.verdict, C.CAUTION);
  assert.equal(early.latestStart, null);
  assert.equal(C.startAdvice({ ...t, samples: t.samples.map((s) => ({ ...s, aspect: 'N' })) }, { freezingHours: hours }), null);
  const json = { hourly: { time: ['2026-12-08T04:00', '2026-12-08T06:00', '2026-12-08T12:00'], wind_gusts_10m: [1, 1, 1], snowfall: [0, 0, 0], visibility: [9e3, 9e3, 9e3], freezing_level_height: [1000, 1200, 2000] } };
  const w = C.condenseWeather(json, new Date('2026-12-08T06:00:00Z'), new Date('2026-12-08T13:00:00Z'));
  assert.deepEqual(w.freezingHours.map((x) => x.z), [1000, 1200, 2000]);
});

test('WGS84 nach LV95 passt zu den Tourendaten', () => {
  const s = fx('tours-stoos.json').tours[0].parts[0][5];
  const c = C.wgs84ToLV95(s.lat, s.lon);
  assert.ok(Math.abs(c.e - s.e) < 3 && Math.abs(c.n - s.n) < 3, `${c.e} ${c.n} gegen ${s.e} ${s.n}`);
});

test('Kacheln für ein Gebiet', () => {
  const t = C.tilesFor({ west: 8.6, east: 8.7, north: 47.05, south: 46.95 }, 12, 13);
  assert.ok(t.length > 4 && t.length < 40);
  assert.ok(t.every((k) => k.z === 12 || k.z === 13));
});

test('SAC Erwartung', () => {
  assert.equal(C.sacMaxSlope('WS-'), 35);
  assert.equal(C.sacMaxSlope('ZS+'), 40);
  assert.equal(C.sacMaxSlope('S-'), 45);
  assert.equal(C.sacMaxSlope('SS'), 50);
  assert.equal(C.sacMaxSlope(null), null);
});

test('Stufe 1: extremes Steilgelände ist gelb', () => {
  const t = { ...tour([20, 45, 46, 45, 20], 'N', 2300), difficulty: 'S' };
  const a = C.assess(t, bulletin(1), calm, now);
  assert.equal(a.verdict, C.CAUTION);
  assert.ok(a.reasons.some((r) => r.text.startsWith('Extremes Steilgelände')));
});

test('unplausibel steil für die SAC Schwierigkeit ist gelb mit Prüfhinweis', () => {
  const t = { ...tour([20, 51, 51, 51, 20], 'N', 2300), difficulty: 'WS-' };
  const a = C.assess(t, bulletin(2), calm, now);
  assert.equal(a.verdict, C.CAUTION);
  assert.ok(a.reasons.some((r) => r.text.includes('unüblich steil')));
});

test('plausibel steil bei Stufe 2 in der Kernzone bleibt rot', () => {
  const t = { ...tour([20, 38, 38, 38, 20], 'N', 2300), difficulty: 'ZS' };
  assert.equal(C.assess(t, bulletin(2), calm, now).verdict, C.AVOID);
});

test('Neu laden nach 30 Minuten und nach Ausgabezeiten', () => {
  const at = (d, h, m = 0) => new Date(2026, 11, d, h, m);
  assert.equal(C.needsRefresh(null, at(8, 10)), true);
  assert.equal(C.needsRefresh(at(8, 10), at(8, 10, 20)), false);
  assert.equal(C.needsRefresh(at(8, 10), at(8, 10, 45)), true);
  assert.equal(C.needsRefresh(at(8, 16, 50), at(8, 17, 5)), true, 'neues Bulletin um 17 Uhr');
  assert.equal(C.needsRefresh(at(8, 17, 2), at(8, 17, 20)), false);
  assert.equal(C.latestIssue(at(9, 7)).getTime(), at(8, 17).getTime());
  assert.equal(C.latestIssue(at(9, 9)).getTime(), at(9, 8).getTime());
});

test('Hinweis zur Aktualität', () => {
  const b = { validUntil: new Date(2026, 11, 9, 17) };
  assert.equal(C.staleness(b, new Date(2026, 11, 9, 10), new Date(2026, 11, 9, 10, 10)), null);
  assert.match(C.staleness(b, new Date(2026, 11, 9, 10), new Date(2026, 11, 9, 18)), /abgelaufen/);
  assert.match(C.staleness(null, new Date(2026, 11, 9, 6), new Date(2026, 11, 9, 10)), /vor 4 Stunden/);
});

test('Temperatur und Windrichtung', () => {
  const json = { hourly: { time: ['2026-12-08T06:00', '2026-12-08T09:00', '2026-12-08T12:00'],
    wind_gusts_10m: [20, 60, 30], wind_direction_10m: [200, 315, 90], snowfall: [0, 0, 0], visibility: [9e3, 9e3, 9e3],
    freezing_level_height: [1000, 1200, 1500], temperature_2m: [-6, -3, -1] } };
  const w = C.condenseWeather(json, new Date('2026-12-08T06:00:00Z'), new Date('2026-12-08T13:00:00Z'));
  assert.equal(w.tempMin, -6);
  assert.equal(w.tempMax, -1);
  assert.equal(w.windFrom, 315);
  assert.equal(C.compass(315), 'NW');
  assert.deepEqual([...C.leeAspects(315)].sort(), ['E', 'S', 'SE']);
});

test('Wetterrisiko: Triebschnee in Leehänge der Tour', () => {
  const t = tour([20, 34, 35, 34, 20], 'SE', 2300);
  const windy = { gust: 50, snow72: 10, visibility: 20000, freezing: 1000, windFrom: 315 };
  const r = C.weatherRisk(t, windy);
  assert.equal(r.verdict, C.CAUTION);
  assert.ok(r.reasons.some((x) => x.text.startsWith('Wind aus NW')));
  // gleicher Wind, aber Hänge im Luv: kein Triebschnee Hinweis
  const luv = C.weatherRisk(tour([20, 34, 35, 34, 20], 'NW', 2300), windy);
  assert.ok(!luv.reasons.some((x) => x.text.startsWith('Wind aus')));
  // ruhiges Wetter
  const calmRisk = C.weatherRisk(tour([20, 22]), calm);
  assert.equal(calmRisk.verdict, C.GOOD);
  assert.equal(calmRisk.summary, 'Wetter unkritisch für diese Tour.');
  // assess übernimmt den Triebschnee Hinweis
  assert.ok(C.assess(t, bulletin(1), windy, now).reasons.some((x) => x.text.startsWith('Wind aus NW')));
});

test('Jeder Grund hat eine Kurzform, Abschnitte haben ihre Lage', () => {
  const a = C.assess(tour([25, 36, 37, 36, 25]), bulletin(2), { ...calm, gust: 50 }, now);
  assert.ok(a.reasons.every((r) => typeof r.short === 'string' && r.short.length > 3), JSON.stringify(a.reasons));
  assert.match(C.mainReason(a), /^Kritischer Hang 36° NO auf 2300 m, Kernzone$/);
  const stretch = a.reasons.find((r) => r.from != null);
  assert.equal(stretch.from, 1);
  assert.equal(stretch.to, 3);
  assert.equal(C.mainReason(C.assess(tour([15, 20]), bulletin(1), calm, now)), 'Keine kritischen Stellen');
  // abgelaufenes Bulletin verdeckt den Grund am Hang nicht
  const late = C.assess(tour([25, 38, 38, 38, 25], 'S'), bulletin(2), calm, new Date(+now + 86400e3));
  assert.match(C.mainReason(late), /^Steiler Hang nahe der Grenze/);
});
