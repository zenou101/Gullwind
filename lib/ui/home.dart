/// The home screen: are conditions good, when to go, what to expect, any hazard.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../data/species.dart';
import '../engine/astro.dart';
import '../engine/profiles.dart';
import '../engine/scoring.dart';
import '../engine/windows.dart';
import '../models/models.dart';
import '../services/app_state.dart';
import '../services/assessment.dart';
import '../services/format.dart';
import '../services/settings.dart';
import 'assessment_panel.dart';
import 'common.dart';
import 'day_detail.dart';
import 'scene.dart';
import 'sea_panel.dart';
import 'settings_screen.dart' show SettingsButton;
import 'spots.dart';
import 'wind_panel.dart';

const bomWarnings = 'https://www.bom.gov.au/australia/warnings/';
const bomMarine = 'https://www.bom.gov.au/marine/';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final spot = state.spot;
    if (spot == null) return Welcome(state: state);
    final a = state.assessment;
    final now = state.now();
    return RefreshIndicator(
      onRefresh: state.refresh,
      child: ListView(
        padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          SeaScene(
            look: SeaLook.at(now, spot.latitude, spot.longitude, a?.current?.data),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                gutter(context, 20),
                MediaQuery.paddingOf(context).top + 6,
                gutter(context, 12),
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SpotSelector(state: state),
                  const SizedBox(height: 26),
                  if (a != null) _Verdict(state: state, a: a) else const SizedBox(height: 60),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter(context)),
            child: Column(
              children: [
                if (state.error != null)
                  Notice(
                    a == null
                        ? '${state.error} No forecast has been saved for this spot yet.'
                        : '${state.error} Showing the saved forecast.',
                    icon: Icons.cloud_off_rounded,
                  ),
                if (a == null)
                  state.loading
                      ? const Padding(
                          padding: EdgeInsets.all(40),
                          child: Column(
                            children: [CircularProgressIndicator(), SizedBox(height: 16), Text('Getting the forecast')],
                          ),
                        )
                      : FilledButton.icon(
                          onPressed: state.refresh,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Try again'),
                        )
                else
                  ..._forecast(context, a),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _forecast(BuildContext context, Assessment a) {
    final today = a.days.first;
    final hazards = distinctWarnings([...today.hazards, ...a.days[1].hazards]);
    final hazardous = [today, a.days[1]].any((d) => d.worstHazard == HazardLevel.hazardous);
    final updated = stamp(local(a.forecast.fetchedAt, a.location));
    final hours = _nextDay(a);
    final usesSea = methodProfiles[state.spot!.method]!.usesMarine;
    final example = a.nextBest?.window.middle ?? today.example ?? a.days[1].example;

    return [
      if (a.expired)
        Notice(
          'This forecast is out of date (downloaded $updated). Refresh before relying on it.',
          color: bad,
          icon: Icons.history_rounded,
        )
      else if (a.stale)
        Notice('Saved forecast downloaded $updated. It may no longer be accurate.', icon: Icons.history_rounded),
      if (hazards.isNotEmpty && !a.expired)
        Notice(
          '${hazardous ? 'Hazardous conditions' : 'Take care'} today or tomorrow: ${hazards.join('. ')}.',
          color: hazardous ? bad : amber,
        ),
      if (!a.expired) ...[
        if (example != null) AssessmentPanel(a: a, hour: example),
        if (a.current != null) _Now(state: state, hour: a.current!.data, usesSea: usesSea),
        _HourStrip(state: state, a: a),
        WindPanel(a: a, hours: hours, settings: state.settings, observed: state.observed),
        if (usesSea) SeaPanel(a: a, hours: hours, onRetry: state.refresh),
        Panel(
          padding: 8,
          child: Column(
            children: [for (final day in a.days.skip(1).take(3)) DayRow(state: state, a: a, day: day)],
          ),
        ),
      ],
      ListenableBuilder(
        listenable: state.voice.speaking,
        builder: (context, _) {
          final speaking = state.voice.speaking.value;
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60)),
                icon: Icon(speaking ? Icons.stop_rounded : Icons.volume_up_rounded, size: 28),
                label: Text(speaking ? 'Stop speaking' : 'Hear the forecast'),
                onPressed: () async {
                  if (speaking) return state.voice.stop();
                  final problem = await state.voice.speak(spokenForecast(a), state.settings.speechRate);
                  if (problem != null && context.mounted) showMessage(context, problem);
                },
              ),
            ),
          );
        },
      ),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Check official warnings before you leave', style: Theme.of(context).textTheme.titleMedium),
            const Text('Gullwind has not checked them for you.', style: TextStyle(color: textSoft)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                OutlinedButton(onPressed: () => openLink(context, bomMarine), child: const Text('Marine')),
                OutlinedButton(onPressed: () => openLink(context, bomWarnings), child: const Text('Weather')),
              ],
            ),
          ],
        ),
      ),
      Text(
        'Updated $updated. Forecasts are computer estimates.',
        textAlign: TextAlign.center,
        style: const TextStyle(color: textSoft, fontSize: 15),
      ),
      TextButton.icon(
        onPressed: state.loading ? null : state.refresh,
        icon: const Icon(Icons.refresh_rounded),
        label: Text(state.loading ? 'Refreshing' : 'Refresh forecast'),
      ),
      TextButton(
        onPressed: () => openLink(context, 'https://open-meteo.com/'),
        child: const Text('Weather data by Open-Meteo.com', style: TextStyle(fontSize: 15, color: textSoft)),
      ),
    ];
  }

  /// The hour in progress and the 24 after it.
  List<HourData> _nextDay(Assessment a) {
    final from = a.now.subtract(const Duration(hours: 1));
    return a.forecast.hours.where((h) => h.time.isAfter(from)).take(25).toList();
  }
}

