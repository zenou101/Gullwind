/// The shape of the coast around a spot, read once from an elevation model.
///
/// It answers three questions no weather service does: which way the water is,
/// how much open water the wind crosses to get here, and whether there is land
/// between the spot and a patch of sea.
library;

import 'dart:convert';
import 'dart:math' as math;

/// How the wind meets the shoreline.
enum WindSide {
  onshore('Blowing in off the water'),
  across('Blowing along the shore'),
  offshore('Blowing out from the land');

  const WindSide(this.label);
  final String label;
}

class Shore {
  const Shore._(this._water);

  /// Water or land at each of [distances] along sixteen bearings from north.
  final List<List<bool>> _water;

  static const distances = [0.4, 1.0, 2.0, 4.0, 8.0, 14.0];
  static const _bearings = 16;

  static List<({double lat, double lon})> points(double lat, double lon) => [
    for (var b = 0; b < _bearings; b++)
      for (final km in distances) pointFrom(lat, lon, b * 360 / _bearings, km),
  ];

  /// Null when [body] is missing, unreadable or incomplete.
  static Shore? parse(String? body) {
    final heights = parseHeights(body);
    if (heights == null || heights.length != _bearings * distances.length) return null;
    return Shore._([
      for (var b = 0; b < _bearings; b++)
        [for (var i = 0; i < distances.length; i++) heights[b * distances.length + i] <= 0],
    ]);
  }

  double _share(int bearing) => _water[bearing % _bearings].where((w) => w).length / distances.length;

  double _smoothed(int b) => (_share(b + _bearings - 1) + 2 * _share(b) + _share(b + 1)) / 4;

  /// 0 when wind from [degrees] arrives over land, 1 when it arrives over sea.
  double open(double degrees) {
    final at = (degrees % 360) / (360 / _bearings), b = at.floor();
    return _smoothed(b) + (_smoothed(b + 1) - _smoothed(b)) * (at - b);
  }

  /// False for lakes above sea level, inland rivers and dry land.
  bool get coastal => List.generate(_bearings, _smoothed).any((v) => v >= 0.2);

  /// Whether the spot looks out on open water: at least three directions with
  /// nothing in the way from 1 km out. Of 22 known places, all 13 surf coasts
  /// had four or more and closed rivers and inlets none or one. Sydney Harbour
  /// and Port Phillip count as exposed too, which errs on the careful side.
  bool get exposed => _water.where((ray) => ray.skip(1).every((w) => w)).length >= 3;

  /// Bearing of the open water, or null where water or land is all around.
  double? get seaward {
    var east = 0.0, north = 0.0, total = 0.0;
    for (var b = 0; b < _bearings; b++) {
      final a = b * 2 * math.pi / _bearings, s = _share(b);
      east += s * math.sin(a);
      north += s * math.cos(a);
      total += s;
    }
    if (total == 0 || math.sqrt(east * east + north * north) / total < 0.2) return null;
    return (math.atan2(east, north) * 180 / math.pi + 360) % 360;
  }

  /// Bearing with the most open water, nearest to [seaward] where that is
  /// known: the way a boat would head out.
  double get outward {
    final sea = seaward;
    double off(int b) => sea == null ? 0 : ((b * 360 / _bearings - sea + 540) % 360 - 180).abs();
    var best = 0;
    for (var b = 1; b < _bearings; b++) {
      final more = _share(b).compareTo(_share(best));
      if (more > 0 || (more == 0 && off(b) < off(best))) best = b;
    }
    return best * 360 / _bearings;
  }

  WindSide? side(double? windFrom) {
    final sea = seaward;
    if (sea == null || windFrom == null) return null;
    final apart = ((windFrom - sea + 540) % 360 - 180).abs();
    return apart <= 60
        ? WindSide.onshore
        : apart < 120
        ? WindSide.across
        : WindSide.offshore;
  }

  /// Rough kilometres of land met on the way out, within the mapped 14 km.
  double landKm(double bearing, double km) {
    final ray = _water[(bearing / (360 / _bearings) + 0.5).floor() % _bearings];
    var land = 0.0, from = 0.0;
    for (var i = 0; i < distances.length && from < km; i++) {
      if (!ray[i]) land += math.min(km, distances[i]) - from;
      from = distances[i];
    }
    return land;
  }
}

/// The elevations in an answer, or null if any is missing.
List<double>? parseHeights(String? body) {
  if (body == null) return null;
  try {
    final list = (jsonDecode(body) as Map<String, dynamic>)['elevation'];
    if (list is! List || list.any((v) => v is! num)) return null;
    return [for (final v in list) (v as num).toDouble()];
  } on Object {
    return null;
  }
}

({double lat, double lon}) pointFrom(double lat, double lon, double bearing, double km) => (
  lat: lat + km / 111.2 * math.cos(bearing * math.pi / 180),
  lon: lon + km / 111.2 / math.cos(lat * math.pi / 180) * math.sin(bearing * math.pi / 180),
);

double bearingTo(double lat1, double lon1, double lat2, double lon2) =>
    (math.atan2((lon2 - lon1) * math.cos(lat1 * math.pi / 180), lat2 - lat1) * 180 / math.pi + 360) % 360;
