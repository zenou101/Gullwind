// The weather on the map. Pictures hold numbers; the graphics card colours
// them, blending smoothly between neighbours and between hours. The streaks
// follow the same numbers, so they always agree with the colours.
import { colour, layers } from './scales.js';

const TAIL = 20;
const mercY = (lat) => 0.5 - Math.log(Math.tan(Math.PI / 4 + (lat * Math.PI) / 360)) / (2 * Math.PI);
const mercX = (lon) => (lon + 180) / 360;

/** Downloads the prepared maps, a few hours ahead of what is shown. */
export class Frames {
  constructor(root) {
    this.root = root;
    this.held = new Map();
  }

  async open() {
    const r = await fetch(`${this.root}manifest.json`, { cache: 'no-cache' });
    if (!r.ok) throw Error('no maps');
    const m = await r.json();
    if (m.version === this.info?.version) return this.info;
    this.held.clear();
    this.info = m;
    [this.west, this.south, this.east, this.north] = m.bounds;
    return m;
  }

  /** Times for which [file] exists. */
  times(file) {
    return (this.info?.layers[file] ?? []).map((i) => this.info.times[i]);
  }

  /** The two pictures either side of a moment, and how far it is between them. */
  around(file, t) {
    const at = this.times(file), ids = this.info?.layers[file] ?? [];
    if (!at.length) return null;
    let i = 0;
    while (i < at.length - 1 && at[i + 1] <= t) i++;
    const j = Math.min(i + 1, at.length - 1);
    return { a: ids[i], b: ids[j], f: i === j ? 0 : Math.min(1, Math.max(0, (t - at[i]) / (at[j] - at[i]))) };
  }

  get(file, id) {
    const key = `${file}/${id}`;
    let f = this.held.get(key);
    if (f) return f;
    f = { ready: null };
    this.held.set(key, f);
    if (this.held.size > 130) this.held.delete(this.held.keys().next().value);
    f.wait = fetch(`${this.root}${this.info.version}/${key}.png`)
      .then((r) => (r.ok ? r.blob() : Promise.reject(Error(r.status))))
      .then((b) => createImageBitmap(b, { colorSpaceConversion: 'none', premultiplyAlpha: 'none' }))
      .then((image) => {
        const c = new OffscreenCanvas(image.width, image.height), x = c.getContext('2d', { willReadFrequently: true });
        x.drawImage(image, 0, 0);
        f.ready = { image, data: x.getImageData(0, 0, image.width, image.height).data, w: image.width, h: image.height };
        return f.ready;
      })
      .catch((e) => {
        // A newer set has replaced this one.
        if (e.message === '404') this.gone?.();
        // Asked for again, but not over and over.
        setTimeout(() => this.held.get(key) === f && this.held.delete(key), 8000);
        return null;
      });
    return f;
  }

  /** Fetches the next few hours quietly, so playing never waits. */
  ahead(file, id, count) {
    const ids = this.info.layers[file], i = ids.indexOf(id);
    for (const next of ids.slice(i + 1, i + 1 + count)) this.get(file, next);
  }

  /** Red, green and blue at a place and moment, or null. */
  sample(file, t, lon, lat) {
    const n = this.around(file, t);
    if (!n || lon <= this.west || lon >= this.east || lat <= this.south || lat >= this.north) return null;
    const a = this.get(file, n.a).ready, b = this.get(file, n.b).ready;
    const one = a ?? b;
    if (!one) return null;
    const x = ((lon - this.west) / (this.east - this.west)) * (one.w - 1);
    const y = ((this.north - lat) / (this.north - this.south)) * (one.h - 1);
    const xi = Math.min(one.w - 2, x | 0), yi = Math.min(one.h - 2, y | 0), fx = x - xi, fy = y - yi;
    const k = (yi * one.w + xi) * 4, down = one.w * 4;
    const pick = (d, c) =>
      (d[k + c] * (1 - fx) + d[k + 4 + c] * fx) * (1 - fy) + (d[k + down + c] * (1 - fx) + d[k + down + 4 + c] * fx) * fy;
    const f = a && b ? n.f : 0;
    return [0, 1, 2].map((c) => (f ? pick(a.data, c) * (1 - f) + pick(b.data, c) * f : pick(one.data, c)));
  }
}

