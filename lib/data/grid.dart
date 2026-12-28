/// A grid of modelled forecast values covering the map view.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'api.dart';
import 'wind.dart';

enum MapLayer {
  wind('Wind', 'km/h'),
  waves('Waves', 'm'),
  swell('Swell', 'm'),
  rain('Rain', 'mm'),
  temperature('Temp', '°C');

  const MapLayer(this.label, this.unit);
  final String label;
  final String unit;

  bool get marine => this == waves || this == swell;
}

/// Mercator y for a latitude, so grid rows are evenly spaced on screen.
double mercatorY(double lat) => math.log(math.tan(math.pi / 4 + lat * math.pi / 360));
double latitudeFor(double y) => (2 * math.atan(math.exp(y)) - math.pi / 2) * 180 / math.pi;

class GridBounds {
  const GridBounds(this.north, this.south, this.west, this.east);
  final double north, south, west, east;

  double get width => east - west;

  bool covers(GridBounds o) => o.north <= north && o.south >= south && o.west >= west && o.east <= east;

  /// Position of a point as fractions across (0 west) and down (0 north).
  ({double u, double v}) locate(double lat, double lon) =>
      (u: (lon - west) / width, v: (mercatorY(north) - mercatorY(lat)) / (mercatorY(north) - mercatorY(south)));
}

class Grid {
  Grid({
    required this.layer,
    required this.bounds,
    required this.times,
    required this.values,
    required this.directions,
    this.columns = gridColumns,
    this.rows = gridRows,
  });

  final MapLayer layer;
  final GridBounds bounds;
  final List<DateTime> times;
  final int columns, rows;

  /// [hour][row * columns + column], null where the model has no value.
  final List<List<double?>> values;

  /// Degrees the wind or waves come from. Empty for layers without direction.
  final List<List<double?>> directions;

  /// Value at fractions across and down, blended from the four nearest points.
  /// Missing neighbours are left out rather than treated as zero.
  double? sample(int hour, double u, double v) => _blend(values[hour], u, v);

  /// Movement towards, as east and south components with length [sample].
  ({double east, double south})? flow(int hour, double u, double v) {
    if (directions.isEmpty) return null;
    final speed = _blend(values[hour], u, v);
    if (speed == null) return null;
    final east = _blend(_component(hour, math.sin), u, v), north = _blend(_component(hour, math.cos), u, v);
    if (east == null || north == null) return null;
    final length = math.sqrt(east * east + north * north);
    if (length == 0) return null;
    // Directions say where it comes from, so it travels the opposite way.
    return (east: -east / length * speed, south: north / length * speed);
  }

  final _components = <(int, Function), List<double?>>{};
  List<double?> _component(int hour, double Function(num) of) => _components.putIfAbsent((
    hour,
    of,
  ), () => [for (final d in directions[hour]) d == null ? null : of(d * math.pi / 180)]);

  double? _blend(List<double?> data, double u, double v) {
    if (u < 0 || u > 1 || v < 0 || v > 1) return null;
    final x = u * (columns - 1), y = v * (rows - 1);
    final x0 = math.min(x.floor(), columns - 2), y0 = math.min(y.floor(), rows - 2);
    final fx = x - x0, fy = y - y0;
    var sum = 0.0, weight = 0.0;
    void take(int c, int r, double w) {
      final value = data[r * columns + c];
      if (value == null) return;
      sum += value * w;
      weight += w;
    }

    take(x0, y0, (1 - fx) * (1 - fy));
    take(x0 + 1, y0, fx * (1 - fy));
    take(x0, y0 + 1, (1 - fx) * fy);
    take(x0 + 1, y0 + 1, fx * fy);
    return weight < 0.25 ? null : sum / weight;
  }
}

const gridColumns = 7, gridRows = 9, gridHours = 72;

/// The points to ask for, row by row from the north-west.
List<({double lat, double lon})> gridPoints(GridBounds b, {int columns = gridColumns, int rows = gridRows}) {
  final top = mercatorY(b.north), bottom = mercatorY(b.south);
  return [
    for (var r = 0; r < rows; r++)
      for (var c = 0; c < columns; c++)
        (lat: latitudeFor(top + (bottom - top) * r / (rows - 1)), lon: b.west + b.width * c / (columns - 1)),
  ];
}

