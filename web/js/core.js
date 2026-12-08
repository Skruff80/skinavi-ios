// SkiNavi Bewertungslogik für die Web App.
// Fachlich identisch mit SkiNaviCore (Swift). Änderungen am Modell in beiden Umsetzungen
// und in docs/anforderungen.md nachführen.

export const ASPECTS = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
export const ASPECT_DE = { N: 'N', NE: 'NO', E: 'O', SE: 'SO', S: 'S', SW: 'SW', W: 'W', NW: 'NW' };
export const ASPECT_SPOKEN = { N: 'Nord', NE: 'Nordost', E: 'Ost', SE: 'Südost', S: 'Süd', SW: 'Südwest', W: 'West', NW: 'Nordwest' };
const SUNNY = new Set(['E', 'SE', 'S', 'SW', 'W']);

export const LEVEL = { low: 1, moderate: 2, considerable: 3, high: 4, very_high: 5 };
export const LEVEL_DE = ['', 'gering', 'mässig', 'erheblich', 'gross', 'sehr gross'];
export const LEVEL_COLOR = ['#999', '#ccff66', '#ffff00', '#ff9900', '#ff0000', '#a00000'];
export const SUB_DE = { minus: 'unterer Bereich', neutral: 'mittlerer Bereich', plus: 'oberer Bereich' };
export const PROBLEM_DE = {
  new_snow: 'Neuschnee', wind_slab: 'Triebschnee', persistent_weak_layers: 'Altschnee', wet_snow: 'Nassschnee',
  gliding_snow: 'Gleitschnee', favourable_situation: 'Günstige Situation', no_distinct_avalanche_problem: 'Kein ausgeprägtes Lawinenproblem',
};
export const GOOD = 0, CAUTION = 1, AVOID = 2;
export const VERDICT_DE = ['Gut', 'Mit Vorsicht', 'Abraten'];
export const VERDICT_ADVICE = [
  'Nach aktueller Datenlage gut machbar.',
  'Machbar mit sorgfältiger Beurteilung vor Ort und angepasster Spur.',
  'Nach aktueller Datenlage nicht empfohlen. Alternative wählen.',
];

export const BULLETIN_URL = 'https://aws.slf.ch/api/bulletin/caaml/de/json';

// ---------- Lawinenbulletin (SLF CAAML v6 JSON, Lizenz CC BY 4.0) ----------

const num = (s) => (s != null && /^\d+$/.test(String(s)) ? Number(s) : null);

export function parseCAAML(doc) {
  const out = [];
  for (const b of doc.bulletins || []) {
    const ratings = (b.dangerRatings || [])
      .filter((r) => LEVEL[r.mainValue])
      .map((r) => ({
        level: LEVEL[r.mainValue],
        subdivision: r.customData?.CH?.subdivision ?? null,
        lower: num(r.elevation?.lowerBound),
        upper: num(r.elevation?.upperBound),
      }));
    if (!ratings.length) continue;
    const problems = (b.avalancheProblems || []).map((p) => ({
      type: p.problemType,
      aspects: new Set((p.aspects || []).filter((a) => ASPECTS.includes(a))),
      lower: num(p.elevation?.lowerBound),
      upper: num(p.elevation?.upperBound),
      comment: p.comment || '',
    }));
    for (const r of b.regions || []) {
      out.push({
        regionID: r.regionID, regionName: r.name,
        validFrom: new Date(b.validTime.startTime), validUntil: new Date(b.validTime.endTime),
        ratings, problems,
        snowpack: b.snowpackStructure?.comment || '', tendency: (b.tendency || []).map((t) => t.comment).filter(Boolean).join(' '),
      });
    }
  }
  return out;
}

export const bulletinFor = (doc, regionID) => parseCAAML(doc).find((b) => b.regionID === regionID) || null;

export const maxRating = (b) => b.ratings.reduce((m, r) => (r.level > m.level ? r : m), b.ratings[0]);

const inBand = (x, h) => !((x.lower != null && h < x.lower) || (x.upper != null && h > x.upper));

export function ratingAt(b, h) {
  const m = b.ratings.filter((r) => inBand(r, h));
  return m.length ? m.reduce((a, r) => (r.level > a.level ? r : a)) : maxRating(b);
}

