import './style.css';
import { Detail } from './detail.js';
import { labelTowns, makeMap, pin, Popup, Radar } from './map.js';
import { drawPlace, drawStart, fairest, markDay, whenBest } from './place.js';
import { comesFrom, css, inkOn, colour, layers, read } from './scales.js';
import { $, clock, compass, dayName, h, keep, prefs, show, svg, unit, withUnit } from './say.js';
import towns from './towns.json';
import { pointForecast } from './point.js';
import { Frames } from './weather.js';
import { Week } from './week.js';

const HOUR = 36e5;
const main = ['wind', 'gust', 'rain', 'radar', 'wave', 'swell'], more = ['temp', 'cloud', 'press', 'sea', 'current'];
const small = matchMedia('(max-width: 899px)');
const store = 'caches' in window ? caches.open('nagi-forecasts').catch(() => null) : Promise.resolve(null);
const engine = new Promise((ok, no) => {
  const s = h('script', { src: `engine.js?${BUILD}`, onload: () => ok(window.nagiEngine), onerror: () => no(Error('engine')) });
  document.head.append(s);
});
const ask = async (name, ...args) => {
  const r = JSON.parse(await (await engine)[name](...args));
  if (r.error) throw Error(r.error);
  return r.ok;
};
const distance = (a, b, c, d) => Math.hypot((a - c) * 111, (b - d) * 111 * Math.cos((a * Math.PI) / 180));

class App {
  prefs = prefs;
  spot = null;
  forecast = null;
  time = Date.now();
  extras = {};
  layer = layers[prefs.layer] ? prefs.layer : 'wind';

  /** The clock at the chosen place, or here. */
  wall = (t) => {
    const q = this.forecast?.hours;
    if (!q) return t - new Date(t).getTimezoneOffset() * 6e4;
    const i = Math.min(q.length - 1, Math.max(0, Math.floor((t - q[0].t) / HOUR)));
    return t + q[i].l - q[i].t;
  };

  async start() {
    document.documentElement.classList.toggle('large', prefs.large);
    this.frames = new Frames(new URL('wx/', location.href).href);
    this.week = new Week((t) => { this.stop(); this.setTime(t); });
    this.detail = new Detail(this);
    this.buttons();
    this.drawLayers();
    const spot = prefs.spot;
    if (spot) this.spot = spot;
    drawStart(this);
    this.opened = this.frames.open();
    this.frames.gone = () => this.newMaps();
    const maps = await this.opened.catch(() => null);
    if (maps && Date.now() / 1000 - maps.generated > 12 * 3600) this.say('These weather maps are more than 12 hours old. Newer ones have not arrived yet.');
    const wide = innerWidth > 899;
    const view = makeMap(this.frames, spot ? { center: [spot.lon, spot.lat], zoom: 7 } : { center: wide ? [131, -28] : [134, -27], zoom: wide ? Math.min(4.3, 3.7 + (innerWidth - 900) / 1200) : 2.9 },
      'Weather: <a href="https://open-meteo.com/" target="_blank">Open-Meteo</a>');
    this.map = view.map;
    this.weather = view.weather;
    this.radar = new Radar(this.map);
    window.nagi = this; // For checking from the console.
    this.pad();
    if (spot) this.map.jumpTo({ center: [spot.lon, spot.lat] });
    else this.map.fitBounds([[113, -43.8], [154, -10.5]], { padding: 14, animate: false });
    this.map.on('load', () => {
      this.setLayer(this.layer);
      if (this.spot) this.pinAt(this.spot);
    });
    this.map.on('click', (e) => this.peekAt(e.lngLat));
    if (maps) {
      this.range();
      this.setTime(Math.max(this.week.from, Date.now()));
    } else this.say('The weather map could not be loaded. Forecasts for places still work.');
    this.choices = JSON.parse((await engine).choices());
    if (spot) await this.load();
    new ResizeObserver(() => this.pad()).observe($('week'));
    small.addEventListener('change', () => this.pad());
    setInterval(() => this.refresh(), 5 * 6e4);
    document.addEventListener('visibilitychange', () => document.hidden || this.refresh());
    // Without internet at the start there is no map to bring back to life.
    addEventListener('online', () => (maps ? this.spot && this.load() : location.reload()));
    addEventListener('offline', () => this.forecast && drawPlace(this));
  }

