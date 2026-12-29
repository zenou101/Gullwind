/// Weather maps prepared several times a day by this project and published
/// with its website: small pictures whose colours hold numbers. They cover all
/// of Australia, so moving the map never waits for a download. How they are
/// written is described in tools/weather_maps.py.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'api.dart';
import 'grid.dart';

const siteMaps = 'https://zenou101.github.io/Gullwind/wx/';

/// Which picture holds each layer. Air quality is not among them.
const _files = {
  MapLayer.wind: 'wind',
  MapLayer.gusts: 'wind',
  MapLayer.waves: 'wave',
  MapLayer.swell: 'swell',
  MapLayer.rain: 'air',
  MapLayer.temperature: 'air',
  MapLayer.clouds: 'air',
  MapLayer.pressure: 'press',
  MapLayer.seaTemp: 'ocean',
  MapLayer.current: 'ocean',
};

class SiteMaps {
  SiteMaps._(this.version, this.generated, this.bounds, this.columns, this.rows, this._times, this._have);

  factory SiteMaps.parse(String body) {
    try {
      final j = jsonDecode(body) as Map<String, dynamic>;
      DateTime at(Object? s) => DateTime.fromMillisecondsSinceEpoch((s! as num).toInt() * 1000, isUtc: true);
      final b = [for (final v in j['bounds'] as List) (v as num).toDouble()];
      final size = (j['size'] as List).cast<int>();
      return SiteMaps._(
        j['version'] as String,
        at(j['generated']),
        GridBounds(b[3], b[1], b[0], b[2]),
        size[0],
        size[1],
        [for (final t in j['times'] as List) at(t)],
        {for (final e in (j['layers'] as Map<String, dynamic>).entries) e.key: (e.value as List).cast<int>()},
      );
    } on Object {
      throw ApiException('The weather maps could not be read.');
    }
  }

  final String version;
  final DateTime generated;
  final GridBounds bounds;
  final int columns, rows;
  final List<DateTime> _times;
  final Map<String, List<int>> _have;

  bool has(MapLayer layer) => _have[_files[layer]]?.isNotEmpty ?? false;

  /// Moments for which [layer] exists.
  List<DateTime> times(MapLayer layer) => [for (final i in _have[_files[layer]] ?? const <int>[]) _times[i]];

  Uri uri(MapLayer layer, int step) =>
      Uri.parse('$siteMaps$version/${_files[layer]}/${_have[_files[layer]]![step]}.png');

  /// The numbers of one step. Rows are respaced as the map draws them.
  Grid grid(MapLayer layer, int step, List<int> rgba) {
    final values = List<double?>.filled(columns * rows, null);
    final flows = _flows.contains(layer);
    final directions = flows ? List<double?>.filled(columns * rows, null) : const <double?>[];
    final top = mercatorY(bounds.north), bottom = mercatorY(bounds.south);
    for (var r = 0; r < rows; r++) {
      final lat = latitudeFor(top + (bottom - top) * r / (rows - 1));
      final y = (bounds.north - lat) / (bounds.north - bounds.south) * (rows - 1);
      final y0 = math.min(y.floor(), rows - 2), f = y - y0;
      for (var c = 0; c < columns; c++) {
        final a = (y0 * columns + c) * 4, b = a + columns * 4;
        double at(int band) => rgba[a + band] * (1 - f) + rgba[b + band] * f;
        final i = r * columns + c;
        if (layer.marine && at(2) < 20) continue; // Land.
        final east = at(0) - 128, north = at(1) - 128, length = math.sqrt(east * east + north * north);
        values[i] = switch (layer) {
          MapLayer.wind => length,
          MapLayer.gusts => at(2),
          MapLayer.waves || MapLayer.swell => length / 10,
          MapLayer.current => length / 12.7,
          MapLayer.seaTemp => at(2) / 7,
          MapLayer.temperature => at(0) / 3.8 - 15,
          MapLayer.clouds => at(1) / 2.55,
          MapLayer.rain => at(2) * at(2) / 625,
          MapLayer.pressure => at(0) / 2.55 + 960,
          _ => null,
        };
        if (flows) directions[i] = math.atan2(-east, -north) * 180 / math.pi;
      }
    }
    final all = times(layer);
    return Grid(
      layer: layer,
      bounds: bounds,
      columns: columns,
      rows: rows,
      times: all,
      only: step,
      values: [for (var i = 0; i < all.length; i++) i == step ? values : const []],
      directions: flows ? [for (var i = 0; i < all.length; i++) i == step ? directions : const []] : const [],
    );
  }

  static const _flows = {MapLayer.wind, MapLayer.gusts, MapLayer.waves, MapLayer.swell, MapLayer.current};
}

Future<List<int>> decodeMap(List<int> png) async {
  final codec = await ui.instantiateImageCodec(Uint8List.fromList(png));
  try {
    final image = (await codec.getNextFrame()).image;
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  } finally {
    codec.dispose();
  }
}