export const inCoreZone = (b, aspect, h) => !!aspect && b.problems.some((p) => p.aspects.has(aspect) && inBand(p, h));
export const coreAspects = (b) => new Set(b.problems.flatMap((p) => [...p.aspects]));
export function coreLower(b) {
  const v = b.problems.map((p) => p.lower).filter((x) => x != null);
  return v.length ? Math.min(...v) : null;
}
export const isValid = (b, d) => d >= b.validFrom && d <= b.validUntil;

// ---------- Wetter (Open Meteo, Lizenz CC BY 4.0) ----------

export function openMeteoURL(lat, lon, elevation) {
  const q = new URLSearchParams({
    latitude: lat.toFixed(4), longitude: lon.toFixed(4),
    hourly: 'wind_gusts_10m,wind_direction_10m,snowfall,visibility,freezing_level_height,temperature_2m',
    past_days: '3', forecast_days: '2', timezone: 'GMT',
  });
  if (elevation != null) q.set('elevation', String(elevation));
  return `https://api.open-meteo.com/v1/forecast?${q}`;
}

/** Verdichtet Stundenwerte (Zeiten in GMT) auf das Tourenfenster [start, end]. */
export function condenseWeather(json, start, end) {
  const h = json.hourly;
  const snowStart = start.getTime() - 72 * 3600e3;
  let gust = 0, snow = 0, vis = Infinity, freeze = 0, any = false;
  let tMin = Infinity, tMax = -Infinity, windFrom = null;
  const freezingHours = [];
  const hours = [];
  h.time.forEach((t, i) => {
    const ms = Date.parse(t.length === 16 ? `${t}:00Z` : t);
    if (Number.isNaN(ms)) return;
    if (ms >= snowStart && ms < start.getTime() && h.snowfall?.[i] != null) snow += h.snowfall[i];
    if (ms >= start.getTime() - 2 * 3600e3 && ms <= end.getTime() + 4 * 3600e3 && h.freezing_level_height?.[i] != null) {
      freezingHours.push({ t: ms, z: h.freezing_level_height[i] });
    }
    if (ms < start.getTime() || ms > end.getTime()) return;
    any = true;
    hours.push({ t: ms, gust: h.wind_gusts_10m?.[i] ?? null, dir: h.wind_direction_10m?.[i] ?? null, snow: h.snowfall?.[i] ?? null,
      z: h.freezing_level_height?.[i] ?? null, temp: h.temperature_2m?.[i] ?? null, vis: h.visibility?.[i] ?? null });
    if (h.wind_gusts_10m?.[i] != null && h.wind_gusts_10m[i] >= gust) {
      gust = h.wind_gusts_10m[i];
      if (h.wind_direction_10m?.[i] != null) windFrom = h.wind_direction_10m[i]; // Richtung bei der stärksten Böe
    }
    if (h.temperature_2m?.[i] != null) { tMin = Math.min(tMin, h.temperature_2m[i]); tMax = Math.max(tMax, h.temperature_2m[i]); }
    if (h.visibility?.[i] != null) vis = Math.min(vis, h.visibility[i]);
    if (h.freezing_level_height?.[i] != null) freeze = Math.max(freeze, h.freezing_level_height[i]);
  });
  if (!any) throw new Error('Keine Wetterdaten im Tourenfenster');
  return {
    gust, snow72: Math.round(snow * 10) / 10, visibility: Number.isFinite(vis) ? vis : 50000, freezing: freeze, freezingHours,
    tempMin: Number.isFinite(tMin) ? tMin : null, tempMax: Number.isFinite(tMax) ? tMax : null, windFrom, hours,
  };
}

/** Windrichtung in Grad (woher) als Himmelsrichtung. */
export const compass = (deg) => ASPECTS[Math.round((((deg % 360) + 360) % 360) / 45) % 8];

/** Hänge, in die Wind aus `deg` Schnee verfrachtet: die Gegenrichtung und ihre Nachbarn (Lee). */
export function leeAspects(deg) {
  const i = ASPECTS.indexOf(compass(deg));
  return new Set([ASPECTS[(i + 3) % 8], ASPECTS[(i + 4) % 8], ASPECTS[(i + 5) % 8]]);
}

/** Neigung jeder Stichprobe, über drei Nachbarn geglättet, in Reihenfolge von tour.samples. */
export function smoothedSlopes(tour) {
  return tour.parts.flatMap((part) => medianSmoothed(part.map((s) => s.slope)));
}

