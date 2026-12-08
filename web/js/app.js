import * as C from './core.js';

const VERSION = '0.8.0';
// Wetterpunkt pro Gebiet (Punktprognose Open Meteo)
const AREA_WX = {
  'Stoos und Fronalpstock': { lat: 46.969, lon: 8.638, elevation: 1900, label: 'Fronalpstock 1900 m' },
  Mythen: { lat: 47.031, lon: 8.687, elevation: 1700, label: 'Mythen 1700 m' },
  Muotathal: { lat: 46.93, lon: 8.824, elevation: 1800, label: 'Bisistal 1800 m' },
};
const TILES = {
  winter: 'https://wmts.geo.admin.ch/1.0.0/ch.swisstopo.pixelkarte-farbe-winter/default/current/3857/{z}/{x}/{y}.jpeg',
  slope: 'https://wmts.geo.admin.ch/1.0.0/ch.swisstopo.hangneigung-ueber_30/default/current/3857/{z}/{x}/{y}.png',
};
const VCOL = ['#2e9e5b', '#e7a700', '#e0262f'];

const st = {
  tours: [], areas: [], source: '', sel: null, assess: new Map(),
  bulletins: new Map(), bulletinAt: null, bulletinErr: null,
  weather: new Map(), weatherAt: null, weatherErr: null,
  nav: null, voice: true,
  day: null, // null = automatisch, 0 = heute, 1 = morgen
  weatherRaw: new Map(),
};
const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const store = {
  get(k) { try { return JSON.parse(localStorage.getItem(k)); } catch { return null; } },
  set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch { /* voll oder gesperrt */ } },
};
const fmtTime = (d) => d.toLocaleTimeString('de-CH', { hour: '2-digit', minute: '2-digit' });
const fmtDate = (d) => d.toLocaleDateString('de-CH', { weekday: 'short', day: 'numeric', month: 'numeric' });

// ---------- Symbole ----------

function levelIcon(level, size = 44) {
  const l = level || 0;
  return `<svg class="lvl" width="${size}" height="${size}" viewBox="0 0 44 44" aria-label="Gefahrenstufe ${l || 'unbekannt'}">
    <rect x="1" y="1" width="42" height="42" rx="9" fill="${C.LEVEL_COLOR[l]}" stroke="rgba(0,0,0,.25)"/>
    <text x="22" y="30" text-anchor="middle" font-size="24" font-weight="800" fill="${l >= 5 ? '#fff' : '#111'}">${l || '?'}</text></svg>`;
}

function aspectRose(aspects, size = 64) {
  const r1 = 9, r2 = 30;
  const wedges = C.ASPECTS.map((a, i) => {
    const a1 = ((i * 45 - 22.5 - 90) * Math.PI) / 180, a2 = ((i * 45 + 22.5 - 90) * Math.PI) / 180;
    const p = (r, t) => `${(r * Math.cos(t)).toFixed(1)} ${(r * Math.sin(t)).toFixed(1)}`;
    return `<path d="M${p(r1, a1)}L${p(r2, a1)}A${r2} ${r2} 0 0 1 ${p(r2, a2)}L${p(r1, a2)}A${r1} ${r1} 0 0 0 ${p(r1, a1)}Z" fill="${aspects.has(a) ? '#14212e' : '#fff'}" stroke="#9aa6b2"/>`;
  }).join('');
  return `<svg width="${size}" height="${size}" viewBox="-33 -33 66 66" role="img" aria-label="Kritische Expositionen: ${[...aspects].map((a) => C.ASPECT_DE[a]).join(' ') || 'keine'}">${wedges}<text y="-19" text-anchor="middle" font-size="9" font-weight="700" fill="${aspects.has('N') ? '#fff' : '#14212e'}">N</text></svg>`;
}

function elevationIcon(lower, size = 64) {
  const band = lower == null ? '' : `<clipPath id="m"><path d="M4 56 32 10l28 46Z"/></clipPath><rect x="0" y="0" width="64" height="34" fill="#14212e" clip-path="url(#m)"/>`;
  return `<svg width="${size}" height="${size}" viewBox="0 0 64 64" role="img" aria-label="${lower == null ? 'Alle Höhenlagen' : `Oberhalb ${lower} m`}">${band}<path d="M4 56 32 10l28 46Z" fill="${lower == null ? '#14212e' : 'none'}" stroke="#14212e" stroke-width="2"/>${lower == null ? '' : '<path d="M14 34h36" stroke="#14212e" stroke-width="2" stroke-dasharray="3 2"/>'}</svg>`;
}

// ---------- Daten laden ----------

async function loadTours() {
  const res = await fetch('data/tours.json');
  const cat = await res.json();
  st.tours = cat.tours.map(C.prepareTour);
  st.areas = cat.meta.areas || [...new Set(st.tours.map((t) => t.area))];
  st.source = cat.meta.source;
  const last = store.get('sn.sel');
  st.sel = st.tours.find((t) => t.id === last)?.id ?? st.tours.find((t) => t.summit === 'Huser Stock')?.id ?? st.tours[0]?.id;
}

const win = () => C.tourWindow(new Date(), st.day);

function computeWeather() {
  const w = win();
  st.weather.clear();
  for (const [area, raw] of st.weatherRaw) {
    try { st.weather.set(area, C.condenseWeather(raw, w.start, w.end)); } catch { /* keine Daten für diesen Tag */ }
  }
}

async function loadConditions() {
  // erst laden, wenn die Touren da sind (sonst ist unklar, welche Regionen gebraucht werden)
  if (st.loading || !st.tours.length) return;
  st.loading = true;
  st.lastAttempt = new Date();
  const regions = [...new Set(st.tours.map((t) => t.regionID).filter(Boolean))];
  await Promise.all([
    (async () => {
      let doc;
      try {
        doc = await (await fetch(C.BULLETIN_URL, { cache: 'no-store' })).json();
        const raw = { bulletins: doc.bulletins.filter((b) => b.regions.some((r) => regions.includes(r.regionID))) };
        store.set('sn.bulletins', { at: Date.now(), raw });
        st.bulletinAt = new Date(); st.bulletinErr = null;
      } catch {
        const c = store.get('sn.bulletins');
        if (c) { doc = c.raw; st.bulletinAt = new Date(c.at); st.bulletinErr = 'offline, gespeicherter Stand'; } else st.bulletinErr = 'Bulletin nicht verfügbar';
      }
      st.bulletins.clear();
      if (doc) for (const b of C.parseCAAML(doc)) if (regions.includes(b.regionID)) st.bulletins.set(b.regionID, b);
    })(),
    ...st.areas.map(async (area) => {
      const p = AREA_WX[area];
      if (!p) return;
      const key = `sn.weather.${area}`;
      try {
        const json = await (await fetch(C.openMeteoURL(p.lat, p.lon, p.elevation), { cache: 'no-store' })).json();
        store.set(key, { at: Date.now(), raw: json });
        st.weatherRaw.set(area, json); st.weatherAt = new Date(); st.weatherErr = null;
      } catch {
        const c = store.get(key);
        if (c) { st.weatherRaw.set(area, c.raw); st.weatherAt = new Date(c.at); st.weatherErr = 'offline, gespeicherter Stand'; } else st.weatherErr = 'Wetter nicht verfügbar';
      }
    }),
  ]);
  computeWeather();
  recompute();
  renderAll();
  st.loading = false;
}

