import * as C from './core.js';

const VERSION = '0.2.0';
// Wetterpunkt pro Gebiet (Punktprognose Open Meteo)
const AREA_WX = {
  'Stoos und Fronalpstock': { lat: 46.969, lon: 8.638, elevation: 1900, label: 'Fronalpstock 1900 m' },
  Mythen: { lat: 47.031, lon: 8.687, elevation: 1700, label: 'Mythen 1700 m' },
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

async function loadConditions() {
  const win = C.tourWindow();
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
        st.weather.set(area, C.condenseWeather(json, win.start, win.end)); st.weatherAt = new Date(); st.weatherErr = null;
      } catch {
        const c = store.get(key);
        try { st.weather.set(area, C.condenseWeather(c.raw, win.start, win.end)); st.weatherAt = new Date(c.at); st.weatherErr = 'offline, gespeicherter Stand'; } catch { st.weatherErr = 'Wetter nicht verfügbar'; }
      }
    }),
  ]);
  recompute();
  renderAll();
}

function recompute() {
  st.assess.clear();
  for (const t of st.tours) st.assess.set(t.id, C.assess(t, st.bulletins.get(t.regionID) || null, st.weather.get(t.area) || null));
}

const selTour = () => st.tours.find((t) => t.id === st.sel);
const selBulletin = () => st.bulletins.get(selTour()?.regionID) || null;
const selWeather = () => st.weather.get(selTour()?.area) || null;

// ---------- Karte ----------

let map, slopeLayer, allLayer, selLayer, meMarker;

function initMap() {
  map = L.map('map', { zoomControl: false, attributionControl: true, maxBounds: [[45.7, 5.8], [47.9, 10.6]] })
    .setView([47.0, 8.69], 12);
  L.tileLayer(TILES.winter, { maxZoom: 18, attribution: '©swisstopo · SLF · Open Meteo' }).addTo(map);
  slopeLayer = L.tileLayer(TILES.slope, { maxZoom: 18, opacity: 0.45 });
  if (store.get('sn.slope') !== false) slopeLayer.addTo(map); else $('lySlope').checked = false;
  allLayer = L.layerGroup().addTo(map);
  selLayer = L.layerGroup().addTo(map);
  map.on('click', () => { $('layers').hidden = true; });
}

function drawRoutes(fit) {
  allLayer.clearLayers();
  selLayer.clearLayers();
  for (const t of st.tours) {
    if (t.id === st.sel) continue;
    for (const part of t.parts) {
      const ll = part.map((s) => [s.lat, s.lon]);
      L.polyline(ll, { color: '#3c4650', weight: 2.5, dashArray: '6 5', opacity: 0.8 }).addTo(allLayer);
      L.polyline(ll, { color: '#000', weight: 18, opacity: 0 }).on('click', (e) => { L.DomEvent.stop(e); select(t.id, true); }).addTo(allLayer);
    }
  }
  const t = selTour();
  if (!t) return;
  const a = st.assess.get(t.id);
  let off = 0;
  const bounds = [];
  for (const part of t.parts) {
    let i = 0;
    while (i < part.length - 1) {
      const v = a.samples[off + i].verdict;
      let j = i + 1;
      while (j < part.length - 1 && a.samples[off + j].verdict === v) j++;
      const ll = part.slice(i, j + 1).map((s) => [s.lat, s.lon]);
      bounds.push(...ll);
      L.polyline(ll, { color: '#fff', weight: 10, opacity: 1, lineCap: 'round' }).addTo(selLayer);
      L.polyline(ll, { color: VCOL[v], weight: 6, opacity: 1, lineCap: 'round' }).addTo(selLayer);
      i = j;
    }
    off += part.length;
  }
  const top = t.samples.reduce((m, s) => (s.h > m.h ? s : m));
  L.circleMarker([top.lat, top.lon], { radius: 6, color: '#fff', weight: 2, fillColor: '#14212e', fillOpacity: 1 })
    .bindTooltip(`${esc(t.summit)} ${t.summitAltitude} m`, { permanent: true, direction: 'top', offset: [0, -6] }).addTo(selLayer);
  if (fit && bounds.length) {
    const sheetH = $('sheet').offsetHeight || 260;
    map.fitBounds(bounds, { paddingTopLeft: [30, 90], paddingBottomRight: [30, sheetH + 20], maxZoom: 15 });
  }
}

function select(id, fit) {
  if (st.nav) return;
  st.sel = id;
  store.set('sn.sel', id);
  drawRoutes(fit);
  renderChip();
  renderSheet();
  renderTours();
  renderBulletin();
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
  $('chipBulletin').innerHTML = `${levelIcon(r?.level)}<span><b>${r ? `Gefahr ${C.LEVEL_DE[r.level]}` : esc(st.bulletinErr || 'Bulletin wird geladen …')}</b>
    <small>${b ? `Region ${esc(b.regionName)}` : ''}${w ? ` · Böen ${Math.round(w.gust)} km/h · 0° ${Math.round(w.freezing)} m` : ''}</small></span>`;
}

function stat(v, l) { return `<div><b>${v}</b><span>${l}</span></div>`; }

