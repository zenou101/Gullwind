/// Turns a forecast for a spot into what the screens, voice and alerts show.
library;

import 'package:timezone/timezone.dart' as tz;

import '../data/species.dart';
import '../engine/personal.dart';
import '../engine/scoring.dart';
import '../engine/windows.dart';
import '../models/models.dart';
import 'format.dart';
import 'settings.dart';

tz.Location locationFor(String? name) {
  try {
    return tz.getLocation(name ?? 'Australia/Sydney');
  } on tz.LocationNotFoundException {
    return tz.getLocation('Australia/Sydney');
  }
}

class Assessment {
  Assessment({
    required this.spot,
    required this.forecast,
    required this.location,
    required this.days,
    required this.now,
    this.current,
  });

  final Spot spot;
  final Forecast forecast;
  final tz.Location location;
  final List<DaySummary> days;
  final DateTime now;

  /// The hour in progress, for "conditions now".
  final HourScore? current;

  bool get expired => forecast.isExpired(now);
  bool get stale => forecast.isStale(now);

  /// Recommendations are withheld once the forecast has expired.
  ({DaySummary day, FishingWindow window})? get nextBest {
    if (expired) return null;
    for (final d in days.take(2)) {
      if (d.best != null) return (day: d, window: d.best!);
    }
    return bestUpcoming(days);
  }

  tz.TZDateTime get today => local(now, location);
}

Assessment assess({
  required Spot spot,
  required Forecast forecast,
  required DateTime now,
  required Settings settings,
  LogStats? history,
}) {
  final location = locationFor(forecast.timezone);
  final engine = ScoringEngine(
    method: spot.method,
    species: speciesById(spot.speciesId),
    latitude: spot.latitude,
    longitude: spot.longitude,
  );
  var scores = engine.scoreAll(forecast.hours);
  if (history != null) scores = personalise(scores, history, spot.latitude, spot.longitude);
  HourScore? current;
  for (final s in scores) {
    if (!s.time.isAfter(now) && now.difference(s.time) < const Duration(hours: 1)) current = s;
  }
  return Assessment(
    spot: spot,
    forecast: forecast,
    location: location,
    days: planDays(scores: scores, location: location, now: now, includeNight: settings.nightFishing),
    now: now,
    current: current,
  );
}

/// The short spoken forecast. Says only what the data supports.
String spokenForecast(Assessment? a) {
  if (a == null) return 'There is no forecast yet. Please refresh when you have an internet connection.';
  final warning = 'Please check the latest Bureau of Meteorology warnings before leaving.';
  if (a.expired) {
    return 'The saved forecast is too old to use. Please refresh when you have an internet connection. $warning';
  }
  final parts = <String>['Fishing forecast for ${a.spot.name}.'];
  if (a.stale) parts.add('This forecast was saved earlier and may be out of date.');
  final best = a.nextBest;
  if (best == null) {
    parts.add('There are no favourable fishing times in the coming week.');
    final why = a.days.first.drawbacks;
    if (why.isNotEmpty) parts.add(why.first);
  } else {
    final when = dayName(best.day.date, a.today);
    final start = local(best.window.start, a.location), end = local(best.window.end, a.location);
    parts.add('Fishing suitability looks ${best.window.rating.label.toLowerCase()} $when.');
    parts.add('The recommended time is between ${shortClock(start)} and ${shortClock(end)}.');
    parts.addAll(best.window.reasons.take(2));
    final h = best.window.hours[best.window.hours.length ~/ 2].data;
    if (h.swellHeight != null) {
      parts.add(
        'Swell about ${h.swellHeight!.toStringAsFixed(1)} metres'
        "${h.swellDirection == null ? '' : ' from the ${compassName(h.swellDirection!)}'}.",
      );
    }
    for (final c in best.window.cautions.take(2)) {
      parts.add('Caution. $c.');
    }
  }
  if (a.days.take(2).any((d) => d.worstHazard == HazardLevel.hazardous)) {
    parts.add('Warning. Hazardous weather is forecast today or tomorrow.');
  }
  parts.add(warning);
  return parts.join(' ');
}