const fieldVertex = `#version 300 es
uniform mat4 m; in vec2 p; out vec2 q;
void main(){ q=p; gl_Position=m*vec4(p,0.,1.); }`;

const fieldFragment = (value) => `#version 300 es
precision highp float;
uniform sampler2D A,B,ramp; uniform float mixed,low,high,alpha; uniform vec4 box; uniform vec2 size;
in vec2 q; out vec4 o;
// Smooth curves between points, not the diamonds plain blending leaves.
vec3 soft(sampler2D s, vec2 uv){
  vec2 x=uv*size-.5, f=fract(x); x=floor(x);
  vec2 w0=(1.-f)*(1.-f)*(1.-f)/6., w1=(4.-6.*f*f+3.*f*f*f)/6., w3=f*f*f/6., w2=1.-w0-w1-w3;
  vec2 g0=w0+w1, g1=w2+w3, h0=(x-.5+w1/g0)/size, h1=(x+1.5+w3/g1)/size;
  return g0.y*(g0.x*texture(s,vec2(h0.x,h0.y)).rgb+g1.x*texture(s,vec2(h1.x,h0.y)).rgb)
        +g1.y*(g0.x*texture(s,vec2(h0.x,h1.y)).rgb+g1.x*texture(s,vec2(h1.x,h1.y)).rgb);
}
void main(){
  float lat=degrees(atan(sinh(3.14159265*(1.-2.*q.y)))), lon=q.x*360.-180.;
  vec2 uv=vec2((lon-box.x)/(box.z-box.x),(box.w-lat)/(box.w-box.y));
  uv=(uv*(size-1.)+.5)/size;
  vec3 c=mix(soft(A,uv),soft(B,uv),mixed)*255.;
  float v=${value};
  o=vec4(texture(ramp,vec2((clamp((v-low)/(high-low),0.,1.)*255.+.5)/256.,.5)).rgb,1.)*alpha;
}`;

const streakVertex = `#version 300 es
uniform mat4 m; uniform vec2 view; uniform float wide;
in vec2 corner; in vec3 a,b; out float fade; out float side;
void main(){
  vec4 p=m*vec4(a.xy,0.,1.), q=m*vec4(b.xy,0.,1.);
  vec2 d=(q.xy/q.w-p.xy/p.w)*view; float len=length(d);
  vec2 n=len>0.001?vec2(-d.y,d.x)/len:vec2(0.);
  vec4 at=corner.x<.5?p:q; float s=corner.x<.5?a.z:b.z;
  at.xy+=n*corner.y*wide*(.55+.45*s)/view*at.w;
  fade=s*step(.001,len); side=corner.y; gl_Position=at;
}`;
const streakFragment = `#version 300 es
precision mediump float; uniform vec4 ink; in float fade,side; out vec4 o;
void main(){ float e=1.-smoothstep(.55,1.,abs(side)); o=ink*fade*fade*e; }`;

function program(gl, vertex, fragment) {
  const p = gl.createProgram();
  for (const [type, text] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
    const s = gl.createShader(type);
    gl.shaderSource(s, text);
    gl.compileShader(s);
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(s));
    gl.attachShader(p, s);
  }
  gl.linkProgram(p);
  const u = {};
  for (let i = 0; i < gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i++) {
    const n = gl.getActiveUniform(p, i).name;
    u[n] = gl.getUniformLocation(p, n);
  }
  return { p, u };
}

/** A map layer in two halves: 'field' for the colours, 'flow' for the streaks. */
export class Weather {
  constructor(frames) {
    this.frames = frames;
    this.kind = 'wind';
    this.time = 0;
    this.still = matchMedia('(prefers-reduced-motion: reduce)').matches;
    this.programs = {};
    this.textures = new Map();
  }

  get layer() {
    return layers[this.kind];
  }

