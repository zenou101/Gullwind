/// One day in detail: hourly suitability, charts, tides, sun and moon.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../data/species.dart';
import '../engine/astro.dart';
import '../engine/profiles.dart';
import '../engine/scoring.dart';
import '../engine/windows.dart';
import '../services/app_state.dart';
import '../services/assessment.dart';
import '../services/format.dart';
import 'assessment_panel.dart';
import 'common.dart';
import 'home.dart' show DayCurve;
import 'scene.dart';
import 'sea_panel.dart';
import 'wind_panel.dart';

const bomTides = 'https://www.bom.gov.au/australia/tides/';

/// Windy is opened as an ordinary website at the spot; Gullwind reads nothing
/// from it.
String windyUrl(double lat, double lon, String overlay) {
  final y = lat.toStringAsFixed(3), x = lon.toStringAsFixed(3);
  return 'https://www.windy.com/$y/$x?${overlay.isEmpty ? '' : '$overlay,'}$y,$x,10';
}

void openDay(BuildContext context, AppState state, DateTime date) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => DayScreen(state: state, date: date),
    ),
  );
}

class DayScreen extends StatelessWidget {
  const DayScreen({super.key, required this.state, required this.date});
  final AppState state;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final a = state.assessment;
        final day = a?.days.where((d) => d.date == date).firstOrNull;
        if (a == null || day == null || day.hours.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: Text(a == null ? 'Forecast' : dayName(date, a.today))),
            body: const Center(child: Text('No forecast for this day.')),
          );
        }
        return Scaffold(
          body: StatusStrip(
            child: ListView(
              padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                _hero(context, a, day),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: gutter(context)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _content(context, a, day)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The sea as it should look at the best time, or at midday without one.
  Widget _hero(BuildContext context, Assessment a, DaySummary day) {
    final text = Theme.of(context).textTheme;
    final best = a.expired ? null : day.best;
    final shown = best?.hours[best.hours.length ~/ 2] ?? day.hours[day.hours.length ~/ 2];
    return SeaScene(
      look: SeaLook.at(shown.time, a.spot.latitude, a.spot.longitude, shown.data),
      child: Padding(
        padding: EdgeInsets.fromLTRB(gutter(context, 8), MediaQuery.paddingOf(context).top + 6, gutter(context, 20), 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const BackButton(color: textMain),
            Padding(
              padding: const EdgeInsets.only(left: 12, top: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(dayName(date, a.today), style: text.headlineLarge),
                        const SizedBox(height: 4),
                        Text(
                          best == null ? 'No favourable time' : 'Best ${briefRange(best.start, best.end, a.location)}',
                          style: text.titleLarge,
                        ),
                        if (!a.expired) Text('${day.rating.label} conditions'),
                      ],
                    ),
                  ),
                  if (day.score != null && !a.expired) ScoreRing(day.score!, day.rating, size: 84),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, Assessment a, DaySummary day) {
    final spot = state.spot!;
    final profile = methodProfiles[spot.method]!;
    final midnight = tz.TZDateTime(a.location, date.year, date.month, date.day).toUtc();
    final sun = sunTimes(midnight, spot.latitude, spot.longitude);
    final moonRise = moonTimes(midnight, spot.latitude, spot.longitude);
    final noon = midnight.add(const Duration(hours: 12));
    final moon = moonInfo(noon);
    String at(DateTime? t) => t == null ? 'none today' : clock(local(t, a.location));
    final shown = day.hours.where((h) => h.daylight || state.settings.nightFishing).toList();
    final species = speciesById(spot.speciesId);
    final best = day.best;
    final example =
        best?.hours[best.hours.length ~/ 2] ??
        shown.where((h) => h.score != null).fold<HourScore?>(null, (x, h) => x == null || h.score! > x.score! ? h : x);

    return [
      if (a.expired) const Notice('This saved forecast has expired. It is shown for reference only.', color: bad),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (best != null && !a.expired) ...[
              Text(
                'Why ${briefRange(best.start, best.end, a.location)}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              DayCurve(day: day, window: best, location: a.location),
              const SizedBox(height: 12),
              for (final r in best.reasons) Text(r),
            ] else ...[
              Text('What holds it back', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              for (final r in day.drawbacks) Text(r),
            ],
            for (final m in day.hazardMessages)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: amber),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(m, style: const TextStyle(color: amber)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      if (example != null) AssessmentPanel(a: a, hour: example),
      WindPanel(a: a, hours: [for (final h in day.hours) h.data], settings: state.settings, start: best?.start),
      if (profile.usesMarine)
        SeaPanel(a: a, hours: [for (final h in day.hours) h.data], start: best?.start, onRetry: state.refresh),
      const SectionTitle('Hour by hour'),
      Panel(
        padding: 8,
        child: Column(
          children: [
            if (shown.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No daylight hours left today.')),
            for (final h in shown) _HourTile(state: state, a: a, hour: h),
          ],
        ),
      ),
      if (example != null) ...[
        const SectionTitle('How the score is worked out'),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'For the hour starting ${clock(local(example.time, a.location))}. Each factor is scored out of 100. The '
                'overall score mixes the three parts below, but is never higher than ease of fishing, which is only as '
                'good as its weakest factor.',
                style: const TextStyle(color: textSoft),
              ),
              for (final part in Part.values)
                if (example.parts[part] != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: Text(
                      '${part.label}: ${example.parts[part]}/100',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  for (final f in example.factors.where((f) => f.part == part))
                    MergeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${Factor.labels[f.id]}: ${f.score.round()}/100${part == Part.practical ? '' : ' (weight ${f.weight.round()})'}',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              value: f.score / 100,
                              minHeight: 8,
                              borderRadius: BorderRadius.circular(8),
                              color: ratingColor(Rating.of(f.score.round())),
                              backgroundColor: cardAlt,
                            ),
                            Text(f.note, style: const TextStyle(color: textSoft, fontSize: 16)),
                          ],
                        ),
                      ),
                    ),
                ],
              for (final id in [...example.missingEssential, ...example.missingOptional])
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    '${Factor.labels[id]}: data not available, not included.',
                    style: const TextStyle(color: amber),
                  ),
                ),
              if (species.waterTempMin == null && species.id != 'general')
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'No verified ${species.name} preferences are loaded, so the general method scoring is used.',
                    style: const TextStyle(color: textSoft),
                  ),
                ),
            ],
          ),
        ),
      ],
      if (profile.usesMarine) ...[const SectionTitle('Tide (modelled)'), _TidePanel(a: a, day: day)],
      const SectionTitle('Sun and moon'),
      Panel(
        child: Column(
          children: [
            Fact(Icons.wb_twilight_rounded, 'Sunrise and sunset', '${at(sun.rise)} and ${at(sun.set)}'),
            Fact(
              Icons.dark_mode_outlined,
              'Moon',
              '${moon.name}, ${(moon.illumination * 100).round()}% lit, day ${moon.ageDays.round()} of 29',
            ),
            Fact(Icons.nights_stay_outlined, 'Moonrise and moonset', '${at(moonRise.rise)} and ${at(moonRise.set)}'),
            if (state.settings.solunar) ...[
              for (final p in solunarPeriods(midnight, spot.latitude, spot.longitude))
                Fact(
                  Icons.brightness_3_outlined,
                  p.major ? 'Solunar major period' : 'Solunar minor period',
                  'around ${clock(local(p.time, a.location))}',
                ),
              const Text(
                'Solunar periods are a traditional idea with weak evidence. They do not change the score.',
                style: TextStyle(color: textSoft, fontSize: 15),
              ),
            ],
          ],
        ),
      ),
      const SectionTitle('Detailed maps'),
      Panel(
        child: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (label, overlay) in const [
              ('Wind', 'wind'),
              ('Rain', 'rain'),
              ('Waves', 'waves'),
              ('Swell', 'swell1'),
              ('Forecast', ''),
            ])
              OutlinedButton(
                onPressed: () => openLink(context, windyUrl(spot.latitude, spot.longitude, overlay)),
                child: Text('Windy: $label'),
              ),
          ],
        ),
      ),
      if (state.settings.advanced || day.hours.isNotEmpty)
        Panel(
          padding: 0,
          child: ExpansionTile(
            title: const Text('Air pressure'),
            initiallyExpanded: state.settings.advanced,
            shape: const Border(),
            childrenPadding: const EdgeInsets.all(16),
            children: [
              LineChart(title: 'Air pressure (hPa)', points: [for (final h in day.hours) _pt(a, h, h.data.pressure)]),
            ],
          ),
        ),
    ];
  }

  (String, double?) _pt(Assessment a, HourScore h, double? v) => (shortClock(local(h.time, a.location)), v);
}

