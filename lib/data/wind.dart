/// Blends four global weather models into one corrected wind forecast.
///
/// The weights, correction and ranges were fitted against wind measured at 20
/// Australian airports in winter and spring 2026. At the coast the land
/// correction does not hold, so [coastalWind] mixes land and open-water wind
/// instead, checked against a year of readings at 13 coastal weather stations.
/// See docs/WIND.md.
library;

import 'dart:math' as math;

/// Open-Meteo model names and their share of the blend.
const windModels = <String, double>{
  'ecmwf_ifs': 0.32,
  'icon_global': 0.32,
  'ukmo_global_deterministic_10km': 0.26,
  'gfs_global': 0.10,
};

const windVars = 'wind_speed_10m,wind_direction_10m,wind_gusts_10m';

typedef ModelWind = ({double weight, double? speed, double? direction, double? gust});

/// How closely the models agree with each other.
enum Agreement {
  close('Forecasts agree closely'),
  fair('Forecasts mostly agree'),
  poor('Forecasts disagree, so this is less certain');

  const Agreement(this.label);
  final String label;
}

class WindEstimate {
  const WindEstimate({
    required this.speed,
    required this.low,
    required this.high,
    this.direction,
    this.gust,
    this.agreement,
    this.openWater,
    this.openWaterGust,
  });

  /// km/h, ten metres above open ground.
  final double speed;

  /// About eight in ten measured winds fell between these.
  final double low, high;

  /// Degrees the wind comes from.
  final double? direction;
  final double? gust;

  /// Null when only one model was available.
  final Agreement? agreement;

  /// The wind out on the water, where that was asked for.
  final double? openWater, openWaterGust;
}

/// Straight lines between points, flat beyond the ends.
double _between(double x, List<double> xs, List<double> ys) {
  if (x <= xs.first) return ys.first;
  for (var i = 1; i < xs.length; i++) {
    if (x <= xs[i]) return ys[i - 1] + (ys[i] - ys[i - 1]) * (x - xs[i - 1]) / (xs[i] - xs[i - 1]);
  }
  return ys.last;
}

/// Null when no model has a wind speed. [correct] lifts the blend to match
/// measured winds; it is only for land and coast, where models read low.
WindEstimate? blendWind(Iterable<ModelWind> models, {required double daysAhead, bool correct = true}) {
  final usable = [
    for (final m in models)
      if (m.speed != null) m,
  ];
  if (usable.isEmpty) return null;
  var total = 0.0, sum = 0.0;
  for (final m in usable) {
    total += m.weight;
    sum += m.weight * m.speed!;
  }
  final mix = sum / total;
  var variance = 0.0, east = 0.0, north = 0.0, gustSum = 0.0, gustWeight = 0.0;
  var directed = false;
  for (final m in usable) {
    variance += m.weight * math.pow(m.speed! - mix, 2) / total;
    if (m.direction != null) {
      directed = true;
      east += m.weight * m.speed! * math.sin(m.direction! * math.pi / 180);
      north += m.weight * m.speed! * math.cos(m.direction! * math.pi / 180);
    }
    if (m.gust != null) {
      gustSum += m.weight * m.gust!;
      gustWeight += m.weight;
    }
  }
  final spread = math.sqrt(variance);

  const days = [1.0, 2.0, 3.0, 5.0];
  final speed = correct
      ? mix * _between(daysAhead, days, const [1.188, 1.170, 1.159, 1.108]) +
            _between(daysAhead, days, const [1.71, 1.92, 2.03, 2.64])
      : mix;

  const at = [5.0, 15.0, 25.0, 35.0];
  final widen =
      (1 + 0.035 * (daysAhead.clamp(1, 7) - 1)) *
      _between(spread, const [1, 3, 5.5, 8.5], const [0.9, 1.02, 1.2, 1.45]);
  return WindEstimate(
    speed: speed,
    low: math.max(0, speed - widen * _between(speed, at, const [6.7, 6.5, 7.9, 11.1])),
    high: speed + widen * _between(speed, at, const [5.9, 6.9, 7.8, 8.3]),
    direction: directed && (east != 0 || north != 0) ? (math.atan2(east, north) * 180 / math.pi + 360) % 360 : null,
    // Gusts are never below 1.3 times the corrected steady wind.
    gust: gustWeight == 0 ? null : math.max(gustSum / gustWeight, speed * 1.3),
    agreement: usable.length < 2
        ? null
        : spread < 2
        ? Agreement.close
        : spread < 4
        ? Agreement.fair
        : Agreement.poor,
  );
}

/// Wind at the shore. [open] is the share of open water upwind: 1 gives the
/// wind at sea, 0 the wind over land. No correction is added, because the
/// airport one made coastal forecasts worse. Without [sea] the corrected land
/// wind is the best there is. [water] is further out, for boats.
WindEstimate? coastalWind(
  List<ModelWind> land,
  List<ModelWind> sea, {
  List<ModelWind> water = const [],
  required double? Function(double from) open,
  required double daysAhead,
}) {
  final l = blendWind(land, daysAhead: daysAhead, correct: false);
  final s = blendWind(sea, daysAhead: daysAhead, correct: false);
  if (s == null) return blendWind(land, daysAhead: daysAhead);
  if (l == null) return s;
  final out = blendWind(water, daysAhead: daysAhead, correct: false) ?? s;
  final f = open(s.direction ?? l.direction ?? 0) ?? 0.5;
  double mix(double a, double b) => a + f * (b - a);
  final speed = mix(l.speed, s.speed);
  // Measured winds fell inside this range 77% of the time at stations that
  // were left out when it was worked out.
  final widen = 1 + 0.035 * (daysAhead.clamp(1, 7) - 1);
  const at = [5.0, 15.0, 25.0, 35.0, 45.0];
  final lg = l.gust, sg = s.gust;
  // The Bureau's rule of thumb: gusts run about 40% above the average wind.
  final gust = speed * 1.4;
  return WindEstimate(
    speed: speed,
    low: math.max(0, speed - widen * _between(speed, at, const [6.2, 9.1, 12.0, 10.8, 10.4])),
    high: speed + widen * _between(speed, at, const [6.6, 7.3, 7.7, 9.1, 12.4]),
    direction: (f >= 0.3 ? s.direction : l.direction) ?? s.direction,
    gust: lg == null || sg == null ? math.max(gust, lg ?? sg ?? 0) : math.max(gust, mix(lg, sg)),
    agreement: f >= 0.5 ? s.agreement : l.agreement,
    openWater: out.speed,
    openWaterGust: math.max(out.speed * 1.4, out.gust ?? 0),
  );
}