  field() {
    return {
      id: 'field', type: 'custom', renderingMode: '2d',
      onAdd: (map, gl) => this.setUp(map, gl),
      render: (gl, a) => this.drawField(gl, a.defaultProjectionData.mainMatrix),
    };
  }

  flow() {
    return {
      id: 'flow', type: 'custom', renderingMode: '2d',
      render: (gl, a) => this.drawFlow(gl, a.defaultProjectionData.mainMatrix),
    };
  }

  setUp(map, gl) {
    this.map = map;
    this.gl = gl;
    this.programs = {};
    this.textures.clear();
    this.quad = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, this.quad);
    const f = this.frames, x0 = mercX(f.west), x1 = mercX(f.east), y0 = mercY(f.north), y1 = mercY(f.south);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([x0, y0, x1, y0, x0, y1, x1, y1]), gl.STATIC_DRAW);
    this.corners = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, this.corners);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([0, -1, 1, -1, 0, 1, 1, 1]), gl.STATIC_DRAW);
    this.trail = gl.createBuffer();
    this.fieldArray = gl.createVertexArray();
    this.flowArray = gl.createVertexArray();
  }

  show(kind, time) {
    if (kind !== this.kind) this.reseed = true;
    this.kind = kind;
    this.time = time;
    this.map?.triggerRepaint();
  }

  texture(file, id) {
    const key = `${file}/${id}`, gl = this.gl;
    let t = this.textures.get(key);
    if (t) {
      this.textures.delete(key); // Moved to the back: the oldest goes first.
      this.textures.set(key, t);
      return t;
    }
    const f = this.frames.get(file, id);
    if (!f.ready) {
      f.wait.then((r) => r && this.map.triggerRepaint());
      return null;
    }
    t = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, t);
    gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, f.ready.image);
    for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
    this.textures.set(key, t);
    if (this.textures.size > 24) {
      const [oldest, old] = this.textures.entries().next().value;
      gl.deleteTexture(old);
      this.textures.delete(oldest);
    }
    return t;
  }

  ramp(kind) {
    const gl = this.gl, stops = layers[kind].stops, low = stops[0][0], high = stops.at(-1)[0];
    this.ramps ??= {};
    if (this.ramps[kind]?.gl === gl) return this.ramps[kind];
    const d = new Uint8Array(1024);
    for (let i = 0; i < 256; i++) d.set([...colour(stops, low + ((high - low) * i) / 255), 255], i * 4);
    const t = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, t);
    gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, 256, 1, 0, gl.RGBA, gl.UNSIGNED_BYTE, d);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    return (this.ramps[kind] = { gl, t, low, high });
  }

  drawField(gl, matrix) {
    const { layer, kind } = this;
    if (!layer.file) return;
    const n = this.frames.around(layer.file, this.time);
    if (!n) return;
    let a = this.texture(layer.file, n.a), b = this.texture(layer.file, n.b);
    // While an hour is on its way, the last picture of the same layer stays.
    if (!a && !b) [a, b] = this.last?.kind === kind && this.textures.has(this.last.key) ? [this.textures.get(this.last.key), null] : [null, null];
    else this.last = { kind, key: `${layer.file}/${a ? n.a : n.b}` };
    if (!a && !b) return;
    const ramp = this.ramp(kind);
    const { p, u } = (this.programs[kind] ??= program(gl, fieldVertex, fieldFragment(layer.value)));
    gl.useProgram(p);
    [a ?? b, b ?? a, ramp.t].forEach((t, i) => {
      gl.activeTexture(gl.TEXTURE0 + i);
      gl.bindTexture(gl.TEXTURE_2D, t);
      gl.bindSampler?.(i, null);
    });
    gl.uniform1i(u.A, 0);
    gl.uniform1i(u.B, 1);
    gl.uniform1i(u.ramp, 2);
    gl.uniform1f(u.mixed, a && b ? n.f : 0);
    gl.uniform1f(u.low, ramp.low);
    gl.uniform1f(u.high, ramp.high);
    gl.uniform1f(u.alpha, 1);
    const f = this.frames;
    gl.uniform4f(u.box, f.west, f.south, f.east, f.north);
    gl.uniform2f(u.size, ...f.info.size);
    gl.uniformMatrix4fv(u.m, false, matrix);
    gl.bindVertexArray(this.fieldArray);
    gl.bindBuffer(gl.ARRAY_BUFFER, this.quad);
    const at = gl.getAttribLocation(p, 'p');
    gl.enableVertexAttribArray(at);
    gl.vertexAttribPointer(at, 2, gl.FLOAT, false, 0, 0);
    gl.disable(gl.DEPTH_TEST);
    gl.disable(gl.STENCIL_TEST);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    gl.bindVertexArray(null);
  }

  /** Moves every streak on by [dt] seconds. */
  advance(dt) {
    const map = this.map, { width, height } = map.getCanvas().getBoundingClientRect();
    const count = Math.round(Math.min(3200, Math.max(500, (width * height) / 380)));
    if (this.count !== count || this.reseed) {
      this.count = count;
      this.reseed = false;
      this.x = new Float64Array(count * TAIL);
      this.y = new Float64Array(count * TAIL);
      this.age = new Float32Array(count).fill(1e9);
      this.life = new Float32Array(count);
      this.head = 0;
      this.out = new Float32Array(count * (TAIL - 1) * 6);
    }
    const b = map.getBounds(), f = this.frames;
    const x0 = mercX(Math.max(f.west, b.getWest())), x1 = mercX(Math.min(f.east, b.getEast()));
    const y0 = mercY(Math.min(f.north, b.getNorth())), y1 = mercY(Math.max(f.south, b.getSouth()));
    const world = 512 * 2 ** map.getZoom(), layer = this.layer;
    const n = f.around(layer.file, this.time);
    const a = n && f.get(layer.file, n.a).ready, c = n && f.get(layer.file, n.b).ready, one = a || c;
    if (!one) return false;
    const mix = a && c ? n.f : 0, other = a && c ? c : one;
    // Pixels a second for one step of the picture's own scale.
    const push = ((layer.flow * 1.9 + 0) / (layer.flow > 5 ? 10 : 1) / world) * dt * (0.75 + map.getZoom() * 0.07);
    const { w, h, data } = one, late = other.data;
    const head = (this.head = (this.head + 1) % TAIL), before = (head + TAIL - 1) % TAIL;
    const sx = (w - 1) / (f.east - f.west), sy = (h - 1) / (f.north - f.south);
    for (let i = 0; i < count; i++) {
      const k = i * TAIL;
      let x = this.x[k + before], y = this.y[k + before];
      this.age[i] += dt;
      let u = 0, v = 0, ok = false;
      if (this.age[i] < this.life[i] && x > x0 && x < x1 && y > y0 && y < y1) {
        const lon = x * 360 - 180, lat = (Math.atan(Math.sinh(Math.PI * (1 - 2 * y))) * 180) / Math.PI;
        const gx = (lon - f.west) * sx, gy = (f.north - lat) * sy;
        const xi = gx | 0, yi = gy | 0;
        if (xi >= 0 && yi >= 0 && xi < w - 1 && yi < h - 1) {
          const q = (yi * w + xi) * 4, r = q + w * 4, fx = gx - xi, fy = gy - yi;
          const p = (d, c) => (d[q + c] * (1 - fx) + d[q + 4 + c] * fx) * (1 - fy) + (d[r + c] * (1 - fx) + d[r + 4 + c] * fx) * fy;
          u = p(data, 0) * (1 - mix) + p(late, 0) * mix - 128;
          v = p(data, 1) * (1 - mix) + p(late, 1) * mix - 128;
          ok = Math.abs(u) + Math.abs(v) > 0.8;
        }
      }
      if (ok) {
        this.x[k + head] = x + u * push;
        this.y[k + head] = y - v * push;
      } else {
        x = x0 + Math.random() * (x1 - x0);
        y = y0 + Math.random() * (y1 - y0);
        for (let j = 0; j < TAIL; j++) {
          this.x[k + j] = x;
          this.y[k + j] = y;
        }
        this.life[i] = 1.6 + Math.random() * 2.6;
        this.age[i] = this.age[i] > 1e8 ? Math.random() * this.life[i] : 0;
      }
    }
    return true;
  }

  drawFlow(gl, matrix) {
    const layer = this.layer;
    if (!layer.flow || this.hidden) return;
    const now = performance.now(), dt = Math.min(0.05, (now - (this.then ?? now)) / 1000);
    this.then = now;
    // Trails keep one length in time whatever the screen's refresh rate.
    this.owed = (this.owed ?? 0) + dt;
    if (this.still) {
      if (this.stillFor !== `${this.kind}${this.time}${this.map.getZoom()}${this.map.getCenter()}`) {
        this.stillFor = `${this.kind}${this.time}${this.map.getZoom()}${this.map.getCenter()}`;
        this.reseed = true;
        for (let i = 0; i < TAIL; i++) this.advance(0.045);
      }
    } else if (this.owed >= 0.03) {
      this.advance(Math.min(0.05, this.owed));
      this.owed = 0;
    }
    if (!this.out) return void this.map.triggerRepaint();
    const o = this.out, head = this.head;
    // The world is moved to the middle of the view, which keeps small steps
    // exact when zoomed far in.
    const c = this.map.getCenter(), cx = mercX(c.lng), cy = mercY(c.lat);
    let n = 0;
    for (let i = 0; i < this.count; i++) {
      const k = i * TAIL, grown = Math.min(1, this.age[i] * 3), left = Math.min(1, (this.life[i] - this.age[i]) * 2.5);
      const s = Math.max(0, Math.min(grown, left));
      if (!s) continue;
      for (let j = 0; j < TAIL - 1; j++) {
        const p = k + ((head + 1 + j) % TAIL), q = k + ((head + 2 + j) % TAIL);
        if (this.x[p] === this.x[q] && this.y[p] === this.y[q]) continue;
        o[n++] = this.x[p] - cx; o[n++] = this.y[p] - cy; o[n++] = (s * j) / (TAIL - 1);
        o[n++] = this.x[q] - cx; o[n++] = this.y[q] - cy; o[n++] = (s * (j + 1)) / (TAIL - 1);
      }
    }
    const m = Float64Array.from(matrix);
    for (let r = 0; r < 4; r++) m[12 + r] += m[r] * cx + m[4 + r] * cy;
    const { p, u } = (this.programs.flow ??= program(gl, streakVertex, streakFragment));
    gl.useProgram(p);
    gl.uniformMatrix4fv(u.m, false, Float32Array.from(m));
    const canvas = gl.canvas, ratio = canvas.width / canvas.clientWidth;
    gl.uniform2f(u.view, canvas.width / 2, canvas.height / 2);
    gl.uniform1f(u.wide, 1.05 * ratio);
    gl.uniform4f(u.ink, 0.95, 0.95, 0.95, 0.95);
    gl.bindVertexArray(this.flowArray);
    const corner = gl.getAttribLocation(p, 'corner');
    gl.bindBuffer(gl.ARRAY_BUFFER, this.corners);
    gl.enableVertexAttribArray(corner);
    gl.vertexAttribPointer(corner, 2, gl.FLOAT, false, 0, 0);
    gl.bindBuffer(gl.ARRAY_BUFFER, this.trail);
    gl.bufferData(gl.ARRAY_BUFFER, o.subarray(0, n), gl.DYNAMIC_DRAW);
    for (const [name, off] of [['a', 0], ['b', 12]]) {
      const at = gl.getAttribLocation(p, name);
      gl.enableVertexAttribArray(at);
      gl.vertexAttribPointer(at, 3, gl.FLOAT, false, 24, off);
      gl.vertexAttribDivisor(at, 1);
    }
    gl.disable(gl.DEPTH_TEST);
    gl.disable(gl.STENCIL_TEST);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, n / 6);
    gl.bindVertexArray(null);
    if (!this.still) this.map.triggerRepaint();
  }
}
