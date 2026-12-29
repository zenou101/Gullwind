/// Deterministic hourly suitability scoring and hazard assessment.
///
/// score = sum(factorScore * weight) / sum(weights of applicable factors)
library;

import 'dart:math' as math;

import '../data/species.dart';
import '../models/models.dart';
import 'astro.dart';
import 'profiles.dart';

const thunderForecast = 'Thunderstorms forecast: lightning risk';
const thunderPossible = 'Thunderstorms possible';

enum Rating {
  excellent('Excellent'),
  good('Good'),
  fair('Fair'),
  poor('Poor'),
  veryPoor('Very poor'),
  insufficient('No forecast');

  const Rating(this.label);
  final String label;

  static Rating of(int? score) {
    if (score == null) return insufficient;
    if (score >= 85) return excellent;
    if (score >= 70) return good;
    if (score >= 50) return fair;
    if (score >= 30) return poor;
    return veryPoor;
  }
}

enum HazardLevel { none, caution, hazardous }

class Hazard {
  const Hazard(this.level, this.message);
  final HazardLevel level;
  final String message;
}

class FactorScore {
  const FactorScore(this.id, this.score, this.weight, this.note);
  final String id;

  /// 0 to 100.
  final double score;
  final double weight;

  /// Plain-English description built from the actual values.
  final String note;
}

class HourScore {
  const HourScore({
    required this.data,
    required this.factors,
    required this.missingEssential,
    required this.missingOptional,
    required this.hazards,
    required this.score,
    required this.daylight,
  });

  final HourData data;
  final List<FactorScore> factors;
  final List<String> missingEssential;
  final List<String> missingOptional;
  final List<Hazard> hazards;

  /// Null only when there is no wind forecast at all.
  final int? score;

  /// Sea data this method relies on is missing, so the score rests on weather.
  bool get weatherOnly => score != null && missingEssential.isNotEmpty;

  /// True from one hour before sunrise to one hour after sunset.
  final bool daylight;

  DateTime get time => data.time;
  Rating get rating => Rating.of(score);

  HazardLevel get hazardLevel => hazards.fold(HazardLevel.none, (a, h) => h.level.index > a.index ? h.level : a);

  /// A factor this poor rules the hour out of recommendations even if the
  /// weighted average is high.
  bool get hasAdverseFactor => factors.any(
    (f) => f.score < 25 && (f.id == Factor.wind || f.id == Factor.gusts || f.id == Factor.waves || f.id == Factor.rain),
  );

  bool get recommendable => score != null && score! >= 70 && hazardLevel != HazardLevel.hazardous && !hasAdverseFactor;

  HourScore withScore(int? s) => HourScore(
    data: data,
    factors: factors,
    missingEssential: missingEssential,
    missingOptional: missingOptional,
    hazards: hazards,
    score: s,
    daylight: daylight,
  );
}

const _waveCritical = {FishingMethod.rock, FishingMethod.boat, FishingMethod.offshore, FishingMethod.kayak};

double _ramp(double value, double good, double bad) => (100 * (bad - value) / (bad - good)).clamp(0, 100).toDouble();

/// 100 at sunrise or sunset, falling away with distance from them.
double _timeScore(double hoursFromTwilight, bool daylight) {
  if (hoursFromTwilight <= 1) return 100;
  if (hoursFromTwilight <= 2) return 85;
  if (hoursFromTwilight <= 3) return 70;
  return daylight ? 55 : 45;
}

String windWord(double kmh) {
  if (kmh < 12) return 'light';
  if (kmh < 20) return 'gentle';
  if (kmh < 30) return 'moderate';
  if (kmh < 40) return 'fresh';
  return 'strong';
}

const _compass = ['north', 'north-east', 'east', 'south-east', 'south', 'south-west', 'west', 'north-west'];
String compassName(double degrees) => _compass[((degrees % 360) / 45 + 0.5).floor() % 8];

class ScoringEngine {
  ScoringEngine({required this.method, required this.species, required this.latitude, required this.longitude})
    : profile = methodProfiles[method]!;

  final FishingMethod method;
  final Species species;
  final double latitude;
  final double longitude;
  final MethodProfile profile;

  List<HourScore> scoreAll(List<HourData> hours) => [for (var i = 0; i < hours.length; i++) scoreHour(hours, i)];