class _HourTile extends StatelessWidget {
  const _HourTile({required this.state, required this.a, required this.hour});
  final AppState state;
  final Assessment a;
  final HourScore hour;

  @override
  Widget build(BuildContext context) {
    final d = hour.data;
    final s = state.settings;
    final hazard = hour.hazardLevel;
    final usesSea = methodProfiles[a.spot.method]!.usesMarine;
    final sea = [
      if (usesSea && d.waveHeight != null) 'waves ${d.waveHeight!.toStringAsFixed(1)} m',
      if (usesSea && d.swellHeight != null) 'swell ${d.swellHeight!.toStringAsFixed(1)} m',
      if ((d.precipitation ?? 0) >= 0.2) 'rain ${d.precipitation!.toStringAsFixed(1)} mm',
    ].join(', ');
    final color = hazard == HazardLevel.hazardous ? bad : ratingColor(hour.rating);
    final label = hazard == HazardLevel.hazardous ? 'Hazardous' : hour.rating.label;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 6,
              height: 52,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    children: [
                      Text(clock(local(hour.time, a.location)), style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        hour.score == null ? label : '$label ${hour.score}',
                        style: TextStyle(color: color, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      if (d.windDirection != null) ...[
                        FlowArrow(d.windDirection!, size: 18, color: lagoon),
                        const SizedBox(width: 6),
                      ],
                      Flexible(child: Text('Wind ${s.wind(d.windSpeed)}, ${s.temp(d.airTemp)}')),
                    ],
                  ),
                  if (sea.isNotEmpty) Text('${sea[0].toUpperCase()}${sea.substring(1)}'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TidePanel extends StatelessWidget {
  const _TidePanel({required this.a, required this.day});
  final Assessment a;
  final DaySummary day;

  @override
  Widget build(BuildContext context) {
    final has = day.hours.any((h) => h.data.seaLevel != null);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!has)
            const Text('No modelled sea level for this spot.')
          else ...[
            for (final t in turningPoints([for (final h in day.hours) h.data]))
              Fact(
                t.high ? Icons.north_rounded : Icons.south_rounded,
                t.high ? 'Modelled high water' : 'Modelled low water',
                'around ${clock(local(t.time, a.location))}',
              ),
            LineChart(
              title: 'Sea level (m, from mean sea level)',
              points: [for (final h in day.hours) (shortClock(local(h.time, a.location)), h.data.seaLevel)],
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'An ocean model estimate from Open-Meteo, downloaded ${stamp(local(a.forecast.fetchedAt, a.location))}. '
            'It is not a tide station prediction, can be badly wrong in rivers and harbours, and must not be used for '
            'navigation. Check the official prediction.',
            style: const TextStyle(color: textSoft, fontSize: 15),
          ),
          const SizedBox(height: 10),
          OutlinedButton(onPressed: () => openLink(context, bomTides), child: const Text('Official tide predictions')),
        ],
      ),
    );
  }
}

/// A small single-series chart with its range and end times written out.
class LineChart extends StatelessWidget {
  const LineChart({super.key, required this.title, required this.points});
  final String title;
  final List<(String, double?)> points;