  /** Moves an open page on to newer maps and forecasts. */
  async refresh() {
    if (document.hidden) return;
    if (this.spot && this.forecast && Date.now() - this.forecast.fetchedAt > HOUR) this.load();
    if (this.frames.info && Date.now() / 1000 - this.frames.info.generated > 3.3 * 3600) this.newMaps();
  }

  async newMaps() {
    const old = this.frames.info.version;
    await this.frames.open().catch(() => {});
    if (this.frames.info.version === old) return;
    this.weather.textures.clear();
    this.range();
    this.setTime(this.time);
  }

  /** Keeps places in the part of the map nothing covers. */
  pad() {
    const foot = $('week').offsetHeight + (small.matches ? 0 : 16);
    document.documentElement.style.setProperty('--foot', `${foot + 6}px`);
    this.map?.setPadding(small.matches ? { top: 100, bottom: foot, left: 0, right: 0 } : { top: 90, bottom: foot, left: $('side').offsetWidth, right: 0 });
  }

  // ---- time

  range() {
    if (this.layer === 'radar') {
      const f = this.radar.frames;
      if (f.length) this.week.set({ from: f[0].time * 1000, to: f.at(-1).time * 1000, wall: this.wall, nudge: 6e5 });
      return;
    }
    const at = this.frames.times(layers[this.layer].file ?? 'wind');
    const q = this.forecast?.hours;
    const from = at.length ? at[0] * 1000 : q?.[0].t ?? Date.now(), to = at.length ? at.at(-1) * 1000 : q?.at(-1).t ?? Date.now() + 7 * 24 * HOUR;
    this.week.set({ from: Math.max(from, Math.floor(Date.now() / HOUR) * HOUR), to, wall: this.wall, forecast: this.forecast });
  }

  setTime(t) {
    if (this.layer === 'radar') {
      const f = this.radar.frames;
      let i = 0;
      f.forEach((x, k) => Math.abs(x.time * 1000 - t) < Math.abs(f[i].time * 1000 - t) && (i = k));
      if (f[i]) { this.radar.show(i); this.week.move(f[i].time * 1000); }
    } else {
      this.time = Math.min(this.week.to || t, Math.max(this.week.from || t, t));
      this.week.move(this.time);
      this.detail.mark();
      markDay(this);
      const l = layers[this.layer], n = this.frames.around(l.file, this.time / 1000);
      this.weather?.show(this.layer, this.time / 1000);
      if (n) this.frames.ahead(l.file, n.a, this.timer ? 5 : 2);
      this.labels();
    }
    this.words();
  }

  words() {
    const radar = this.layer === 'radar', t = radar ? this.week.time : this.time;
    if (!t) return;
    const l = this.wall(t), today = this.wall(Date.now());
    const exact = radar ? clock(l, true) : clock(l - (l % HOUR));
    let tail = radar ? 'rain in the last two hours' : '';
    if (!radar && this.forecast) {
      const q = this.forecast.hours.reduce((a, b) => (Math.abs(b.t - t) < Math.abs(a.t - t) ? b : a));
      if (q.wind != null && Math.abs(q.t - t) < 2 * HOUR) tail = `${show(q.wind, 'wind')} ${unit('wind')} ${q.dir == null ? '' : `from the ${compass(q.dir)}`} at ${this.spot.name}`;
    }
    $('when').replaceChildren(`${dayName(l, today)} ${exact}`, tail ? h('small', {}, tail) : '');
  }