/** Neu laden, wenn der Stand veraltet ist (30 Minuten oder neue Bulletin Ausgabe um 08 und 17 Uhr). */
function refreshIfNeeded() {
  if (document.visibilityState !== 'visible') return;
  if (C.needsRefresh(st.lastAttempt)) loadConditions();
}

function recompute() {
  st.assess.clear();
  // Gültigkeit des Bulletins zum Start des gewählten Tourenfensters prüfen
  const at = new Date(Math.max(Date.now(), win().start.getTime()));
  for (const t of st.tours) st.assess.set(t.id, C.assess(t, st.bulletins.get(t.regionID) || null, st.weather.get(t.area) || null, at));
}

const selTour = () => st.tours.find((t) => t.id === st.sel);
const selBulletin = () => st.bulletins.get(selTour()?.regionID) || null;
const selWeather = () => st.weather.get(selTour()?.area) || null;

// ---------- Karte ----------

let map, slopeLayer, allLayer, selLayer, meMarker;

function initMap() {
  map = L.map('map', { zoomControl: false, attributionControl: false, maxBounds: [[45.7, 5.8], [47.9, 10.6]] })
    .setView([47.0, 8.69], 12);
  L.control.attribution({ position: 'topright', prefix: '<a href="https://leafletjs.com" target="_blank" rel="noopener">Leaflet</a>' }).addTo(map);
  L.tileLayer(TILES.winter, { maxZoom: 18, attribution: '©swisstopo · SLF · Open Meteo' }).addTo(map);
  slopeLayer = L.tileLayer(TILES.slope, { maxZoom: 18, opacity: 0.45 });
  if (store.get('sn.slope') !== false) slopeLayer.addTo(map); else $('lySlope').checked = false;
  allLayer = L.layerGroup().addTo(map);
  selLayer = L.layerGroup().addTo(map);
  map.on('click', () => { $('layers').hidden = true; if (!isWide() && sheetState !== 'peek') setSheet('peek'); });
}

const isWide = () => window.matchMedia('(min-width: 760px)').matches;

/** Abstand, damit Routen nicht unter Seitenleiste oder Detailfeld liegen. */
function mapPadding() {
  if (isWide()) return { paddingTopLeft: [($('sheet').offsetWidth || 400) + 30, 80], paddingBottomRight: [70, 40] };
  return { paddingTopLeft: [30, 90], paddingBottomRight: [30, ($('sheet').offsetHeight || 260) + 20] };
}

function tourLabel(t) {
  const v = st.assess.get(t.id)?.verdict ?? C.GOOD;
  const why = v !== C.GOOD ? `<br><span class="small">${esc(C.mainReason(st.assess.get(t.id)))}</span>` : '';
  return `<b>${esc(t.summit)} ${t.summitAltitude} m</b><br>${esc(t.name)}<br><span style="color:${VCOL[v]};font-weight:700">● ${C.VERDICT_DE[v]}</span>${t.difficulty ? ` · ${esc(t.difficulty)}` : ''}${why}`;
}

function drawRoutes(fit) {
  allLayer.clearLayers();
  selLayer.clearLayers();
  const hasSel = !!selTour();
  for (const t of st.tours) {
    if (t.id === st.sel) continue;
    const v = st.assess.get(t.id)?.verdict ?? C.GOOD;
    // dunkler Rand, damit die Route auf der farbigen Winterkarte und der Hangneigung sichtbar bleibt
    const edge = { color: '#14212e', weight: 6.5, opacity: 0.75, lineCap: 'round', lineJoin: 'round', interactive: false };
    const base = { color: VCOL[v], weight: 3.5, opacity: 1, lineCap: 'round', lineJoin: 'round', interactive: false };
    const edges = t.parts.map((part) => L.polyline(part.map((s) => [s.lat, s.lon]), edge).addTo(allLayer));
    const lines = t.parts.map((part) => L.polyline(part.map((s) => [s.lat, s.lon]), base).addTo(allLayer));
    const hover = (on) => {
      edges.forEach((l) => l.setStyle(on ? { weight: 10, opacity: 0.9 } : edge));
      lines.forEach((l) => l.setStyle(on ? { weight: 6 } : base));
    };
    for (const part of t.parts) {
      L.polyline(part.map((s) => [s.lat, s.lon]), { color: '#000', weight: 20, opacity: 0 })
        .bindTooltip(tourLabel(t), { sticky: true, direction: 'top', className: 'tourtip' })
        .on('mouseover', () => hover(true)).on('mouseout', () => hover(false))
        .on('click', (e) => { L.DomEvent.stop(e); select(t.id, false); })
        .addTo(allLayer);
    }
    const top = t.samples.reduce((m, s) => (s.h > m.h ? s : m));
    L.circleMarker([top.lat, top.lon], { radius: 6, color: '#14212e', weight: 2.5, fillColor: VCOL[v], fillOpacity: 1 })
      .bindTooltip(tourLabel(t), { direction: 'top', className: 'tourtip' })
      .on('click', (e) => { L.DomEvent.stop(e); select(t.id, false); })
      .addTo(allLayer);
  }
  const t = selTour();
  if (!t) return;
  const a = st.assess.get(t.id);
  let off = 0;
  const bounds = [];
  for (const part of t.parts) {
    bounds.push(...part.map((s) => [s.lat, s.lon]));
    L.polyline(part.map((s) => [s.lat, s.lon]), { color: '#14212e', weight: 18, opacity: 0.7, lineCap: 'round', interactive: false }).addTo(selLayer);
    L.polyline(part.map((s) => [s.lat, s.lon]), { color: '#fff', weight: 14, opacity: 1, lineCap: 'round', interactive: false }).addTo(selLayer);
    let i = 0;
    while (i < part.length - 1) {
      const v = a.samples[off + i].verdict;
      let j = i + 1;
      while (j < part.length - 1 && a.samples[off + j].verdict === v) j++;
      L.polyline(part.slice(i, j + 1).map((s) => [s.lat, s.lon]), { color: VCOL[v], weight: 8, opacity: 1, lineCap: 'round', interactive: false }).addTo(selLayer);
      i = j;
    }
    off += part.length;
  }
  const top = t.samples.reduce((m, s) => (s.h > m.h ? s : m));
  L.circleMarker([top.lat, top.lon], { radius: 7, color: '#fff', weight: 2.5, fillColor: '#14212e', fillOpacity: 1 })
    .bindTooltip(`${esc(t.summit)} ${t.summitAltitude} m`, { permanent: true, direction: 'top', offset: [0, -7], className: 'seltip' }).addTo(selLayer);
  if (bounds.length) {
    const b = L.latLngBounds(bounds);
    const pad = mapPadding();
    if (fit) map.fitBounds(b, { ...pad, maxZoom: 15 });
    else if (!map.getBounds().contains(b)) map.fitBounds(b, { ...pad, maxZoom: map.getZoom() });
  }
}

let stretchLayer = null;

