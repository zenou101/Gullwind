/// A grid of modelled forecast values covering the map view.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'api.dart';
import 'wind.dart';

/// Layers that come from the same download, so changing between them is free.
enum GridSource { wind, weather, sea, air }

enum MapLayer {
  wind('Wind', 'km/h', GridSource.wind),
  gusts('Gusts', 'km/h', GridSource.wind),
  waves('Waves', 'm', GridSource.sea, 'wave_height', 'wave_direction'),
  swell('Swell', 'm', GridSource.sea, 'swell_wave_height', 'swell_wave_direction'),
  radar('Radar', 'rain now', null),
  rain('Rain', 'mm', GridSource.weather, 'precipitation'),
  temperature('Temp', '°C', GridSource.weather, 'temperature_2m'),
  clouds('Clouds', '%', GridSource.weather, 'cloud_cover'),
  pressure('Pressure', 'hPa', GridSource.weather, 'pressure_msl'),
  seaTemp('Sea temp', '°C', GridSource.sea, 'sea_surface_temperature'),
  current('Currents', 'km/h', GridSource.sea, 'ocean_current_velocity', 'ocean_current_direction'),
  air('Air quality', 'AQI', GridSource.air, 'us_aqi');

  const MapLayer(this.label, this.unit, this.source, [this.variable, this.heading]);
  final String label;
  final String unit;

  /// Null for the radar, which is pictures rather than numbers.
  final GridSource? source;
  final String? variable, heading;

  bool get marine => source == GridSource.sea;

