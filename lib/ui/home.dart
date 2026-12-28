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
import 'common.dart';
import 'day_detail.dart';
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
    return RefreshIndicator(
      onRefresh: state.refresh,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          _SpotSelector(state: state),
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
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : Panel(
                    child: Column(
                      children: [
                        const Text('Forecast unavailable'),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: state.refresh,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Try again'),
                        ),
                      ],
                    ),
                  )
          else
            ..._forecast(context, a),
        ],
      ),
    );
  }

  List<Widget> _forecast(BuildContext context, Assessment a) {
    final text = Theme.of(context).textTheme;
    final best = a.nextBest;
    final today = a.days.first;
    final hazards = <String>{...today.hazardMessages, ...a.days[1].hazardMessages};
    final hazardous = [today, a.days[1]].any((d) => d.worstHazard == HazardLevel.hazardous);
    final updated = stamp(local(a.forecast.fetchedAt, a.location));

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
          '${hazardous ? 'Hazardous conditions' : 'Weather warning'} today or tomorrow: ${hazards.join('. ')}.',
          color: hazardous ? bad : amber,
        ),
      _BestCard(state: state, a: a, best: best),
      if (!a.expired) WindPanel(a: a, hours: _nextDay(a), settings: state.settings, observed: state.observed),
      if (a.current != null) _Conditions(state: state, hour: a.current!.data),
      if (!a.expired)
        Panel(
          padding: 8,
          child: Column(
            children: [for (final day in a.days.skip(1).take(3)) DayRow(state: state, a: a, day: day)],
          ),
        ),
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
            const Text(
              'Check official warnings before you leave',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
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
        style: text.bodyMedium?.copyWith(color: textSoft, fontSize: 15),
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

class _SpotSelector extends StatelessWidget {
  const _SpotSelector({required this.state});
  final AppState state;

  static final _chip = OutlinedButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 18),
    minimumSize: const Size(64, 50),
    textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
  );

  @override
  Widget build(BuildContext context) {
    final spot = state.spot!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => chooseSpot(context, state),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(spot.name, style: Theme.of(context).textTheme.headlineLarge),
                      const SizedBox(height: 2),
                      Text(
                        spot.region.isEmpty ? 'Tap to change location' : '${spot.region}, tap to change',
                        style: const TextStyle(color: textSoft, fontSize: 16),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.expand_more_rounded, size: 32),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Wrap(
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
        ),
      ],
    );
  }
}

class _BestCard extends StatelessWidget {
  const _BestCard({required this.state, required this.a, required this.best});
  final AppState state;
  final Assessment a;
  final ({DaySummary day, FishingWindow window})? best;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final b = best;
    if (a.expired) {
      return const Panel(child: Text('No recommendation: the saved forecast has expired.'));
    }
    if (b == null) {
      final today = a.days.first;
      final insufficient = a.days.every((d) => d.score == null);
      return Panel(
        onTap: () => openDay(context, state, today.date),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(insufficient ? 'Not enough information' : 'No favourable time this week', style: text.headlineMedium),
            const SizedBox(height: 10),
            for (final r in (insufficient ? a.days[1] : today).drawbacks) Text('• $r'),
          ],
        ),
      );
    }
    final w = b.window;
    final when = dayName(b.day.date, a.today);
    return Panel(
      onTap: () => openDay(context, state, b.day.date),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Best time to go', style: TextStyle(color: textSoft)),
          const SizedBox(height: 4),
          Text(when, style: text.headlineMedium),
          Text(timeRange(w.start, w.end, a.location), style: text.headlineLarge),
          const SizedBox(height: 12),
          RatingBadge(w.rating, score: w.score),
          if (w.weatherOnly)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text('Weather only: there is no wave or tide data here.', style: TextStyle(color: textSoft)),
            ),
          const SizedBox(height: 14),
          DayCurve(day: b.day, window: w, location: a.location),
          const SizedBox(height: 14),
          for (final r in w.reasons.take(3)) Text(r),
          for (final c in w.cautions)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.warning_amber_rounded, color: amber, size: 22),
                  const SizedBox(width: 10),
                  Expanded(child: Text(c)),
                ],
              ),
            ),
          const SizedBox(height: 10),
          const Text(
            'An estimate of good conditions, not a chance of catching fish.',
            style: TextStyle(color: textSoft, fontSize: 15),
          ),
        ],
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
          colors: [Color(0x556BEBDD), Color(0x056BEBDD)],
        ).createShader(rect),
    );
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = const Color(0x886BEBDD);
    canvas.drawPath(line, stroke);
    // Redraw the chosen hours brighter.
    var first = hours.indexWhere((h) => !h.time.isBefore(window.start));
    var last = hours.lastIndexWhere((h) => h.time.isBefore(window.end));
    if (first < 0 || last < 0) return;
    final left = point(first).dx, right = point(math.min(hours.length - 1, last + 1)).dx;
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(left, 0, right, size.height));
    canvas.drawPath(water, Paint()..color = const Color(0x40FFA27F));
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

/// The other numbers for this hour, two to a row.
class _Conditions extends StatelessWidget {
  const _Conditions({required this.state, required this.hour});
  final AppState state;
  final HourData hour;

  @override
  Widget build(BuildContext context) {
    final s = state.settings;
    final marine = methodProfiles[state.spot!.method]!.usesMarine;
    final moon = moonInfo(hour.time);
    final tiles = <(String, String)>[
      if (hour.airTemp != null) ('Air', s.temp(hour.airTemp)),
      if (marine && hour.seaTemp != null) ('Water', s.temp(hour.seaTemp)),
      if (marine && hour.waveHeight != null) ('Waves', '${hour.waveHeight!.toStringAsFixed(1)} m'),
      if (hour.rainProbability != null) ('Rain', '${hour.rainProbability!.round()}% chance'),
      ('Moon', '${(moon.illumination * 100).round()}% lit'),
    ];
    // One column when text is large, so nothing is squeezed.
    final wide = MediaQuery.textScalerOf(context).scale(16) < 23;
    return Panel(
      child: LayoutBuilder(
        builder: (context, box) => Wrap(
          runSpacing: 14,
          children: [
            for (final (label, value) in tiles)
              SizedBox(
                width: wide ? box.maxWidth / 2 : box.maxWidth,
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: const TextStyle(color: textSoft, fontSize: 16)),
                      Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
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
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => openDay(context, state, day.date),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 6,
              children: [
                Text(dayName(day.date, a.today), style: Theme.of(context).textTheme.titleMedium),
                if (!a.expired) RatingBadge(day.rating, score: day.score),
              ],
            ),
            const SizedBox(height: 4),
            if (a.expired)
              const Text('Forecast expired', style: TextStyle(color: bad))
            else
              Text(w == null ? 'No favourable time' : 'Best ${timeRange(w.start, w.end, a.location)}'),
            if (winds.isNotEmpty) ...[
              const SizedBox(height: 10),
              WindStrip(hours: [for (final h in day.hours) h.data]),
              const SizedBox(height: 6),
              Text(
                'Wind ${state.settings.windNumber(winds.reduce(math.min))} to '
                '${state.settings.wind(winds.reduce(math.max))}',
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