/** Zoomt auf einen Abschnitt der gewählten Tour und hebt ihn kurz hervor. */
function showStretch(from, to) {
  const t = selTour();
  if (!t) return;
  const pts = t.samples.slice(Math.max(0, from - 1), to + 2).map((s) => [s.lat, s.lon]);
  if (!pts.length) return;
  if (!isWide()) setSheet('peek');
  stretchLayer?.remove();
  stretchLayer = L.layerGroup([
    L.polyline(pts, { color: '#000', weight: 20, opacity: 0.25, lineCap: 'round', interactive: false }),
    L.polyline(pts, { color: '#fff', weight: 4, dashArray: '6 8', opacity: 1, lineCap: 'round', interactive: false, className: 'stretchflash' }),
  ]).addTo(map);
  setTimeout(() => map.fitBounds(L.latLngBounds(pts), { ...mapPadding(), maxZoom: 16 }), 50);
  setTimeout(() => { stretchLayer?.remove(); stretchLayer = null; }, 6000);
}

function select(id, fit) {
  if (st.nav) return;
  st.sel = id;
  store.set('sn.sel', id);
  if (!isWide() && sheetState === 'peek') setSheet('half');
  $('sheetBody').scrollTop = 0;
  drawRoutes(fit);
  renderChip();
  renderSheet();
  renderTours();
  renderBulletin();
}

// ---------- Detailfeld auf dem Handy ----------

let sheetState = 'peek';
const SHEET_STATES = ['peek', 'half', 'full'];

function setSheet(state) {
  sheetState = state;
  const s = $('sheet');
  s.style.height = '';
  SHEET_STATES.forEach((k) => s.classList.toggle(k, k === state));
}

function initSheetDrag() {
  const sheet = $('sheet'), grab = $('grab');
  let startY = 0, startH = 0, moved = false, dragging = false;
  grab.addEventListener('pointerdown', (e) => {
    if (isWide()) return;
    dragging = true; moved = false; startY = e.clientY; startH = sheet.offsetHeight;
    sheet.style.transition = 'none';
    grab.setPointerCapture(e.pointerId);
  });
  grab.addEventListener('pointermove', (e) => {
    if (!dragging) return;
    const dy = startY - e.clientY;
    if (Math.abs(dy) > 4) moved = true;
    const max = sheet.parentElement.offsetHeight * 0.9;
    sheet.style.height = `${Math.min(max, Math.max(120, startH + dy))}px`;
  });
  const end = () => {
    if (!dragging) return;
    dragging = false;
    sheet.style.transition = '';
    if (!moved) { setSheet(SHEET_STATES[(SHEET_STATES.indexOf(sheetState) + 1) % 3]); return; }
    const ratio = sheet.offsetHeight / sheet.parentElement.offsetHeight;
    setSheet(ratio < 0.33 ? 'peek' : ratio < 0.7 ? 'half' : 'full');
  };
  grab.addEventListener('pointerup', end);
  grab.addEventListener('pointercancel', end);
  window.matchMedia('(min-width: 760px)').addEventListener('change', () => { setSheet(sheetState); map.invalidateSize(); });
}

// ---------- Darstellung ----------

function renderAll() {
  renderChip();
  drawRoutes(!renderAll.done);
  renderAll.done = true;
  renderSheet();
  renderBulletin();
  renderTours();
}

function renderChip() {
  const b = selBulletin();
  const r = b && C.maxRating(b);
  const w = selWeather();
  const stale = C.staleness(b, st.bulletinAt);
  $('chipBulletin').classList.toggle('stale', !!stale);
  $('chipBulletin').innerHTML = `${levelIcon(r?.level)}<span><b>${r ? `Gefahr ${C.LEVEL_DE[r.level]}` : esc(st.bulletinErr || 'Bulletin wird geladen …')}</b>
    <small>${b ? `Region ${esc(b.regionName)}` : ''}${w ? ` · Böen ${Math.round(w.gust)} km/h · 0° ${Math.round(w.freezing)} m` : ''}</small>
    ${stale ? `<small class="stalenote">${esc(stale)}</small>` : ''}</span>`;
}

function stat(v, l) { return `<div><b>${v}</b><span>${l}</span></div>`; }

function renderSheet() {
  const t = selTour();
  if (!t) { $('sheetBody').innerHTML = '<p>Keine Touren geladen.</p>'; return; }
  const a = st.assess.get(t.id);
  const maxSlope = Math.round(Math.max(...a.samples.map((s) => s.slope)));
  const adv = C.startAdvice(t, selWeather());
  const siblings = st.tours.filter((x) => x.area === t.area && x.id !== t.id)
    .sort((x, y) => st.assess.get(x.id).verdict - st.assess.get(y.id).verdict || x.summit.localeCompare(y.summit));
  $('sheetBody').innerHTML = `
    <div class="verdict v${a.verdict}">
      <h2>${C.VERDICT_DE[a.verdict]}: ${esc(t.summit)} ${t.summitAltitude} m</h2>
      <p class="sub">${esc(t.name)}${t.difficulty ? ` · ${esc(t.difficulty)}` : ''}</p>
      ${verdictWhy(a)}
    </div>
    <div class="btnrow">
      <button class="btn primary" data-act="start">Tour starten</button>
      <button class="btn secondary" data-act="sim">Simulieren</button>
    </div>
    ${daySeg()}
    ${adv ? `<div class="advice c${adv.verdict}"><svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"><path fill="currentColor" d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm0 18a8 8 0 1 1 0-16 8 8 0 0 1 0 16Zm.5-13H11v6l5.2 3.1.8-1.2-4.5-2.7V7Z"/></svg><span>${esc(adv.text)}</span></div>` : ''}
    ${profileSVG(t, a)}
    <div class="kv">${stat(t.ascent ?? '–', 'Hm Aufstieg')}${stat(esc(t.ascentTime ?? '–'), 'Aufstieg')}${stat(`${maxSlope}°`, 'steilste Stelle')}${stat(`${(t.lengthM / 1000).toFixed(1)} km`, 'Länge')}</div>
    ${weatherDays(t)}
    <ul class="reasons">${a.reasons.map((r) => (r.from != null
    ? `<li><span class="dot d${r.verdict}"></span><button class="reasonlink" data-from="${r.from}" data-to="${r.to}">${esc(r.text)} <span class="onmap">Auf der Karte zeigen ›</span></button></li>`
    : `<li><span class="dot d${r.verdict}"></span><span>${esc(r.text)}</span></li>`)).join('')}</ul>
    ${t.sacUrl ? `<a class="link" href="${esc(t.sacUrl)}" target="_blank" rel="noopener">Beschreibung im SAC Tourenportal ›</a>` : ''}
    <h3 class="sect">Weitere Touren im Gebiet ${esc(t.area)}</h3>
    <div class="minilist">${siblings.map((x) => {
      const v = st.assess.get(x.id).verdict;
      const why = v !== C.GOOD ? `<small class="rowwhy">${esc(C.mainReason(st.assess.get(x.id)))}</small>` : '';
      return `<button class="minirow" data-tour="${esc(x.id)}"><span class="dot d${v}"></span><span><b>${esc(x.summit)}</b> <small>${esc(x.name)}</small>${why}</span><span class="sac">${esc(x.difficulty ?? '')}</span></button>`;
    }).join('')}</div>
    <p class="small">Gebiet ${esc(t.area)}, SLF Region ${esc(t.regionName || t.regionID || 'unbekannt')}. Planungshilfe, ersetzt keine Beurteilung vor Ort. Bulletin ${st.bulletinAt ? `Stand ${fmtTime(st.bulletinAt)}` : 'fehlt'}${st.bulletinErr ? ` (${esc(st.bulletinErr)})` : ''}.</p>`;
}

