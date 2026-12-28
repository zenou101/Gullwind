/// Wind actually measured at the nearest airport, from the keyless
/// aviationweather.gov service.
library;

import 'dart:convert';

import 'api.dart';

class ObservedWind {
  const ObservedWind({
    required this.station,
    required this.distanceKm,
    required this.time,
    required this.speed,
    this.direction,
    this.gust,
  });

  final String station;
  final double distanceKm;
  final DateTime time;

  /// km/h.
  final double speed;

  /// Degrees it comes from, or null when variable or calm.
  final double? direction;
  final double? gust;

  /// Older or further than this says little about the wind here and now.
  static const maxAge = Duration(minutes: 90);
  static const maxKm = 60.0;

  bool isCurrent(DateTime now) => now.difference(time) <= maxAge;
}

Uri observedUri(double lat, double lon) {
  // Whole-area box, rounded, so the exact spot is not sent.
  final y = (lat * 2).round() / 2, x = (lon * 2).round() / 2;
  return Uri.https('aviationweather.gov', '/api/data/metar', {
    'bbox': '${y - 1},${x - 1},${y + 1},${x + 1}',
    'format': 'json',
  });
}

/// The closest recent measurement, or null if there is none worth showing.
ObservedWind? parseObserved(String body, double lat, double lon, DateTime now) {
  final Object? list;
  try {
    list = body.trim().isEmpty ? const <Object?>[] : jsonDecode(body);
  } on FormatException {
    return null;
  }
  if (list is! List) return null;
  ObservedWind? best;
  for (final m in list.whereType<Map<String, dynamic>>()) {
    final speed = m['wspd'], at = m['obsTime'], y = m['lat'], x = m['lon'];
    if (speed is! num || at is! num || y is! num || x is! num) continue;
    final direction = m['wdir'], gust = m['wgst'];
    final o = ObservedWind(
      station: '${m['name'] ?? m['icaoId']}'
          .split(',')
          .first
          .replaceAll('Arpt', 'Airport')
          .replaceAll('Intl', 'Airport'),
      distanceKm: distanceKm(lat, lon, y.toDouble(), x.toDouble()),
      time: DateTime.fromMillisecondsSinceEpoch(at.toInt() * 1000, isUtc: true),
      speed: speed * 1.852,
      direction: direction is num && speed > 0 ? direction.toDouble() : null,
      gust: gust is num ? gust * 1.852 : null,
    );
    if (o.distanceKm > ObservedWind.maxKm || !o.isCurrent(now)) continue;
    if (best == null || o.distanceKm < best.distanceKm) best = o;
  }
  return best;
}
