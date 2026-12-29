// A forecast for one place out of the prepared maps: one small file, no
// waiting, and it still works when the forecast service is busy. Written in
// the shape the service uses, so the same scoring reads both.
const kmBetween = (a, b, c, d) => Math.hypot((a - c) * 111.2, (b - d) * 111.2 * Math.cos((a * Math.PI) / 180));

/** Australian clocks by position. Good to a few kilometres at state borders. */
function zone(lat, lon) {
  if (lon < 129) return 'Australia/Perth';
  if (lat > -26 && lon < 138) return 'Australia/Darwin';
  if (lat <= -26 && lon < 141) return 'Australia/Adelaide';
  if (lat > (lon > 153 ? -28.17 : -29)) return 'Australia/Brisbane';
  return lat < -39.2 && lon < 149 ? 'Australia/Hobart' : 'Australia/Sydney';
}

export async function pointForecast(frames, lat, lon) {
  const m = frames.info, [west, , , north] = m.bounds;
  const x = (lon - west) * 4, y = (north - lat) * 4, col = Math.floor(x / 8), row = Math.floor(y / 8);
  const r = await fetch(`${frames.root}${m.version}/points/${row}_${col}.png`);
  if (!r.ok) throw Error('no file');
  const image = await createImageBitmap(await r.blob(), { colorSpaceConversion: 'none', premultiplyAlpha: 'none' });
  const paper = new OffscreenCanvas(100, image.height).getContext('2d', { willReadFrequently: true });
  paper.drawImage(image, 0, 0);
  const d = paper.getImageData(0, 0, 100, image.height).data;
  const px = x - col * 8 + 1, py = y - row * 8 + 1, xi = Math.floor(px), yi = Math.floor(py), fx = px - xi, fy = py - yi;
  const cell = (line, c) => d[(line * 100 + c) * 4];
  const blend = (line) => {
    const c = yi * 10 + xi;
    return (cell(line, c) * (1 - fx) + cell(line, c + 1) * fx) * (1 - fy) + (cell(line, c + 10) * (1 - fx) + cell(line, c + 11) * fx) * fy;
  };
  const steps = m.times.length, first = {};
  let at = 0;
  for (const [k, n] of Object.entries(m.bands)) {
    first[k] = at;
    at += n * steps;
  }
  const line = (k, i, b) => first[k] + i * m.bands[k] + b;
  const has = Object.fromEntries([...Object.keys(m.layers).map((k) => [k, new Set(m.layers[k])]), ['more', new Set(m.more)], ['models', new Set(m.models)]]);

  // The nearest cell with water in it, for the waves.
  let sea = null, far = Infinity;
  const known = m.layers.wave[0];
  if (known != null) for (let c = 0; c < 100; c++) {
    if (cell(line('wave', known, 2), c) < 200) continue;
    const la = north - (row * 8 + Math.floor(c / 10) - 1) / 4, lo = west + (col * 8 + (c % 10) - 1) / 4, km = kmBetween(lat, lon, la, lo);
    if (km < far) { far = km; sea = { c, lat: la, lon: lo }; }
  }

  // Each value at each three hours; hours between lie on a straight line.
  const every = (k, read) => m.times.map((_, i) => (has[k].has(i) ? read(i) : null));
  const flow = (k, get, scale) => every(k, (i) => {
    const u = (get(line(k, i, 0)) - 128) / scale, v = (get(line(k, i, 1)) - 128) / scale;
    return [u, v, Math.hypot(u, v)];
  });
  const atSea = (l) => cell(l, sea.c), hours = (steps - 1) * 3 + 1, times = Array.from({ length: hours }, (_, h) => m.times[0] + h * 3600);
  const between = (list, f = (v) => v) => times.map((_, h) => {
    const i = Math.floor(h / 3), a = list[i], b = list[Math.min(i + 1, steps - 1)], t = (h % 3) / 3;
    return a == null || (t && b == null) ? null : t ? f(Array.isArray(a) ? a.map((v, n) => v * (1 - t) + b[n] * t) : a * (1 - t) + b * t) : f(a);
  });
  const size = (list) => between(list, (v) => v[2]), from = (list) => between(list, (v) => ((Math.atan2(-v[0], -v[1]) * 180) / Math.PI + 360) % 360);

  const wind = flow('wind', blend, 1), temp = between(every('air', (i) => blend(line('air', i, 0)) / 3.8 - 15));
  const cloud = between(every('air', (i) => blend(line('air', i, 1)) / 2.55));
  // Rain is the total up to each three hours, so it is shared among them.
  const wet = every('air', (i) => (blend(line('air', i, 2)) / 25) ** 2), rain = times.map((_, h) => (wet[Math.ceil(h / 3)] == null ? null : wet[Math.ceil(h / 3)] / 3));
  const cape = between(every('more', (i) => blend(line('more', i, 2)) * 20));
  const code = times.map((_, h) => {
    const p = rain[h], c = cloud[h];
    if (p == null || c == null) return null;
    if (p >= 0.3 && cape[h] >= 1000) return 95;
    return p >= 2.5 ? 65 : p >= 1 ? 63 : p >= 0.2 ? 61 : c > 80 ? 3 : c > 45 ? 2 : c > 15 ? 1 : 0;
  });
  const weather = {
    timezone: zone(lat, lon),
    hourly: {
      time: times, temperature_2m: temp, cloud_cover: cloud, precipitation: rain, weather_code: code, cape,
      wind_speed_10m: size(wind), wind_direction_10m: from(wind), wind_gusts_10m: between(every('wind', (i) => blend(line('wind', i, 2)))),
      pressure_msl: between(every('press', (i) => blend(line('press', i, 0)) / 2.55 + 960)),
    },
  };
  // Each model's own speed, so the scoring can see how far they agree.
  const one = { time: times };
  ['ecmwf_ifs', 'ukmo_global_deterministic_10km', 'gfs_global'].forEach((id, b) => {
    one[`wind_speed_10m_${id}`] = between(every('models', (i) => blend(line('models', i, b))));
    one[`wind_direction_10m_${id}`] = weather.hourly.wind_direction_10m;
    one[`wind_gusts_10m_${id}`] = weather.hourly.wind_gusts_10m;
  });
  let marine = null;
  if (sea) {
    const wave = flow('wave', atSea, 10), swell = flow('swell', atSea, 10), current = flow('ocean', atSea, 12.7), tides = new Set(m.tide);
    marine = {
      latitude: sea.lat, longitude: sea.lon,
      hourly: {
        time: times, wave_height: size(wave), wave_direction: from(wave), swell_wave_height: size(swell), swell_wave_direction: from(swell),
        wave_period: between(every('more', (i) => atSea(line('more', i, 0)) / 10)), swell_wave_period: between(every('more', (i) => atSea(line('more', i, 1)) / 10)),
        sea_surface_temperature: between(every('ocean', (i) => atSea(line('ocean', i, 2)) / 7)),
        ocean_current_velocity: size(current), ocean_current_direction: from(current).map((v) => (v == null ? null : (v + 180) % 360)),
        sea_level_height_msl: times.map((_, h) => (tides.has(h) ? (cell(at + h, sea.c) * 256 + cell(at + hours + h, sea.c)) / 100 - 8 : null)),
      },
    };
  }
  return { raw: [JSON.stringify(weather), marine && JSON.stringify(marine), JSON.stringify({ hourly: one }), null, null], at: m.generated * 1000, simple: true };
}
