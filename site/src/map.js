// The map itself: our own quiet style over free OpenStreetMap data.
import * as maplibre from 'maplibre-gl';
import towns from './towns.json';
import { Weather } from './weather.js';

maplibre.setWorkerUrl(new URL(`map-worker.js?${BUILD}`, location.href).href);

const ink = '#0e1f2b';
const name = ['coalesce', ['get', 'name:en'], ['get', 'name']];
const halo = { 'text-color': ink, 'text-halo-color': 'rgba(255,255,255,.72)', 'text-halo-width': 1.4, 'text-halo-blur': 0.6 };

function style() {
  const line = (id, layer, filter, paint, extra = {}) => ({ id, type: 'line', source: 'osm', 'source-layer': layer, filter, paint, ...extra });
  const text = (id, layer, filter, layout, paint = {}, extra = {}) => ({
    id, type: 'symbol', source: 'osm', 'source-layer': layer, filter,
    layout: { 'text-font': ['Noto Sans Regular'], 'text-field': name, 'text-size': 13, ...layout },
    paint: { ...halo, ...paint }, ...extra,
  });
  return {
    version: 8,
    glyphs: 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf',
    sources: {
      osm: { type: 'vector', url: 'https://tiles.openfreemap.org/planet' },
      land: { type: 'geojson', data: { type: 'FeatureCollection', features: [] } },
      towns: { type: 'geojson', data: { type: 'FeatureCollection', features: [] } },
    },
    layers: [
      { id: 'back', type: 'background', paint: { 'background-color': '#a9c4d4' } },
      // Covers the land under sea layers. From zoom 9 the outline is too
      // coarse to be fair to the shore, so it gives way.
      {
        id: 'land', type: 'fill', source: 'land', layout: { visibility: 'none' },
        // Not quite solid: solid fills are drawn first, under the weather.
        paint: { 'fill-color': 'rgba(233,237,238,.996)', 'fill-antialias': false, 'fill-opacity': ['interpolate', ['linear'], ['zoom'], 8.5, 1, 10, 0] },
      },
      { id: 'lakes', type: 'fill', source: 'osm', 'source-layer': 'water', minzoom: 7, filter: ['!=', ['get', 'class'], 'ocean'], paint: { 'fill-color': 'rgba(255,255,255,.22)' } },
      line('rivers', 'waterway', ['in', ['get', 'class'], ['literal', ['river', 'canal']]], { 'line-color': 'rgba(14,31,43,.2)', 'line-width': ['interpolate', ['linear'], ['zoom'], 8, 0.5, 13, 2] }, { minzoom: 8 }),
      line('roads', 'transportation', ['in', ['get', 'class'], ['literal', ['motorway', 'trunk', 'primary', 'secondary', 'tertiary']]], { 'line-color': 'rgba(255,255,255,.5)', 'line-width': ['interpolate', ['linear'], ['zoom'], 7, 0.4, 13, 3] }, { minzoom: 7 }),
      line('streets', 'transportation', ['in', ['get', 'class'], ['literal', ['minor', 'service', 'track', 'path']]], { 'line-color': 'rgba(255,255,255,.35)', 'line-width': ['interpolate', ['linear'], ['zoom'], 11, 0.4, 14, 1.6] }, { minzoom: 11 }),
      line('piers', 'transportation', ['==', ['get', 'class'], 'pier'], { 'line-color': 'rgba(14,31,43,.75)', 'line-width': 2 }, { minzoom: 11 }),
      line('states', 'boundary', ['all', ['<=', ['get', 'admin_level'], 4], ['!=', ['get', 'maritime'], 1]], { 'line-color': 'rgba(14,31,43,.22)', 'line-width': 0.9 }),
      line('coast', 'water', ['==', ['get', 'class'], 'ocean'], { 'line-color': 'rgba(14,31,43,.62)', 'line-width': ['interpolate', ['linear'], ['zoom'], 3, 0.7, 8, 1.4, 12, 2] }),
      text('seas', 'water_name', ['in', ['get', 'class'], ['literal', ['ocean', 'sea', 'bay', 'strait']]], { 'text-font': ['Noto Sans Italic'], 'text-size': 13, 'text-letter-spacing': 0.06, 'text-max-width': 7 }, { 'text-color': 'rgba(14,31,43,.68)', 'text-halo-width': 0.8, 'text-halo-color': 'rgba(255,255,255,.4)' }),
      text('villages', 'place', ['in', ['get', 'class'], ['literal', ['town', 'village', 'hamlet', 'island', 'suburb']]], { 'text-size': ['interpolate', ['linear'], ['zoom'], 7, 12, 12, 15], 'symbol-sort-key': ['get', 'rank'], 'text-padding': 10 }, {}, { minzoom: 7.2 }),
      {
        id: 'towns', type: 'symbol', source: 'towns',
        filter: ['<=', ['get', 'rank'], ['step', ['zoom'], 1, 4.6, 2, 5.8, 3]],
        layout: {
          'text-font': ['Noto Sans Bold'],
          'text-field': ['format', ['get', 'name'], { 'font-scale': 0.9 }, ['get', 'value'], { 'font-scale': 1.15 }],
          'text-size': ['interpolate', ['linear'], ['zoom'], 3.5, 13, 7, 16.5],
          'text-line-height': 1.15, 'text-padding': 5, 'symbol-sort-key': ['get', 'rank'],
          'text-variable-anchor': ['top', 'bottom', 'left', 'right'], 'text-radial-offset': 0.35, 'text-justify': 'auto',
          'icon-image': 'dot', 'icon-size': ['case', ['==', ['get', 'rank'], 0], 2, 1], 'icon-allow-overlap': true, 'icon-optional': false, 'text-optional': true,
        },
        paint: { ...halo, 'text-halo-width': 1.6 },
      },
    ],
  };
}

