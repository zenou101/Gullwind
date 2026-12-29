/// Deterministic hourly assessment.
///
/// Fish activity, the weather and sea, how practical the fishing is, hazards
/// and confidence are each judged on their own. The overall score is a mix of
/// the first three that can never be higher than the practicality, nor than
/// the ceiling set by any hazard. Good fish activity therefore cannot make up
/// for bad weather. See docs/ALGORITHM.md.
library;

import 'dart:math' as math;

import '../data/shore.dart';
import '../data/species.dart';
import '../data/wind.dart';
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

/// Which assessment a factor belongs to.
enum Part {
  fish('Fish activity'),
  conditions('Weather and sea'),
  practical('Ease of fishing');

  const Part(this.label);
  final String label;
}

const _strongWind = 'Dangerously strong wind for this type of fishing';
const _bigWaves = 'Dangerous waves or swell for this type of fishing';

/// Warnings worth saying together: the worst first, and none that a firmer one
/// already covers.
Set<String> distinctWarnings(Iterable<Hazard> hazards) {
  final sorted = hazards.toList()..sort((a, b) => b.level.index.compareTo(a.level.index));
  final all = {for (final h in sorted) h.message};
  const covers = {
    thunderForecast: [thunderPossible],
    _strongWind: ['Strong wind', 'Strong gusts', 'Wind could turn out dangerously strong'],
    'Strong wind': ['Strong gusts', 'Wind could turn out dangerously strong'],
    'Strong gusts': ['Wind could turn out dangerously strong'],
    _bigWaves: ['Large waves or swell'],
  };
  covers.forEach((firm, weaker) {
    if (all.contains(firm)) all.removeAll(weaker);
  });
  return all;
}

class FactorScore {
  const FactorScore(this.id, this.score, this.weight, this.note, this.part);
  final String id;

  /// 0 to 100.
  final double score;
  final double weight;

  /// Plain-English description built from the actual values.
  final String note;
  final Part part;
}

enum Confidence {
  high('High'),
  medium('Medium'),
  low('Low');

  const Confidence(this.label);
  final String label;
}

/// Highest overall score allowed alongside each problem.
const hazardCeiling = 25, unknownWavesCeiling = 49, cautionCeiling = 59, lowConfidenceCeiling = 69;

class HourScore {
  const HourScore({
    required this.data,
    required this.factors,
    required this.missingEssential,
    required this.missingOptional,
    required this.hazards,
    required this.score,
    required this.daylight,
    this.parts = const {},
    this.ceiling = 100,
    this.confidence = Confidence.medium,
    this.doubts = const [],
  });

  final HourData data;
  final List<FactorScore> factors;
  final List<String> missingEssential;
  final List<String> missingOptional;
  final List<Hazard> hazards;

  /// Overall suitability. Null only when there is no wind forecast at all.
  final int? score;

  /// The separate scores behind it.
  final Map<Part, int> parts;

  /// The most [score] may be, whatever else is favourable.
  final int ceiling;
  final Confidence confidence;

  /// Why the confidence is not higher.
  final List<String> doubts;

  /// Sea data this method relies on is missing, so the score rests on weather.
  bool get weatherOnly => score != null && missingEssential.isNotEmpty;

  /// True from one hour before sunrise to one hour after sunset.
  final bool daylight;

  DateTime get time => data.time;
  Rating get rating => Rating.of(score);
  HazardLevel get hazardLevel => hazards.fold(HazardLevel.none, (a, h) => h.level.index > a.index ? h.level : a);

  bool get recommendable => score != null && score! >= 70 && hazardLevel != HazardLevel.hazardous;

  /// The practical factor that limits the hour most.
  FactorScore? get limit {
    FactorScore? worst;
    for (final f in factors.where((f) => f.part == Part.practical)) {
      if (worst == null || f.score < worst.score) worst = f;
    }
    return worst;
  }