function bulletinCard(b) {
  const r = C.maxRating(b);
  const n = st.tours.filter((t) => t.regionID === b.regionID).length;
  return `<div class="card">
    <div class="danger-head">${levelIcon(r.level, 56)}<div><h2>${esc(b.regionName)}: ${r.level} ${C.LEVEL_DE[r.level]}${r.subdivision ? `, ${C.SUB_DE[r.subdivision]}` : ''}</h2>
    <div class="small">${n} ${n === 1 ? 'Tour' : 'Touren'} · gültig ${fmtDate(b.validFrom)} ${fmtTime(b.validFrom)} bis ${fmtDate(b.validUntil)} ${fmtTime(b.validUntil)}</div></div></div>
    ${b.problems.map((p) => `<div class="problem"><h3>${esc(C.PROBLEM_DE[p.type] || p.type)}</h3>
      <div class="icons"><figure>${aspectRose(p.aspects)}<figcaption>Exposition</figcaption></figure><figure>${elevationIcon(p.lower)}<figcaption>${p.lower != null ? `über ${p.lower} m` : 'alle Höhen'}</figcaption></figure></div>
      <p class="pre">${esc(p.comment.replace(/<br\s*\/?>/gi, '\n').replace(/<[^>]+>/g, ''))}</p></div>`).join('')}
    ${b.snowpack ? `<details class="problem"><summary><b>Schneedecke</b></summary><p class="pre">${esc(b.snowpack.replace(/<[^>]+>/g, ''))}</p></details>` : ''}
  </div>`;
}

function weatherCard(area, w) {
  const p = AREA_WX[area];
  let html = `<div class="card"><h2>Wetter ${esc(area)}</h2>`;
  if (w) {
    const flag = (v, a, b2) => (v >= b2 ? 'var(--avoid)' : v >= a ? 'var(--caution)' : 'transparent');
    const visFlag = w.visibility < 500 ? 'var(--avoid)' : w.visibility < 2000 ? 'var(--caution)' : 'transparent';
    html += `<div class="wxgrid">
      <div style="border-color:${flag(w.gust, 45, 70)}"><b>${Math.round(w.gust)}</b><span>Böen km/h</span></div>
      <div style="border-color:${flag(w.snow72, 20, 50)}"><b>${Math.round(w.snow72)} cm</b><span>Neuschnee 72 h</span></div>
      <div style="border-color:${visFlag}"><b>${w.visibility >= 1000 ? `${Math.round(w.visibility / 1000)} km` : `${Math.round(w.visibility)} m`}</b><span>Sicht</span></div>
      <div><b>${Math.round(w.freezing)}</b><span>0° Grenze m</span></div></div>`;
  } else html += `<p>${esc(st.weatherErr || 'Wird geladen …')}</p>`;
  return `${html}<p class="small" style="margin-top:8px">Prognosepunkt ${esc(p?.label || '')}</p></div>`;
}

function renderBulletin() {
  const w0 = win();
  const first = selTour()?.regionID;
  const list = [...st.bulletins.values()].sort((a, b) => (b.regionID === first) - (a.regionID === first) || a.regionName.localeCompare(b.regionName));
  let html = daySeg();
  html += list.length ? list.map(bulletinCard).join('')
    : `<div class="card"><h2>${esc(st.bulletinErr || 'Bulletin wird geladen …')}</h2><p class="small">Ohne Bulletin bewertet SkiNavi nur das Gelände.</p></div>`;
  html += `<p class="small">Lawinenbulletin: <a href="https://www.slf.ch/de/lawinenbulletin-und-schneesituation.html" target="_blank" rel="noopener">WSL Institut für Schnee und Lawinenforschung SLF</a>, CC BY 4.0${st.bulletinAt ? ` · Stand ${fmtTime(st.bulletinAt)}` : ''}${st.bulletinErr ? ` · ${esc(st.bulletinErr)}` : ''}</p>`;
  html += `<h2 class="sect">Wetter im Tourenfenster ${fmtDate(w0.start)}, ${fmtTime(w0.start)} bis ${fmtTime(w0.end)}</h2>`;
  html += st.areas.map((a) => weatherCard(a, st.weather.get(a))).join('');
  html += `<p class="small">Wetter: Open Meteo, CC BY 4.0${st.weatherErr ? ` · ${esc(st.weatherErr)}` : ''}</p>`;
  $('bulletinBody').innerHTML = html;
}

function daySeg() {
  const d = win().dayOffset;
  const note = d === 1 && Date.now() < new Date().setHours(17, 0, 0, 0) ? '<p class="small" style="margin:-4px 0 10px">Das Bulletin für morgen erscheint um 17 Uhr. Bis dahin gilt die Bewertung mit dem heutigen Bulletin nur als Vorschau.</p>' : '';
  return `<div class="seg" role="group" aria-label="Tag"><button data-day="0" aria-pressed="${d === 0}">Heute</button><button data-day="1" aria-pressed="${d === 1}">Morgen</button></div>${note}`;
}

function setDay(d) {
  st.day = d;
  computeWeather();
  recompute();
  renderAll();
}

/** Hauptgrund und weitere Gründe in Kurzform für die Ampelkarte. */
function verdictWhy(a) {
  if (a.verdict === C.GOOD) return `<p>${C.VERDICT_ADVICE[a.verdict]}</p>`;
  const main = C.mainReason(a);
  const others = a.reasons.filter((r) => r.verdict !== C.GOOD && r.short && r.short !== main).slice(0, 2).map((r) => esc(r.short));
  return `<p class="why"><b>Grund:</b> ${esc(main)}</p>${others.length ? `<p class="why2">Ausserdem: ${others.join(' · ')}</p>` : ''}`;
}

const fmtTemp = (v) => (v == null ? '–' : `${Math.round(v) < 0 ? '−' : ''}${Math.abs(Math.round(v))}`);