/// Place, method and target, written on the sky.
class _SpotSelector extends StatelessWidget {
  const _SpotSelector({required this.state});
  final AppState state;

  static final _chip = OutlinedButton.styleFrom(
    backgroundColor: const Color(0x29FFFFFF),
    padding: const EdgeInsets.symmetric(horizontal: 18),
    minimumSize: const Size(64, 48),
    textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
  );

  @override
  Widget build(BuildContext context) {
    final spot = state.spot!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => chooseSpot(context, state),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // The arrow follows the last word, however long the name.
                        Text.rich(
                          TextSpan(
                            text: '${spot.name}\u00A0',
                            children: const [
                              WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: Icon(Icons.expand_more_rounded, size: 30),
                              ),
                            ],
                          ),
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        Text(
                          spot.region.isEmpty ? 'Tap to change location' : '${spot.region}, tap to change',
                          style: const TextStyle(fontSize: 16),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SettingsButton(state: state),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            OutlinedButton(
              style: _chip,
              child: Text(spot.method.label),
              onPressed: () async {
                final m = await pickOne(
                  context,
                  'How are you fishing?',
                  FishingMethod.values,
                  (m) => m.label,
                  spot.method,
                );
                if (m != null) await state.updateSpot(spot.copyWith(method: m));
              },
            ),
            OutlinedButton(
              style: _chip,
              child: Text(speciesById(spot.speciesId).name),
              onPressed: () async {
                final s = await pickOne(
                  context,
                  'What are you after?',
                  speciesList,
                  (s) => s.name,
                  speciesById(spot.speciesId),
                );
                if (s != null) await state.updateSpot(spot.copyWith(speciesId: s.id));
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// The answer to "when should I go?", the largest words in the app.
class _Verdict extends StatelessWidget {
  const _Verdict({required this.state, required this.a});
  final AppState state;
  final Assessment a;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (a.expired) return Text('Saved forecast has expired', style: text.headlineMedium);
    final b = a.nextBest;
    if (b == null) {
      final today = a.days.first;
      final insufficient = a.days.every((d) => d.score == null);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(insufficient ? 'Not enough information' : 'No favourable time this week', style: text.headlineLarge),
          const SizedBox(height: 10),
          for (final r in (insufficient ? a.days[1] : today).drawbacks.take(3)) Text(r),
        ],
      );
    }
    final w = b.window;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => openDay(context, state, b.day.date),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Best time to go', style: TextStyle(fontSize: 18)),
            Text(dayName(b.day.date, a.today), style: text.headlineLarge),
            Text(
              briefRange(w.start, w.end, a.location),
              semanticsLabel: timeRange(w.start, w.end, a.location),
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
              style: const TextStyle(fontSize: 54, fontWeight: FontWeight.w800, height: 1.08, letterSpacing: -2),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                ScoreRing(w.score, w.rating),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${w.rating.label} conditions', style: text.titleLarge),
                      const Text('An estimate, not a chance of catching fish', style: TextStyle(fontSize: 16)),
                    ],
                  ),
                ),
              ],
            ),
            if (w.weatherOnly)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('Weather only: some sea data is missing here.'),
              ),
          ],
        ),
      ),
    );
  }
}

