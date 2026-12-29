/// The single observable state behind every screen.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../data/api.dart';
import '../data/db.dart';
import '../data/observed.dart';
import '../data/sea.dart';
import '../engine/personal.dart';
import '../models/models.dart';
import 'assessment.dart';
import 'notifications.dart';
import 'settings.dart';
import 'voice.dart';

/// A position or a plain-English reason there is none.
typedef Locator = Future<({double? lat, double? lon, String? problem})> Function();

Future<({double? lat, double? lon, String? problem})> deviceLocator() async {
  ({double? lat, double? lon, String? problem}) fail(String why) => (lat: null, lon: null, problem: why);
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return fail('Location is turned off on your phone. Turn it on, or search for a place instead.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      return fail('Gullwind does not have permission to use your location. You can search for a place instead.');
    }
    Position p;
    try {
      // High accuracy uses GPS, which works on a coast with no Wi-Fi or towers.
      p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 30)),
      );
    } catch (_) {
      // A fix from the last few minutes is still the right fishing spot.
      final last = await Geolocator.getLastKnownPosition();
      if (last == null || DateTime.now().difference(last.timestamp) > const Duration(minutes: 10)) rethrow;
      p = last;
    }
    return (lat: p.latitude, lon: p.longitude, problem: null);
  } catch (_) {
    return fail('Your location could not be found. Try again outdoors, or search for a place instead.');
  }
}

class AppState extends ChangeNotifier {
  AppState({
    required this.store,
    required this.api,
    Notifier? notifier,
    Voice? voice,
    Locator? locator,
    DateTime Function()? clock,
  }) : notifier = notifier ?? Notifier(),
       voice = voice ?? Voice(),
       locate = locator ?? deviceLocator,
       now = clock ?? (() => DateTime.now().toUtc());

  final Store store;
  final OpenMeteoApi api;
  final Notifier notifier;
  final Voice voice;
  final Locator locate;
  final DateTime Function() now;

  Settings settings = Settings();
  List<Spot> spots = [];
  List<TripRecord> trips = [];
  Spot? spot;
  Forecast? forecast;
  Assessment? assessment;

  /// Wind measured near the current spot, when an airport is close enough.
  ObservedWind? observed;
  DateTime? _observedChecked;
  bool loading = false;

  /// Why the last refresh failed. The cached forecast, if any, stays visible.
  String? error;

  static const autoRefreshAfter = Duration(hours: 1);

  /// Sooner when the waves or the wind at sea could not be downloaded.
  static const retrySeaAfter = Duration(minutes: 5);

  Future<void> start() async {
    settings = Settings(await store.settings());
    spots = await store.spots();
    trips = await store.trips();
    final preferred = settings.defaultSpot;
    spot = spots.where((s) => s.id == preferred).firstOrNull ?? spots.firstOrNull;
    await _loadCache();
    notifyListeners();
    await refreshIfOld();
  }

  Future<void> _loadCache() async {
    forecast = null;
    observed = null;
    _observedChecked = null;
    error = null;
    final s = spot;
    if (s != null) {
      final cached = await store.cachedForecast(forecastKey(s.latitude, s.longitude));
      if (cached != null) {
        try {
          forecast = parseForecast(cached.raw, cached.fetchedAt, s.latitude, s.longitude);
        } on ApiException {
          forecast = null;
        }
      }
    }
    recalculate();
  }

  LogStats stats() {
    final at = {for (final r in trips) r.trip.id: r};
    return LogStats(
      [for (final r in trips) r.trip],
      latitude: (t) => at[t.id]!.latitude,
      longitude: (t) => at[t.id]!.longitude,
      location: forecast == null ? null : locationFor(forecast!.timezone),
    );
  }

  /// Re-scores the held forecast, for example as hours pass into the past.
  void recalculate() {
    final s = spot, f = forecast;
    if (s == null || f == null) {
      assessment = null;
    } else {
      final relevant = trips.where((r) => r.trip.method == s.method).map((r) => r.trip.id).toSet();
      final history = LogStats(
        [
          for (final r in trips)
            if (relevant.contains(r.trip.id)) r.trip,
        ],
        latitude: (t) => s.latitude,
        longitude: (t) => s.longitude,
      );
      assessment = assess(spot: s, forecast: f, now: now(), settings: settings, history: history);
    }
    notifyListeners();
  }

  Future<void> refreshIfOld() async {
    final f = forecast;
    if (f == null || now().difference(f.fetchedAt) > (f.incomplete ? retrySeaAfter : autoRefreshAfter)) {
      await refresh();
    } else {
      recalculate();
      unawaited(_loadObserved());
    }
  }

  /// A bonus on top of the forecast: any failure just leaves it out.
  /// Never awaited, because this service is often slow or down.
  /// Airports report every half hour, so asking more often gains nothing.
  Future<void> _loadObserved() async {
    final s = spot, checked = _observedChecked;
    if (s == null || (checked != null && now().difference(checked) < const Duration(minutes: 15))) return;
    _observedChecked = now();
    try {
      final body = await api.get(observedUri(s.latitude, s.longitude));
      if (spot?.id != s.id) return;
      observed = parseObserved(body, s.latitude, s.longitude, now());
      notifyListeners();
    } on ApiException {
      if (spot?.id == s.id) _observedChecked = null; // Try again next time.
    }
  }