export function makeMap(frames, start, credits) {
  const map = new maplibre.Map({
    container: 'map', style: style(), center: start.center, zoom: start.zoom,
    minZoom: 2.6, maxZoom: 13, maxPitch: 0, dragRotate: false, pitchWithRotate: false, touchPitch: false,
    attributionControl: false, fadeDuration: 120, renderWorldCopies: false,
    maxBounds: frames.info ? [[frames.west, frames.south], [frames.east, frames.north]] : undefined,
  });
  map.touchZoomRotate.disableRotation();
  map.keyboard.disableRotation();
  map.addControl(new maplibre.AttributionControl({ compact: true, customAttribution: credits }), 'bottom-left');
  map.setMissingStyleImageResolver((id) => {
    if (id !== 'dot' || map.hasImage('dot')) return;
    const c = new OffscreenCanvas(20, 20), x = c.getContext('2d');
    x.fillStyle = '#fff'; x.beginPath(); x.arc(10, 10, 8, 0, 7); x.fill();
    x.fillStyle = ink; x.beginPath(); x.arc(10, 10, 5, 0, 7); x.fill();
    map.addImage('dot', x.getImageData(0, 0, 20, 20), { pixelRatio: 2 });
  });
  const weather = new Weather(frames);
  map.on('load', () => {
    if (!frames.info) return;
    map.addLayer(weather.field(), 'land');
    map.addLayer(weather.flow(), 'states');
  });
  return { map, weather };
}

/** Writes a number under each town. [say] turns a place into text. */
export function labelTowns(map, spot, say) {
  map.getSource('towns')?.setData({
    type: 'FeatureCollection',
    // The pin already marks a town it stands on.
    features: (spot ? [{ type: 'Feature', geometry: { type: 'Point', coordinates: [spot.lon, spot.lat] }, properties: { name: '', value: '', rank: 0 } }] : []).concat(towns.filter((t) => !spot || Math.hypot(t[1] - spot.lon, t[2] - spot.lat) > 0.06).map(([name, lon, lat, rank]) => {
      const value = say(lon, lat);
      return { type: 'Feature', geometry: { type: 'Point', coordinates: [lon, lat] }, properties: { name, rank, value: value ? `\n${value}` : '' } };
    })),
  });
}

export function pin(map, onDrag) {
  const el = document.createElement('div');
  el.className = 'pin';
  return new maplibre.Marker({ element: el, anchor: 'center' });
}
export const { Popup } = maplibre;

/** Rain radar: the last two hours, one set of pictures for each ten minutes. */
export class Radar {
  constructor(map) {
    this.map = map;
    this.frames = [];
  }

  async load() {
    const r = await fetch('https://api.rainviewer.com/public/weather-maps.json');
    if (!r.ok) throw Error('radar');
    const j = await r.json();
    this.hide();
    this.frames = j.radar.past.map((f) => ({ time: f.time, url: `${j.host}${f.path}/256/{z}/{x}/{y}/2/1_1.png` }));
    this.at = this.frames.length - 1;
  }

  show(i) {
    this.at = i;
    // The frame shown and the next one, so playing does not flicker.
    for (const k of [i, (i + 1) % this.frames.length]) {
      const id = `radar${k}`;
      if (this.map.getSource(id)) continue;
      this.map.addSource(id, { type: 'raster', tiles: [this.frames[k].url], tileSize: 256, maxzoom: 7 });
      this.map.addLayer({ id, type: 'raster', source: id, paint: { 'raster-opacity': 0, 'raster-fade-duration': 0, 'raster-opacity-transition': { duration: 0 } } }, 'states');
    }
    this.frames.forEach((_, k) => this.map.getLayer(`radar${k}`) && this.map.setPaintProperty(`radar${k}`, 'raster-opacity', k === i ? 0.85 : 0));
  }

  hide() {
    this.frames.forEach((_, k) => {
      if (!this.map.getLayer(`radar${k}`)) return;
      this.map.removeLayer(`radar${k}`);
      this.map.removeSource(`radar${k}`);
    });
  }
}
