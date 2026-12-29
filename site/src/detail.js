// Hour by hour: a table that reads like a timetable, one tab at a time.
import { colour, css, heightStops, inkOn, layers, windStops } from './scales.js';
import { $, clock, compass, h, keep, midnight, prefs, show, short, svg, unit, weekday } from './say.js';

const arrow = (from) => {
  const s = svg('<path d="M12 2.500 19 20.500 12 16.500 5 20.500z"/>', 'arrow');
  s.style.transform = `rotate(${from + 180}deg)`;
  return s;
};
const cloud = '<path d="M9 23.500a5.500 5.500 0 0 1-.6-11 7.500 7.500 0 0 1 14.500 1.500 4.800 4.800 0 0 1-.4 9.500z" fill="#a9b9c4"/>';
const sun = (x, y, r) => `<circle cx="${x}" cy="${y}" r="${r}" fill="#f0a92e"/>`;
const moon = (x, y, k) => `<path transform="translate(${x} ${y}) scale(${k})" d="M7 0a9 9 0 1 0 9 11A8 8 0 0 1 7 0z" fill="#7c8fb0"/>`;
const drops = '<path d="m11 26-1.500 4M17 26l-1.500 4M23 26l-1.500 4" stroke="#2f7fd0" stroke-width="2.200" stroke-linecap="round"/>';
export function sky(code, day) {
  if (code == null) return null;
  const [body, words] =
    code === 0 ? [day ? sun(16, 16, 8) : moon(8, 7, 1), 'clear']
    : code < 3 ? [(day ? sun(21, 11, 6) : moon(15, 4, 0.75)) + cloud, 'partly cloudy']
    : code === 3 ? [cloud, 'cloudy']
    : code < 50 ? [cloud + '<path d="M7 27h18" stroke="#a9b9c4" stroke-width="2.200" stroke-linecap="round"/>', 'fog']
    : code >= 95 ? [cloud + '<path d="m17 20-4 6h4l-2 5 6-7h-4l2-4z" fill="#e8951c"/>', 'thunderstorms']
    : [cloud.replace('#a9b9c4', '#8fa3b1') + drops, 'rain'];
  const s = svg(body, 'ico', 32);
  s.setAttribute('aria-hidden', 'false');
  s.setAttribute('role', 'img');
  s.setAttribute('aria-label', words);
  return s;
}

const tabs = { all: 'Overview', wind: 'Wind', sea: 'Waves and tide', charts: 'Charts', compare: 'Compare models', air: 'Air and UV', high: 'High up' };
const needs = { compare: 'models', air: 'air', high: 'levels' };

export class Detail {
  constructor(app) {
    this.app = app;
    this.tab = 'all';
    this.step = 3;
    this.compared = 'wind';
  }

  show() {
    const f = this.app.forecast, box = $('detail');
    if (!f || box.hidden) return;
    const source = prefs.mix && ['all', 'wind', 'charts'].includes(this.tab) ? 'models' : needs[this.tab];
    const held = source && this.app.extra(source, () => this.show());
    const old = box.querySelector('.scroll')?.scrollLeft ?? null;
    box.replaceChildren(this.head());
    if (source && !held?.data) {
      box.append(held?.error
        ? h('div.under', {}, held.error, ' ', h('button.plain', { onclick: () => { this.app.dropExtra(source); this.show(); } }, 'Try again'))
        : h('div.under', {}, 'Getting this forecast'));
      return;
    }
    this.data = held?.data;
    box.append(...this.table(f));
    const s = box.querySelector('.scroll');
    if (old != null && this.kept === this.step) s.scrollLeft = old;
    this.kept = this.step;
    this.mark(true);
  }