  HourScore withScore(int? s) => HourScore(
    data: data,
    factors: factors,
    missingEssential: missingEssential,
    missingOptional: missingOptional,
    hazards: hazards,
    score: s == null ? null : math.min(s, ceiling),
    daylight: daylight,
    parts: parts,
    ceiling: ceiling,
    confidence: confidence,
    doubts: doubts,
  );
}

const _waveCritical = {FishingMethod.rock, FishingMethod.boat, FishingMethod.offshore, FishingMethod.kayak};

const _casting = {FishingMethod.beach, FishingMethod.jetty, FishingMethod.rock};

/// Waves behind land say little about water in front of it. Shore fishing in a
/// harbour or river is judged without them; anyone afloat still is.
bool _usesWaves(FishingMethod method, Forecast? forecast) =>
    !(forecast?.sheltered ?? false) || _waveCritical.contains(method);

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

  /// With [forecast] and [now] the confidence also reflects where the numbers
  /// came from and how old they are.
  List<HourScore> scoreAll(List<HourData> hours, {Forecast? forecast, DateTime? now}) => [
    for (var i = 0; i < hours.length; i++) scoreHour(hours, i, forecast: forecast, now: now),
  ];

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

  HourScore scoreHour(List<HourData> hours, int i, {Forecast? forecast, DateTime? now}) {
    final h = hours[i];
    final factors = <FactorScore>[];
    final missingEssential = <String>[];
    final missingOptional = <String>[];

    void add(Part part, String id, double? score, String Function() note) {
      var weight = profile.weights[id];
      if (weight == null) return;
      weight *= species.weightAdjust[id] ?? 1;
      if (score == null) {
        final missing = profile.essential.contains(id) ? missingEssential : missingOptional;
        if (!missing.contains(id)) missing.add(id);
        return;
      }
      factors.add(FactorScore(id, score, weight, note(), part));
    }

    /// Judged twice: against a scale that is the same for everyone, and
    /// against what this kind of fishing can put up with.
    void both(String id, double? general, double? practical, String Function() note) {
      add(Part.conditions, id, general, note);
      add(Part.practical, id, practical, note);
    }

    final wind = h.windSpeed;
    // Casting into the wind is harder than having it behind you.
    final push = !_casting.contains(method)
        ? 1.0
        : switch (h.windSide) {
            WindSide.onshore => 1.1,
            WindSide.offshore => 0.85,
            _ => 1.0,
          };
    both(
      Factor.wind,
      wind == null ? null : _ramp(wind, 10, 50),
      wind == null ? null : _ramp(wind * push, profile.windGood, profile.windBad),
      () {
        final from = h.windDirection == null ? '' : ' ${compassName(h.windDirection!)}';
        final side = switch (h.windSide) {
          WindSide.onshore => ', onto the shore',
          WindSide.offshore => ', off the shore',
          _ => '',
        };
        return '${windWord(wind!)}$from winds, about ${wind.round()} km/h$side';
      },
    );

    final gust = h.windGusts;
    both(
      Factor.gusts,
      gust == null ? null : _ramp(gust, 18, 70),
      gust == null ? null : _ramp(gust, profile.windGood * 1.4 + 4, profile.gustHazard),
      () => 'gusts up to ${gust!.round()} km/h',
    );

    final wave = _maxOf(h.waveHeight, h.swellHeight);
    final period = h.wavePeakPeriod ?? h.swellPeriod ?? h.wavePeriod;
    if (_usesWaves(method, forecast)) {
      // Long-period swell carries far more energy onto rocks and beaches.
      final long = period != null && period >= 13 && (method == FishingMethod.rock || method == FishingMethod.beach);
      both(
        Factor.waves,
        wave == null ? null : _ramp(wave, 0.5, 3.5),
        wave == null ? null : _ramp(wave, profile.waveGood, profile.waveBad) * (long ? 0.8 : 1),
        () {
          final apart = period == null ? '' : ', ${period.round()} seconds apart';
          return 'waves about ${wave!.toStringAsFixed(1)} m in open water$apart';
        },
      );
    }

    final move = _waterMovement(hours, i);
    add(Part.fish, Factor.tide, move?.score, () => move!.note);

    final twilights = _twilights(h.time);
    final mid = h.time.add(const Duration(minutes: 30));
    final daylight =
        sunAltitude(mid, latitude, longitude) > 0 || twilights.any((t) => (mid.difference(t).inMinutes).abs() <= 60);
    var nearest = 24.0;
    for (final t in twilights) {
      nearest = math.min(nearest, mid.difference(t).inMinutes.abs() / 60);
    }
    add(
      Part.fish,
      Factor.timeOfDay,
      _timeScore(nearest, daylight),
      () => nearest <= 1.5
          ? (sunAltitude(mid.add(const Duration(minutes: 20)), latitude, longitude) >
                    sunAltitude(mid, latitude, longitude)
                ? 'close to sunrise'
                : 'close to sunset')
          : (daylight ? 'middle of the day' : 'night time'),
    );

    final lo = species.waterTempMin, hi = species.waterTempMax;
    if (lo != null && hi != null) {
      final sea = h.seaTemp;
      final outside = sea == null ? null : math.max(0, math.max(lo - sea, sea - hi));
      add(
        Part.fish,
        Factor.waterTemp,
        outside == null ? null : _ramp(outside.toDouble(), 0, 6),
        () => 'water about ${sea!.round()}°C',
      );
    }

    final trend = _pressureTrend(hours, i);
    add(
      Part.fish,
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
    both(Factor.rain, rain == null ? null : _ramp(rain, 0.1, 6), rain == null ? null : _ramp(rain, 0.5, 8), () {
      if (rain! < 0.2) return 'little or no rain';
      return 'about ${rain.toStringAsFixed(1)} mm of rain in the hour';
    });

    final air = h.apparentTemp ?? h.airTemp;
    add(
      Part.conditions,
      Factor.airTemp,
      air == null ? null : (air < 18 ? _ramp(18 - air, 0, 16) : _ramp(air - 27, 0, 14)),
      () => 'feels like ${air!.round()}°C',
    );

    final hazards = assessHazards(h, profile, method: method, forecast: forecast);
    final trust = _confidence(h, wave, forecast, now);
    final parts = <Part, int>{};
    for (final p in Part.values) {
      final own = factors.where((f) => f.part == p);
      if (own.isEmpty) continue;
      // One thing you cannot fish in is enough, so practicality is its weakest
      // factor. The others are weighted averages.
      parts[p] = p == Part.practical
          ? own.map((f) => f.score).reduce(math.min).round()
          : (own.fold(0.0, (a, f) => a + f.score * f.weight) / own.fold(0.0, (a, f) => a + f.weight)).round();
    }

    int? score;
    var ceiling = 100;
    // Wind is the one thing no estimate can do without.
    if (wind != null) {
      final practical = parts[Part.practical]!;
      ceiling = [
        practical,
        if (hazards.any((z) => z.level == HazardLevel.hazardous)) hazardCeiling,
        if (hazards.isNotEmpty) cautionCeiling,
        // Out on the water or the rocks, unknown waves must never look like a
        // good day.
        if (wave == null && _waveCritical.contains(method)) unknownWavesCeiling,
        if (trust.level == Confidence.low) lowConfidenceCeiling,
      ].reduce(math.min);
      final mix = 0.35 * (parts[Part.fish] ?? 50) + 0.25 * parts[Part.conditions]! + 0.4 * practical;
      score = math.min(mix.round(), ceiling);
    }

    return HourScore(
      data: h,
      factors: factors,
      missingEssential: missingEssential,
      missingOptional: missingOptional,
      hazards: hazards,
      score: score,
      daylight: daylight,
      parts: parts,
      ceiling: ceiling,
      confidence: trust.level,
      doubts: trust.doubts,
    );
  }

  /// How far to trust the hour: how the models agree, how far ahead it is and
  /// what had to be borrowed or done without.
  ({Confidence level, List<String> doubts}) _confidence(HourData h, double? wave, Forecast? f, DateTime? now) {
    var points = 100.0;
    final doubts = <String>[];
    void doubt(double cost, String why) {
      points -= cost;
      doubts.add(why);
    }

    final ahead = now == null ? 0.0 : math.max(0, h.time.difference(now).inHours / 24);
    points -= 5 * ahead;
    if (ahead >= 4) doubts.add('It is ${ahead.round()} days away');
    if (f != null && now != null && f.isStale(now)) doubt(20, 'The saved forecast is getting old');
    switch (h.windAgreement) {
      case Agreement.poor:
        doubt(30, 'Wind forecasts disagree');
      case Agreement.fair:
        points -= 8;
      case null:
        doubt(20, 'Only one wind forecast was available');
      case Agreement.close:
    }
    if (f != null && f.coastal && !f.openWaterWind) doubt(20, 'Wind over the water was not available');
    if (f != null && f.coastal && !f.coastKnown) doubt(10, 'The shape of the coast could not be checked');
    if (profile.weights.containsKey(Factor.waves)) {
      final second = h.waveHeightSecond;
      if (wave == null) {
        doubt(30, 'There is no wave forecast');
      } else {
        if (f?.sheltered ?? false) {
          doubt(20, 'Waves are only forecast for the open sea, not this sheltered water');
        } else if (f?.wavesFromAfar ?? false) {
          doubt(15, 'The wave forecast is for water ${f!.waveDistanceKm!.round()} km away');
        }
        if (second != null && (second - h.waveHeight!).abs() > math.max(0.4, 0.3 * h.waveHeight!)) {
          doubt(15, 'Wave forecasts disagree');
        }
        if (f?.seaKeptFrom != null) doubt(10, 'The sea forecast is an earlier one');
      }
    }
    return (
      level: points >= 75
          ? Confidence.high
          : points >= 50
          ? Confidence.medium
          : Confidence.low,
      doubts: doubts,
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
/// particular vessel or place.
List<Hazard> assessHazards(HourData h, MethodProfile p, {FishingMethod? method, Forecast? forecast}) {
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

  // A missing number raises nothing here; the confidence and the score's
  // ceiling are what suffer.
  bool over(double? v, double limit) => v != null && v >= limit;
  if (over(h.windSpeed, p.windHazard) || over(h.windGusts, p.gustHazard)) {
    out.add(const Hazard(HazardLevel.hazardous, _strongWind));
  } else if (over(h.windSpeed, p.windCaution)) {
    out.add(const Hazard(HazardLevel.caution, 'Strong wind'));
  } else if (over(h.windGusts, p.gustCaution)) {
    out.add(const Hazard(HazardLevel.caution, 'Strong gusts'));
  } else if (over(h.windHigh, p.windHazard)) {
    out.add(const Hazard(HazardLevel.caution, 'Wind could turn out dangerously strong'));
  }
  if (method == FishingMethod.kayak && h.windSide == WindSide.offshore && over(h.windSpeed, 15)) {
    out.add(const Hazard(HazardLevel.caution, 'Offshore wind can carry a kayak out to sea'));
  }

  if (p.waveHazard != null && (method == null || _usesWaves(method, forecast))) {
    final wave = _maxOf(h.waveHeight, h.swellHeight);
    final second = h.waveHeightSecond;
    final period = h.wavePeakPeriod ?? h.swellPeriod;
    if (wave == null) {
      out.add(const Hazard(HazardLevel.caution, 'No wave forecast here, so check the water yourself'));
    } else if (wave >= p.waveHazard! || (second != null && (wave + second) / 2 >= p.waveHazard!)) {
      out.add(const Hazard(HazardLevel.hazardous, _bigWaves));
    } else if (math.max(wave, second ?? 0) >= p.waveCaution!) {
      // Either wave model is enough for a caution: together they caught 92% of
      // measured waves over 2 m, the main one alone 78%.
      out.add(const Hazard(HazardLevel.caution, 'Large waves or swell'));
    } else if (over(period, 13) && wave >= 1 && (p.waveHazard! <= 1.5 || method == FishingMethod.beach)) {
      out.add(const Hazard(HazardLevel.caution, 'Long-period swell: sudden large waves possible'));
    }
  }
  return out;
}