/** Wetter heute und morgen für das Gebiet der Tour, mit Einschätzung pro Tag. */
function weatherDays(t) {
  const raw = st.weatherRaw.get(t.area);
  const p = AREA_WX[t.area];
  if (!raw) return `<h3 class="sect">Wetter</h3><p class="small">${esc(st.weatherErr || 'Wetter wird geladen …')}</p>`;
  const days = [0, 1].map((d) => {
    const win = C.tourWindow(new Date(), d);
    let w = null;
    try { w = C.condenseWeather(raw, win.start, win.end); } catch { /* keine Daten */ }
    return { d, win, w, risk: w ? C.weatherRisk(t, w) : null };
  });
  const tile = ({ d, win, w, risk }) => {
    const past = d === 0 && Date.now() > win.end.getTime() ? ' <span class="small">(vorbei)</span>' : '';
    const label = `${d === 0 ? 'Heute' : 'Morgen'} ${fmtDate(win.start)}${past}`;
    if (!w) return `<div class="wxday"><div class="wxhead"><b>${label}</b></div><p class="small">Keine Prognose</p></div>`;
    const dir = w.windFrom != null ? ` aus ${C.ASPECT_DE[C.compass(w.windFrom)]}` : '';
    const vis = w.visibility >= 1000 ? `${Math.round(w.visibility / 1000)} km` : `${Math.round(w.visibility)} m`;
    const more = risk.reasons.length > 1 ? `<p class="small">${risk.reasons.slice(1).map((r) => esc(r.text)).join('<br>')}</p>` : '';
    return `<div class="wxday">
      <div class="wxhead"><b>${label}</b><span class="pill v${risk.verdict}">${C.VERDICT_DE[risk.verdict]}</span></div>
      <dl>
        <dt>Böen</dt><dd>${Math.round(w.gust)} km/h${dir}</dd>
        <dt>Temperatur</dt><dd>${fmtTemp(w.tempMin)} bis ${fmtTemp(w.tempMax)} °C</dd>
        <dt>Neuschnee 72 h</dt><dd>${Math.round(w.snow72)} cm</dd>
        <dt>Sicht</dt><dd>${vis}</dd>
        <dt>0° Grenze</dt><dd>${Math.round(w.freezing)} m</dd>
      </dl>
      <p class="wxsum">${esc(risk.summary)}</p>${more}
    </div>`;
  };
  return `<h3 class="sect">Wetter für diese Tour <span>07 bis 14 Uhr</span></h3>
    <div class="wxdays">${days.map(tile).join('')}</div>
    <details class="wxhours"><summary>Stundenverlauf</summary>${days.filter((x) => x.w).map((x) => hourChart(x, t)).join('')}</details>
    <p class="small">Prognose für das Gebiet ${esc(t.area)} (${esc(p?.label || '')}), Open Meteo.</p>`;
}

/** Kleine Verlaufsgrafiken: Böen, Nullgradgrenze mit Gipfelhöhe, Temperatur. */
function hourChart({ d, win, w }, t) {
  const hrs = w.hours;
  const W = 320, rowH = 46, padL = 70, padR = 8;
  const X = (i) => (padL + (i / Math.max(1, hrs.length - 1)) * (W - padL - padR)).toFixed(1);
  const row = (k, label, unit, vals, lo, hi, color, refs) => {
    const top = k * (rowH + 8) + 6, Y = (v) => (top + rowH - ((v - lo) / Math.max(1, hi - lo)) * rowH).toFixed(1);
    const pts = vals.map((v, i) => (v == null ? null : `${X(i)},${Y(v)}`)).filter(Boolean).join(' ');
    const refLines = refs.filter((r) => r.v >= lo && r.v <= hi).map((r) => `<line x1="${padL}" x2="${W - padR}" y1="${Y(r.v)}" y2="${Y(r.v)}" stroke="${r.c}" stroke-dasharray="3 3"/><text x="${W - padR}" y="${Number(Y(r.v)) - 2}" font-size="9" fill="${r.c}" text-anchor="end">${r.t}</text>`).join('');
    const last = vals.filter((v) => v != null).pop();
    return `<text x="0" y="${top + 14}" font-size="11" font-weight="600" fill="#14212e">${label}</text>
      <text x="0" y="${top + 28}" font-size="11" fill="#5d6b78">${last != null ? `${Math.round(last)} ${unit}` : ''}</text>
      <rect x="${padL}" y="${top}" width="${W - padL - padR}" height="${rowH}" fill="#f3f5f7" rx="4"/>${refLines}
      <polyline points="${pts}" fill="none" stroke="${color}" stroke-width="2.2" stroke-linejoin="round"/>`;
  };
  const g = hrs.map((h) => h.gust), z = hrs.map((h) => h.z), tp = hrs.map((h) => h.temp);
  const num = (a) => a.filter((v) => v != null);
  const zl = Math.min(...num(z), t.summitAltitude) - 200, zh = Math.max(...num(z), t.summitAltitude) + 200;
  const tl = Math.min(...num(tp), 0) - 2, th = Math.max(...num(tp), 0) + 2;
  const svgH = 3 * (rowH + 8) + 18;
  const ticks = hrs.map((h, i) => (i % 2 === 0 ? `<text x="${X(i)}" y="${svgH - 2}" font-size="9" fill="#5d6b78" text-anchor="middle">${new Date(h.t).getHours()}</text>` : '')).join('');
  return `<p class="small" style="margin:10px 0 2px"><b>${d === 0 ? 'Heute' : 'Morgen'} ${fmtDate(win.start)}</b></p>
    <svg class="wxchart" viewBox="0 0 ${W} ${svgH}" role="img" aria-label="Stundenverlauf ${d === 0 ? 'heute' : 'morgen'}">
      ${row(0, 'Böen', 'km/h', g, 0, Math.max(80, ...num(g)), '#0b63ce', [{ v: 45, c: '#e7a700', t: '45' }, { v: 70, c: '#e0262f', t: '70' }])}
      ${row(1, '0° Grenze', 'm', z, zl, zh, '#7a4fd0', [{ v: t.summitAltitude, c: '#14212e', t: 'Gipfel' }])}
      ${row(2, 'Temp.', '°C', tp, tl, th, '#e0262f', [{ v: 0, c: '#5d6b78', t: '0 °C' }])}
      ${ticks}</svg>`;
}

/** Höhenprofil mit Ampelfarben pro Abschnitt. */
function profileSVG(t, a) {
  const W = 320, H = 92, pad = 4, total = t.lengthM || 1;
  const hs = t.samples.map((s) => s.h);
  const lo = Math.min(...hs), hi = Math.max(...hs), span = Math.max(50, hi - lo);
  const X = (i) => (pad + (t.cum[i] / total) * (W - 2 * pad)).toFixed(1);
  const Y = (h) => (H - 16 - ((h - lo) / span) * (H - 30)).toFixed(1);
  let area = `M${X(0)} ${H - 16}`;
  t.samples.forEach((s, i) => { area += `L${X(i)} ${Y(s.h)}`; });
  area += `L${X(t.samples.length - 1)} ${H - 16}Z`;
  let lines = '';
  for (let i = 1; i < t.samples.length; i++) {
    if (t.cum[i] === t.cum[i - 1]) continue;
    lines += `<path d="M${X(i - 1)} ${Y(t.samples[i - 1].h)}L${X(i)} ${Y(t.samples[i].h)}" stroke="${VCOL[a.samples[i].verdict]}" stroke-width="3.5" stroke-linecap="round"/>`;
  }
  return `<svg class="profile" viewBox="0 0 ${W} ${H}" role="img" aria-label="Höhenprofil von ${lo} bis ${hi} m">
    <path d="${area}" fill="#eef2f5"/>${lines}
    <text x="${pad}" y="11" font-size="10" fill="#5d6b78">${hi} m</text>
    <text x="${pad}" y="${H - 3}" font-size="10" fill="#5d6b78">${lo} m</text>
    <text x="${W - pad}" y="${H - 3}" font-size="10" fill="#5d6b78" text-anchor="end">${(total / 1000).toFixed(1)} km</text></svg>`;
}