/**
 * Wetterbedingte Gründe für eine Tour. Wird von assess verwendet und für die Wetterkacheln pro Tag.
 * slopes: geglättete Neigung pro Stichprobe (smoothedSlopes).
 */
export function weatherReasons(tour, slopes, weather) {
  const reasons = [];
  const high = tour.highest >= 2000;
  if (weather.gust >= 70) reasons.push({ verdict: high ? AVOID : CAUTION, short: `Sturmböen bis ${Math.round(weather.gust)} km/h`, text: `Sturmböen bis ${Math.round(weather.gust)} km/h: Grat und Gipfel gefährlich, Triebschnee wird laufend aufgebaut.` });
  else if (weather.gust >= 45) reasons.push({ verdict: CAUTION, short: `Starke Böen bis ${Math.round(weather.gust)} km/h`, text: `Starke Böen bis ${Math.round(weather.gust)} km/h am Grat.` });
  if (weather.snow72 >= 50) reasons.push({ verdict: AVOID, short: `${Math.round(weather.snow72)} cm Neuschnee`, text: `${Math.round(weather.snow72)} cm Neuschnee in 72 h: Hänge über 30° meiden.` });
  else if (weather.snow72 >= 20) reasons.push({ verdict: CAUTION, short: `${Math.round(weather.snow72)} cm Neuschnee`, text: `${Math.round(weather.snow72)} cm Neuschnee in 72 h: frische Triebschneeansammlungen beachten.` });
  // Triebschnee: Wind mit lockerem Schnee verfrachtet in Leehänge
  if (weather.windFrom != null && weather.gust >= 40 && weather.snow72 >= 5) {
    const lee = leeAspects(weather.windFrom);
    if (tour.samples.some((s, i) => slopes[i] >= 30 && lee.has(s.aspect))) {
      const names = ASPECTS.filter((a) => lee.has(a)).map((a) => ASPECT_DE[a]).join(', ');
      reasons.push({ verdict: CAUTION, short: `Triebschnee in ${names} Hängen`, text: `Wind aus ${ASPECT_DE[compass(weather.windFrom)]} mit Böen bis ${Math.round(weather.gust)} km/h verfrachtet Neuschnee in ${names} Hänge. Die Tour hat steile Hänge in diesen Expositionen.` });
    }
  }
  const maxSlope = Math.max(0, ...slopes);
  if (weather.visibility < 500) reasons.push({ verdict: maxSlope > 30 || high ? AVOID : CAUTION, short: 'Sicht unter 500 m', text: 'Sicht unter 500 m: Gelände und Hänge kaum beurteilbar.' });
  else if (weather.visibility < 2000) reasons.push({ verdict: CAUTION, short: 'Eingeschränkte Sicht', text: `Eingeschränkte Sicht (${Math.round(weather.visibility)} m).` });
  if (weather.freezing > tour.highest && tour.samples.some((s, i) => slopes[i] >= 28 && SUNNY.has(s.aspect))) {
    reasons.push({ verdict: CAUTION, short: 'Nassschnee, Nullgradgrenze über dem Gipfel', text: `Nullgradgrenze ${Math.round(weather.freezing)} m über dem Gipfel: früh starten, besonnte Hänge vor Mittag abfahren.` });
  }
  return reasons;
}

/**
 * Einschätzung, ob das Wetter eines Tages ein Risiko für diese Tour bedeutet (Wetterkacheln).
 * Enthält zusätzlich Nassschnee an besonnten Steilhängen unter der Nullgradgrenze.
 */
export function weatherRisk(tour, weather) {
  if (!weather) return null;
  const slopes = smoothedSlopes(tour);
  const reasons = weatherReasons(tour, slopes, weather);
  const wet = tour.samples.some((s, i) => slopes[i] >= 28 && SUNNY.has(s.aspect) && weather.freezing > s.h);
  if (wet && weather.freezing <= tour.highest) {
    reasons.push({ verdict: CAUTION, short: 'Nassschnee an besonnten Hängen', text: 'Nassschnee: besonnte Hänge ab 28° liegen zeitweise unter der Nullgradgrenze. Früh begehen.' });
  }
  reasons.sort((a, b) => b.verdict - a.verdict);
  const verdict = Math.max(GOOD, ...reasons.map((r) => r.verdict));
  return { verdict, reasons, summary: reasons.length ? reasons[0].text : 'Wetter unkritisch für diese Tour.', short: reasons.length ? reasons[0].short : 'Wetter unkritisch' };
}

