/// Logbook statistics and cautious personalisation.
library;

import 'package:timezone/timezone.dart' as tz;

import '../models/models.dart';
import 'astro.dart';
import 'scoring.dart';

/// Fewer trips than this and no pattern is claimed at all.
const minTripsForPatterns = 8;

/// A time of day needs this many trips before it can nudge a score.
const minTripsPerBucket = 3;

/// The largest number of points personal history can add or remove.
const maxAdjustment = 5;

enum DayPart {
  dawn('Around sunrise'),
  day('Middle of the day'),
  dusk('Around sunset'),
  night('Night');

  const DayPart(this.label);
  final String label;
}

DayPart dayPartOf(DateTime t, double lat, double lon) {
  final now = sunAltitude(t, lat, lon);
  if (now > 15) return DayPart.day;
  if (now < -9) return DayPart.night;
  final rising = sunAltitude(t.add(const Duration(minutes: 20)), lat, lon) > now;
  return rising ? DayPart.dawn : DayPart.dusk;
}

class Rate {
  int trips = 0;
  int fish = 0;
  double hours = 0;
  double get perHour => hours == 0 ? 0 : fish / hours;

  void add(Trip t) {
    trips++;
    fish += t.count;
    hours += t.hours;
  }
}

class LogStats {
  LogStats(
    List<Trip> trips, {
    required double Function(Trip) latitude,
    required double Function(Trip) longitude,
    tz.Location? location,
  }) {
    for (final t in trips) {
      total.add(t);
      if (t.count > 0) successful++;
      bySpot.putIfAbsent(t.spotName, Rate.new).add(t);
      final local = location == null ? t.start.toLocal() : tz.TZDateTime.from(t.start, location);
      byMonth.putIfAbsent(local.month, Rate.new).add(t);
      final mid = t.start.add(t.end.difference(t.start) ~/ 2);
      byDayPart.putIfAbsent(dayPartOf(mid, latitude(t), longitude(t)), Rate.new).add(t);
      if (t.count > 0 && t.caughtSpecies.trim().isNotEmpty) {
        final species = speciesBySpot.putIfAbsent(t.spotName, () => <String, int>{});
        species[t.caughtSpecies.trim()] = (species[t.caughtSpecies.trim()] ?? 0) + t.count;
      }
      final c = t.conditions;
      if (t.count > 0 && c != null) {
        for (final key in const ['wind', 'wave', 'pressure', 'sea']) {
          final v = c[key];
          if (v is num) successConditions.putIfAbsent(key, () => <double>[]).add(v.toDouble());
        }
      }
    }
  }

  final total = Rate();
  int successful = 0;
  final bySpot = <String, Rate>{};
  final byMonth = <int, Rate>{};
  final byDayPart = <DayPart, Rate>{};
  final speciesBySpot = <String, Map<String, int>>{};
  final successConditions = <String, List<double>>{};

  bool get enough => total.trips >= minTripsForPatterns;

  /// Points to add for an hour in [part]. Zero until there is enough history.
  int adjustment(DayPart part) {
    final rate = byDayPart[part];
    if (!enough || rate == null || rate.trips < minTripsPerBucket || total.perHour == 0) return 0;
    final relative = (rate.perHour - total.perHour) / total.perHour;
    return (relative * maxAdjustment).round().clamp(-maxAdjustment, maxAdjustment);
  }
}

/// Personal history only moves the suitability number. Hazards, missing data
/// and adverse factors are untouched.
List<HourScore> personalise(List<HourScore> scores, LogStats stats, double lat, double lon) => [
  for (final h in scores)
    h.score == null
        ? h
        : h.withScore(
            (h.score! + stats.adjustment(dayPartOf(h.time.add(const Duration(minutes: 30)), lat, lon))).clamp(0, 100),
          ),
];
