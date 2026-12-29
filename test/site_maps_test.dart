import 'dart:convert';

import 'package:fishmate/data/api.dart';
import 'package:fishmate/data/grid.dart';
import 'package:fishmate/data/site_maps.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final maps = SiteMaps.parse(
    jsonEncode({
      'version': 'v1',
      'generated': 7200,
      'times': [10800, 21600, 32400],
      'bounds': [110.0, -40.0, 112.0, -36.0],
      'size': [2, 3],
      'layers': {
        'wind': [0, 2],
        'wave': [1],
      },
    }),
  );

  /// The same colour everywhere.
  List<int> picture(int r, int g, int b) => [
    for (var i = 0; i < 6; i++) ...[r, g, b, 255],
  ];

  test('steps that were never made are left out', () {
    expect(maps.times(MapLayer.wind).map((t) => t.millisecondsSinceEpoch ~/ 1000), [10800, 32400]);
    expect(maps.uri(MapLayer.wind, 1).toString(), '${siteMaps}v1/wind/2.png');
    expect(maps.has(MapLayer.seaTemp), isFalse);
    expect(maps.has(MapLayer.air), isFalse);
  });

  test('colours turn back into wind that blows the right way', () {
    // 30 km/h towards the east and 40 towards the north.
    final g = maps.grid(MapLayer.wind, 1, picture(158, 168, 70));
    expect(g.sample(1, 0.5, 0.5), closeTo(50, 0.01));
    final flow = g.flow(1, 0.5, 0.5)!;
    expect(flow.east, closeTo(30, 0.01));
    expect(flow.south, closeTo(-40, 0.01));
    expect(maps.grid(MapLayer.gusts, 1, picture(158, 168, 70)).sample(1, 0.5, 0.5), closeTo(70, 0.01));
  });

  test('asking for an hour still on its way gives the one on screen', () {
    final g = maps.grid(MapLayer.wind, 1, picture(158, 168, 70));
    expect(g.sample(0, 0.5, 0.5), closeTo(50, 0.01));
    expect(g.flow(0, 0.5, 0.5), isNotNull);
  });

  test('land has no waves, rather than waves of zero', () {
    expect(maps.grid(MapLayer.waves, 0, picture(128, 148, 255)).sample(0, 0.5, 0.5), closeTo(2, 0.01));
    expect(maps.grid(MapLayer.waves, 0, picture(128, 128, 0)).sample(0, 0.5, 0.5), isNull);
  });

  test('a broken list is reported in plain words', () {
    expect(() => SiteMaps.parse('<html>'), throwsA(isA<ApiException>()));
  });
}