/**
 * Tourenfenster 07 bis 14 Uhr. dayOffset 0 = heute, 1 = morgen.
 * Ohne Angabe: heute, nach 14 Uhr morgen.
 */
export function tourWindow(now = new Date(), dayOffset = null) {
  const d = new Date(now);
  const offset = dayOffset ?? (d.getHours() >= 14 ? 1 : 0);
  d.setDate(d.getDate() + offset);
  const start = new Date(d); start.setHours(7, 0, 0, 0);
  const end = new Date(d); end.setHours(14, 0, 0, 0);
  return { start, end, dayOffset: offset };
}

const hhmm = (ms) => new Date(ms).toLocaleTimeString('de-CH', { hour: '2-digit', minute: '2-digit', timeZone: 'Europe/Zurich' });

/** "03:00 h" zu Stunden; ohne Angabe aus Höhenmetern (400 Hm pro Stunde). */
export function ascentHours(tour) {
  const m = /^(\d{1,2}):(\d{2})/.exec(tour.ascentTime || '');
  if (m) return Number(m[1]) + Number(m[2]) / 60;
  return Math.max(0.5, (tour.ascent ?? (tour.highest - Math.min(...tour.samples.map((s) => s.h)))) / 400);
}

/**
 * Startzeit gegen Nassschnee: Ab wann liegt die Nullgradgrenze über den besonnten Steilhängen (ab 28°)
 * der Tour? Diese Hänge sollen bis dahin begangen sein. Spätester Start = Zeitpunkt minus Aufstieg minus 30 min.
 */
export function startAdvice(tour, weather) {
  if (!weather?.freezingHours?.length) return null;
  const sunny = tour.samples.filter((s) => s.aspect && SUNNY.has(s.aspect) && s.slope >= 28);
  if (!sunny.length) return null;
  const height = Math.max(...sunny.map((s) => s.h));
  const hit = weather.freezingHours.find((x) => x.z >= height);
  if (!hit) return null;
  if (hit === weather.freezingHours[0]) {
    return {
      deadline: new Date(hit.t), latestStart: null, height, verdict: CAUTION,
      text: `Nullgradgrenze liegt schon frühmorgens über ${height} m, den höchsten besonnten Steilhängen. Diese Hänge weichen früh auf: Tour mit Schattenhängen wählen oder verschieben.`,
    };
  }
  const latest = hit.t - (ascentHours(tour) + 0.5) * 3600e3;
  const localHour = Number(new Intl.DateTimeFormat('en-GB', { hour: 'numeric', hourCycle: 'h23', timeZone: 'Europe/Zurich' }).format(latest));
  const early = localHour < 5;
  const asc = ascentHours(tour);
  const ascText = `${Math.floor(asc)}:${String(Math.round((asc % 1) * 60)).padStart(2, '0')} h`;
  return {
    deadline: new Date(hit.t), latestStart: new Date(latest), height,
    verdict: early ? CAUTION : GOOD,
    text: early
      ? `Nullgradgrenze steigt um ${hhmm(hit.t)} über ${height} m, die höchsten besonnten Steilhänge. Mit ${ascText} Aufstieg kaum rechtzeitig machbar: Tour mit Schattenhängen wählen oder verschieben.`
      : `Nullgradgrenze steigt um ${hhmm(hit.t)} über ${height} m, die höchsten besonnten Steilhänge. Start spätestens ${hhmm(latest)}, damit diese Hänge vorher hinter dir liegen.`,
  };
}

// ---------- Touren ----------

export function prepareTour(t) {
  const samples = t.parts.flat();
  const cum = [0];
  for (let i = 1; i < samples.length; i++) {
    const step = Math.hypot(samples[i].e - samples[i - 1].e, samples[i].n - samples[i - 1].n);
    cum.push(cum[i - 1] + (step > 200 ? 0 : step)); // Sprünge zwischen Linienteilen nicht zählen
  }
  return { ...t, samples, cum, lengthM: cum[cum.length - 1], highest: Math.max(...samples.map((s) => s.h)) };
}

// ---------- Bewertung ----------