function renderTours() {
  const row = (t) => {
    const v = st.assess.get(t.id).verdict;
    return `<button class="tourrow" data-tour="${esc(t.id)}" aria-label="${esc(`${t.summit}, ${t.name}, ${C.VERDICT_DE[v]}`)}">
      <span class="dot d${v}"></span><span><b>${esc(t.summit)} ${t.summitAltitude} m</b><small>${esc(t.name)} · ${esc(t.regionName || '')}</small>${v !== C.GOOD ? `<small class="rowwhy">${esc(C.mainReason(st.assess.get(t.id)))}</small>` : ''}</span><span class="sac">${esc(t.difficulty ?? '')}</span></button>`;
  };
  $('toursBody').innerHTML = st.areas.map((area) => {
    const list = st.tours.filter((t) => t.area === area)
      .sort((a, b) => st.assess.get(a.id).verdict - st.assess.get(b.id).verdict || a.summit.localeCompare(b.summit));
    const off = store.get(`sn.offline.${area}`);
    return `<h2 class="sect">${esc(area)} <span>${list.length} Touren</span></h2>
      <div class="offline"><span>${off ? `Offline gespeichert am ${fmtDate(new Date(off.at))}` : 'Karte für unterwegs ohne Netz speichern'}</span>
      <button class="btn secondary" data-offline="${esc(area)}">${off ? 'Aktualisieren' : 'Speichern'}</button></div>
      ${list.map(row).join('')}`;
  }).join('') + `<p class="small">${esc(st.source)}</p>`;
}

// ---------- Tabs und Bedienung ----------

function showTab(tab) {
  document.querySelectorAll('.view').forEach((v) => v.classList.toggle('active', v.id === `view-${tab}`));
  document.querySelectorAll('.tabbar button').forEach((b) => (b.dataset.tab === tab ? b.setAttribute('aria-current', 'page') : b.removeAttribute('aria-current')));
  if (tab === 'map') setTimeout(() => map.invalidateSize(), 0);
}

function bind() {
  $('tabbar').addEventListener('click', (e) => { const b = e.target.closest('[data-tab]'); if (b) showTab(b.dataset.tab); });
  $('chipBulletin').addEventListener('click', () => showTab('bulletin'));
  $('btnRefresh').addEventListener('click', loadConditions);
  $('btnLayers').addEventListener('click', (e) => { e.stopPropagation(); $('layers').hidden = !$('layers').hidden; });
  $('lySlope').addEventListener('change', (e) => { e.target.checked ? slopeLayer.addTo(map) : slopeLayer.remove(); store.set('sn.slope', e.target.checked); });
  $('lyTours').addEventListener('change', (e) => { e.target.checked ? allLayer.addTo(map) : allLayer.remove(); });
  $('btnLocate').addEventListener('click', locateOnce);

  $('toursBody').addEventListener('click', (e) => { const b = e.target.closest('[data-tour]'); if (b) { showTab('map'); select(b.dataset.tour, true); } });
  $('sheetBody').addEventListener('click', (e) => {
    const b = e.target.closest('[data-act]');
    if (b) startNav(b.dataset.act === 'sim');
    const r = e.target.closest('[data-tour]');
    if (r) { select(r.dataset.tour, true); $('sheetBody').scrollTop = 0; }
    const link = e.target.closest('[data-from]');
    if (link) showStretch(Number(link.dataset.from), Number(link.dataset.to));
  });
  initSheetDrag();
  $('navStop').addEventListener('click', () => stopNav());
  $('navVoice').addEventListener('click', (e) => {
    st.voice = !st.voice;
    e.target.textContent = st.voice ? 'Ton an' : 'Ton aus';
    e.target.setAttribute('aria-pressed', st.voice);
    if (!st.voice) window.speechSynthesis?.cancel();
  });
  $('navSpeed').addEventListener('click', (e) => {
    if (!st.nav) return;
    st.nav.speed = st.nav.speed >= 4 ? 1 : st.nav.speed * 2;
    e.target.textContent = `Tempo ${st.nav.speed}×`;
  });
  for (const id of ['sheetBody', 'bulletinBody']) {
    $(id).addEventListener('click', (e) => { const b = e.target.closest('[data-day]'); if (b) setDay(Number(b.dataset.day)); });
  }
  $('toursBody').addEventListener('click', (e) => { const b = e.target.closest('[data-offline]'); if (b) saveOffline(b.dataset.offline, b); });
  $('btnSOS').addEventListener('click', () => showSOS());
  $('navSOS').addEventListener('click', () => showSOS());
  $('modal').addEventListener('click', (e) => { if (e.target.id === 'modal' || e.target.closest('[data-close]')) closeModal(); });
  $('logBody').addEventListener('click', onLogClick);
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState !== 'visible') return;
    if (st.nav) requestWakeLock();
    refreshIfNeeded();
  });
  window.addEventListener('pageshow', refreshIfNeeded);
  window.addEventListener('online', () => loadConditions());
  setInterval(refreshIfNeeded, 5 * 60e3);
}

function locateOnce() {
  if (!navigator.geolocation) return;
  navigator.geolocation.getCurrentPosition((p) => {
    const ll = [p.coords.latitude, p.coords.longitude];
    setMe(ll);
    map.setView(ll, Math.max(map.getZoom(), 15));
  }, () => alertBox('Position nicht verfügbar. Standortzugriff für Safari erlauben.'), { enableHighAccuracy: true, timeout: 15000 });
}

function setMe(ll) {
  if (!meMarker) meMarker = L.marker(ll, { icon: L.divIcon({ className: '', html: '<div class="me"></div>', iconSize: [20, 20], iconAnchor: [10, 10] }), interactive: false, zIndexOffset: 1000 }).addTo(map);
  else meMarker.setLatLng(ll);
}

function alertBox(text) {
  const b = $('navBanner');
  b.hidden = false;
  b.style.setProperty('--bar', 'var(--caution)');
  b.innerHTML = `<div class="main" style="font-size:17px">${esc(text)}</div>`;
  setTimeout(() => { if (!st.nav) b.hidden = true; }, 4000);
}

// ---------- Navigation ----------

let wakeLock = null;
async function requestWakeLock() {
  try { wakeLock = await navigator.wakeLock?.request('screen'); } catch { wakeLock = null; }
}

function say(text) {
  if (!st.voice || !('speechSynthesis' in window)) return;
  const u = new SpeechSynthesisUtterance(text);
  u.lang = 'de-CH';
  const v = speechSynthesis.getVoices().find((x) => x.lang === 'de-CH') || speechSynthesis.getVoices().find((x) => x.lang.startsWith('de'));
  if (v) u.voice = v;
  speechSynthesis.speak(u);
}

