// The side panel: is it worth going, when, and why.
import { $, clock, compass, dayName, h, quiet, short, show, svg, unit, weekday } from './say.js';

const rules = {
  'Western Australia': 'https://www.dpird.wa.gov.au/individuals/recreational-fishing/recreational-fishing-rules/',
  'South Australia': 'https://pir.sa.gov.au/recreational_fishing/rules',
  Victoria: 'https://vfa.vic.gov.au/recreational-fishing/recreational-fishing-guide',
  'New South Wales': 'https://www.dpi.nsw.gov.au/fishing/recreational/fishing-rules-and-regs',
  Queensland: 'https://www.qld.gov.au/recreation/activities/boating-fishing/rec-fishing/rules',
  Tasmania: 'https://fishing.tas.gov.au/',
  'Northern Territory': 'https://nt.gov.au/marine/recreational-fishing',
  'Australian Capital Territory': 'https://www.act.gov.au/environment/animals-and-plants/animals/wildlife-management/fish/recreational-fishing-in-the-act',
};
const picks = [['Fremantle', 'Western Australia'], ['Glenelg', 'South Australia'], ['St Kilda', 'Victoria'], ['Port Stephens', 'New South Wales'], ['Hervey Bay', 'Queensland'], ['Hobart', 'Tasmania'], ['Darwin', 'Northern Territory']];
const rated = { excellent: 'Excellent', good: 'Good', fair: 'Fair', poor: 'Poor', veryPoor: 'Very poor', insufficient: 'No score' };
const star = '<path d="m12 3.500 2.600 5.600 6.100.700-4.500 4.200 1.200 6-5.400-3-5.400 3 1.200-6-4.500-4.200 6.100-.700z"/>';

export function shade(q, night) {
  if (q.score == null) return '#e9eef0';
  if (!q.day && !night) return '#dbe2e8';
  return q.score >= 85 ? '#0b7a55' : q.score >= 70 ? '#46a882' : q.score >= 55 ? '#cfe3c9' : '#e9eef0';
}

/** The best of the merely fair times. */
export const fairest = (f) => f.days.map((d) => d.fair).filter(Boolean).sort((a, b) => b.score - a.score || a.start - b.start)[0];

/** "Today, 5 to 8 am", or "Now, until 8 am" while it lasts. */
export function whenBest(b, f, now) {
  if (now >= b.start && now < b.end) return `Now, until ${clock(b.to)}`;
  return `${dayName(b.from, f.today)}, ${quiet(b.when).replace(/ (am|pm)/g, '\u00a0$1')}`;
}

export function drawStart(app) {
  $('place').replaceChildren(
    h('p.start', {}, 'Know when to cast.'),
    h('p.soft', {}, 'Choose where you fish and see the best time to go this week. Free, with no account and no ads.'),
    h('p', { style: 'margin-top:18px' }, h('button.key', { onclick: () => app.locate() }, 'Use my location')),
    h('ul.picks', {}, picks.map(([n, r]) => h('li', {}, h('button', { onclick: () => app.findOne(n, r) }, n, h('span', {}, r))))),
    h('p.fine', {}, 'You can also pick any point on the map.'));
}