  /** Numbers under the towns, at most a few times a second. */
  labels() {
    if (this.waiting) return;
    this.waiting = setTimeout(() => {
      this.waiting = 0;
      const l = layers[this.layer];
      if (!this.map?.getSource('towns')) return;
      const n = l.file && this.frames.around(l.file, this.time / 1000);
      const held = n && [n.a, n.b].map((i) => this.frames.get(l.file, i));
      if (held && !held.some((x) => x.ready)) Promise.race(held.map((x) => x.wait)).then((r) => r && this.labels());
      labelTowns(this.map, this.spot, (lon, lat) => {
        if (!l.file) return '';
        const v = read(this.layer, this.frames.sample(l.file, this.time / 1000, lon, lat));
        return v == null || (this.layer === 'rain' && v < 0.1) ? '' : `${show(v, l.unit)}${l.unit === 'temp' ? '°' : ''}`;
      });
    }, this.timer ? 220 : 40);
  }

  play() {
    if (this.timer) return this.stop();
    const radar = this.layer === 'radar';
    let last = performance.now(), hold = 0;
    if (!radar && this.time >= this.week.to - HOUR) this.time = this.week.from;
    const step = (now) => {
      const dt = Math.min(100, now - last);
      last = now;
      if (radar) {
        hold += dt;
        if (hold > 480) { hold = 0; const f = this.radar.frames; if (f.length) { const i = (this.radar.at + 1) % f.length; this.setTime(f[i].time * 1000); } }
      } else {
        // Waits for a picture that is still on its way, rather than skip it.
        const l = layers[this.layer], n = this.frames.around(l.file, this.time / 1000 + 1800);
        if (!n || this.frames.get(l.file, n.b).ready) this.setTime(this.time >= this.week.to ? this.week.from : this.time + dt * 7 * 3600);
      }
      this.timer = requestAnimationFrame(step);
    };
    this.timer = requestAnimationFrame(step);
    this.playing(true);
  }

  stop() {
    if (!this.timer) return;
    cancelAnimationFrame(this.timer);
    this.timer = 0;
    this.playing(false);
  }

  playing(on) {
    $('play').setAttribute('aria-label', on ? 'Pause' : 'Play forecast');
    $('play').replaceChildren(svg(on ? '<path d="M7 5h3v14H7zM14 5h3v14h-3z"/>' : '<path d="M7 4.500v15l12-7.500z"/>'));
  }

  // ---- layers

  drawLayers() {
    const button = (k) => h('button', { 'aria-pressed': String(k === this.layer), onclick: () => this.setLayer(k) }, layers[k].name);
    const inMain = small.matches ? ['wind', 'rain', 'radar', 'wave'] : main, rest = [...main.filter((k) => !inMain.includes(k)), ...more];
    const picked = rest.includes(this.layer);
    const menu = h('details', {}, h(`summary${picked ? '.on' : ''}`, {}, picked ? (small.matches && { temp: 'Temp', sea: 'Sea temp' }[this.layer]) || layers[this.layer].name : 'More', svg('<path d="m7 10 5 5 5-5"/>')), h('div', {}, rest.map(button)));
    $('tabs').replaceChildren(...inMain.map(button), menu);
    const l = layers[this.layer], s = l.stops, low = s[0][0], span = s.at(-1)[0] - low;
    const key = $('key');
    key.style.background = `linear-gradient(90deg,${s.map(([v, c]) => `${c} ${((v - low) / span) * 100}%`).join()})`;
    const mark = (v, words) => h('span', { style: `left:${((v - low) / span) * 100}%;color:${inkOn(colour(s, v))}` }, words);
    if (this.layer === 'radar') return key.replaceChildren(...['Light', 'Moderate', 'Heavy'].map((w, i) => mark(low + span * (0.1 + i * 0.39), w)));
    // Round numbers in the reader's own unit.
    const into = (v) => (l.unit === 'wind' ? v / { kmh: 1, kn: 1.852, ms: 3.6 }[prefs.wind] : l.unit === 'temp' && prefs.temp === 'f' ? v * 1.8 + 32 : v);
    const a = into(low), b = into(low + span), step = [0.5, 1, 2, 5, 10, 20, 50].find((x) => (b - a) / x < 6.5), marks = [];
    for (let n = Math.ceil(a / step) * step; n < b - step * 0.25; n += step) if ((n - a) / (b - a) > (l.of ? 0.19 : 0.16)) marks.push(mark(low + ((n - a) / (b - a)) * span, String(n)));
    key.replaceChildren(h('span.of', { style: `color:${inkOn(colour(s, low))}` }, l.of ?? unit(l.unit)), ...marks);
  }

