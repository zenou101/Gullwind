/// Best fishing windows over the coming seven days, in the spot's local time.
library;

import 'dart:math' as math;

import 'package:timezone/timezone.dart' as tz;

import 'scoring.dart';

class FishingWindow {
  FishingWindow(this.hours);
  final List<HourScore> hours;

  DateTime get start => hours.first.time;
  DateTime get end => hours.last.time.add(const Duration(hours: 1));

  double get average => hours.fold<int>(0, (a, h) => a + h.score!) / hours.length;
  int get score => average.round();
  int get minimum => hours.map((h) => h.score!).reduce(math.min);
  Rating get rating => Rating.of(score);
  bool get weatherOnly => hours.any((h) => h.weatherOnly);

  double get _spread {
    final a = average;
    return math.sqrt(hours.fold<double>(0, (s, h) => s + math.pow(h.score! - a, 2)) / hours.length);
  }

  /// Ranks on average, worst hour and steadiness; three hours is preferred.
  double get rank =>
      0.6 * average +
      0.25 * minimum +
      0.15 * math.max(0, 100 - 2 * _spread) +
      (hours.length == 3
          ? 1.5
          : hours.length == 4
          ? 1.0
          : 0);

  /// The hour that stands for the whole window.
  HourScore get middle => hours[hours.length ~/ 2];

  Set<String> get cautions => distinctWarnings([for (final h in hours) ...h.hazards]);

  /// Reasons taken from the factors that actually scored well.
  List<String> get reasons {
    final mid = middle;
    // The weather factors appear twice, so the practical ones are left out.
    final good = mid.factors.where((f) => f.score >= 70 && f.part != Part.practical).toList()
      ..sort((a, b) => (b.weight * b.score).compareTo(a.weight * a.score));
    return [for (final f in good.take(4)) _sentence(f.note)];
  }
}

String _sentence(String s) => '${s[0].toUpperCase()}${s.substring(1)}.';

class DaySummary {
  DaySummary({required this.date, required this.hours, required this.windows});

  /// Local calendar date at the fishing spot.
  final DateTime date;

  /// All hours of the day that have not already passed.
  final List<HourScore> hours;

  /// Recommended windows, best first. Empty when nothing is favourable.
  final List<FishingWindow> windows;

  FishingWindow? get best => windows.isEmpty ? null : windows.first;

  /// The window's score, or for a day with none, the best three-hour daylight
  /// average (shown as information, not a recommendation).
  int? get score {
    if (best != null) return best!.score;
    final scored = [
      for (final h in hours)
        if (h.daylight && h.score != null) h.score!,
    ];
    if (scored.isEmpty) return null;
    final n = math.min(3, scored.length);
    var top = 0.0;
    for (var i = 0; i + n <= scored.length; i++) {
      top = math.max(top, scored.sublist(i, i + n).reduce((a, b) => a + b) / n);
    }
    // Without a recommended window the day never reads as Good or better.
    return math.min(69, top.round());
  }

  Rating get rating => Rating.of(score);

  /// The hour that explains the day: the middle of its best window, or failing
  /// that its best hour of daylight.
  HourScore? get example {
    if (best != null) return best!.middle;
    HourScore? top;
    for (final h in hours) {
      if (h.daylight && h.score != null && (top == null || h.score! > top.score!)) top = h;
    }
    return top;
  }

  HazardLevel get worstHazard => hours
      .where((h) => h.daylight)
      .fold(HazardLevel.none, (a, h) => h.hazardLevel.index > a.index ? h.hazardLevel : a);

  /// Everything that could go wrong in daylight, before tidying up.
  List<Hazard> get hazards => [
    for (final h in hours)
      if (h.daylight) ...h.hazards,
  ];

  Set<String> get hazardMessages => distinctWarnings(hazards);

  /// Why the day has no recommendation, from the hours' actual factors.
  List<String> get drawbacks {
    final daytime = hours.where((h) => h.daylight).toList();
    if (daytime.isEmpty) return const ['No daylight hours are left today.'];
    if (daytime.every((h) => h.score == null)) {
      return const ['There is no wind forecast for this day yet.'];
    }
    final worst = <String, FactorScore>{};
    final count = <String, int>{};
    for (final h in daytime) {
      for (final f in h.factors.where((f) => f.score < 55 && f.part != Part.conditions)) {
        count[f.id] = (count[f.id] ?? 0) + 1;
        if (worst[f.id] == null || f.score < worst[f.id]!.score) worst[f.id] = f;
      }
    }
    // What makes fishing impractical comes before what makes fish shy.
    int rank(String id) => worst[id]!.part == Part.practical ? 0 : 1;
    final ids = count.keys.toList()
      ..sort((a, b) {
        final byPart = rank(a).compareTo(rank(b));
        return byPart != 0 ? byPart : (count[b]! * worst[b]!.weight).compareTo(count[a]! * worst[a]!.weight);
      });
    return [
      if (daytime.any((h) => h.weatherOnly)) 'Some sea data is missing here, so this leans on the weather.',
      for (final id in ids.take(3)) _sentence(worst[id]!.note),
    ];
  }
}

/// Splits future hours into local days and finds windows of two to four
/// consecutive recommendable hours. Past hours are never recommended: the first
/// candidate is the next full hour after [now].
List<DaySummary> planDays({
  required List<HourScore> scores,
  required tz.Location location,
  required DateTime now,
  bool includeNight = false,
  int days = 7,
}) {
  final today = tz.TZDateTime.from(now, location);
  final out = <DaySummary>[];
  for (var d = 0; d < days; d++) {
    final date = DateTime.utc(today.year, today.month, today.day + d);
    final dayHours = scores.where((h) {
      final l = tz.TZDateTime.from(h.time, location);
      return l.year == date.year && l.month == date.month && l.day == date.day && !h.time.isBefore(now);
    }).toList();
    final candidates = <FishingWindow>[];
    var run = <HourScore>[];
    void closeRun() {
      for (var len = 2; len <= 4; len++) {
        for (var i = 0; i + len <= run.length; i++) {
          candidates.add(FishingWindow(run.sublist(i, i + len)));
        }
      }
      run = [];
    }

    for (final h in dayHours) {
      final ok = h.recommendable && (includeNight || h.daylight);
      final consecutive = run.isEmpty || h.time.difference(run.last.time) == const Duration(hours: 1);
      if (!ok || !consecutive) closeRun();
      if (ok) run.add(h);
    }
    closeRun();
    candidates.sort((a, b) => b.rank.compareTo(a.rank));
    final chosen = <FishingWindow>[];
    for (final c in candidates) {
      if (chosen.every((w) => !c.start.isBefore(w.end) || !w.start.isBefore(c.end))) chosen.add(c);
      if (chosen.length == 3) break;
    }
    out.add(DaySummary(date: date, hours: dayHours, windows: chosen));
  }
  return out;
}

/// The best window on any day after today.
({DaySummary day, FishingWindow window})? bestUpcoming(List<DaySummary> days) {
  ({DaySummary day, FishingWindow window})? best;
  for (final d in days.skip(1)) {
    final w = d.best;
    if (w != null && (best == null || w.rank > best.window.rank)) best = (day: d, window: w);
  }
  return best;
}