/// This hour's numbers, just under the surface.
class _Now extends StatelessWidget {
  const _Now({required this.state, required this.hour, required this.usesSea});
  final AppState state;
  final HourData hour;
  final bool usesSea;

  @override
  Widget build(BuildContext context) {
    final s = state.settings, h = hour;
    String from(double? d) => d == null ? '' : 'from ${compassName(d)}';
    final tiles = <Widget>[
      if (h.windSpeed != null)
        _tile('Wind', s.windNumber(h.windSpeed!), s.windUnit.label, from(h.windDirection), h.windDirection),
      if (usesSea && h.waveHeight != null)
        _tile('Waves', h.waveHeight!.toStringAsFixed(1), 'm', from(h.waveDirection), h.waveDirection),
      if (usesSea && h.swellHeight != null)
        _tile('Swell', h.swellHeight!.toStringAsFixed(1), 'm', from(h.swellDirection), h.swellDirection),
      if (h.airTemp != null)
        _tile(
          'Air',
          s.temp(h.airTemp),
          '',
          [
            if (usesSea && h.seaTemp != null) 'water ${s.temp(h.seaTemp)}',
            if (h.rainProbability != null) '${h.rainProbability!.round()}% rain',
          ].join(', '),
          null,
        ),
    ];
    // One column when text is large, so nothing is squeezed.
    final columns = MediaQuery.textScalerOf(context).scale(16) < 23 ? 2 : 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 20),
      child: LayoutBuilder(
        builder: (context, box) => Wrap(
          runSpacing: 18,
          children: [
            SizedBox(
              width: box.maxWidth,
              child: Text('Right now', style: Theme.of(context).textTheme.titleLarge),
            ),
            for (final t in tiles) SizedBox(width: box.maxWidth / columns, child: t),
          ],
        ),
      ),
    );
  }

  Widget _tile(String label, String value, String unit, String note, double? direction) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: textSoft, fontSize: 16)),
        BigValue(value, unit, size: 40),
        Row(
          children: [
            if (direction != null) ...[FlowArrow(direction, size: 20, color: lagoon), const SizedBox(width: 6)],
            Flexible(child: Text(note, style: const TextStyle(fontSize: 16))),
          ],
        ),
      ],
    ),
  );
}

/// The next 24 hours side by side, best time marked.
class _HourStrip extends StatelessWidget {
  const _HourStrip({required this.state, required this.a});
  final AppState state;
  final Assessment a;

