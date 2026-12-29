// The week as one drawing: the wind as a coloured curve, nights shaded, and
// the good hours to fish marked underneath. Drag anywhere to move in time.
import { css, windStops } from './scales.js';
import { $, clock, prefs, short, show, unit, weekday } from './say.js';

export class Week {
  constructor(onTime) {
    this.canvas = $('line');
    this.onTime = onTime;
    this.from = this.to = this.time = 0;
    this.wall = (t) => t;
    const at = (e) => {
      const r = this.canvas.getBoundingClientRect(), f = (e.clientX - r.left - this.pad) / (r.width - 2 * this.pad);
      return this.from + Math.min(1, Math.max(0, f)) * (this.to - this.from);
    };
    this.canvas.addEventListener('pointerdown', (e) => {
      this.canvas.setPointerCapture(e.pointerId);
      this.held = true;
      onTime(at(e));
    });
    this.canvas.addEventListener('pointermove', (e) => {
      if (this.held) onTime(at(e));
      this.hover = e.pointerType === 'mouse' ? at(e) : null;
      this.draw();
    });
    for (const x of ['pointerup', 'pointercancel']) this.canvas.addEventListener(x, () => (this.held = false));
    this.canvas.addEventListener('pointerleave', () => {
      this.hover = null;
      this.draw();
    });
    this.canvas.addEventListener('keydown', (e) => {
      const step = { ArrowRight: 1, ArrowLeft: -1, ArrowUp: 1, ArrowDown: -1, PageUp: 24, PageDown: -24 }[e.key];
      if (!step) return;
      e.preventDefault();
      onTime(Math.min(this.to, Math.max(this.from, this.time + step * this.nudge)));
    });
    new ResizeObserver(() => this.draw()).observe(this.canvas);
  }

  pad = 18;
  nudge = 36e5;

  /** [forecast] may be missing: then only the days are drawn. */
  set({ from, to, wall, forecast, nudge = 36e5 }) {
    Object.assign(this, { from, to, wall, forecast, nudge });
    this.draw();
  }

  move(time) {
    this.time = time;
    this.canvas.setAttribute('aria-valuetext', `${weekday(this.wall(time))} ${clock(this.wall(time), true)}`);
    this.canvas.setAttribute('aria-valuenow', Math.round((time - this.from) / 36e5));
    this.draw();
  }

  draw() {
    if (this.queued) return;
    this.queued = requestAnimationFrame(() => {
      this.queued = 0;
      this.paint();
    });
  }

