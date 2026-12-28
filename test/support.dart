/// Synthetic forecasts for tests only. Nothing here is shown in the app.
library;

import 'dart:convert';

import 'package:fishmate/data/api.dart';
import 'package:fishmate/data/db.dart';
import 'package:fishmate/models/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const lat = -32.056, lon = 115.746; // Fremantle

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
  return RawForecast(build(w), withMarine ? build(m) : null);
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
