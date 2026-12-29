/// Forecasts beyond the main one, fetched only when their tab is opened:
/// each weather model on its own, the air above, and air quality.
library;

import 'dart:convert';

import 'api.dart';

/// A model whose own forecast can be shown.
enum WeatherModel {
  ecmwf('ecmwf_ifs', 'ECMWF', 'Europe', 9),
  icon('icon_global', 'ICON', 'Germany', 11),
  gfs('gfs_global', 'GFS', 'United States', 13),
  ukmo('ukmo_global_deterministic_10km', 'UK Met', 'United Kingdom', 10),
  gem('gem_global', 'GEM', 'Canada', 15),
  arpege('meteofrance_arpege_world', 'ARPEGE', 'France', 25);

  const WeatherModel(this.id, this.label, this.country, this.gridKm);
  final String id, label, country;

  /// Rough distance between the points it calculates.
  final int gridKm;
}

/// Pressure levels, and roughly how high each is.
const airLevels = [(300, '9 km'), (500, '5.6 km'), (700, '3 km'), (850, '1.5 km'), (925, '750 m'), (1000, '100 m')];

/// Hourly numbers by variable name.
class Series {
  Series._(this._at, this._hourly);

  factory Series.parse(String body) {
    try {
      final hourly = (jsonDecode(body) as Map<String, dynamic>)['hourly'] as Map<String, dynamic>;
      final times = (hourly['time'] as List).cast<num>();
      return Series._({for (final (i, t) in times.indexed) t.toInt(): i}, hourly);
    } catch (_) {
      throw ApiException('The weather service sent an unreadable answer.');
    }
  }

  final Map<int, int> _at;
  final Map<String, dynamic> _hourly;

  double? at(DateTime time, String variable) {
    final i = _at[time.millisecondsSinceEpoch ~/ 1000];
    if (i == null) return null;
    return ((_hourly[variable] as List?)?.elementAtOrNull(i) as num?)?.toDouble();
  }
}

Uri _uri(String host, String path, double lat, double lon, Map<String, String> more) => Uri.https(host, path, {
  'latitude': lat.toStringAsFixed(3),
  'longitude': lon.toStringAsFixed(3),
  'timeformat': 'unixtime',
  ...more,
});

Uri modelsUri(double lat, double lon) => _uri('api.open-meteo.com', '/v1/forecast', lat, lon, {
  'hourly': 'temperature_2m,precipitation,wind_speed_10m,wind_direction_10m,wind_gusts_10m',
  'models': WeatherModel.values.map((m) => m.id).join(','),
  'forecast_days': '8',
});

Uri levelsUri(double lat, double lon) => _uri('api.open-meteo.com', '/v1/forecast', lat, lon, {
  'hourly': [
    for (final (hpa, _) in airLevels) ...['wind_speed_${hpa}hPa', 'wind_direction_${hpa}hPa', 'temperature_${hpa}hPa'],
  ].join(','),
  'forecast_days': '8',
});

Uri airUri(double lat, double lon) => _uri('air-quality-api.open-meteo.com', '/v1/air-quality', lat, lon, {
  'hourly': 'us_aqi,pm2_5,pm10,ozone,dust,uv_index',
  'forecast_days': '5',
});
