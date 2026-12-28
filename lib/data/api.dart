/// Keyless Open-Meteo access: weather, marine and place search.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../models/models.dart';
import 'wind.dart';

class ApiException implements Exception {
  ApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class Place {
  const Place(this.name, this.region, this.latitude, this.longitude, this.timezone);
  final String name;
  final String region;
  final double latitude;
  final double longitude;
  final String? timezone;
}

/// Raw provider responses, kept as text so they can be cached unchanged.
class RawForecast {
  const RawForecast(this.weather, this.marine, [this.wind]);
  final String weather;
  final String? marine;

  /// Wind from each of [windModels]. Null if only the main forecast arrived.
  final String? wind;
}

const _weatherVars =
    'temperature_2m,apparent_temperature,wind_speed_10m,wind_direction_10m,'
    'wind_gusts_10m,precipitation,precipitation_probability,cloud_cover,pressure_msl,weather_code,cape';
const _marineVars =
    'wave_height,wave_direction,wave_period,swell_wave_height,swell_wave_direction,'
    'swell_wave_period,sea_surface_temperature,sea_level_height_msl,ocean_current_velocity,ocean_current_direction';

/// A marine grid cell further than this from the spot says nothing about it.
const maxMarineDistanceKm = 30.0;

class OpenMeteoApi {
  OpenMeteoApi({
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
    Future<void> Function(Duration)? delay,
  }) : _client = client ?? http.Client(),
       _delay = delay ?? Future.delayed;

  final http.Client _client;
  final Duration timeout;
  final Future<void> Function(Duration) _delay;

  /// GET with up to three attempts and exponential backoff. Client errors other
  /// than 429 are not retried.
  Future<String> _get(Uri uri) async {
    Object error = 'unknown';
    for (var attempt = 0; attempt < 3; attempt++) {
      if (attempt > 0) await _delay(Duration(seconds: 1 << attempt));
      try {
        final r = await _client.get(uri).timeout(timeout);
        if (r.statusCode == 200) return utf8.decode(r.bodyBytes);
        if (r.statusCode == 429) {
          error = 'The weather service is busy. Please try again in a few minutes.';
        } else if (r.statusCode >= 500) {
          error = 'The weather service is having trouble (error ${r.statusCode}).';
        } else {
          throw ApiException('The weather service rejected the request (error ${r.statusCode}).');
        }
      } on ApiException {
        rethrow;
      } on TimeoutException {
        error = 'The weather service took too long to answer.';
      } catch (_) {
        error = 'No internet connection.';
      }
    }
    throw ApiException('$error');
  }

  /// A GET with the same retries and messages, for the weather map.
  Future<String> get(Uri uri) => _get(uri);

  Future<RawForecast> fetch(double lat, double lon) async {
    // About 100 m precision: enough for the forecast grid, less identifying.
    final common = <String, String>{
      'latitude': lat.toStringAsFixed(3),
      'longitude': lon.toStringAsFixed(3),
      'timezone': 'auto',
      'timeformat': 'unixtime',
      'past_days': '1',
      'forecast_days': '8',
    };
    // The forecast is still useful without these two.
    Future<String?> optional(Uri uri) async {
      try {
        return await _get(uri);
      } on ApiException {
        return null;
      }
    }

    // Started together; only the main forecast can fail the download.
    final marine = optional(
      Uri.https('marine-api.open-meteo.com', '/v1/marine', {...common, 'hourly': _marineVars, 'cell_selection': 'sea'}),
    );
    final wind = optional(
      Uri.https('api.open-meteo.com', '/v1/forecast', {
        ...common,
        'hourly': windVars,
        'models': windModels.keys.join(','),
      }),
    );
    final weather = await _get(Uri.https('api.open-meteo.com', '/v1/forecast', {...common, 'hourly': _weatherVars}));
    return RawForecast(weather, await marine, await wind);
  }

  Future<List<Place>> search(String query) async {
    if (query.trim().length < 2) return const [];
    final body = await _get(
      Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
        'name': query.trim(),
        'countryCode': 'AU',
        'count': '15',
        'language': 'en',
      }),
    );
    final results = (jsonDecode(body) as Map<String, dynamic>)['results'] as List? ?? const [];
    return [
      for (final r in results.cast<Map<String, dynamic>>())
        Place(
          r['name'] as String,
          (r['admin1'] as String?) ?? 'Australia',
          (r['latitude'] as num).toDouble(),
          (r['longitude'] as num).toDouble(),
          r['timezone'] as String?,
        ),
    ];
  }
}

