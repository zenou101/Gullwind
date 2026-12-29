/// Finds wave and swell data for spots whose nearest sea cell has none.
///
/// Rivers, harbours and narrow gulfs often sit on a grid cell that carries sea
/// temperature but no waves. The nearest cell that does have them, counting
/// land in between against it, is used instead, and its distance is shown.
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

typedef WaveCell = ({Map<String, dynamic> cell, double lat, double lon, double km});

/// Points checked for land along the way to each candidate.
const _stepsToCell = 12;
const _maxCandidates = 8;

/// The nearest cells with waves in a search answer, closest first.
List<WaveCell> waveCells(String search, double lat, double lon) {
  final found = jsonDecode(search);
  final out = <WaveCell>[];
  for (final cell in (found is List ? found : [found]).whereType<Map<String, dynamic>>()) {
    final y = cell['latitude'], x = cell['longitude'];
    if (y is! num || x is! num || !_hasWaves(cell)) continue;
    final c = (cell: cell, lat: y.toDouble(), lon: x.toDouble(), km: distanceKm(lat, lon, y.toDouble(), x.toDouble()));
    if (c.km <= maxWaveDistanceKm && !out.any((o) => o.lat == c.lat && o.lon == c.lon)) out.add(c);
  }
  out.sort((a, b) => a.km.compareTo(b.km));
  return out.take(_maxCandidates).toList();
}

/// Where to look for land between the spot and each cell.
List<({double lat, double lon})> pathPoints(List<WaveCell> cells, double lat, double lon) => [
  for (final c in cells)
    for (var i = 1; i <= _stepsToCell; i++)
      (lat: lat + (c.lat - lat) * i / (_stepsToCell + 1), lon: lon + (c.lon - lon) * i / (_stepsToCell + 1)),
];

/// Copies the waves of the best cell into [marine]; everything else is kept.
/// With [heights] along the [pathPoints], a cell behind a headland loses to
/// one further off that is reached by water, so a bay is not given the waves
/// of an unrelated coast. Returns [marine] unchanged when there is no cell.
String addNearestWaves(String marine, List<WaveCell> cells, [List<double>? heights]) {
  final base = jsonDecode(marine) as Map<String, dynamic>;
  if (cells.isEmpty) return marine;
  double? landKm(int i) => heights == null || heights.length != cells.length * _stepsToCell
      ? null
      : cells[i].km * heights.skip(i * _stepsToCell).take(_stepsToCell).where((h) => h > 0).length / _stepsToCell;
  var pick = 0;
  double cost(int i) => cells[i].km + 3 * (landKm(i) ?? 0);
  for (var i = 1; i < cells.length; i++) {
    if (cost(i) < cost(pick)) pick = i;
  }
  final best = cells[pick].cell;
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
  if (landKm(pick) != null) base['wave_land_km'] = landKm(pick);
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

/// A second wave model, asked for at the same water. It is the only one with
/// the peak period, which is what gives long-period swell away.
const secondWaveModel = 'ecmwf_wam';
const secondWaveVars = 'wave_height,wave_peak_period';

/// Adds the second model's answer beside the first. Where the first has no
/// waves at all, the second stands in for it.
String addSecondWaves(String marine, String second) {
  final base = jsonDecode(marine) as Map<String, dynamic>, other = jsonDecode(second) as Map<String, dynamic>;
  final from = other['hourly'], into = base['hourly'];
  if (from is! Map || into is! Map<String, dynamic> || from['time'] is! List || into['time'] is! List) return marine;
  final index = {for (final (i, t) in (from['time'] as List).indexed) t: i};
  List<Object?> aligned(String key) => [
    for (final t in into['time'] as List) index[t] == null ? null : (from[key] as List?)?.elementAtOrNull(index[t]!),
  ];
  final height = aligned('wave_height');
  if (_hasWaves(base)) {
    into['second_wave_height'] = height;
  } else if (height.any((v) => v != null)) {
    into['wave_height'] = height;
    base['wave_latitude'] = other['latitude'];
    base['wave_longitude'] = other['longitude'];
  }
  into['wave_peak_period'] = aligned('wave_peak_period');
  return jsonEncode(base);
}
