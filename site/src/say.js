// Settings, units and words.
const defaults = { wind: 'kmh', temp: 'c', night: false, large: false, method: 'beach', species: 'general', spots: [], spot: null, layer: 'wind', mix: '' };
export const prefs = (() => {
  try {
    return { ...defaults, ...JSON.parse(localStorage.getItem('nagi') ?? '{}') };
  } catch {
    return { ...defaults };
  }
})();
export function keep(changes) {
  Object.assign(prefs, changes);
  try {
    localStorage.setItem('nagi', JSON.stringify(prefs));
  } catch {} // Private windows may refuse; the page still works.
}

const winds = { kmh: [1, 'km/h'], kn: [1 / 1.852, 'knots'], ms: [1 / 3.6, 'm/s'] };
export const unit = (u) => (u === 'wind' ? winds[prefs.wind][1] : u === 'temp' ? `°${prefs.temp.toUpperCase()}` : u === 'kmh' ? 'km/h' : u);
export function show(v, u) {
  if (v == null || Number.isNaN(v)) return null;
  if (u === 'wind') return String(Math.round(v * winds[prefs.wind][0]));
  if (u === 'temp') return String(Math.round(prefs.temp === 'f' ? v * 1.8 + 32 : v));
  if (u === 'm' || u === 'kmh') return v.toFixed(1).replace(/^-0\.0$/, '0.0');
  if (u === 'mm') return v < 0.05 ? '0' : v < 10 ? v.toFixed(1) : String(Math.round(v));
  return String(Math.round(v));
}
export const withUnit = (v, u) => (show(v, u) == null ? null : `${show(v, u)}${u === 'temp' ? '°' : ` ${unit(u)}`}`);

const points = ['north', 'north-east', 'east', 'south-east', 'south', 'south-west', 'west', 'north-west'];
export const compass = (d) => points[Math.round(d / 45) % 8];

const names = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
// Times arrive as the clock at the place, written as if it were UTC.
export const weekday = (l) => names[new Date(l).getUTCDay()];
export const short = (l) => `${weekday(l).slice(0, 3)} ${new Date(l).getUTCDate()}`;
export function clock(l, exact = false) {
  const d = new Date(l), h = d.getUTCHours(), m = d.getUTCMinutes();
  return `${h % 12 || 12}${m || exact ? `:${String(m).padStart(2, '0')}` : ''} ${h < 12 ? 'am' : 'pm'}`;
}
export const midnight = (l) => l - (((l % 864e5) + 864e5) % 864e5);
export function dayName(l, today) {
  const d = Math.round((midnight(l) - midnight(today)) / 864e5);
  return d === 0 ? 'Today' : d === 1 ? 'Tomorrow' : weekday(l);
}
export const quiet = (s) => s.replace(/ (AM|PM)/g, (x) => x.toLowerCase());

/** Builds an element: h('p.soft', {onclick}, 'text', child). */
export function h(tag, props = {}, ...children) {
  const [t, ...c] = tag.split('.'), e = document.createElement(t || 'div');
  if (c.length) e.className = c.join(' ');
  for (const [k, v] of Object.entries(props)) {
    if (k in e && !k.startsWith('aria')) e[k] = v;
    else if (v != null) e.setAttribute(k, v);
  }
  e.append(...children.flat().filter((x) => x != null && x !== false));
  return e;
}
export const $ = (id) => document.getElementById(id);
export function svg(markup, cls = '', box = 24) {
  const t = document.createElement('template');
  t.innerHTML = `<svg class="${cls}" viewBox="0 0 ${box} ${box}" aria-hidden="true">${markup}</svg>`;
  return t.content.firstChild;
}