function startNav(simulate) {
  const t = selTour();
  if (!t) return;
  const a = st.assess.get(t.id);
  st.nav = { tour: t, a, simulate, idx: null, lastWarned: -1, offAnnounced: false, speed: 1, timer: null, watch: null, sim: 0, track: [], started: Date.now() };
  document.getElementById('app').classList.add('nav-on');
  $('sheet').hidden = true; $('topbar').hidden = true; $('layers').hidden = true;
  $('navBanner').hidden = false; $('navPanel').hidden = false; $('navSpeed').hidden = !simulate;
  $('navSpeed').textContent = 'Tempo 1×';
  map.invalidateSize();
  requestWakeLock();
  say(`Tour gestartet. ${t.summit}. Empfehlung: ${C.VERDICT_DE[a.verdict]}.`);
  renderNav();
  if (simulate) {
    st.nav.timer = setInterval(() => {
      const n = st.nav;
      n.sim += n.speed;
      if (n.sim >= t.samples.length) { say('Ende der Route erreicht.'); stopNav(); return; }
      const s = t.samples[n.sim];
      onPosition(s.lat, s.lon, 5);
    }, 700);
  } else if (navigator.geolocation) {
    st.nav.watch = navigator.geolocation.watchPosition(
      (p) => onPosition(p.coords.latitude, p.coords.longitude, p.coords.accuracy),
      () => { $('navBanner').innerHTML = '<div class="main">Kein GPS</div><div class="ph">Standortzugriff für Safari erlauben und im Freien versuchen.</div>'; },
      { enableHighAccuracy: true, maximumAge: 2000, timeout: 20000 },
    );
  }
}

function stopNav() {
  const n = st.nav;
  if (!n) return;
  if (n.track.length > 2) setTimeout(() => offerLog(n), 300);
  clearInterval(n.timer);
  if (n.watch != null) navigator.geolocation.clearWatch(n.watch);
  window.speechSynthesis?.cancel();
  wakeLock?.release?.().catch(() => {});
  wakeLock = null;
  st.nav = null;
  document.getElementById('app').classList.remove('nav-on');
  $('sheet').hidden = false; $('topbar').hidden = false;
  $('navBanner').hidden = true; $('navPanel').hidden = true;
  if (meMarker) { meMarker.remove(); meMarker = null; }
  map.invalidateSize();
  drawRoutes(true);
}

function onPosition(lat, lon, accuracy) {
  const n = st.nav;
  if (!n || accuracy > 100) return;
  const t = n.tour;
  const p = C.locate(lat, lon, t, n.idx);
  if (!p) return;
  n.idx = p.index;
  n.pos = p;
  const lastPt = n.track[n.track.length - 1];
  if (!lastPt || Math.hypot((lastPt[0] - lat) * 111320, (lastPt[1] - lon) * 75800) > 20) n.track.push([lat, lon, Math.round(t.samples[p.index].h), Date.now()]);
  n.last = [lat, lon];
  setMe([lat, lon]);
  map.panTo([lat, lon], { animate: true });
  if (map.getZoom() < 15) map.setZoom(15);

  if (p.offRoute) {
    if (!n.offAnnounced) say(`Route verlassen. Abstand ${Math.round(p.distanceToRoute)} Meter.`);
    n.offAnnounced = true;
  } else n.offAnnounced = false;

  const w = C.upcomingWarning(p.index, t, n.a);
  n.warn = w;
  if (w && w.sample.index > n.lastWarned + 1) {
    const s = t.samples[w.sample.index];
    const dir = s.aspect ? `, ${C.ASPECT_SPOKEN[s.aspect]}` : '';
    const dist = w.distance < 30 ? 'Jetzt' : `In ${Math.round(w.distance / 10) * 10} Metern`;
    if (navigator.vibrate) navigator.vibrate(w.sample.verdict === C.AVOID ? [300, 150, 300] : 200);
    say(w.sample.verdict === C.AVOID
      ? `Achtung. ${dist} kritischer Hang, ${Math.round(w.sample.slope)} Grad${dir}. Gemäss Bulletin meiden oder umkehren.`
      : `Vorsicht. ${dist} steiler Hang, ${Math.round(w.sample.slope)} Grad${dir}. Einzeln gehen, Abstände einhalten.`);
  }
  if (w) n.lastWarned = w.sample.index;
  renderNav();
}

function renderNav() {
  const n = st.nav;
  if (!n) return;
  const t = n.tour;
  const s = n.idx != null ? t.samples[n.idx] : null;
  const v = n.idx != null ? n.a.samples[n.idx].verdict : C.GOOD;
  const b = $('navBanner');
  b.style.setProperty('--bar', VCOL[v]);
  if (!s) {
    b.innerHTML = `<div class="ph">${n.simulate ? 'Simulation' : 'GPS'}</div><div class="main">Position wird gesucht …</div>`;
  } else if (n.pos?.offRoute) {
    b.style.setProperty('--bar', 'var(--avoid)');
    b.innerHTML = `<div class="ph">Navigation</div><div class="main">Route verlassen</div><div>Abstand ${Math.round(n.pos.distanceToRoute)} m zur geplanten Spur</div>`;
  } else {
    let warn = '<div class="ph" style="margin-top:4px">Keine kritischen Hänge in den nächsten 150 m</div>';
    if (n.warn) {
      const ws = n.warn.sample, wt = t.samples[ws.index];
      warn = `<span class="warnline" style="background:${VCOL[ws.verdict]}">${n.warn.distance < 30 ? 'Jetzt' : `In ${Math.round(n.warn.distance)} m`}: ${Math.round(ws.slope)}° ${C.ASPECT_DE[wt.aspect] || ''}${ws.inCore ? ', Kernzone' : ''}, ${ws.limit ? `Grenze ${ws.limit}°` : 'keine Touren'}</span>`;
    }
    b.innerHTML = `<div class="ph">${n.simulate ? 'Simulation · ' : ''}${C.VERDICT_DE[v]}</div>
      <div class="main">Hang ${Math.round(n.a.samples[n.idx].slope)}° · ${C.ASPECT_DE[s.aspect] || 'flach'} · ${s.h} m</div>${warn}`;
  }
  $('navStats').innerHTML = `${stat(s ? `${s.h} m` : '–', 'Höhe')}${stat(s ? Math.max(0, t.summitAltitude - s.h) : '–', 'Hm bis Gipfel')}${stat(esc(t.difficulty ?? '–'), 'SAC')}`;
}

// ---------- Modal ----------

function openModal(html) { $('modalBox').innerHTML = html; $('modal').hidden = false; }
function closeModal() { $('modal').hidden = true; $('modalBox').innerHTML = ''; }

// ---------- Notfall ----------

function showSOS() {
  const render = (lat, lon, acc) => {
    const has = lat != null;
    const lv = has ? C.wgs84ToLV95(lat, lon) : null;
    const text = has ? `Notfall Skitour. Position: ${lat.toFixed(5)}, ${lon.toFixed(5)} (LV95 ${lv.e} / ${lv.n})${acc ? `, Genauigkeit ${Math.round(acc)} m` : ''}. https://map.geo.admin.ch/?lang=de&center=${lv.e},${lv.n}&z=10&crosshair=marker` : '';
    openModal(`<h2>Notfall</h2>
      <div class="coords">${has ? `${lat.toFixed(5)} N, ${lon.toFixed(5)} O<br>LV95 ${lv.e} / ${lv.n}${acc ? `<br><span class="small">Genauigkeit ${Math.round(acc)} m</span>` : ''}` : 'Position wird bestimmt …'}</div>
      <div class="stack">
        <a class="btn call" href="tel:1414">Rega anrufen: 1414</a>
        <a class="btn call" href="tel:112">Notruf 112</a>
        ${has ? '<button class="btn light" id="sosShare">Position teilen</button>' : ''}
        <button class="btn light" data-close>Schliessen</button>
      </div>
      <p class="small" style="margin-top:10px">Ruhig bleiben, Unfallort sichern, Verschüttete sofort mit LVS suchen. Ohne Netz: Notruf 112 versuchen, er nutzt jedes verfügbare Netz.</p>`);
    $('sosShare')?.addEventListener('click', async () => {
      try { if (navigator.share) { await navigator.share({ text }); return; } } catch { return; }
      location.href = `sms:?&body=${encodeURIComponent(text)}`;
    });
  };
  const n = st.nav;
  if (n?.last) render(n.last[0], n.last[1], null); else render(null);
  navigator.geolocation?.getCurrentPosition(
    (p) => { if (!$('modal').hidden) render(p.coords.latitude, p.coords.longitude, p.coords.accuracy); },
    () => {}, { enableHighAccuracy: true, timeout: 15000, maximumAge: 10000 },
  );
}