  async setLayer(k) {
    this.stop();
    const was = this.layer;
    this.layer = k;
    keep({ layer: k === 'radar' ? 'wind' : k });
    this.drawLayers();
    this.popup?.remove();
    const radar = k === 'radar', visible = (id, on) => this.map?.getLayer(id) && this.map.setLayoutProperty(id, 'visibility', on ? 'visible' : 'none');
    visible('field', !radar);
    visible('flow', !radar && !!layers[k].flow);
    const plain = !!layers[k].sea || radar;
    if (plain && !this.landed) this.map?.getSource('land')?.setData(new URL('land.json', location.href).href), (this.landed = true);
    visible('land', plain);
    if (was === 'radar' && !radar) this.radar?.hide();
    if (radar) {
      $('when').textContent = 'Loading the radar';
      try {
        await this.radar.load();
      } catch {
        this.say('The radar could not be loaded. Please try again in a few minutes.');
        return this.layer === 'radar' && this.setLayer('wind');
      }
      if (this.layer !== 'radar') return this.radar.hide();
      this.range();
      this.setTime(this.radar.frames.at(-1).time * 1000);
      this.labels();
    } else if (this.frames.info) {
      this.range();
      this.setTime(this.time);
    }
  }

  // ---- places

  pinAt(p) {
    this.marker ??= pin(this.map);
    this.marker.setLngLat([p.lon, p.lat]).addTo(this.map);
  }

  peekAt({ lng, lat }) {
    const l = layers[this.layer];
    const c = l.file && this.frames.sample(l.file, this.time / 1000, lng, lat), v = read(this.layer, c);
    const body = h('div', {}, h('span.soft', {}, l.name), h('b', {}, v == null ? 'Forecast' : withUnit(v, l.unit)),
      v != null && l.flow ? (this.layer === 'current' ? `towards the ${compass(comesFrom(c) + 180)}` : `from the ${compass(comesFrom(c))}`) : '',
      h('button.key', { onclick: () => { this.popup.remove(); this.choose(this.nameFor(lat, lng)); } }, 'Forecast here'));
    this.popup?.remove();
    this.popup = new Popup({ closeButton: false, maxWidth: '260px', offset: 8, anchor: this.map.project([lng, lat]).y > (innerHeight - $('week').offsetHeight) * 0.45 ? 'bottom' : 'top' }).setLngLat([lng, lat]).setDOMContent(body).addTo(this.map);
  }

  nameFor(lat, lon) {
    const [km, t] = towns.map((t) => [distance(lat, lon, t[2], t[1]), t]).sort((a, b) => a[0] - b[0])[0];
    return { name: km < 3 ? t[0] : km < 150 ? `${Math.round(km)} km from ${t[0]}` : 'Dropped pin', region: '', lat: +lat.toFixed(4), lon: +lon.toFixed(4) };
  }

  async choose(p) {
    if (!(p.lat <= -9 && p.lat >= -47 && p.lon >= 105 && p.lon <= 165)) return this.say('Fishing forecasts cover Australian waters only.');
    this.spot = p;
    this.forecast = null;
    this.problem = null;
    this.extras = {};
    keep({ spot: p });
    this.pinAt(p);
    this.labels();
    document.body.classList.remove('sheeted');
    this.map.flyTo({ center: [p.lon, p.lat], zoom: Math.max(7, this.map.getZoom()), duration: 1100 });
    this.choices ??= JSON.parse((await engine).choices());
    await this.load();
  }