Uri gridUri(MapLayer layer, GridBounds bounds) {
  final points = gridPoints(bounds);
  final hourly = switch (layer) {
    MapLayer.wind => 'wind_speed_10m,wind_direction_10m',
    MapLayer.waves => 'wave_height,wave_direction',
    MapLayer.swell => 'swell_wave_height,swell_wave_direction',
    MapLayer.rain => 'precipitation',
    MapLayer.temperature => 'temperature_2m',
  };
  return Uri.https(
    layer.marine ? 'marine-api.open-meteo.com' : 'api.open-meteo.com',
    layer.marine ? '/v1/marine' : '/v1/forecast',
    {
      'latitude': points.map((p) => p.lat.toStringAsFixed(2)).join(','),
      'longitude': points.map((p) => p.lon.toStringAsFixed(2)).join(','),
      'hourly': hourly,
      'timeformat': 'unixtime',
      'forecast_hours': '$gridHours',
      // Points near the shore take the sea beside them; parseGrid drops those
      // whose sea is too far off, so the land stays empty.
      if (layer.marine) 'cell_selection': 'sea',
      if (layer == MapLayer.wind) 'models': windModels.keys.join(','),
    },
  );
}

Grid parseGrid(MapLayer layer, GridBounds bounds, String body, {int columns = gridColumns, int rows = gridRows}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    throw ApiException('The weather service sent an unreadable answer.');
  }
  if (decoded is! List || decoded.length != columns * rows) {
    throw ApiException('The weather service sent an incomplete map.');
  }
  final points = decoded.cast<Map<String, dynamic>>();
  final times = ((points.first['hourly'] as Map?)?['time'] as List?)?.cast<num>();
  if (times == null || times.isEmpty) throw ApiException('The weather service sent no hourly forecast.');
  final hours = [for (final t in times) DateTime.fromMillisecondsSinceEpoch(t.toInt() * 1000, isUtc: true)];
  if (layer == MapLayer.wind) {
    double? at(Map<String, dynamic> p, String key, int h) =>
        (((p['hourly'] as Map?)?[key] as List?)?.elementAtOrNull(h) as num?)?.toDouble();
    final blended = [
      for (var h = 0; h < times.length; h++)
        [
          for (final p in points)
            blendWind(
              [
                for (final e in windModels.entries)
                  (
                    weight: e.value,
                    speed: at(p, 'wind_speed_10m_${e.key}', h),
                    direction: at(p, 'wind_direction_10m_${e.key}', h),
                    gust: null,
                  ),
              ],
              daysAhead: h / 24,
              // The correction was measured on land; models read truer at sea.
              correct: ((p['elevation'] as num?) ?? 0) > 0,
            ),
        ],
    ];
    return Grid(
      layer: layer,
      bounds: bounds,
      columns: columns,
      rows: rows,
      times: hours,
      values: [
        for (final row in blended) [for (final w in row) w?.speed],
      ],
      directions: [
        for (final row in blended) [for (final w in row) w?.direction],
      ],
    );
  }
  final asked = gridPoints(bounds, columns: columns, rows: rows);
  // Roughly half the gap between points, so neighbours never share a cell far away.
  final reach = math.max(9.0, bounds.width / (columns - 1) * 111 * 0.55);
  final atSea = [
    for (final (i, p) in points.indexed)
      p['latitude'] is num && p['longitude'] is num
          ? distanceKm(
                  asked[i].lat,
                  asked[i].lon,
                  (p['latitude'] as num).toDouble(),
                  (p['longitude'] as num).toDouble(),
                ) <=
                reach
          : ((p['elevation'] as num?) ?? 0) <= 10,
  ];
  final (value, direction) = switch (layer) {
    MapLayer.wind => throw StateError('handled above'),
    MapLayer.waves => ('wave_height', 'wave_direction'),
    MapLayer.swell => ('swell_wave_height', 'swell_wave_direction'),
    MapLayer.rain => ('precipitation', null),
    MapLayer.temperature => ('temperature_2m', null),
  };
  List<List<double?>> read(String key) => [
    for (var h = 0; h < times.length; h++)
      [
        for (final (i, p) in points.indexed)
          layer.marine && !atSea[i]
              ? null
              : (((p['hourly'] as Map?)?[key] as List?)?.elementAtOrNull(h) as num?)?.toDouble(),
      ],
  ];
  return Grid(
    layer: layer,
    bounds: bounds,
    columns: columns,
    rows: rows,
    times: hours,
    values: read(value),
    directions: direction == null ? const [] : read(direction),
  );
}