  @override
  Widget build(BuildContext context) {
    final hours = [
      if (a.current != null) a.current!,
      for (final d in a.days.take(2))
        for (final h in d.hours)
          if (h.time != a.current?.time) h,
    ].take(24).toList();
    if (hours.isEmpty) return const SizedBox.shrink();
    final s = state.settings, best = a.nextBest?.window;
    final sea = hours.any((h) => h.data.waveHeight != null) && methodProfiles[state.spot!.method]!.usesMarine;
    return Panel(
      padding: 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Text('Next 24 hours', style: Theme.of(context).textTheme.titleLarge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'Wind in ${s.windUnit.label}${sea ? ', waves in metres' : ''}',
              style: const TextStyle(color: textSoft, fontSize: 16),
            ),
          ),
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.5,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
              child: Row(
                children: [
                  for (final h in hours)
                    _HourColumn(
                      hour: h,
                      a: a,
                      settings: s,
                      sea: sea,
                      best: best != null && !h.time.isBefore(best.start) && h.time.isBefore(best.end),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HourColumn extends StatelessWidget {
  const _HourColumn({
    required this.hour,
    required this.a,
    required this.settings,
    required this.sea,
    required this.best,
  });
  final HourScore hour;
  final Assessment a;
  final Settings settings;
  final bool sea, best;

  @override
  Widget build(BuildContext context) {
    final d = hour.data, now = !hour.time.isAfter(a.now);
    final time = shortClock(local(hour.time, a.location));
    final sky = skyWords(d.weatherCode, night: sunAltitude(hour.time, a.spot.latitude, a.spot.longitude) < -1);
    final color = hour.hazardLevel == HazardLevel.hazardous ? bad : ratingColor(hour.rating);
    return Semantics(
      label:
          '${now ? 'Now' : time}, ${sky.words}, ${settings.temp(d.airTemp)}, wind ${settings.wind(d.windSpeed)}'
          '${sea && d.waveHeight != null ? ', waves ${d.waveHeight!.toStringAsFixed(1)} metres' : ''}'
          ', ${hour.hazardLevel == HazardLevel.hazardous ? 'hazardous' : hour.rating.label}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: best ? dawn.withValues(alpha: 0.2) : null,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          children: [
            Text(now ? 'Now' : time, style: TextStyle(fontSize: 16, color: best ? dawn : textSoft)),
            const SizedBox(height: 8),
            Icon(sky.icon, size: 26, color: sky.icon == Icons.wb_sunny_rounded ? amber : textMain),
            const SizedBox(height: 4),
            Text(d.airTemp == null ? '–' : settings.temp(d.airTemp).replaceAll(RegExp('[CF]'), '')),
            const SizedBox(height: 10),
            if (d.windDirection != null) FlowArrow(d.windDirection!, size: 20, color: lagoon),
            Text(
              d.windSpeed == null ? '–' : settings.windNumber(d.windSpeed!),
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
            ),
            if (sea) ...[
              const SizedBox(height: 8),
              const Icon(Icons.waves_rounded, size: 20, color: lagoon),
              Text(d.waveHeight?.toStringAsFixed(1) ?? '–', style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
            const SizedBox(height: 10),
            Container(
              width: 34,
              height: 7,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
            ),
          ],
        ),
      ),
    );
  }
}

/// The day's hourly scores drawn as a swell, with the best window lit.
class DayCurve extends StatelessWidget {
  const DayCurve({super.key, required this.day, required this.window, required this.location});
  final DaySummary day;
  final FishingWindow window;
  final tz.Location location;

  @override
  Widget build(BuildContext context) {
    final hours = day.hours.where((h) => h.score != null).toList();
    if (hours.length < 4) return const SizedBox.shrink();
    String at(DateTime t) => shortClock(local(t, location));
    return Semantics(
      label: 'Suitability through the day, highest ${timeRange(window.start, window.end, location)}',
      excludeSemantics: true,
      child: Column(
        children: [
          SizedBox(
            height: 76,
            width: double.infinity,
            child: CustomPaint(painter: _CurvePainter(hours, window)),
          ),
          // The same times are written large above, so these stay small.
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(at(hours.first.time), style: const TextStyle(color: textSoft, fontSize: 14)),
                Text(at(hours[hours.length ~/ 2].time), style: const TextStyle(color: textSoft, fontSize: 14)),
                Text(at(hours.last.time), style: const TextStyle(color: textSoft, fontSize: 14)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.hours, this.window);
  final List<HourScore> hours;
  final FishingWindow window;

  @override
  void paint(Canvas canvas, Size size) {
    Offset point(int i) =>
        Offset(size.width * i / (hours.length - 1), 4 + (size.height - 8) * (1 - hours[i].score! / 100));
    final line = Path()..moveTo(0, point(0).dy);
    for (var i = 1; i < hours.length; i++) {
      final a = point(i - 1), b = point(i), mid = (a.dx + b.dx) / 2;
      line.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    final water = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    final rect = Offset.zero & size;
    canvas.drawPath(
      water,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x5586DEEA), Color(0x0586DEEA)],
        ).createShader(rect),
    );
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = const Color(0x8886DEEA);
    canvas.drawPath(line, stroke);
    // Redraw the chosen hours brighter.
    var first = hours.indexWhere((h) => !h.time.isBefore(window.start));
    var last = hours.lastIndexWhere((h) => h.time.isBefore(window.end));
    if (first < 0 || last < 0) return;
    final left = point(first).dx, right = point(math.min(hours.length - 1, last + 1)).dx;
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(left, 0, right, size.height));
    canvas.drawPath(water, Paint()..color = const Color(0x40FFA184));
    canvas.drawPath(
      line,
      stroke
        ..color = dawn
        ..strokeWidth = 4,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CurvePainter old) => old.hours != hours || old.window != window;
}

/// One day: name, best time, rating, and its wind from morning to night.
class DayRow extends StatelessWidget {
  const DayRow({super.key, required this.state, required this.a, required this.day});
  final AppState state;
  final Assessment a;
  final DaySummary day;

  @override
  Widget build(BuildContext context) {
    final w = day.best;
    final hazard = day.worstHazard;
    final winds = [
      for (final h in day.hours)
        if (h.data.windSpeed != null) h.data.windSpeed!,
    ];
    double? highest(double? Function(HourData) of) {
      final v = day.hours.map((h) => of(h.data)).whereType<double>();
      return v.isEmpty ? null : v.reduce(math.max);
    }

    final wave = highest((h) => h.waveHeight), swell = highest((h) => h.swellHeight);
    final sea = !methodProfiles[state.spot!.method]!.usesMarine
        ? ''
        : '${wave == null ? '' : ', waves to ${wave.toStringAsFixed(1)} m'}'
              '${swell == null ? '' : ', swell to ${swell.toStringAsFixed(1)} m'}';
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => openDay(context, state, day.date),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(dayName(day.date, a.today), style: Theme.of(context).textTheme.titleMedium),
                      if (a.expired)
                        const Text('Forecast expired', style: TextStyle(color: bad))
                      else ...[
                        Text(
                          day.rating.label,
                          style: TextStyle(color: ratingColor(day.rating), fontWeight: FontWeight.w700),
                        ),
                        Text(w == null ? 'No favourable time' : 'Best ${briefRange(w.start, w.end, a.location)}'),
                      ],
                    ],
                  ),
                ),
                if (day.score != null && !a.expired) ScoreRing(day.score!, day.rating, size: 62),
              ],
            ),
            if (winds.isNotEmpty) ...[
              const SizedBox(height: 10),
              WindStrip(hours: [for (final h in day.hours) h.data]),
              const SizedBox(height: 6),
              Text(
                'Wind ${state.settings.windNumber(winds.reduce(math.min))} to '
                '${state.settings.wind(winds.reduce(math.max))}$sea',
                style: const TextStyle(color: textSoft, fontSize: 16),
              ),
            ],
            if (hazard != HazardLevel.none)
              Text(
                '${day.hazardMessages.join('. ')}.',
                style: TextStyle(color: hazard == HazardLevel.hazardous ? bad : amber),
              ),
          ],
        ),
      ),
    );
  }
}