  async findOne(name, region) {
    try {
      const all = await ask('search', name);
      const p = all.find((x) => x.region === region) ?? all[0];
      if (p) this.choose(p);
    } catch (e) {
      this.say(e.message);
    }
  }

  locate() {
    if (!navigator.geolocation) return this.say('This browser cannot find your location. Search for a place instead.');
    this.say('Finding your location');
    navigator.geolocation.getCurrentPosition(
      ({ coords: c }) => { $('note').hidden = true; this.choose({ ...this.nameFor(c.latitude, c.longitude), name: 'My location' }); },
      (e) => this.say(e.code === 1 ? 'Your browser did not allow your location. Search for a place instead.' : 'Your location could not be found. Search for a place instead.'),
      { enableHighAccuracy: true, timeout: 20000, maximumAge: 3e5 });
  }

  toggleSaved() {
    const s = this.spot, has = prefs.spots.some((x) => x.lat === s.lat && x.lon === s.lon);
    keep({ spots: has ? prefs.spots.filter((x) => x.lat !== s.lat || x.lon !== s.lon) : [s, ...prefs.spots].slice(0, 30) });
    this.say(has ? 'Removed from your places.' : 'Saved. Find it again under the search box.');
    this.draw();
  }

  change(c) {
    keep(c);
    this.score();
  }

  /** Fetches the forecast, or falls back on the one kept from last time. */
  async load(force) {
    const s = this.spot, key = `/f/${s.lat},${s.lon}`, box = await store;
    let kept = await box?.match(key).then((r) => r?.json()).catch(() => null);
    this.problem = null;
    if (kept) { this.raw = kept; this.score(); } else this.draw();
    if (kept && !force && Date.now() - kept.at < HOUR && kept.raw[1]) return;
    // The prepared forecast is there at once; the finer one follows.
    let quick = null;
    if (!kept || Date.now() - kept.at > 6 * HOUR) {
      quick = await this.opened.then(() => pointForecast(this.frames, s.lat, s.lon)).catch(() => null);
      if (s !== this.spot) return;
      if (quick && quick.at > (kept?.at ?? 0)) { this.raw = quick; this.score(); } else quick = null;
    }
    try {
      const raw = await ask('fetch', s.lat, s.lon, kept?.raw[4] ?? null);
      if (s !== this.spot) return;
      this.raw = { raw, at: Date.now() };
      await box?.put(key, new Response(JSON.stringify(this.raw))).catch(() => {});
      const all = (await box?.keys()) ?? [];
      for (const old of all.slice(0, Math.max(0, all.length - 12))) box.delete(old);
    } catch (e) {
      if (s !== this.spot) return;
      this.problem = e.message;
      if (quick) this.problem = null;
      else if (!kept) return this.draw();
    }
    this.score();
  }

  async score() {
    const s = this.spot, { raw, at, simple } = this.raw;
    try {
      this.forecast = JSON.parse((await engine).assess(JSON.stringify(raw), JSON.stringify({ lat: s.lat, lon: s.lon, fetchedAt: at, now: Date.now(), night: prefs.night, method: prefs.method, species: prefs.species })));
      this.forecast.simple = !!simple;
    } catch {
      this.problem = 'The forecast could not be read. Please try again.';
      this.forecast = null;
    }
    this.draw();
    if (this.layer !== 'radar') this.range();
    this.words();
  }

  /** Forecasts only some tabs need. */
  extra(kind, done) {
    return (this.extras[kind] ??= (() => {
      const e = {}, s = this.spot;
      ask('extra', kind, s.lat, s.lon).then((d) => (e.data = d), (x) => (e.error = x.message)).then(() => s === this.spot && done());
      return e;
    })());
  }
  dropExtra(kind) { delete this.extras[kind]; }