  /// Sunrise and sunset instants near [t].
  List<DateTime> _twilights(DateTime t) {
    // Solar midnight approximated from longitude, so the 24 hour search window
    // brackets exactly one sunrise and one sunset.
    final offset = Duration(minutes: (longitude * 4).round());
    final solar = t.toUtc().add(offset);
    final midnight = DateTime.utc(solar.year, solar.month, solar.day).subtract(offset);
    final out = <DateTime>[];
    for (final shift in const [-1, 0, 1]) {
      final s = sunTimes(midnight.add(Duration(days: shift)), latitude, longitude);
      if (s.rise != null) out.add(s.rise!);
      if (s.set != null) out.add(s.set!);
    }
    return out;
  }

  HourScore scoreHour(List<HourData> hours, int i) {
    final h = hours[i];
    final factors = <FactorScore>[];
    final missingEssential = <String>[];
    final missingOptional = <String>[];

    void add(String id, double? score, String Function() note) {
      var weight = profile.weights[id];
      if (weight == null) return;
      weight *= species.weightAdjust[id] ?? 1;
      if (score == null) {
        (profile.essential.contains(id) ? missingEssential : missingOptional).add(id);
        return;
      }
      factors.add(FactorScore(id, score, weight, note()));
    }

    final wind = h.windSpeed;
    add(Factor.wind, wind == null ? null : _ramp(wind, profile.windGood, profile.windBad), () {
      final from = h.windDirection == null ? '' : ' ${compassName(h.windDirection!)}';
      return '${windWord(wind!)}$from winds, about ${wind.round()} km/h';
    });

    final gust = h.windGusts;
    add(
      Factor.gusts,
      gust == null ? null : _ramp(gust, profile.windGood + 10, profile.windBad + 20),
      () => 'gusts up to ${gust!.round()} km/h',
    );

    final wave = _maxOf(h.waveHeight, h.swellHeight);
    double? waveScore;
    if (wave != null) {
      waveScore = _ramp(wave, profile.waveGood, profile.waveBad);
      // Long-period swell carries far more energy onto rocks and beaches.
      final period = h.swellPeriod ?? h.wavePeriod;
      if (period != null && period >= 14 && (method == FishingMethod.rock || method == FishingMethod.beach)) {
        waveScore *= 0.8;
      }
    }
    add(Factor.waves, waveScore, () {
      final period = h.wavePeriod == null ? '' : ' every ${h.wavePeriod!.round()} seconds';
      return 'waves and swell about ${wave!.toStringAsFixed(1)} m$period';
    });

    final move = _waterMovement(hours, i);
    add(Factor.tide, move?.score, () => move!.note);

    final twilights = _twilights(h.time);
    final mid = h.time.add(const Duration(minutes: 30));
    final daylight =
        sunAltitude(mid, latitude, longitude) > 0 || twilights.any((t) => (mid.difference(t).inMinutes).abs() <= 60);
    var nearest = 24.0;
    for (final t in twilights) {
      nearest = math.min(nearest, mid.difference(t).inMinutes.abs() / 60);
    }
    add(
      Factor.timeOfDay,
      _timeScore(nearest, daylight),
      () => nearest <= 1.5 ? 'close to sunrise or sunset' : (daylight ? 'middle of the day' : 'night time'),
    );

    final lo = species.waterTempMin, hi = species.waterTempMax;
    if (lo != null && hi != null) {
      final sea = h.seaTemp;
      final outside = sea == null ? null : math.max(0, math.max(lo - sea, sea - hi));
      add(
        Factor.waterTemp,
        outside == null ? null : _ramp(outside.toDouble(), 0, 6),
        () => 'water about ${sea!.round()}°C',
      );
    }

    final trend = _pressureTrend(hours, i);
    add(
      Factor.pressure,
      trend == null
          ? null
          : (trend <= -4
                ? 35.0
                : trend < -1
                ? 90.0
                : trend <= 1
                ? 80.0
                : trend <= 4
                ? 65.0
                : 45.0),
      () => trend! < -1
          ? 'air pressure falling'
          : trend > 1
          ? 'air pressure rising'
          : 'steady air pressure',
    );

    final rain = h.precipitation;
    add(Factor.rain, rain == null ? null : _ramp(rain, 0.1, 6), () {
      if (rain! < 0.2) return 'little or no rain';
      return 'about ${rain.toStringAsFixed(1)} mm of rain in the hour';
    });

    final air = h.apparentTemp ?? h.airTemp;
    add(
      Factor.airTemp,
      air == null ? null : (air < 18 ? _ramp(18 - air, 0, 16) : _ramp(air - 27, 0, 14)),
      () => 'feels like ${air!.round()}°C',
    );

    int? score;
    // Wind is the one thing no estimate can do without.
    if (wind != null) {
      var sum = 0.0, weight = 0.0;
      for (final f in factors) {
        sum += f.score * f.weight;
        weight += f.weight;
      }
      score = (sum / weight).round();
      // Out on the water or the rocks, unknown waves must never look like a
      // good day: hold the score below "Good" so it is not recommended.
      if (wave == null && _waveCritical.contains(method)) score = math.min(score, 69);
    }

    return HourScore(
      data: h,
      factors: factors,
      missingEssential: missingEssential,
      missingOptional: missingOptional,
      hazards: assessHazards(h, profile),
      score: score,
      daylight: daylight,
    );
  }

