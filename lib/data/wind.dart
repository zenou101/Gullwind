/// Blends four global weather models into one corrected wind forecast.
///
/// The weights, correction and ranges were fitted against wind measured at 20
/// Australian airports in winter and spring 2026. See docs/WIND.md.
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
  poor('Forecasts disagree, so check again closer to the day');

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
