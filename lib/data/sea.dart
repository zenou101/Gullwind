/// Finds wave and swell data for spots whose nearest sea cell has none.
///
/// Rivers, harbours and narrow gulfs often sit on a grid cell that carries sea
/// temperature but no waves. The nearest cell that does have them is used
/// instead, and its distance is shown to the user.
library;

import 'dart:convert';
import 'dart:math' as math;

const waveVars = 'wave_height,wave_direction,wave_period,swell_wave_height,swell_wave_direction,swell_wave_period';

/// A tide or water temperature further than this from the spot says nothing
/// about it.
const maxMarineDistanceKm = 30.0;

/// Open-sea waves further than this are no guide at all.
const maxWaveDistanceKm = 65.0;

double distanceKm(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0, d = math.pi / 180;
  final a =
      math.pow(math.sin((lat2 - lat1) * d / 2), 2) +
      math.cos(lat1 * d) * math.cos(lat2 * d) * math.pow(math.sin((lon2 - lon1) * d / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

/// Eight directions at five distances around the spot.
List<({double lat, double lon})> seaSearchPoints(double lat, double lon) => [
  for (final km in const [8, 16, 28, 42, 60])
    for (var i = 0; i < 8; i++)
      (
        lat: lat + km / 111.2 * math.cos(i * math.pi / 4),
        lon: lon + km / 111.2 / math.cos(lat * math.pi / 180) * math.sin(i * math.pi / 4),
      ),
];

bool _hasWaves(Object? response) {
  final hourly = response is Map ? response['hourly'] : null;
  final heights = hourly is Map ? hourly['wave_height'] : null;
  return heights is List && heights.any((v) => v != null);
}

/// False for unreadable text too, so a broken answer is looked up again.
bool hasWaves(String marine) {
  try {
    return _hasWaves(jsonDecode(marine));
  } on FormatException {
    return false;
  }
}

/// Copies the waves of the closest cell in [search] into [marine]. Everything
/// else in [marine] is kept. Returns it unchanged when no cell has waves.
String addNearestWaves(String marine, String search, double lat, double lon) {
  final base = jsonDecode(marine) as Map<String, dynamic>;
  final found = jsonDecode(search);
  Map<String, dynamic>? best;
  var bestKm = maxWaveDistanceKm;
  for (final cell in (found is List ? found : [found]).whereType<Map<String, dynamic>>()) {
    final y = cell['latitude'], x = cell['longitude'];
    if (y is! num || x is! num || !_hasWaves(cell)) continue;
    final km = distanceKm(lat, lon, y.toDouble(), x.toDouble());
    if (km <= bestKm) {
      best = cell;
      bestKm = km;
    }
  }
  if (best == null) return marine;
  final from = best['hourly'] as Map<String, dynamic>;
  final into = (base['hourly'] ??= <String, dynamic>{}) as Map<String, dynamic>;
  final index = {for (final (i, t) in (from['time'] as List).indexed) t: i};
  into['time'] ??= from['time'];
  for (final key in waveVars.split(',')) {
    final values = from[key] as List?;
    into[key] = [for (final t in into['time'] as List) index[t] == null ? null : values?.elementAtOrNull(index[t]!)];
  }
  base['wave_latitude'] = best['latitude'];
  base['wave_longitude'] = best['longitude'];
  return jsonEncode(base);
}

/// Marks a saved sea forecast that is standing in for a failed download.
String keepMarine(String marine, DateTime downloaded) {
  final m = jsonDecode(marine) as Map<String, dynamic>;
  m['kept_from'] ??= downloaded.millisecondsSinceEpoch;
  return jsonEncode(m);
}

DateTime? keptFrom(String marine) {
  final at = (jsonDecode(marine) as Map<String, dynamic>)['kept_from'];
  return at is int ? DateTime.fromMillisecondsSinceEpoch(at, isUtc: true) : null;
}