  /// Change in modelled sea level or current around the hour.
  ({double score, String note})? _waterMovement(List<HourData> hours, int i) {
    final h = hours[i];
    final next = i + 1 < hours.length ? hours[i + 1] : null;
    final level = h.seaLevel, after = next?.seaLevel;
    double? rate;
    if (level != null && after != null) rate = after - level;
    final current = h.currentSpeed;
    if (rate == null && current == null) return null;

    final parts = <String>[];
    final scores = <double>[];
    if (rate != null) {
      // 0.15 m per hour or more counts as a good run of water.
      scores.add((35 + 65 * (rate.abs() / 0.15)).clamp(35, 100).toDouble());
      parts.add(
        rate.abs() < 0.03 ? 'little modelled tide movement' : 'modelled tide ${rate > 0 ? 'rising' : 'falling'}',
      );
    }
    if (current != null) {
      scores.add(
        current < 0.3
            ? 55
            : current <= 2
            ? 85
            : current <= 4
            ? 55
            : 25,
      );
      if (rate == null) parts.add('ocean current about ${current.toStringAsFixed(1)} km/h');
    }
    final score = scores.length == 2 ? scores[0] * 0.75 + scores[1] * 0.25 : scores.first;
    return (score: score, note: parts.join(', '));
  }

  double? _pressureTrend(List<HourData> hours, int i) {
    if (i < 3) return null;
    final now = hours[i].pressure, before = hours[i - 3].pressure;
    return now == null || before == null ? null : now - before;
  }
}

double? _maxOf(double? a, double? b) => a == null ? b : (b == null ? a : math.max(a, b));

/// Weather hazards are judged separately from suitability and take priority.
/// Thresholds are deliberately cautious and are not safe limits for any
/// particular vessel or place. Wind levels are informed by the Bureau of
/// Meteorology's strong wind warning threshold (26 knots, about 48 km/h).
List<Hazard> assessHazards(HourData h, MethodProfile p) {
  final out = <Hazard>[];
  final code = h.weatherCode;
  if (code != null && code >= 95) {
    out.add(const Hazard(HazardLevel.hazardous, thunderForecast));
  } else if ((h.cape ?? 0) >= 1000 && (h.rainProbability ?? 0) >= 40) {
    out.add(const Hazard(HazardLevel.caution, thunderPossible));
  }
  if (code == 65 || code == 67 || code == 82 || (h.precipitation ?? 0) >= 10) {
    out.add(const Hazard(HazardLevel.caution, 'Heavy rain forecast'));
  }
  final wind = h.windSpeed, gust = h.windGusts;
  if ((wind ?? 0) >= p.windHazard || (gust ?? 0) >= p.gustHazard) {
    out.add(const Hazard(HazardLevel.hazardous, 'Dangerously strong wind for this type of fishing'));
  } else if ((wind ?? 0) >= p.windCaution) {
    out.add(const Hazard(HazardLevel.caution, 'Strong wind'));
  }
  if (p.waveHazard != null) {
    final wave = _maxOf(h.waveHeight, h.swellHeight);
    final period = h.swellPeriod ?? 0;
    if (wave == null) {
      out.add(const Hazard(HazardLevel.caution, 'No wave forecast here, so check the water yourself'));
    } else if (wave >= p.waveHazard!) {
      out.add(const Hazard(HazardLevel.hazardous, 'Dangerous waves or swell for this type of fishing'));
    } else if (wave >= p.waveCaution!) {
      out.add(const Hazard(HazardLevel.caution, 'Large waves or swell'));
    } else if (period >= 14 && wave >= 1 && p.waveHazard! <= 1.5) {
      out.add(const Hazard(HazardLevel.caution, 'Long-period swell: sudden large waves possible'));
    }
  }
  return out;
}
