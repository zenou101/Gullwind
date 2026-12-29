// What each layer shows, in which colours, and how to read its pictures.
const speed = [
  [0, '#7fa9d3'], [8, '#5fa6c8'], [16, '#4bada6'], [24, '#62b67c'], [31, '#c3bd5c'],
  [40, '#e09c4b'], [50, '#d2604d'], [65, '#a0417b'], [90, '#5c3490'],
];
const height = [
  [0, '#7fa9d3'], [0.5, '#5fa6c8'], [1, '#4bada6'], [1.5, '#62b67c'], [2, '#c3bd5c'],
  [3, '#e09c4b'], [4, '#d2604d'], [6, '#a0417b'], [9, '#5c3490'],
];

// file: which picture. value: GLSL turning a pixel c (0 to 255) into a number.
// flow: whether red and green hold a movement, and how lively to draw it.
export const layers = {
  wind: { name: 'Wind', file: 'wind', value: 'length(c.rg-128.)', flow: 1, stops: speed, unit: 'wind' },
  gust: { name: 'Gusts', file: 'wind', value: 'c.b', flow: 1, stops: speed, unit: 'wind' },
  rain: {
    name: 'Rain', file: 'air', value: '(c.b/25.)*(c.b/25.)', unit: 'mm', of: 'mm in 3 h',
    stops: [[0, '#dfe7ea'], [0.2, '#c9dde8'], [1, '#8fc0e0'], [4, '#4d8fd0'], [10, '#4557b8'], [25, '#8a3f9e'], [50, '#c2417c']],
  },
  radar: { name: 'Radar', unit: '', stops: [[0, '#88ddee'], [1, '#0099cc'], [2, '#ffee00'], [3, '#ff4400'], [4, '#c10000']] },
  wave: { name: 'Waves', file: 'wave', value: 'length(c.rg-128.)/10.', flow: 9, stops: height, unit: 'm', sea: true },
  swell: { name: 'Swell', file: 'swell', value: 'length(c.rg-128.)/10.', flow: 9, stops: height, unit: 'm', sea: true },
  sea: {
    name: 'Sea temperature', file: 'ocean', value: 'c.b/7.', unit: 'temp', sea: true,
    stops: [[6, '#6c62b8'], [12, '#4f8cc4'], [17, '#45a8a6'], [21, '#62b67c'], [25, '#c3bd5c'], [28, '#e09c4b'], [31, '#d2604d']],
  },
  current: {
    name: 'Currents', file: 'ocean', value: 'length(c.rg-128.)/12.7', flow: 1.1, unit: 'kmh', sea: true,
    stops: [[0, '#7fa9d3'], [0.8, '#5fa6c8'], [1.6, '#4bada6'], [2.5, '#62b67c'], [4, '#c3bd5c'], [6, '#e09c4b']],
  },
  temp: {
    name: 'Temperature', file: 'air', value: 'c.r/3.8-15.', unit: 'temp',
    stops: [[-5, '#7a6cc0'], [5, '#5a86c8'], [12, '#4fa3c0'], [18, '#54b08e'], [24, '#a9bd60'], [30, '#e0a84b'], [36, '#d8704b'], [44, '#a53a5c']],
  },
  cloud: { name: 'Clouds', file: 'air', value: 'c.g/2.55', unit: '%', stops: [[0, '#6fa3cd'], [30, '#8fb3cd'], [65, '#b4c2cc'], [100, '#d5dade']] },
  press: {
    name: 'Pressure', file: 'press', value: 'c.r/2.55+960.', unit: 'hPa',
    stops: [[980, '#8a4c94'], [995, '#5f72bd'], [1005, '#5a9ac8'], [1013, '#4bada6'], [1020, '#72b777'], [1028, '#c3bd5c'], [1036, '#e09c4b']],
  },
};

const rgb = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));

export function colour(stops, v) {
  let i = 1;
  while (i < stops.length - 1 && v > stops[i][0]) i++;
  const [a, ca] = stops[i - 1], [b, cb] = stops[i];
  const f = Math.min(1, Math.max(0, (v - a) / (b - a))), p = rgb(ca), q = rgb(cb);
  return p.map((x, k) => Math.round(x + (q[k] - x) * f));
}
export const css = (stops, v) => `rgb(${colour(stops, v).join()})`;

// Dark or white writing, whichever stands out more.
export function inkOn([r, g, b]) {
  const l = [r, g, b].map((x) => ((x /= 255) <= 0.04 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4));
  const y = 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2];
  return 1.05 / (y + 0.05) > (y + 0.05) / 0.058 ? '#fff' : '#0e1f2b';
}
export const windStops = speed, heightStops = height;

// The same readings as the graphics card makes, for one place.
const speedOf = (c) => Math.hypot(c[0] - 128, c[1] - 128);
const readings = {
  wind: speedOf, gust: (c) => c[2], rain: (c) => (c[2] / 25) ** 2, temp: (c) => c[0] / 3.8 - 15, cloud: (c) => c[1] / 2.55,
  press: (c) => c[0] / 2.55 + 960, wave: (c) => (c[2] < 5 ? null : speedOf(c) / 10), swell: (c) => (c[2] < 5 ? null : speedOf(c) / 10),
  sea: (c) => (c[2] < 20 ? null : c[2] / 7), current: (c) => (c[2] < 20 ? null : speedOf(c) / 12.7),
};
export const read = (kind, c) => (c && readings[kind] ? readings[kind](c) : null);
/** Degrees it comes from. */
export const comesFrom = (c) => ((Math.atan2(-(c[0] - 128), -(c[1] - 128)) * 180) / Math.PI + 360) % 360;