double distanceKm(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0, d = math.pi / 180;
  final a =
      math.pow(math.sin((lat2 - lat1) * d / 2), 2) +
      math.cos(lat1 * d) * math.cos(lat2 * d) * math.pow(math.sin((lon2 - lon1) * d / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

/// Parses cached or fresh responses. Missing variables and nulls stay null.
Forecast parseForecast(RawForecast raw, DateTime fetchedAt, double lat, double lon) {
  final Map<String, dynamic> weather;
  try {
    weather = jsonDecode(raw.weather) as Map<String, dynamic>;
  } on FormatException {
    throw ApiException('The weather service sent an unreadable answer.');
  }
  final hourly = weather['hourly'] as Map<String, dynamic>?;
  final times = (hourly?['time'] as List?)?.cast<num>();
  if (hourly == null || times == null || times.isEmpty) {
    throw ApiException('The weather service sent no hourly forecast.');
  }

  var marineAvailable = false;
  final marineByTime = <int, int>{};
  Map<String, dynamic>? marine;
  if (raw.marine != null) {
    try {
      final m = jsonDecode(raw.marine!) as Map<String, dynamic>;
      final mLat = (m['latitude'] as num?)?.toDouble(), mLon = (m['longitude'] as num?)?.toDouble();
      final near = mLat == null || mLon == null || distanceKm(lat, lon, mLat, mLon) <= maxMarineDistanceKm;
      marine = near ? m['hourly'] as Map<String, dynamic>? : null;
      final mt = (marine?['time'] as List?)?.cast<num>();
      if (mt != null) {
        for (var i = 0; i < mt.length; i++) {
          marineByTime[mt[i].toInt()] = i;
        }
      }
    } on FormatException {
      marine = null;
    }
  }

  Map<String, dynamic>? wind;
  final windByTime = <int, int>{};
  if (raw.wind != null) {
    try {
      wind = (jsonDecode(raw.wind!) as Map<String, dynamic>)['hourly'] as Map<String, dynamic>?;
      for (final (i, t) in ((wind?['time'] as List?) ?? const []).cast<num>().indexed) {
        windByTime[t.toInt()] = i;
      }
    } on FormatException {
      wind = null;
    }
  }

  double? at(Map<String, dynamic>? source, String key, int? i) {
    final list = source?[key];
    if (list is! List || i == null || i < 0 || i >= list.length) return null;
    return (list[i] as num?)?.toDouble();
  }

  final hours = <HourData>[];
  for (var i = 0; i < times.length; i++) {
    final t = times[i].toInt();
    final m = marineByTime[t];
    final wave = at(marine, 'wave_height', m);
    if (wave != null) marineAvailable = true;
    // The provider reports precipitation as the total of the preceding hour and
    // gusts as the maximum of the preceding hour, so the value stamped at the
    // end of this hour is the one that describes it.
    double? gust(Map<String, dynamic>? source, String key, int? i) {
      if (i == null) return null;
      final from = at(source, key, i), to = at(source, key, i + 1);
      return from == null || to == null ? to ?? from : math.max(from, to);
    }

    final w = windByTime[t];
    final start = DateTime.fromMillisecondsSinceEpoch(t * 1000, isUtc: true);
    final daysAhead = start.difference(fetchedAt).inHours / 24;
    final blend =
        blendWind([
          for (final e in windModels.entries)
            (
              weight: e.value,
              speed: at(wind, 'wind_speed_10m_${e.key}', w),
              direction: at(wind, 'wind_direction_10m_${e.key}', w),
              gust: gust(wind, 'wind_gusts_10m_${e.key}', w),
            ),
        ], daysAhead: daysAhead) ??
        blendWind([
          (
            weight: 1,
            speed: at(hourly, 'wind_speed_10m', i),
            direction: at(hourly, 'wind_direction_10m', i),
            gust: gust(hourly, 'wind_gusts_10m', i),
          ),
        ], daysAhead: daysAhead);
    hours.add(
      HourData(
        time: start,
        airTemp: at(hourly, 'temperature_2m', i),
        apparentTemp: at(hourly, 'apparent_temperature', i),
        windSpeed: blend?.speed,
        windDirection: blend?.direction,
        windGusts: blend?.gust,
        windLow: blend?.low,
        windHigh: blend?.high,
        windAgreement: blend?.agreement,
        precipitation: at(hourly, 'precipitation', i + 1),
        rainProbability: at(hourly, 'precipitation_probability', i + 1),
        cloudCover: at(hourly, 'cloud_cover', i),
        pressure: at(hourly, 'pressure_msl', i),
        weatherCode: at(hourly, 'weather_code', i)?.toInt(),
        cape: at(hourly, 'cape', i),
        waveHeight: wave,
        waveDirection: at(marine, 'wave_direction', m),
        wavePeriod: at(marine, 'wave_period', m),
        swellHeight: at(marine, 'swell_wave_height', m),
        swellDirection: at(marine, 'swell_wave_direction', m),
        swellPeriod: at(marine, 'swell_wave_period', m),
        seaTemp: at(marine, 'sea_surface_temperature', m),
        seaLevel: at(marine, 'sea_level_height_msl', m),
        currentSpeed: at(marine, 'ocean_current_velocity', m),
        currentDirection: at(marine, 'ocean_current_direction', m),
      ),
    );
  }
  return Forecast(
    hours: hours,
    timezone: weather['timezone'] as String? ?? 'Australia/Sydney',
    fetchedAt: fetchedAt,
    marineAvailable: marineAvailable,
  );
}