export function slopeLimit(level, inCore, subdivision) {
  if (level >= 5) return 0;
  let limit = [0, 40, 40, 35, 30][level];
  if (inCore && level >= 2) limit -= 5;
  if (subdivision === 'plus') limit -= 2;
  return limit;
}

/**
 * Grobe obere Neigung pro SAC Skitourenskala (L bis etwa 30°, WS 35°, ZS 40°, S 45°, SS 50°, AS 55°).
 * Dient nur der Plausibilitätsprüfung der berechneten Neigung.
 */
export function sacMaxSlope(difficulty) {
  const m = /^(L|WS|ZS|SS|S|AS|EX)/.exec(difficulty || '');
  if (!m) return null;
  return { L: 30, WS: 35, ZS: 40, S: 45, SS: 50, AS: 55, EX: 60 }[m[1]];
}

/** Ab so viel Grad über der SAC Erwartung gilt ein Wert als unsicher. */
export const PLAUSIBILITY_MARGIN = 5;

export function medianSmoothed(v) {
  if (v.length < 3) return v.slice();
  return v.map((x, i) => (i === 0 || i === v.length - 1 ? x : [v[i - 1], x, v[i + 1]].sort((a, b) => a - b)[1]));
}

export function assess(tour, bulletin, weather, now = new Date(), cautionMargin = 3) {
  const samples = [];
  const expected = sacMaxSlope(tour.difficulty);
  const reasons = [];
  let offset = 0;
  for (const part of tour.parts) {
    const sm = medianSmoothed(part.map((s) => s.slope));
    part.forEach((s, i) => {
      const slope = sm[i];
      let verdict = GOOD, limit = 40, inCore = false, level = null, ratingLevel = null;
      let uncertain = false, extreme = false, wet = false;
      if (bulletin) {
        const r = ratingAt(bulletin, s.h);
        ratingLevel = r.level;
        inCore = inCoreZone(bulletin, s.aspect, s.h);
        level = bulletin.problems.length && !inCore ? Math.max(1, r.level - 1) : r.level;
        limit = slopeLimit(level, inCore, inCore ? r.subdivision : null);
      }
      if (slope > limit) {
        verdict = AVOID;
        if (expected != null && slope > expected + PLAUSIBILITY_MARGIN) {
          // Für die SAC Schwierigkeit unüblich steil: eher Messfehler der schematischen Linie, prüfen statt abraten
          verdict = CAUTION; uncertain = true;
        } else if (ratingLevel === 1) {
          // Stufe 1: extremes Steilgelände mit Vorsicht, keine harte Grenze
          verdict = CAUTION; extreme = true;
        }
      } else if (slope > limit - cautionMargin) verdict = CAUTION;
      if (weather) {
        if (weather.snow72 >= 30 && slope >= 30) verdict = AVOID;
        if (verdict === GOOD && s.aspect && SUNNY.has(s.aspect) && slope >= 28 && weather.freezing > s.h) { verdict = CAUTION; wet = true; }
      }
      samples.push({ index: offset + i, verdict, slope, limit, inCore, level, uncertain, extreme, wet, nearSummit: s.h >= tour.summitAltitude - 100 });
    });
    offset += part.length;
  }

  if (bulletin) {
    if (maxRating(bulletin).level === 5) reasons.push({ verdict: AVOID, short: 'Gefahrenstufe 5', text: 'Gefahrenstufe 5 (sehr gross): auf Skitouren verzichten.' });
    if (!isValid(bulletin, now)) reasons.push({ verdict: CAUTION, kind: 'data', short: now > bulletin.validUntil ? 'Bulletin für diesen Tag fehlt noch' : 'Bulletin nicht gültig', text: 'Das geladene Bulletin gilt nicht für diesen Zeitpunkt. Aktuelles Bulletin laden, das neue erscheint täglich um 17 Uhr.' });
  } else {
    reasons.push({ verdict: CAUTION, kind: 'data', short: 'Kein Lawinenbulletin', text: 'Kein Lawinenbulletin geladen. Beurteilung nur nach Gelände.' });
  }

  reasons.push(...stretches(samples, tour));

  if (weather) {
    reasons.push(...weatherReasons(tour, samples.map((x) => x.slope), weather));
  } else {
    reasons.push({ verdict: CAUTION, kind: 'data', short: 'Keine Wetterprognose', text: 'Keine Wetterprognose geladen.' });
  }

  const verdict = Math.max(GOOD, ...samples.map((s) => s.verdict), ...reasons.map((r) => r.verdict));
  if (!reasons.length) reasons.push({ verdict: GOOD, short: 'Keine kritischen Stellen', text: 'Alle Abschnitte liegen unter der Neigungsgrenze, das Wetter ist unkritisch. Trotzdem vor Ort beurteilen.' });
  reasons.sort((a, b) => b.verdict - a.verdict);
  return { verdict, samples, reasons };
}