  @override
  Widget build(BuildContext context) {
    final values = [
      for (final p in points)
        if (p.$2 != null) p.$2!,
    ];
    if (values.length < 2) {
      return Padding(padding: const EdgeInsets.only(bottom: 16), child: Text('$title: not available'));
    }
    final lo = values.reduce(math.min), hi = values.reduce(math.max);
    final summary = '$title: from ${lo.toStringAsFixed(1)} to ${hi.toStringAsFixed(1)}';
    return Semantics(
      label: summary,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(summary, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            SizedBox(
              height: 90,
              width: double.infinity,
              child: CustomPaint(painter: _LinePainter(points, lo, hi)),
            ),
            ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(points.first.$1, style: const TextStyle(color: textSoft, fontSize: 14)),
                  Text(points.last.$1, style: const TextStyle(color: textSoft, fontSize: 14)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.points, this.lo, this.hi);
  final List<(String, double?)> points;
  final double lo, hi;

  @override
  void paint(Canvas canvas, Size size) {
    final span = hi - lo == 0 ? 1.0 : hi - lo;
    final grid = Paint()..color = const Color(0x33FFFFFF);
    canvas.drawLine(Offset.zero, Offset(size.width, 0), grid);
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), grid);
    final line = Paint()
      ..color = lagoon
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    var drawing = false;
    for (var i = 0; i < points.length; i++) {
      final v = points[i].$2;
      if (v == null) {
        drawing = false;
        continue;
      }
      final x = size.width * i / math.max(1, points.length - 1);
      final y = size.height - 4 - (size.height - 8) * (v - lo) / span;
      drawing ? path.lineTo(x, y) : path.moveTo(x, y);
      drawing = true;
    }
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.points != points;
}