  head() {
    const model = this.app.choices.models;
    const pick = (value, options, change, label) =>
      h('label', {}, `${label} `, h('select', { onchange: (e) => change(e.target.value) }, options.map(([v, t]) => h('option', { value: v, selected: v === value }, t))));
    return h('div', { id: 'views', role: 'tablist' },
      Object.entries(tabs).map(([k, t]) => h('button', { role: 'tab', 'aria-selected': String(k === this.tab), onclick: () => { this.tab = k; this.show(); } }, t)),
      this.tab === 'compare'
        ? pick(this.compared, [['wind', 'wind'], ['gust', 'gusts'], ['temp', 'temperature'], ['rain', 'rain']], (v) => { this.compared = v; this.show(); }, 'Show')
        : ['all', 'wind', 'charts'].includes(this.tab)
          ? pick(prefs.mix, [['', 'nagi mix'], ...model.map((m) => [m.id, `${m.label}, ${m.km} km`])], (v) => { keep({ mix: v }); this.show(); }, 'Source')
          : null,
      pick(String(this.step), [['3', '3 hours'], ['1', 'hour']], (v) => { this.step = +v; this.show(); }, 'Every'));
  }

  table(f) {
    const { step, tab } = this;
    const start = f.hours.findIndex((q) => new Date(q.l).getUTCHours() % step === 0);
    const cols = f.hours.filter((q, i) => i >= start && new Date(q.l).getUTCHours() % step === 0);
    const group = cols.map((q) => { const i = f.hours.indexOf(q); return f.hours.slice(i, i + step); });
    const own = !prefs.mix || !['all', 'wind', 'charts'].includes(tab) ? null : prefs.mix;
    const x = this.data, ix = x && new Map(x.time.map((t, i) => [t * 1000, i]));
    const other = (q, key) => { const i = ix?.get(q.t); return i == null ? null : x[key]?.[i] ?? null; };
    const from = (key, long) => (q) => (own ? other(q, `${long}_${own}`) : q[key]);
    const wind = from('wind', 'wind_speed_10m'), gust = from('gust', 'wind_gusts_10m'), dir = from('dir', 'wind_direction_10m');
    const temp = from('temp', 'temperature_2m'), rain = from('rain', 'precipitation');
    const most = (g, get) => { const v = g.map(get).filter((n) => n != null); return v.length ? Math.max(...v) : null; };
    const sum = (g, get) => { const v = g.map(get).filter((n) => n != null); return v.length ? v.reduce((a, b) => a + b) : null; };
    const W = Math.round(48 * (parseFloat(getComputedStyle(document.documentElement).fontSize) / 16)), n = cols.length;

    const rows = [];
    const row = (name, u, high, cell, more = {}) => rows.push({ name, u, high, cell, ...more });
    const text = (name, get, u, high = 34) => cols.some((q, i) => get(q, i) != null) && row(name, unit(u), high, (q, i) => show(get(q, i), u) ?? '–');
    const heat = (name, get, u, stops, high = 34, faint = false) => row(name, unit(u), high, (q, i) => show(get(q, i), u) ?? '–', { heat: cols.map(get), stops, faint });
    const point = (name, get) => row(name, '', 32, (q) => (get(q) == null ? '–' : arrow(get(q))), { say: (q) => (get(q) == null ? '' : `from the ${compass(get(q))}`) });
    const curve = (name, get, u, high, ink, opts = {}) => row(name, unit(u), high, (q, i) => h('b', { style: 'font-weight:600' }, show(get(q, i), u) ?? ''), { curve: { get, ink, ...opts } });
    const score = () => row('Fishing', 'out of 100', 42, (q) => {
      if (q.score == null) return '–';
      const good = q.score >= 70;
      return h('i', { style: good ? `background:${q.score >= 85 ? '#0b7a55' : '#d5ecdf'};color:${q.score >= 85 ? '#fff' : '#075a3e'}` : q.score >= 55 ? 'background:#f6eccf;color:#694a00' : 'color:#536570' }, String(q.score));
    }, { cls: 'marks' });
    let note = '';
    if (tab === 'all') {
      score();
      row('Sky', '', 40, (q) => sky(q.code, q.day) ?? '–');
      text('Temperature', temp, 'temp');
      if (!own) text('Feels like', (q) => q.feels, 'temp', 30);
      row('Rain', 'mm', 32, (q, i) => { const v = sum(group[i], rain); return v == null ? '–' : v < 0.05 ? '' : show(v, 'mm'); }, { heat: cols.map((q, i) => sum(group[i], rain)), stops: [[0, '#ffffff'], [0.1, '#eaf3fa'], [2, '#b5d5ee'], [10, '#6ea6d8'], [30, '#4a63b8']] });
      heat('Wind', wind, 'wind', windStops, 36);
      heat('Gusts', (q, i) => most(group[i], gust), 'wind', windStops, 32);
      point('Wind from', dir);
      note = `Fishing is nagi's own estimate for ${f.method.toLowerCase()}, not a chance of catching fish.`;
    } else if (tab === 'wind') {
      heat('Wind', wind, 'wind', windStops, 38);
      heat('Gusts', (q, i) => most(group[i], gust), 'wind', windStops, 34);
      point('Wind from', dir);
      if (!own) {
        text('Likely from', (q) => q.low, 'wind', 30);
        text('Likely to', (q) => q.high, 'wind', 30);
        if (f.coastal) heat('10 km out to sea', (q) => q.open, 'wind', windStops, 34);
        row('Models agree', '', 32, (q) => h('small.word1', {}, { close: 'yes', fair: 'mostly', poor: 'no' }[q.agree] ?? '–'));
        note = 'The likely range covers about four hours in five.';
      } else note = `Straight from ${this.app.choices.models.find((m) => m.id === own).label}, without nagi's adjustment for the coast.`;
    } else if (tab === 'sea') {
      curve('Tide', (q) => q.tide, 'm', 84, '#1f6f8f', { fill: true, turns: true });
      heat('Waves', (q) => q.wave, 'm', heightStops, 36);
      point('Waves from', (q) => q.waveDir);
      heat('Swell', (q) => q.swell, 'm', heightStops, 34);
      point('Swell from', (q) => q.swellDir);
      row('Swell every', 'seconds', 30, (q) => show(q.swellGap, 's') ?? '–');
      text('Water', (q) => q.sea, 'temp', 30);
      note = !f.marine ? 'There is no wave forecast for this place.'
        : f.sheltered ? `These waves are for the open sea about ${f.waveKm} km away. Sheltered water is usually calmer.`
        : 'Waves are for open water, not breaking surf. The tide is an ocean model, not a tide table. Do not navigate by it.';
    } else if (tab === 'charts') {
      curve('Temperature', temp, 'temp', 74, '#c97a14');
      curve('Rain', (q, i) => { const v = sum(group[i], rain); return v < 0.05 ? null : v; }, 'mm', 56, '#4d8fd0', { bars: true, low: 0, high: 5 });
      row('Cloud', '%', 30, (q) => show(q.cloud, '%') ?? '–', { heat: cols.map((q) => q.cloud), stops: [[0, '#ffffff'], [100, '#c3ced6']] });
      curve('Wind', wind, 'wind', 84, '#1f7f78', { low: 0, second: (q, i) => most(group[i], gust), fill: true });
      curve('Pressure', (q) => q.press, 'hPa', 66, '#5b5fb0');
      note = 'The dashed line above the wind is the gusts.';
    } else if (tab === 'compare') {
      const key = { wind: 'wind_speed_10m', gust: 'wind_gusts_10m', temp: 'temperature_2m', rain: 'precipitation' }[this.compared];
      const l = layers[this.compared], u = l.unit;
      heat('nagi mix', (q) => q[this.compared], u, l.stops, 38);
      for (const m of this.app.choices.models) {
        heat(m.label, (q) => other(q, `${key}_${m.id}`), u, l.stops, 34);
        rows.at(-1).u = `${m.km} km`;
      }
      note = `All in ${unit(u)}. Where the rows differ, the forecast is less certain. Kilometres are the size of each model's grid.`;
    } else if (tab === 'air') {
      const aqi = [[0, '#4fae95'], [50, '#7dba74'], [100, '#d1bf5c'], [150, '#e09c4b'], [200, '#d2604d'], [300, '#a0417b']];
      row('Air quality', 'AQI', 38, (q) => show(other(q, 'us_aqi'), '') ?? '–', { heat: cols.map((q) => other(q, 'us_aqi')), stops: aqi });
      row('UV index', '', 36, (q) => show(other(q, 'uv_index'), '') ?? '–', { heat: cols.map((q) => other(q, 'uv_index')), stops: [[0, '#ffffff'], [3, '#d1dd8c'], [6, '#ecc25a'], [8, '#e08a4b'], [11, '#c4506a'], [14, '#8a4c94']] });
      for (const [t, k, u] of [['Fine dust', 'pm2_5', 'PM2.5'], ['Coarse dust', 'pm10', 'PM10'], ['Desert dust', 'dust', 'µg/m³'], ['Ozone', 'ozone', 'µg/m³']]) row(t, u, 32, (q) => show(other(q, k), '') ?? '–');
      note = 'Air quality below 50 is good. Above 100 is unhealthy for some people (United States index). No free pollen forecast covers Australia.';
    } else {
      for (const [hpa, high] of this.app.choices.levels) {
        const get = (q) => other(q, `wind_speed_${hpa}hPa`);
        row(high, `${hpa} hPa`, 52, (q) => {
          const d = other(q, `wind_direction_${hpa}hPa`), t = other(q, `temperature_${hpa}hPa`);
          return [d == null ? '' : arrow(d), ' ', show(get(q), 'wind') ?? '–', h('small', {}, t == null ? '' : `${show(t, 'temp')}°`)];
        }, { heat: cols.map(get), stops: windStops });
      }
      note = `Wind in ${unit('wind')} and temperature at each height above the sea.`;
    }

    const columns = `grid-template-columns:repeat(${n},${W}px)`;
    const grid = h('div.grid', { style: `width:${n * W}px;padding-top:34px` });
    const names = h('div.names', {}, h('div', { style: '--h:64px' }));
    // Nights, then days, behind everything.
    cols.forEach((q, i) => !q.day && grid.append(h('div.dark', { style: `left:${i * W}px;width:${W}px` })));
    cols.forEach((q, i) => {
      if (i && midnight(q.l) === midnight(cols[i - 1].l)) return;
      const last = cols.findIndex((p, k) => k > i && midnight(p.l) !== midnight(q.l));
      const wide = ((last < 0 ? n : last) - i) * W;
      grid.append(h('div.day', { style: `left:${i * W}px;width:${wide}px${i ? '' : ';border:0'}` }, h('b', {}, wide > 130 ? `${weekday(q.l)} ${new Date(q.l).getUTCDate()}` : wide > 70 ? short(q.l) : '')));
    });
    if (!f.expired) for (const d of f.days) {
      if (!d.best) continue;
      const a = cols.findIndex((q, i) => (cols[i + 1]?.t ?? Infinity) > d.best.start), b = cols.findIndex((q) => q.t >= d.best.end);
      if (a >= 0) grid.append(h('div.best', { style: `left:${a * W + 3}px;width:${((b < 0 ? n : b) - a) * W - 6}px` }));
    }
    grid.append(h('div.row', { style: `--h:30px;${columns}` }, cols.map((q) => h('span', {}, clock(q.l).replace(' ', '\u200a')))));
    for (const r of rows) {
      names.append(h('div', { style: `--h:${r.high}px` }, r.name, r.u ? h('small', {}, r.u) : ''));
      const e = h(`div.row${r.cls ? `.${r.cls}` : ''}`, { style: `--h:${r.high}px;${columns}` });
      if (r.heat) {
        const known = r.heat.map((v) => (v == null ? null : colour(r.stops, v)));
        e.style.background = `linear-gradient(90deg,${known.map((c, i) => `${c ? `rgb(${c.join()})` : 'transparent'} ${(i + 0.5) * W}px`).join()})`;
        cols.forEach((q, i) => e.append(h('span', { style: known[i] ? `color:${inkOn(known[i])};font-weight:550` : '' }, r.cell(q, i))));
      } else {
        cols.forEach((q, i) => {
          const s = h('span', r.say ? { 'aria-label': r.say(q) } : {}, r.cell(q, i));
          if (r.curve) s.style.alignSelf = 'start';
          e.append(s);
        });
      }
      if (r.curve) e.prepend(drawCurve(cols, r.curve, W, r.high));
      grid.append(e);
    }
    this.pick = h('div.pick', { style: `width:${W}px` });
    grid.append(this.pick);
    this.cols = cols;
    this.wide = W;
    const scroll = h('div.scroll', {}, grid);
    scroll.addEventListener('click', (e) => {
      const i = Math.floor((e.clientX - grid.getBoundingClientRect().left) / W);
      if (cols[i]) this.app.setTime(cols[i].t);
    });
    return [h('div.sheet', {}, names, scroll), h('div.under', {}, note, f.expired ? '' : ' Green bars are the best times to go.')];
  }

