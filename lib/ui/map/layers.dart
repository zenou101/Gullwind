/// Colours, icons and wording for each map layer.
library;

import 'package:material_ui/material_ui.dart';

import '../../data/grid.dart';
import '../../services/settings.dart';
import '../common.dart';

/// Wind colours turn amber at 30 km/h and red at 48, where the app's own
/// caution and danger levels for shore fishing begin.
const _speed = [
  (0.0, 0xFF5A6BB8),
  (8.0, 0xFF3F88BE),
  (16.0, 0xFF31A39B),
  (24.0, 0xFF4FB25C),
  (30.0, 0xFFC2B443),
  (38.0, 0xFFD88B3C),
  (48.0, 0xFFCF5350),
  (63.0, 0xFFA7478F),
  (90.0, 0xFF6C4AAE),
];
const _height = [
  (0.0, 0xFF5A6BB8),
  (0.5, 0xFF3F88BE),
  (1.0, 0xFF31A39B),
  (1.5, 0xFF4FB25C),
  (2.0, 0xFFC2B443),
  (3.0, 0xFFD88B3C),
  (4.0, 0xFFCF5350),
  (6.0, 0xFFA7478F),
];

/// Colour stops for each layer: value, then ARGB.
const layerStops = <MapLayer, List<(double, int)>>{
  MapLayer.wind: _speed,
  MapLayer.gusts: _speed,
  MapLayer.waves: _height,
  MapLayer.swell: _height,
  MapLayer.radar: [(0, 0xFF88DDEE), (1, 0xFF0099CC), (2, 0xFFFFEE00), (3, 0xFFFF4400), (4, 0xFFC10000)],
  MapLayer.rain: [
    (0, 0x003F88BE),
    (0.1, 0x553F88BE),
    (1, 0xFF3F88BE),
    (3, 0xFF4F5FD0),
    (8, 0xFFA7478F),
    (20, 0xFFCF5350),
  ],
  MapLayer.temperature: [
    (0, 0xFF6C5BC0),
    (10, 0xFF3F88BE),
    (17, 0xFF31A39B),
    (22, 0xFF4FB25C),
    (27, 0xFFC2B443),
    (32, 0xFFD88B3C),
    (38, 0xFFCF5350),
    (45, 0xFF8C2B4C),
  ],
  MapLayer.clouds: [(0, 0xFF2F6FA8), (30, 0xFF5B8DB5), (70, 0xFF93A9BA), (100, 0xFFC6D0D8)],
  MapLayer.pressure: [
    (980, 0xFFA7478F),
    (995, 0xFF5A6BB8),
    (1005, 0xFF3F88BE),
    (1013, 0xFF31A39B),
    (1020, 0xFF4FB25C),
    (1028, 0xFFC2B443),
    (1040, 0xFFD88B3C),
  ],
  MapLayer.seaTemp: [
    (8, 0xFF6C5BC0),
    (13, 0xFF3F88BE),
    (18, 0xFF31A39B),
    (22, 0xFF4FB25C),
    (26, 0xFFC2B443),
    (29, 0xFFD88B3C),
    (32, 0xFFCF5350),
  ],
  MapLayer.current: [
    (0, 0xFF5A6BB8),
    (0.8, 0xFF3F88BE),
    (1.6, 0xFF31A39B),
    (2.5, 0xFF4FB25C),
    (4, 0xFFC2B443),
    (6, 0xFFCF5350),
  ],
  // The bands of the United States index: good, moderate, unhealthy and worse.
  MapLayer.air: [
    (0, 0xFF31A39B),
    (50, 0xFF4FB25C),
    (100, 0xFFC2B443),
    (150, 0xFFD88B3C),
    (200, 0xFFCF5350),
    (300, 0xFFA7478F),
  ],
};

Color layerColor(MapLayer layer, double value) {
  final stops = layerStops[layer]!;
  if (value <= stops.first.$1) return Color(stops.first.$2);
  for (var i = 1; i < stops.length; i++) {
    final (at, argb) = stops[i];
    if (value <= at) {
      final (from, before) = stops[i - 1];
      return Color.lerp(Color(before), Color(argb), (value - from) / (at - from))!;
    }
  }
  return Color(stops.last.$2);
}

/// White or dark ink, whichever reads better on [fill].
Color inkOn(Color fill) {
  final light = fill.computeLuminance();
  return 1.05 / (light + 0.05) >= (light + 0.05) / 0.06 ? textMain : ink;
}

extension LayerLook on MapLayer {
  IconData get icon => switch (this) {
    MapLayer.wind => Icons.air_rounded,
    MapLayer.gusts => Icons.storm_rounded,
    MapLayer.waves => Icons.waves_rounded,
    MapLayer.swell => Icons.tsunami_rounded,
    MapLayer.radar => Icons.radar_rounded,
    MapLayer.rain => Icons.water_drop_rounded,
    MapLayer.temperature => Icons.thermostat_rounded,
    MapLayer.clouds => Icons.cloud_rounded,
    MapLayer.pressure => Icons.speed_rounded,
    MapLayer.seaTemp => Icons.pool_rounded,
    MapLayer.current => Icons.double_arrow_rounded,
    MapLayer.air => Icons.masks_rounded,
  };

  bool get isWind => this == MapLayer.wind || this == MapLayer.gusts;
  bool get isTemperature => this == MapLayer.temperature || this == MapLayer.seaTemp;

  /// [value] in the units the user chose, without the unit.
  String number(double value, Settings s) {
    if (isWind) return s.windNumber(value);
    if (isTemperature) return s.tempNumber(value);
    return marine || this == MapLayer.rain ? value.toStringAsFixed(1) : '${value.round()}';
  }

  String unitFor(Settings s) => isWind
      ? s.windUnit.label
      : isTemperature
      ? (s.fahrenheit ? '°F' : '°C')
      : unit;
}