  paint() {
    const c = this.canvas, w = c.clientWidth, H = c.clientHeight, r = devicePixelRatio || 1;
    if (!w || !(this.to > this.from)) return;
    if (c.width !== Math.round(w * r)) c.width = Math.round(w * r);
    if (c.height !== Math.round(H * r)) c.height = Math.round(H * r);
    const x = c.getContext('2d'), size = parseFloat(getComputedStyle(document.documentElement).fontSize);
    x.setTransform(r, 0, 0, r, 0, 0);
    x.clearRect(0, 0, w, H);
    const at = (t) => this.pad + ((t - this.from) / (this.to - this.from)) * (w - 2 * this.pad);
    const top = 26, base = H - 17, f = this.forecast;
    const font = (weight, px) => (x.font = `${weight} ${px}px Instrument, sans-serif`);
    x.textBaseline = 'middle';

    if (this.to - this.from < 864e5) {
      // The radar covers two hours.
      x.fillStyle = '#e9eef0';
      x.beginPath(); x.roundRect(this.pad, 42, w - 2 * this.pad, 8, 4); x.fill();
      x.fillStyle = '#536570'; font(500, size * 0.92);
      x.fillText(clock(this.wall(this.from), true), this.pad, 68);
      x.textAlign = 'right'; x.fillText(clock(this.wall(this.to), true), w - this.pad, 68); x.textAlign = 'left';
    } else {
      const hours = (f?.hours ?? []).filter((q) => q.t >= this.from - 36e5 && q.t <= this.to + 36e5);
      // Nights.
      x.fillStyle = '#f0f4f7';
      let dark = null;
      for (const q of [...hours, null]) {
        if (q && !q.day) dark ??= q.t;
        else if (dark != null) {
          const a = Math.max(this.pad, at(dark)), b = Math.min(w - this.pad, at(q ? q.t : hours.at(-1).t));
          if (b > a) x.fillRect(a, top, b - a, base - top);
          dark = null;
        }
      }
      // Good times to go stand behind the curve as well as under it.
      for (const d of f && !f.expired ? f.days : []) {
        if (!d.best) continue;
        const a = Math.max(this.pad, at(d.best.start)), b = Math.min(w - this.pad, at(d.best.end));
        x.fillStyle = 'rgba(11,122,85,.2)';
        if (b > a) x.fillRect(a, top, Math.max(5, b - a), base - top + 4);
      }
      // Wind: the area takes the map's colours, so the two read together.
      const known = hours.filter((q) => q.wind != null);
      if (known.length > 1) {
        const high = Math.max(35, ...known.map((q) => q.gust ?? q.wind)), y = (v) => base - (v / high) * (base - top - 4);
        const path = (key) => known.forEach((q, i) => (i ? x.lineTo(at(q.t), y(q[key] ?? q.wind)) : x.moveTo(at(q.t), y(q[key] ?? q.wind))));
        x.save();
        x.beginPath(); x.rect(this.pad, 0, w - 2 * this.pad, H); x.clip();
        const g = x.createLinearGradient(at(known[0].t), 0, at(known.at(-1).t), 0), span = known.at(-1).t - known[0].t;
        for (let i = 0; i < known.length; i += 2) g.addColorStop((known[i].t - known[0].t) / span, css(windStops, known[i].wind));
        x.beginPath(); path('wind'); x.lineTo(at(known.at(-1).t), base); x.lineTo(at(known[0].t), base); x.closePath();
        x.globalAlpha = 0.85; x.fillStyle = g; x.fill(); x.globalAlpha = 1;
        x.beginPath(); path('gust'); x.strokeStyle = 'rgba(14,31,43,.38)'; x.lineWidth = 1.2; x.setLineDash([3, 3]); x.stroke(); x.setLineDash([]);
        x.restore();
      } else {
        x.fillStyle = '#e4eaed'; x.fillRect(this.pad, base - 1, w - 2 * this.pad, 1);
      }
      // Good times to go.
      x.fillStyle = '#eef2f4';
      x.beginPath(); x.roundRect(this.pad, base + 4, w - 2 * this.pad, 5, 2.5); x.fill();
      for (const d of f && !f.expired ? f.days : []) {
        if (!d.best) continue;
        const a = Math.max(this.pad, at(d.best.start)), b = Math.min(w - this.pad, at(d.best.end));
        if (b <= a) continue;
        x.fillStyle = d.best.score >= 70 ? '#0b7a55' : '#c59a3a';
        x.beginPath(); x.roundRect(a, base + 4, Math.max(6, b - a), 7, 3); x.fill();
      }
      // Days.
      const first = this.wall(this.from);
      for (let l = first - (first % 864e5); l < this.wall(this.to); l += 864e5) {
        const shift = this.wall(this.from) - this.from, a = Math.max(this.pad, at(l - shift)), b = Math.min(w - this.pad, at(l + 864e5 - shift));
        if (a > this.pad) { x.fillStyle = '#d3dce1'; x.fillRect(Math.round(a), 8, 1, base - 8); }
        x.fillStyle = '#0e1f2b'; font(600, size * 0.92);
        for (const s of [`${weekday(l)} ${new Date(l).getUTCDate()}`, short(l), weekday(l).slice(0, 3)]) {
          if (x.measureText(s).width + 12 > b - a) continue;
          x.fillText(s, a + (a > this.pad ? 7 : 0), 14);
          break;
        }
      }
    }
    const mark = (t, chosen) => {
      const p = at(Math.min(this.to, Math.max(this.from, t)));
      x.fillStyle = chosen ? '#dc4224' : 'rgba(14,31,43,.35)';
      x.fillRect(p - (chosen ? 1.25 : 0.5), 24, chosen ? 2.5 : 1, this.to - this.from < 864e5 ? 32 : base - 20);
      if (!chosen) return;
      x.beginPath(); x.arc(p, 25, 7, 0, 7); x.fill();
      x.strokeStyle = '#fff'; x.lineWidth = 2.5; x.stroke();
    };
    if (this.hover != null && !this.held) {
      mark(this.hover, false);
      const q = f?.hours.reduce((a, b) => (Math.abs(b.t - this.hover) < Math.abs(a.t - this.hover) ? b : a));
      const l = this.wall(this.hover), words = `${short(l)}, ${clock(l - (l % 36e5))}${q?.wind != null ? `, ${show(q.wind, 'wind')} ${unit('wind')}` : ''}`;
      font(600, size * 0.88);
      const wide = x.measureText(words).width + 18, left = Math.min(w - wide - 6, Math.max(6, at(this.hover) - wide / 2));
      x.fillStyle = '#0e1f2b'; x.beginPath(); x.roundRect(left, 30, wide, 25, 6); x.fill();
      x.fillStyle = '#fff'; x.fillText(words, left + 9, 43);
    }
    mark(this.time, true);
  }
}