  draw() {
    if (!this.choices) return;
    this.spot ? drawPlace(this) : drawStart(this);
    const f = this.forecast, b = f && (f.best ?? fairest(f));
    $('more').hidden = !f;
    if (!f) { $('detail').hidden = true; document.body.classList.remove('detailed'); }
    this.detail.show();
    const open = () => document.body.classList.add('sheeted');
    const up = svg('<path d="m6 15 6-6 6 6"/>');
    const peek = !this.spot
      ? h('button', { id: 'peek', onclick: open }, h('span', {}, h('b', {}, 'Where do you fish?'), 'Search or tap the map'), up)
      : h('button', { id: 'peek', onclick: open }, h('span', {}, this.spot.name, h('b', {}, !f ? this.problem ?? 'Getting the forecast' : f.expired ? 'Forecast is out of date' : b ? whenBest(b, f, Date.now()) : 'No good time this week')), b && !f.expired ? h(`em.${b.rating}`, {}, String(b.score)) : '', up);
    $('peek')?.remove();
    $('week').prepend(peek);
  }

  // ---- the rest

  buttons() {
    $('play').onclick = () => this.play();
    $('locate').onclick = () => this.locate();
    for (const b of document.querySelectorAll('[data-zoom]')) b.onclick = () => this.map?.zoomTo(this.map.getZoom() + +b.dataset.zoom, { duration: 260 });
    $('more').onclick = () => {
      const d = $('detail'), open = d.hidden;
      d.hidden = !open;
      document.body.classList.toggle('detailed', open);
      $('more').textContent = open ? 'Close table' : 'Hour by hour';
      $('more').setAttribute('aria-expanded', String(open));
      this.detail.show();
    };
    $('settings').onclick = () => this.settings();
    document.addEventListener('click', (e) => {
      for (const d of document.querySelectorAll('#tabs details[open]')) if (!d.contains(e.target)) d.open = false;
    });
    const close = h('button.plain', { onclick: () => document.body.classList.remove('sheeted') }, 'Map');
    close.id = 'tomap';
    if (small.matches) $('settings').after(close);
    small.addEventListener('change', () => { this.drawLayers(); small.matches ? $('settings').after(close) : close.remove(); });
    document.addEventListener('keydown', (e) => {
      if (e.key === 'Escape') document.body.classList.remove('sheeted');
      if (e.key === ' ' && e.target === document.body) { e.preventDefault(); this.play(); }
      if (e.key === '/' && !/INPUT|SELECT/.test(e.target.tagName)) { e.preventDefault(); $('q').focus(); }
    });
    this.searching();
    this.choices = null;
    engine.then((e) => { this.choices = JSON.parse(e.choices()); this.draw(); }, () => this.say('Part of the page did not load. Check your connection and reload.'));
  }

  searching() {
    const q = $('q'), list = $('found');
    let hits = [], at = 0, wait, asked = 0;
    const draw = (message) => {
      list.hidden = false;
      q.setAttribute('aria-expanded', 'true');
      list.replaceChildren(...(message ? [h('li', {}, message)] : hits.map((x, i) =>
        h('li', { role: 'option', id: `hit${i}`, 'aria-selected': String(i === at), onpointerdown: (e) => e.preventDefault(), onclick: () => take(x) }, h('b', {}, x.name), h('span', {}, x.region ?? '')))));
      q.setAttribute('aria-activedescendant', message ? '' : `hit${at}`);
    };
    const shut = () => { list.hidden = true; q.setAttribute('aria-expanded', 'false'); };
    const take = (x) => { q.value = ''; q.blur(); shut(); x.go ? x.go() : this.choose(x); };
    const usual = () => { hits = [{ name: 'Use my location', go: () => this.locate() }, ...prefs.spots.slice(0, 8)]; at = 0; draw(); };
    q.onfocus = () => (q.value.trim().length > 1 ? hits.length && draw() : usual());
    q.onblur = shut;
    q.oninput = () => {
      clearTimeout(wait);
      const words = q.value.trim();
      if (words.length < 2) return usual();
      wait = setTimeout(async () => {
        const n = ++asked;
        try {
          const found = await ask('search', words);
          if (n !== asked) return;
          hits = found; at = 0;
          draw(found.length ? '' : 'No Australian place by that name.');
        } catch (e) { if (n === asked) draw(e.message); }
      }, 220);
    };
    q.onkeydown = (e) => {
      const step = { ArrowDown: 1, ArrowUp: -1 }[e.key];
      if (step && hits.length) { e.preventDefault(); at = (at + step + hits.length) % hits.length; draw(); $(`hit${at}`).scrollIntoView({ block: 'nearest' }); }
      if (e.key === 'Enter' && hits[at] && !list.hidden) take(hits[at]);
      if (e.key === 'Escape') q.blur();
    };
  }

