import 'dart:convert';

import 'package:fishmate/data/grid.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const bounds = GridBounds(-31, -33, 114, 116);

  Grid grid(MapLayer layer, Map<String, List<Object?>> Function(int point) hourly, {num elevation = 0}) => parseGrid(
    layer,
    bounds,
    jsonEncode([
      for (var p = 0; p < 4; p++)
        {
          'elevation': elevation,
          'hourly': {
            'time': [3600],
            ...hourly(p),
          },
        },
    ]),
    columns: 2,
    rows: 2,
  );

  test('points run west to east, north to south', () {
    final p = gridPoints(bounds, columns: 2, rows: 2);
    expect([p.first.lat.round(), p.first.lon, p.last.lat.round(), p.last.lon], [-31, 114, -33, 116]);
  });

  test('blends between points and locates them', () {
    final g = grid(
      MapLayer.waves,
      (p) => {
        'wave_height': [p.isEven ? 10 : 30],
        'wave_direction': [270],
      },
    );
    expect(g.sample(0, 0.5, 0.5), closeTo(20, 0.001));
    final at = g.bounds.locate(-31, 116);
    expect(at.u, closeTo(1, 0.001));
    expect(at.v, closeTo(0, 0.001));
    // Waves from the west travel towards the east.
    final flow = g.flow(0, 0.5, 0.5)!;
    expect(flow.east, closeTo(20, 0.001));
    expect(flow.south, closeTo(0, 0.001));
    expect(g.sample(0, 1.2, 0.5), isNull);
  });

  test('missing values stay missing, and high ground has no waves', () {
    final none = grid(
      MapLayer.rain,
      (_) => {
        'precipitation': [null],
      },
    );
    expect(none.sample(0, 0.5, 0.5), isNull);
    final hills = grid(
      MapLayer.waves,
      (_) => {
        'wave_height': [2],
        'wave_direction': [200],
      },
      elevation: 300,
    );
    expect(hills.sample(0, 0.5, 0.5), isNull);
  });

  test('asks for marine data only for waves', () {
    expect(gridUri(GridSource.sea, bounds).host, 'marine-api.open-meteo.com');
    final wind = gridUri(GridSource.wind, bounds);
    expect(wind.host, 'api.open-meteo.com');
    expect(wind.queryParameters['latitude']!.split(','), hasLength(gridColumns * gridRows));
  });
}