  /// A failed sea download must not wipe out a good one from earlier today.
  Future<RawForecast> _keepSea(RawForecast raw, String key, DateTime at) async {
    if (raw.marine != null) return raw;
    final old = await store.cachedForecast(key);
    final marine = old?.raw.marine;
    if (marine == null) return raw;
    try {
      final kept = keepMarine(marine, old!.fetchedAt);
      final from = keptFrom(kept);
      if (from == null || at.difference(from) > Forecast.expiredAfter) return raw;
      return RawForecast(raw.weather, kept, raw.wind, raw.windSea, raw.shore);
    } catch (_) {
      return raw;
    }
  }

  Future<void> refresh() async {
    final s = spot;
    if (s == null || loading) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final at = now();
      final key = forecastKey(s.latitude, s.longitude);
      final shore = (await store.cachedForecast(key))?.raw.shore;
      final raw = await _keepSea(await api.fetch(s.latitude, s.longitude, shore: shore), key, at);
      final parsed = parseForecast(raw, at, s.latitude, s.longitude);
      await store.cacheForecast(key, raw, at);
      if (spot?.id == s.id) {
        forecast = parsed;
        if (s.timezone != parsed.timezone) {
          spot = await store.saveSpot(spot!.copyWith(timezone: parsed.timezone));
          spots = await store.spots();
        }
      }
    } on ApiException catch (e) {
      if (spot?.id == s.id) error = e.message;
    } catch (e, stack) {
      debugPrint('Refresh failed: $e\n$stack');
      if (spot?.id == s.id) error = 'The forecast could not be read. Please try again.';
    } finally {
      loading = false;
      recalculate();
    }
    // The spot was changed while the request was in flight.
    if (spot?.id != s.id) return refreshIfOld();
    if (error == null) unawaited(_loadObserved());
  }

  Future<void> selectSpot(Spot s) async {
    await voice.stop();
    spot = await store.saveSpot(s.copyWith(lastUsed: now()));
    spots = await store.spots();
    await _loadCache();
    await refreshIfOld();
  }

  /// Saves edits without switching spot.
  Future<void> updateSpot(Spot s) async {
    final saved = await store.saveSpot(s);
    spots = await store.spots();
    if (spot?.id == saved.id) {
      final moved = spot!.latitude != saved.latitude || spot!.longitude != saved.longitude;
      spot = saved;
      if (moved) {
        await _loadCache();
        await refreshIfOld();
        return;
      }
    }
    recalculate();
  }

  Future<void> deleteSpot(Spot s) async {
    await store.deleteSpot(s.id!);
    spots = await store.spots();
    if (spot?.id == s.id) {
      spot = spots.firstOrNull;
      await _loadCache();
      await refreshIfOld();
    }
    notifyListeners();
  }

  Future<void> set(String key, Object value) async {
    settings.values[key] = '$value';
    await store.setSetting(key, '$value');
    recalculate();
  }

  /// Turns alerts on only if Android grants permission.
  Future<bool> setNotifications(bool enabled) async {
    if (enabled && !await notifier.requestPermission()) return false;
    await set('notifications', enabled);
    await notifier.schedule(enabled);
    return true;
  }

  Future<void> saveTrip(Trip trip, double lat, double lon) async {
    await store.saveTrip(trip, lat, lon);
    trips = await store.trips();
    recalculate();
  }

  Future<void> deleteTrip(int id) async {
    await store.deleteTrip(id);
    trips = await store.trips();
    recalculate();
  }

  Future<void> deleteAllTrips() async {
    await store.deleteTrips();
    trips = [];
    recalculate();
  }

  Future<void> deleteEverything() async {
    await voice.stop();
    await notifier.schedule(false);
    await store.deleteEverything();
    settings = Settings();
    spots = [];
    trips = [];
    spot = null;
    forecast = null;
    error = null;
    recalculate();
  }

  /// Averages of the cached forecast over the trip, or null if it was not held.
  Future<Map<String, Object?>?> conditionsFor(Spot s, DateTime start, DateTime end) async {
    final cached = await store.cachedForecast(forecastKey(s.latitude, s.longitude));
    if (cached == null) return null;
    final Forecast f;
    try {
      f = parseForecast(cached.raw, cached.fetchedAt, s.latitude, s.longitude).forMethod(s.method);
    } on ApiException {
      return null;
    }
    final hours = f.hours
        .where((h) => h.time.isAfter(start.subtract(const Duration(hours: 1))) && h.time.isBefore(end))
        .toList();
    double? mean(double? Function(HourData) get) {
      final v = hours.map(get).whereType<double>().toList();
      return v.isEmpty ? null : double.parse((v.reduce((a, b) => a + b) / v.length).toStringAsFixed(1));
    }

    final out = <String, Object?>{
      'wind': mean((h) => h.windSpeed),
      'wave': mean((h) => h.waveHeight),
      'swell': mean((h) => h.swellHeight),
      'pressure': mean((h) => h.pressure),
      'sea': mean((h) => h.seaTemp),
      'air': mean((h) => h.airTemp),
      'rain': mean((h) => h.precipitation),
    }..removeWhere((_, v) => v == null);
    return out.isEmpty ? null : out;
  }
}