  settings() {
    const box = $('box'), redraw = () => { this.drawLayers(); this.draw(); this.words(); this.labels(); this.week.draw(); draw(); };
    const row = (label, key, options, after) => h('div.set', {}, h('span', {}, label), h('div.pickone', {}, options.map(([v, t]) =>
      h('button', { 'aria-pressed': String(prefs[key] === v), onclick: () => { keep({ [key]: v }); after?.(); redraw(); } }, t))));
    const draw = () => box.replaceChildren(
      h('button.plain.shut', { onclick: () => box.close() }, 'Close'), h('h2', {}, 'Settings'), h('p', {}),
      row('Wind', 'wind', [['kmh', 'km/h'], ['kn', 'Knots'], ['ms', 'm/s']]),
      row('Temperature', 'temp', [['c', '°C'], ['f', '°F']]),
      row('Text', 'large', [[false, 'Normal'], [true, 'Large']], () => { document.documentElement.classList.toggle('large', prefs.large); this.pad(); }),
      row('Suggest night times', 'night', [[false, 'No'], [true, 'Yes']], () => this.raw && this.spot && this.score()),
      h('h3', {}, 'Where the forecast comes from'),
      h('p', {}, 'Forecasts are from Open-Meteo (CC BY 4.0). The map blends the ECMWF, UK Met Office and GFS wind models, and is prepared several times a day. The forecast for a place also uses ICON, and is adjusted for the coast. Waves, currents and sea temperature are from Copernicus Marine through Météo-France. Air quality is from Copernicus CAMS. Radar is from RainViewer. Map data is © OpenStreetMap contributors, through OpenFreeMap. Coastline by Natural Earth.'),
      h('p', {}, 'Everything except the radar is a computer forecast, not a measurement. Nothing here is for navigation.'),
      h('h3', {}, 'Your privacy'),
      h('p', {}, 'nagi. has no accounts, adverts or tracking. Your places and settings stay in this browser. To get a forecast, the position of the place is sent to Open-Meteo. The words you search for go there too. OpenFreeMap and RainViewer can tell roughly which part of the map you look at. The page is hosted by GitHub. As with any website, those services see your internet address.'),
      h('p', {}, h('a', { href: 'https://github.com/zenou101/Gullwind', target: '_blank', rel: 'noopener' }, 'Source code and Android app')),
      h('p', {}, h('button.plain', { onclick: async () => {
        if (!confirm('Delete your saved places, settings and forecasts from this browser? This cannot be undone.')) return;
        localStorage.removeItem('nagi');
        await caches.delete('nagi-forecasts').catch(() => {});
        location.reload();
      } }, 'Delete my data from this browser')));
    draw();
    box.onclick = (e) => e.target === box && box.close();
    box.showModal();
  }

  say(words) {
    const n = $('note');
    n.textContent = words;
    n.hidden = false;
    clearTimeout(this.quiet);
    this.quiet = setTimeout(() => (n.hidden = true), 6000);
  }
}

new App().start();
navigator.serviceWorker?.register('sw.js').catch(() => {});