/** Zusammenhängende gelbe und rote Stichproben als Abschnitte (höchstens drei, kritischste zuerst). */
export function stretches(samples, tour) {
  const groups = [];
  let cur = [];
  for (const s of samples) {
    if (s.verdict !== GOOD && cur.length && cur[cur.length - 1].index + 1 === s.index) cur.push(s);
    else { if (cur.length) groups.push(cur); cur = s.verdict !== GOOD ? [s] : []; }
  }
  if (cur.length) groups.push(cur);
  const key = (g) => [Math.max(...g.map((s) => s.verdict)), Math.max(...g.map((s) => s.slope))];
  return groups
    .sort((a, b) => { const ka = key(a), kb = key(b); return kb[0] - ka[0] || kb[1] - ka[1]; })
    .slice(0, 3)
    .map((g) => {
      const steep = g.reduce((m, s) => (s.slope > m.slope ? s : m));
      const hs = g.map((s) => tour.samples[s.index].h);
      const verdict = Math.max(...g.map((s) => s.verdict));
      const asp = ASPECT_DE[tour.samples[steep.index].aspect] || '';
      const lo = Math.min(...hs), hi = Math.max(...hs);
      const range = lo === hi ? `auf ${lo} m` : `${lo} bis ${hi} m`;
      const summit = g.some((s) => s.nearSummit) ? ' Gipfelaufschwung, eventuell Skidepot.' : '';
      const span = { from: g[0].index, to: g[g.length - 1].index };
      const deg = Math.round(steep.slope);
      const where = lo === hi ? `${lo} m` : `${lo} bis ${hi} m`;
      if (verdict === CAUTION && g.some((s) => s.uncertain)) {
        return { verdict, ...span, short: `Unsichere Neigung ${deg}° auf ${where} prüfen`, text: `Unsichere Stelle ${range}: berechnet bis ${Math.round(steep.slope)}° ${asp}, für ${tour.difficulty} unüblich steil. Stelle auf der Karte prüfen.${summit}` };
      }
      if (verdict === CAUTION && g.every((s) => s.wet)) {
        return { verdict, ...span, short: `Nassschnee ${deg}° ${asp} auf ${where}`, text: `Nassschnee möglich ${range}: ${Math.round(steep.slope)}° ${asp}, besonnt und unter der Nullgradgrenze. Früh begehen.` };
      }
      if (verdict === CAUTION && g.some((s) => s.extreme)) {
        return { verdict, ...span, short: `Extremes Steilgelände ${deg}° ${asp} auf ${where}`, text: `Extremes Steilgelände ${range}: bis ${Math.round(steep.slope)}° ${asp}. Bei Stufe 1 einzeln begehen, Absturzgefahr beachten.${summit}` };
      }
      const what = verdict === AVOID ? 'Kritischer Abschnitt' : 'Heikler Abschnitt';
      const limitText = steep.limit === 0 ? 'keine Touren' : `Grenze ${steep.limit}°`;
      const shortWhat = verdict === AVOID ? 'Kritischer Hang' : 'Steiler Hang nahe der Grenze';
      return { verdict, ...span, short: `${shortWhat} ${deg}° ${asp} auf ${where}${steep.inCore ? ', Kernzone' : ''}`, text: `${what} ${range}: bis ${Math.round(steep.slope)}° ${asp}${steep.inCore ? ', Kernzone' : ''}, ${limitText}.${summit}` };
    });
}

// ---------- Navigation ----------

export const OFF_ROUTE_M = 80;

export function locate(lat, lon, tour, hint = null) {
  const S = tour.samples;
  if (!S.length) return null;
  const k = Math.cos((lat * Math.PI) / 180);
  const dist = (s) => Math.hypot((s.lat - lat) * 111320, (s.lon - lon) * 111320 * k);
  let lo = 0, hi = S.length;
  if (hint != null && hint >= 0 && hint < S.length) { lo = Math.max(0, hint - 10); hi = Math.min(S.length, hint + 30); }
  let best = lo;
  for (let i = lo; i < hi; i++) if (dist(S[i]) < dist(S[best])) best = i;
  if (hint != null && dist(S[best]) > OFF_ROUTE_M) return locate(lat, lon, tour, null);
  const d = dist(S[best]);
  return { index: best, distanceToRoute: d, offRoute: d > OFF_ROUTE_M };
}