// ---------- Offline Paket ----------

async function saveOffline(area, btn) {
  const tours = st.tours.filter((t) => t.area === area);
  const pts = tours.flatMap((t) => t.samples);
  const pad = 0.01;
  const b = { west: Math.min(...pts.map((p) => p.lon)) - pad, east: Math.max(...pts.map((p) => p.lon)) + pad,
    south: Math.min(...pts.map((p) => p.lat)) - pad, north: Math.max(...pts.map((p) => p.lat)) + pad };
  const tiles = C.tilesFor(b, 11, 15);
  const urls = tiles.flatMap(({ z, x, y }) => [TILES.winter, TILES.slope].map((u) => u.replace('{z}', z).replace('{x}', x).replace('{y}', y)));
  if (!('caches' in window)) { btn.textContent = 'Nicht möglich'; return; }
  const cache = await caches.open('skinavi-tiles');
  let done = 0, failed = 0;
  btn.disabled = true;
  const queue = [...urls];
  const worker = async () => {
    while (queue.length) {
      const u = queue.shift();
      try {
        if (!(await cache.match(u))) {
          const res = await fetch(u, { mode: 'no-cors' });
          await cache.put(u, res);
        }
      } catch { failed++; }
      done++;
      if (done % 10 === 0 || done === urls.length) btn.textContent = `${Math.round((done / urls.length) * 100)} %`;
    }
  };
  await Promise.all(Array.from({ length: 6 }, worker));
  store.set(`sn.offline.${area}`, { at: Date.now(), tiles: urls.length, failed });
  btn.disabled = false;
  renderTours();
}

// ---------- Tourenbuch ----------

const OBS = ['Wummgeräusche', 'Risse in der Schneedecke', 'Frische Lawinen', 'Triebschnee', 'Nassschnee', 'Gute Verhältnisse'];
const logList = () => store.get('sn.log') || [];

function trackLength(tr) {
  let d = 0;
  for (let i = 1; i < tr.length; i++) d += Math.hypot((tr[i][0] - tr[i - 1][0]) * 111320, (tr[i][1] - tr[i - 1][1]) * 75800);
  return d;
}

function offerLog(n) {
  const mins = Math.round((Date.now() - n.started) / 60000);
  openModal(`<h2>Ins Tourenbuch?</h2>
    <p>${esc(n.tour.summit)}${n.simulate ? ' (Simulation)' : ''} · ${(trackLength(n.track) / 1000).toFixed(1)} km · ${mins} min</p>
    <p class="small">Was hast du beobachtet?</p>
    <div class="checks">${OBS.map((o, i) => `<label><input type="checkbox" value="${i}">${o}</label>`).join('')}</div>
    <textarea id="logNote" placeholder="Notizen, zum Beispiel Schneequalität oder Spuranlage"></textarea>
    <div class="btnrow"><button class="btn light" data-close>Verwerfen</button><button class="btn primary" id="logSave">Speichern</button></div>`);
  $('logSave').addEventListener('click', () => {
    const obs = [...$('modalBox').querySelectorAll('.checks input:checked')].map((c) => OBS[Number(c.value)]);
    const list = logList();
    list.unshift({ id: String(Date.now()), tourId: n.tour.id, summit: n.tour.summit, name: n.tour.name, sim: n.simulate,
      date: n.started, mins, track: n.track, obs, note: $('logNote').value.trim(), verdict: n.a.verdict });
    store.set('sn.log', list.slice(0, 100));
    closeModal();
    renderLog();
  });
}

function renderLog() {
  const list = logList();
  $('logBody').innerHTML = list.length ? list.map((e) => `<div class="card logentry">
      <h3>${esc(e.summit)}${e.sim ? ' · Simulation' : ''}</h3>
      <div class="meta">${fmtDate(new Date(e.date))} ${new Date(e.date).getFullYear()}, ${fmtTime(new Date(e.date))} · ${(trackLength(e.track) / 1000).toFixed(1)} km · ${e.mins} min · Ampel ${C.VERDICT_DE[e.verdict]}</div>
      <div class="small">${esc(e.name)}</div>
      ${e.obs.length ? `<div class="tags">${e.obs.map((o) => `<span>${esc(o)}</span>`).join('')}</div>` : ''}
      ${e.note ? `<p class="pre">${esc(e.note)}</p>` : ''}
      <div class="rowbtns"><button class="btn secondary" data-gpx="${esc(e.id)}">GPX speichern</button><button class="btn light" data-del="${esc(e.id)}">Löschen</button></div>
    </div>`).join('')
    : '<div class="card"><h2>Noch keine Einträge</h2><p>Nach jeder Tour (oder Simulation) kannst du den Track mit deinen Beobachtungen speichern. Die Einträge bleiben nur auf diesem Gerät.</p></div>';
}

function onLogClick(e) {
  const del = e.target.closest('[data-del]');
  if (del) {
    store.set('sn.log', logList().filter((x) => x.id !== del.dataset.del));
    renderLog();
    return;
  }
  const g = e.target.closest('[data-gpx]');
  if (!g) return;
  const entry = logList().find((x) => x.id === g.dataset.gpx);
  if (!entry) return;
  const pts = entry.track.map(([la, lo, h, t]) => `<trkpt lat="${la.toFixed(6)}" lon="${lo.toFixed(6)}"><ele>${h}</ele><time>${new Date(t).toISOString()}</time></trkpt>`).join('');
  const gpx = `<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1" creator="SkiNavi" xmlns="http://www.topografix.com/GPX/1/1"><trk><name>${esc(entry.summit)}</name><trkseg>${pts}</trkseg></trk></gpx>`;
  const url = URL.createObjectURL(new Blob([gpx], { type: 'application/gpx+xml' }));
  const a = document.createElement('a');
  a.href = url;
  a.download = `SkiNavi ${entry.summit} ${new Date(entry.date).toISOString().slice(0, 10)}.gpx`.replace(/[^\p{L}\p{N} ._-]/gu, '');
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 5000);
}

// ---------- Start ----------

async function main() {
  $('version').textContent = `Version ${VERSION}`;
  initMap();
  bind();
  try { await loadTours(); } catch { $('sheetBody').innerHTML = '<p>Tourendaten konnten nicht geladen werden.</p>'; }
  recompute();
  renderAll();
  renderLog();
  loadConditions();
  if ('serviceWorker' in navigator && location.protocol === 'https:') navigator.serviceWorker.register('sw.js').catch(() => {});
}

main();
