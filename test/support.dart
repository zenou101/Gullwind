/// Synthetic forecasts for tests only. Nothing here is shown in the app.
library;

import 'dart:convert';

import 'package:fishmate/data/api.dart';
import 'package:fishmate/data/db.dart';
import 'package:fishmate/data/shore.dart';
import 'package:fishmate/data/wind.dart';
import 'package:fishmate/models/models.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const lat = -32.056, lon = 115.746; // Fremantle

/// Heights around a spot with open sea wherever [water] says so.
String coast([bool Function(double bearing, double km) water = _west]) => jsonEncode({
  'elevation': [
    for (var b = 0; b < 16; b++)
      for (final km in Shore.distances) water(b * 22.5, km) ? 0 : 12,
  ],
});
bool _west(double bearing, double km) => bearing > 180;

/// What the real services would send for [r] at [url].
http.Response answer(Uri url, RawForecast r) {
  final q = url.queryParameters;
  if (url.path.endsWith('elevation')) {
    final n = q['latitude']!.split(',').length;
    return http.Response(n == 96 ? r.shore! : jsonEncode({'elevation': List.filled(n, 0)}), 200);
  }
  if (url.host.startsWith('marine')) return http.Response(r.marine!, 200);
  if (!q.containsKey('models')) return http.Response(r.weather, 200);
  return http.Response(q['cell_selection'] == 'sea' ? r.windSea! : r.wind!, 200);
}

/// Hourly responses starting at [start] in the provider's own shape.
RawForecast raw(
  DateTime start, {
  int hours = 216,
  Map<String, Object? Function(int)> weather = const {},
  Map<String, Object? Function(int)> marine = const {},
  bool withMarine = true,
  String timezone = 'Australia/Perth',
  double latitude = lat,
  double longitude = lon,
  double Function(int)? windAtSea,
  String? shore,
}) {
  final times = [for (var i = 0; i < hours; i++) start.millisecondsSinceEpoch ~/ 1000 + i * 3600];
  String build(Map<String, Object? Function(int)> values) => jsonEncode({
    'latitude': latitude,
    'longitude': longitude,
    'timezone': timezone,
    'hourly': {
      'time': times,
      for (final e in values.entries) e.key: [for (var i = 0; i < hours; i++) e.value(i)],
    },
  });
  final w = <String, Object? Function(int)>{
    'temperature_2m': (_) => 22,
    'apparent_temperature': (_) => 22,
    'wind_speed_10m': (_) => 8,
    'wind_direction_10m': (_) => 90,
    'wind_gusts_10m': (_) => 14,
    'precipitation': (_) => 0,
    'precipitation_probability': (_) => 5,
    'cloud_cover': (_) => 20,
    'pressure_msl': (_) => 1015,
    'weather_code': (_) => 1,
    'cape': (_) => 0,
    ...weather,
  };
  final m = <String, Object? Function(int)>{
    'wave_height': (_) => 0.5,
    'wave_direction': (_) => 230,
    'wave_period': (_) => 8,
    'swell_wave_height': (_) => 0.4,
    'swell_wave_direction': (_) => 230,
    'swell_wave_period': (_) => 9,
    'sea_surface_temperature': (_) => 23,
    'sea_level_height_msl': (i) => [0.0, 0.2, 0.35, 0.4, 0.35, 0.2, 0.0, -0.2, -0.35, -0.4, -0.35, -0.2][i % 12],
    'ocean_current_velocity': (_) => 0.8,
    'ocean_current_direction': (_) => 180,
    ...marine,
  };
  Map<String, Object? Function(int)> models(Object? Function(int) speed) => {
    for (final m in windModels.keys) ...{
      'wind_speed_10m_$m': speed,
      'wind_direction_10m_$m': w['wind_direction_10m']!,
      'wind_gusts_10m_$m': w['wind_gusts_10m']!,
    },
  };
  final sea = build(models(windAtSea ?? w['wind_speed_10m']!));
  return RawForecast(
    build(w),
    withMarine ? build(m) : null,
    build(models(w['wind_speed_10m']!)),
    '[$sea,$sea]',
    shore ?? coast(),
  );
}

Spot spot({FishingMethod method = FishingMethod.jetty, int? id = 1, bool notify = false, DateTime? used}) => Spot(
  id: id,
  name: 'Favourite Jetty',
  latitude: lat,
  longitude: lon,
  method: method,
  notify: notify,
  lastUsed: used ?? DateTime.utc(2026, 12, 28),
);

Future<Store> memoryStore() async {
  sqfliteFfiInit();
  return Store(
    await databaseFactoryFfiNoIsolate.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(version: dbVersion, onCreate: createSchema, singleInstance: false),
    ),
  );
}