export function upcomingWarning(index, tour, assessment, lookahead = 150) {
  for (const a of assessment.samples) {
    if (a.index < index || a.verdict === GOOD) continue;
    const d = tour.cum[a.index] - tour.cum[index];
    if (d > lookahead) return null;
    return { sample: a, distance: d };
  }
  return null;
}

// ---------- Koordinaten und Kacheln ----------

/** WGS84 nach LV95 (Näherungsformel swisstopo, etwa 1 m genau). */
export function wgs84ToLV95(lat, lon) {
  const p = (lat * 3600 - 169028.66) / 10000;
  const l = (lon * 3600 - 26782.5) / 10000;
  const e = 2600072.37 + 211455.93 * l - 10938.51 * l * p - 0.36 * l * p * p - 44.54 * l ** 3;
  const n = 1200147.07 + 308807.95 * p + 3745.25 * l * l + 76.63 * p * p - 194.56 * l * l * p + 119.79 * p ** 3;
  return { e: Math.round(e), n: Math.round(n) };
}

/** Kachelnummern (Web Mercator) für ein Rechteck in WGS84. */
export function tilesFor(bounds, zMin, zMax) {
  const tx = (lon, z) => Math.floor(((lon + 180) / 360) * 2 ** z);
  const ty = (lat, z) => {
    const r = (lat * Math.PI) / 180;
    return Math.floor(((1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2) * 2 ** z);
  };
  const out = [];
  for (let z = zMin; z <= zMax; z++) {
    for (let x = tx(bounds.west, z); x <= tx(bounds.east, z); x++) {
      for (let y = ty(bounds.north, z); y <= ty(bounds.south, z); y++) out.push({ z, x, y });
    }
  }
  return out;
}

// ---------- Aktualität ----------

/** Ausgabezeiten des SLF Bulletins (Ortszeit): 08 Uhr (Aktualisierung) und 17 Uhr (Hauptausgabe). */
export const ISSUE_HOURS = [8, 17];
export const REFRESH_AFTER_MIN = 30;

/** Letzte Ausgabezeit vor `now`. */
export function latestIssue(now = new Date()) {
  const cands = [];
  for (const dayBack of [0, 1]) {
    for (const h of ISSUE_HOURS) {
      const d = new Date(now);
      d.setDate(d.getDate() - dayBack);
      d.setHours(h, 0, 0, 0);
      if (d <= now) cands.push(d);
    }
  }
  return new Date(Math.max(...cands.map((d) => d.getTime())));
}

/**
 * Neu laden, wenn noch nie geladen, der letzte Abruf älter als 30 Minuten ist
 * oder seit dem letzten Abruf eine Ausgabezeit des Bulletins verstrichen ist.
 */
export function needsRefresh(lastLoad, now = new Date()) {
  if (!lastLoad) return true;
  if (now - lastLoad > REFRESH_AFTER_MIN * 60e3) return true;
  return lastLoad < latestIssue(now);
}

/** Hinweis zur Aktualität für die Kopfzeile, null wenn alles aktuell ist. */
export function staleness(bulletin, lastLoad, now = new Date()) {
  if (bulletin && now > bulletin.validUntil) return 'Bulletin abgelaufen, bitte aktualisieren';
  if (lastLoad && now - lastLoad > 3 * 3600e3) {
    const h = Math.floor((now - lastLoad) / 3600e3);
    return `Stand vor ${h} Stunden, bitte aktualisieren`;
  }
  return null;
}

/** Hauptgrund einer Bewertung in wenigen Worten (für Ampelkarte, Listen, Karte). */
export function mainReason(assessment) {
  // Gründe der Tour selbst (Hang, Wetter) vor Hinweisen zur Datenlage (Bulletin, Prognose fehlt)
  const top = assessment.reasons.filter((x) => x.verdict === assessment.verdict);
  const r = top.find((x) => x.kind !== 'data') || top[0] || assessment.reasons[0];
  return r?.short || '';
}