  /** Follows the time on the map. */
  mark(force) {
    if ($('detail').hidden || !this.cols?.length || !this.pick?.isConnected) return;
    const t = this.app.time;
    let i = 0;
    this.cols.forEach((q, k) => Math.abs(q.t - t) < Math.abs(this.cols[i].t - t) && (i = k));
    if (i === this.at && !force) return;
    this.at = i;
    this.pick.style.left = `${i * this.wide}px`;
    const s = this.pick.closest('.scroll'), x = i * this.wide;
    if (x < s.scrollLeft || x + this.wide > s.scrollLeft + s.clientWidth) s.scrollLeft = Math.max(0, x - s.clientWidth / 3);
  }
}

function drawCurve(cols, c, W, H) {
  const canvas = document.createElement('canvas'), r = Math.min(2, devicePixelRatio || 1), w = cols.length * W;
  canvas.width = w * r;
  canvas.height = H * r;
  canvas.style.cssText = `width:${w}px;height:${H}px`;
  const x = canvas.getContext('2d'), v = cols.map(c.get), all = [...v, ...(c.second ? cols.map(c.second) : [])].filter((n) => n != null);
  if (!all.length) return canvas;
  x.scale(r, r);
  let low = c.low ?? Math.min(...all), high = Math.max(c.high ?? -Infinity, ...all);
  if (high - low < 0.5) high = low + 0.5;
  const y = (n) => H - 6 - ((n - low) / (high - low)) * (H - 34), at = (i) => (i + 0.5) * W;
  if (c.bars) {
    x.fillStyle = c.ink;
    v.forEach((n, i) => { if (n) { x.beginPath(); x.roundRect(at(i) - W * 0.3, y(n), W * 0.6, H - y(n), [4, 4, 0, 0]); x.fill(); } });
    return canvas;
  }
  const line = (list) => {
    let pen = false;
    x.beginPath();
    list.forEach((n, i) => {
      if (n == null) return void (pen = false);
      if (!pen) x.moveTo(at(i), y(n));
      else {
        // Eases through each point instead of cornering.
        const m = (at(i - 1) + at(i)) / 2;
        x.bezierCurveTo(m, y(list[i - 1]), m, y(n), at(i), y(n));
      }
      pen = true;
    });
  };
  if (c.fill) {
    line(v);
    const first = v.findIndex((n) => n != null), last = v.findLastIndex((n) => n != null);
    x.lineTo(at(last), H); x.lineTo(at(first), H); x.closePath();
    x.globalAlpha = 0.14; x.fillStyle = c.ink; x.fill(); x.globalAlpha = 1;
  }
  line(v);
  x.strokeStyle = c.ink; x.lineWidth = 2.4; x.lineCap = 'round'; x.stroke();
  if (c.second) { line(cols.map(c.second)); x.lineWidth = 1.4; x.setLineDash([4, 4]); x.globalAlpha = 0.65; x.stroke(); x.setLineDash([]); x.globalAlpha = 1; }
  if (c.turns) v.forEach((n, i) => {
    const a = v[i - 1], b = v[i + 1];
    if (n == null || a == null || b == null || (n - a) * (n - b) <= 0) return;
    x.beginPath(); x.arc(at(i), y(n), 4, 0, 7); x.fillStyle = c.ink; x.fill();
  });
  return canvas;
}