  /// Currents are given by where they go, wind and waves by where they come from.
  bool get goesTowards => this == current;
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
    this.only,
  });

  final MapLayer layer;
  final GridBounds bounds;
  final List<DateTime> times;
  final int columns, rows;

  /// The one hour held, when hours are fetched one at a time. It is what gets
  /// drawn until the next arrives.
  final int? only;

  /// [hour][row * columns + column], null where the model has no value.
  final List<List<double?>> values;

  /// Degrees the wind or waves come from. Empty for layers without direction.
  final List<List<double?>> directions;

  /// Value at fractions across and down, blended from the four nearest points.
  /// Missing neighbours are left out rather than treated as zero.
  double? sample(int hour, double u, double v) => _blend(values[only ?? hour], u, v);

  /// Movement towards, as east and south components with length [sample].
  ({double east, double south})? flow(int wanted, double u, double v) {
    final hour = only ?? wanted;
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

const gridColumns = 7, gridRows = 9;

/// A week in steps of three hours.
const gridHours = 168;

/// The points to ask for, row by row from the north-west.
List<({double lat, double lon})> gridPoints(GridBounds b, {int columns = gridColumns, int rows = gridRows}) {
  final top = mercatorY(b.north), bottom = mercatorY(b.south);
  return [
    for (var r = 0; r < rows; r++)
      for (var c = 0; c < columns; c++)
        (lat: latitudeFor(top + (bottom - top) * r / (rows - 1)), lon: b.west + b.width * c / (columns - 1)),
  ];
}

Uri gridUri(GridSource source, GridBounds bounds, {int columns = gridColumns, int rows = gridRows}) {
  final points = gridPoints(bounds, columns: columns, rows: rows);
  final (host, path) = switch (source) {
    GridSource.sea => ('marine-api.open-meteo.com', '/v1/marine'),
    GridSource.air => ('air-quality-api.open-meteo.com', '/v1/air-quality'),
    _ => ('api.open-meteo.com', '/v1/forecast'),
  };
  return Uri.https(host, path, {
    'latitude': points.map((p) => p.lat.toStringAsFixed(2)).join(','),
    'longitude': points.map((p) => p.lon.toStringAsFixed(2)).join(','),
    'hourly': source == GridSource.wind
        ? windVars
        : [
            for (final l in MapLayer.values)
              if (l.source == source) ...[l.variable!, ?l.heading],
          ].join(','),
    'timeformat': 'unixtime',
    // Air quality is only forecast five days ahead.
    'forecast_hours': source == GridSource.air ? '96' : '$gridHours',
    'temporal_resolution': 'hourly_3',
    // Points near the shore take the sea beside them; those whose sea is too
    // far off are dropped later, so the land stays empty.
    if (source == GridSource.sea) 'cell_selection': 'sea',
    if (source == GridSource.wind) 'models': windModels.keys.join(','),
  });
}

/// One download, from which each of its layers is drawn.
class GridData {
  GridData._(this.source, this.bounds, this.columns, this.rows, this._points, this.times);

  factory GridData.parse(
    GridSource source,
    GridBounds bounds,
    String body, {
    int columns = gridColumns,
    int rows = gridRows,
  }) {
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
    return GridData._(source, bounds, columns, rows, points, [
      for (final t in times) DateTime.fromMillisecondsSinceEpoch(t.toInt() * 1000, isUtc: true),
    ]);
  }

  final GridSource source;
  final GridBounds bounds;
  final int columns, rows;
  final List<Map<String, dynamic>> _points;
  final List<DateTime> times;
  final _layers = <(MapLayer, String?), Grid>{};

  double? _at(Map<String, dynamic> p, String key, int h) =>
      (((p['hourly'] as Map?)?[key] as List?)?.elementAtOrNull(h) as num?)?.toDouble();

  /// [model] picks one wind model by name; without it they are blended.
  Grid layer(MapLayer layer, [String? model]) =>
      _layers[(layer, model)] ??= source == GridSource.wind ? _wind(layer, model) : _read(layer);

  Grid _grid(MapLayer layer, List<List<double?>> values, List<List<double?>> directions) => Grid(
    layer: layer,
    bounds: bounds,
    columns: columns,
    rows: rows,
    times: times,
    values: values,
    directions: directions,
  );

  Grid _wind(MapLayer layer, String? model) {
    final gusts = layer == MapLayer.gusts;
    if (model != null) {
      List<List<double?>> all(String name) => [
        for (var h = 0; h < times.length; h++) [for (final p in _points) _at(p, '${name}_$model', h)],
      ];
      return _grid(layer, all(gusts ? 'wind_gusts_10m' : 'wind_speed_10m'), all('wind_direction_10m'));
    }
    final blended = [
      for (var h = 0; h < times.length; h++)
        [
          for (final p in _points)
            blendWind(
              [
                for (final e in windModels.entries)
                  (
                    weight: e.value,
                    speed: _at(p, 'wind_speed_10m_${e.key}', h),
                    direction: _at(p, 'wind_direction_10m_${e.key}', h),
                    gust: _at(p, 'wind_gusts_10m_${e.key}', h),
                  ),
              ],
              daysAhead: times[h].difference(times.first).inHours / 24,
              // The correction was measured on land; models read truer at sea.
              correct: ((p['elevation'] as num?) ?? 0) > 0,
            ),
        ],
    ];
    return _grid(
      layer,
      [
        for (final row in blended) [for (final w in row) gusts ? w?.gust : w?.speed],
      ],
      [
        for (final row in blended) [for (final w in row) w?.direction],
      ],
    );
  }

  Grid _read(MapLayer layer) {
    final asked = gridPoints(bounds, columns: columns, rows: rows);
    // Roughly half the gap between points, so neighbours never share a cell far away.
    final reach = math.max(9.0, bounds.width / (columns - 1) * 111 * 0.55);
    final use = [
      for (final (i, p) in _points.indexed)
        !layer.marine ||
            (p['latitude'] is num && p['longitude'] is num
                ? distanceKm(
                        asked[i].lat,
                        asked[i].lon,
                        (p['latitude'] as num).toDouble(),
                        (p['longitude'] as num).toDouble(),
                      ) <=
                      reach
                : ((p['elevation'] as num?) ?? 0) <= 10),
    ];
    List<List<double?>> read(String key, [double turn = 0]) => [
      for (var h = 0; h < times.length; h++)
        [
          for (final (i, p) in _points.indexed)
            switch (use[i] ? _at(p, key, h) : null) {
              null => null,
              final v => turn == 0 ? v : (v + turn) % 360,
            },
        ],
    ];
    return _grid(
      layer,
      read(layer.variable!),
      layer.heading == null ? const [] : read(layer.heading!, layer.goesTowards ? 180 : 0),
    );
  }
}

/// One layer straight from an answer.
Grid parseGrid(MapLayer layer, GridBounds bounds, String body, {int columns = gridColumns, int rows = gridRows}) =>
    GridData.parse(layer.source!, bounds, body, columns: columns, rows: rows).layer(layer);