export function drawPlace(app) {
  const { spot, forecast: f, choices, prefs } = app, box = $('place');
  const saved = prefs.spots.some((s) => s.lat === spot.lat && s.lon === spot.lon);
  const select = (value, list, label, change) => h('select', { 'aria-label': label, onchange: (e) => change(e.target.value) }, list.map(([v, t]) => h('option', { value: v, selected: v === value }, t)));
  const out = [
    h('div.top', {},
      h('div', {}, h('h2', {}, spot.name), h('span.soft', {}, spot.region ?? '')),
      h('button.star', { 'aria-pressed': String(saved), 'aria-label': saved ? 'Remove from saved places' : 'Save this place', title: saved ? 'Saved' : 'Save', onclick: () => app.toggleSaved() }, svg(star))),
    h('div', {},
      h('span.as', {}, select(prefs.method, choices.methods.map((m) => [m.id, m.label]), 'How you fish', (v) => app.change({ method: v })), 'for'),
      ' ', h('span.as', {}, select(prefs.species, choices.species.map((s) => [s.id, s.name.replace(/ \(general\)/, '')]), 'What you are after', (v) => app.change({ species: v })))),
  ];
  if (!f) {
    box.replaceChildren(...out, ...(app.problem
      ? [h('p.care', {}, app.problem), h('p', { style: 'margin-top:14px' }, h('button.key', { onclick: () => app.load() }, 'Try again'))]
      : [h('div.wait', { style: 'height:64px;margin-top:22px' }), h('div.wait', { style: 'width:80%' }), h('div.wait', { style: 'height:180px;margin-top:26px' })]));
    return;
  }
  const now = Date.now(), best = f.best, hour = f.hours[0];
  if (f.expired) out.push(h('p.care', {}, 'This saved forecast is too old to use. ', h('button.plain', { onclick: () => app.load(true) }, 'Refresh')));
  else {
    if (best) out.push(
      h('button.verdict', { onclick: () => app.setTime((best.start + best.end) / 2), 'aria-label': `Best time to go: ${whenBest(best, f, now)}. Score ${best.score}, ${rated[best.rating]}. Show on the map` },
        h('strong', {}, whenBest(best, f, now)),
        h(`span.score.${best.rating}`, {}, String(best.score), h('small', {}, rated[best.rating]))),
      h('p.say', {}, best.reasons.slice(0, 2).join(' ')));
    else {
      const pick = fairest(f);
      out.push(pick
        ? h('button.verdict', { onclick: () => app.setTime((pick.start + pick.end) / 2) }, h('strong', {}, whenBest(pick, f, now)), h('span.score.fair', {}, String(pick.score), h('small', {}, 'Fair')))
        : h('p.start', { style: 'margin-top:20px' }, 'No good time this week'),
      h('p.say', {}, pick ? 'The pick of a week with nothing better than fair.' : f.days.find((d) => d.drawbacks.length && d.score != null)?.drawbacks.slice(0, 2).join(' ') ?? ''));
    }
    if (f.cautions.length) out.push(h(`p.care${f.hazardous ? '.stop' : ''}`, {}, h('b', {}, f.hazardous ? 'Dangerous conditions today or tomorrow. ' : 'Take care today or tomorrow. '), `${f.cautions.join('. ')}.`));
    if (app.problem || f.stale || !navigator.onLine) out.push(h('p.care', {}, `${app.problem ?? (navigator.onLine ? '' : 'No internet.')} Showing the forecast saved ${weekday(app.wall(f.fetchedAt))} at ${clock(app.wall(f.fetchedAt), true)}.`.trim()));
    const fact = (label, v, u, tail) => h('div', {}, h('span', {}, label), h('b', {}, v == null ? '–' : `${v}`, v == null ? '' : h('small', {}, ` ${u}`)), h('span', {}, tail || '\u00a0'));
    const later = f.hours[1]?.tide, tide = hour.tide == null || later == null ? null : later > hour.tide ? 'Rising' : 'Falling';
    out.push(h('div.now', {},
      fact('Wind now', show(hour.wind, 'wind'), unit('wind'), hour.dir == null ? '' : compass(hour.dir)),
      fact('Waves', show(hour.wave, 'm'), 'm', f.sheltered && hour.wave != null ? 'out at sea' : hour.waveDir == null ? '' : compass(hour.waveDir)),
      tide ? h('div', {}, h('span', {}, 'Tide'), h('b', {}, tide), h('span', {}, turn(f, later > hour.tide))) : fact('Air', show(hour.temp, 'temp'), unit('temp'), '')));
    out.push(h('div.days', {}, f.days.map((d) => {
      const own = f.hours.filter((q) => q.l >= d.date && q.l < d.date + 864e5), lead = own.length ? new Date(own[0].l).getUTCHours() : 0;
      return h('button', { 'data-day': d.date, onclick: () => app.setTime(d.best ?? d.fair ? ((d.best ?? d.fair).start + (d.best ?? d.fair).end) / 2 : d.example ?? own[0].t) },
        h('b', {}, short(d.date)),
        h('span', {}, h('span.hours', { 'aria-hidden': 'true' }, Array.from({ length: lead }, () => h('i', { style: 'background:#fff' })), own.map((q) => h('i', { style: `background:${shade(q, prefs.night)}` }))),
          h('small', {}, d.best ? quiet(d.best.when) : d.fair ? `Fair, ${quiet(d.fair.when)}` : d.score == null ? 'Nothing left today' : 'No good time')),
        h(`em.${d.rating}`, { 'aria-label': `score ${d.score ?? 'unknown'}` }, String(d.score ?? '–')));
    })));
    if (f.simple) out.push(h('p.fine', {}, 'Worked out from the weather map. A finer forecast takes over as soon as the forecast service answers.'));
    if (f.why) {
      const l = app.wall(f.why.time);
      out.push(h('h3', {}, `Why, for ${clock(l)} ${dayName(l, f.today).toLowerCase().replace(/^(?!to)/, 'on ').replace(/\b[a-z]+day$/, (x) => (x === 'today' ? x : x[0].toUpperCase() + x.slice(1)))}`),
        f.why.held ? h('p.soft', {}, f.why.held) : null,
        h('ul.why', {}, f.why.parts.map((p) => h('li', {}, h('b', {}, `${p.title}: ${p.word.toLowerCase()}`), h('p', {}, p.reason)))));
    }
  }
  const s = f.sun[0];
  out.push(h('h3', {}, 'About this place'),
    h('dl.facts', {},
      ...[['Sunrise', s?.rise && clock(s.rise, true)], ['Sunset', s?.set && clock(s.set, true)], ['Moon', `${f.moon.name}, ${f.moon.lit}% lit`], ['Water', hour.sea != null && `${show(hour.sea, 'temp')}${unit('temp')}`],
        ['Position', `${Math.abs(spot.lat).toFixed(3)}° S, ${spot.lon.toFixed(3)}° E`], ['Updated', `${weekday(app.wall(f.fetchedAt))} ${clock(app.wall(f.fetchedAt), true)}`]]
        .filter((x) => x[1]).flatMap(([a, b]) => [h('dt', {}, a), h('dd', {}, b)])),
    h('h3', {}, 'Check before you go'),
    h('div.links', {}, ...[['Official weather warnings', 'https://www.bom.gov.au/australia/warnings/'], ['Official marine forecast', 'https://www.bom.gov.au/marine/'], rules[spot.region] && [`Fishing rules in ${spot.region}`, rules[spot.region]]].filter(Boolean).map(([t, u]) => h('a', { href: u, target: '_blank', rel: 'noopener' }, t))),
    h('p.fine', {}, 'Scores are estimates for planning, not a chance of catching fish. nagi. does not show official warnings.'));
  box.replaceChildren(...out.filter(Boolean));
  markDay(app);
}

/** When the tide next turns. */
function turn(f, rising) {
  for (let i = 1; i < f.hours.length - 1; i++) {
    const a = f.hours[i].tide, b = f.hours[i + 1].tide;
    if (a == null || b == null) return '';
    if (rising ? b < a : b > a) return `${rising ? 'high' : 'low'} ${clock(f.hours[i].l)}`;
  }
  return '';
}

export function markDay(app) {
  const l = app.wall(app.time);
  for (const b of $('place').querySelectorAll('[data-day]')) b.setAttribute('aria-pressed', String(l >= +b.dataset.day && l < +b.dataset.day + 864e5));
}