function renderSheet() {
  const t = selTour();
  if (!t) { $('sheetBody').innerHTML = '<p>Keine Touren geladen.</p>'; return; }
  const a = st.assess.get(t.id);
  const maxSlope = Math.round(Math.max(...a.samples.map((s) => s.slope)));
  $('sheetBody').innerHTML = `
    <div class="verdict v${a.verdict}">
      <h2>${C.VERDICT_DE[a.verdict]}: ${esc(t.summit)} ${t.summitAltitude} m</h2>
      <p class="sub">${esc(t.name)}${t.difficulty ? ` · ${esc(t.difficulty)}` : ''}</p>
      <p>${C.VERDICT_ADVICE[a.verdict]}</p>
    </div>
    <div class="btnrow">
      <button class="btn primary" data-act="start">Tour starten</button>
      <button class="btn secondary" data-act="sim">Simulieren</button>
    </div>
    <div class="kv">${stat(t.ascent ?? '–', 'Hm Aufstieg')}${stat(esc(t.ascentTime ?? '–'), 'Aufstieg')}${stat(`${maxSlope}°`, 'steilste Stelle')}${stat(`${(t.lengthM / 1000).toFixed(1)} km`, 'Länge')}</div>
    <ul class="reasons">${a.reasons.map((r) => `<li><span class="dot d${r.verdict}"></span><span>${esc(r.text)}</span></li>`).join('')}</ul>
    ${t.sacUrl ? `<a class="link" href="${esc(t.sacUrl)}" target="_blank" rel="noopener">Beschreibung im SAC Tourenportal ›</a>` : ''}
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
  const win = C.tourWindow();
  const first = selTour()?.regionID;
  const list = [...st.bulletins.values()].sort((a, b) => (b.regionID === first) - (a.regionID === first) || a.regionName.localeCompare(b.regionName));
  let html = list.length ? list.map(bulletinCard).join('')
    : `<div class="card"><h2>${esc(st.bulletinErr || 'Bulletin wird geladen …')}</h2><p class="small">Ohne Bulletin bewertet SkiNavi nur das Gelände.</p></div>`;
  html += `<p class="small">Lawinenbulletin: <a href="https://www.slf.ch/de/lawinenbulletin-und-schneesituation.html" target="_blank" rel="noopener">WSL Institut für Schnee und Lawinenforschung SLF</a>, CC BY 4.0${st.bulletinAt ? ` · Stand ${fmtTime(st.bulletinAt)}` : ''}${st.bulletinErr ? ` · ${esc(st.bulletinErr)}` : ''}</p>`;
  html += `<h2 class="sect">Wetter im Tourenfenster ${fmtDate(win.start)}, ${fmtTime(win.start)} bis ${fmtTime(win.end)}</h2>`;
  html += st.areas.map((a) => weatherCard(a, st.weather.get(a))).join('');
  html += `<p class="small">Wetter: Open Meteo, CC BY 4.0${st.weatherErr ? ` · ${esc(st.weatherErr)}` : ''}</p>`;
  $('bulletinBody').innerHTML = html;
}

function renderTours() {
  const row = (t) => {
    const v = st.assess.get(t.id).verdict;
    return `<button class="tourrow" data-tour="${esc(t.id)}" aria-label="${esc(`${t.summit}, ${t.name}, ${C.VERDICT_DE[v]}`)}">
      <span class="dot d${v}"></span><span><b>${esc(t.summit)} ${t.summitAltitude} m</b><small>${esc(t.name)} · ${esc(t.regionName || '')}</small></span><span class="sac">${esc(t.difficulty ?? '')}</span></button>`;
  };
  $('toursBody').innerHTML = st.areas.map((area) => {
    const list = st.tours.filter((t) => t.area === area)
      .sort((a, b) => st.assess.get(a.id).verdict - st.assess.get(b.id).verdict || a.summit.localeCompare(b.summit));
    return `<h2 class="sect">${esc(area)} <span>${list.length} Touren</span></h2>${list.map(row).join('')}`;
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
  $('grab').addEventListener('click', () => { const s = $('sheet'); s.classList.toggle('full'); s.classList.toggle('peek'); });
  $('toursBody').addEventListener('click', (e) => { const b = e.target.closest('[data-tour]'); if (b) { showTab('map'); select(b.dataset.tour, true); } });
  $('sheetBody').addEventListener('click', (e) => {
    const b = e.target.closest('[data-act]');
    if (b) startNav(b.dataset.act === 'sim');
  });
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
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' && st.nav) requestWakeLock(); });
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
  st.nav = { tour: t, a, simulate, idx: null, lastWarned: -1, offAnnounced: false, speed: 1, timer: null, watch: null, sim: 0 };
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

// ---------- Start ----------

async function main() {
  $('version').textContent = `Version ${VERSION}`;
  initMap();
  bind();
  try { await loadTours(); } catch { $('sheetBody').innerHTML = '<p>Tourendaten konnten nicht geladen werden.</p>'; }
  recompute();
  renderAll();
  loadConditions();
  if ('serviceWorker' in navigator && location.protocol === 'https:') navigator.serviceWorker.register('sw.js').catch(() => {});
}

main();
