/// What the app says when services fail, crawl or contradict each other.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fishmate/data/api.dart';
import 'package:fishmate/data/wind.dart';
import 'package:fishmate/engine/scoring.dart';
import 'package:fishmate/models/models.dart';
import 'package:fishmate/services/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

import 'data_test.dart' show FakeNotifier, now, start;
import 'support.dart';

enum Service { elevation, seaWind, landWind, waves, weather }

Service serviceOf(Uri u) => u.path.endsWith('elevation')
    ? Service.elevation
    : u.host.startsWith('marine')
    ? Service.waves
    : !u.queryParameters.containsKey('models')
    ? Service.weather
    : u.queryParameters['cell_selection'] == 'sea'
    ? Service.seaWind
    : Service.landWind;

/// A state whose services answer with [forecast], except those in [down].
Future<AppState> stateWith({
  Set<Service> down = const {},
  RawForecast Function(Uri)? forecast,
  FishingMethod method = FishingMethod.jetty,
  DateTime Function()? clock,
  Future<http.Response> Function(http.Request)? handler,
  Duration timeout = const Duration(seconds: 15),
}) async {
  final state = AppState(
    store: await memoryStore(),
    api: OpenMeteoApi(
      delay: (_) async {},
      timeout: timeout,
      client: MockClient(
        handler ??
            (r) async {
              if (r.url.host == 'aviationweather.gov') return http.Response('', 500);
              if (down.contains(serviceOf(r.url))) return http.Response('', 503);
              return answer(r.url, (forecast ?? (_) => raw(start))(r.url));
            },
      ),
    ),
    notifier: FakeNotifier(),
    clock: clock ?? () => now,
  );
  await state.start();
  await state.selectSpot(spot(id: null, method: method));
  return state;
}

Iterable<HourScore> hoursOf(AppState s) => s.assessment!.days.expand((d) => d.hours);

void main() {
  setUpAll(tzdata.initializeTimeZones);

  for (final down in [
    {Service.elevation},
    {Service.seaWind},
    {Service.landWind},
    {Service.waves},
    {Service.elevation, Service.seaWind, Service.landWind, Service.waves},
  ]) {
    test('with ${down.map((s) => s.name).join(', ')} down there is still an honest forecast', () async {
      final s = await stateWith(down: down);
      expect(s.error, isNull);
      expect(s.assessment, isNotNull);
      expect(hoursOf(s).where((h) => h.score != null), isNotEmpty);
      if (down.contains(Service.waves)) {
        expect(s.forecast!.hours.every((h) => h.waveHeight == null), isTrue, reason: 'never zero');
        expect(hoursOf(s).every((h) => h.confidence != Confidence.high), isTrue);
      }
    });
  }

  test('with the main weather down there is an error and no forecast', () async {
    final s = await stateWith(down: {Service.weather});
    expect(s.assessment, isNull);
    expect(s.error, isNotNull);
    expect(s.loading, isFalse);
  });

  test('with no waves, a boat trip is never recommended', () async {
    final s = await stateWith(down: {Service.waves}, method: FishingMethod.boat);
    expect(hoursOf(s).map((h) => h.score ?? 0), everyElement(lessThan(50)));
    expect(s.assessment!.nextBest, isNull);
  });

  test('a connection that never answers ends in a message, not a spinner', () async {
    final s = await stateWith(
      handler: (_) => Completer<http.Response>().future,
      timeout: const Duration(milliseconds: 100),
    ).timeout(const Duration(seconds: 20));
    expect(s.loading, isFalse);
    expect(s.error, contains('too long'));
  });

  test('slow but working services still give a full forecast', () async {
    final s = await stateWith(
      handler: (r) async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        return answer(r.url, raw(start));
      },
    );
    expect(s.error, isNull);
    expect(s.forecast!.incomplete, isFalse);
  });

  test('a day-old forecast recommends nothing once the internet is gone', () async {
    var clock = now, offline = false;
    final s = await stateWith(
      clock: () => clock,
      handler: (r) async => offline ? throw http.ClientException('offline') : answer(r.url, raw(start)),
    );
    expect(s.assessment!.nextBest, isNotNull);
    offline = true;
    clock = now.add(const Duration(hours: 25));
    await s.refreshIfOld();
    expect(s.assessment!.nextBest, isNull);
  });

  test('forecasts that contradict each other lower the confidence and widen the range', () async {
    // The models split between a light breeze and a gale.
    String split(String body) {
      Object? edit(Object? j) {
        if (j is List) return j.map(edit).toList();
        final hourly = (j! as Map<String, dynamic>)['hourly'] as Map<String, dynamic>;
        final names = windModels.keys.toList();
        for (var i = 0; i < names.length; i++) {
          final key = 'wind_speed_10m_${names[i]}';
          hourly[key] = List.filled((hourly[key] as List).length, i.isEven ? 6 : 42);
        }
        return j;
      }

      return jsonEncode(edit(jsonDecode(body)));
    }

    final agree = await stateWith();
    final r = raw(start);
    final torn = RawForecast(r.weather, r.marine, split(r.wind!), split(r.windSea!), r.shore);
    final differ = await stateWith(forecast: (_) => torn);
    int at(AppState s) => hoursOf(s).elementAt(12).confidence.index;
    expect(at(differ), greaterThan(at(agree)));
    expect(hoursOf(differ).elementAt(12).doubts, isNotEmpty);
    double width(AppState s) {
      final h = s.forecast!.hours[12];
      return h.windHigh! - h.windLow!;
    }

    expect(width(differ), greaterThan(width(agree)));
  });

  test('changing method or place gives a new answer at once', () async {
    final rough = raw(start, marine: {'wave_height': (_) => 2.7}, weather: {'wind_speed_10m': (_) => 20});
    final s = await stateWith(forecast: (u) => u.queryParameters['latitude']!.startsWith('-32') ? rough : raw(start));
    final jetty = s.assessment!.days[1].score;
    await s.selectSpot(s.spot!.copyWith(method: FishingMethod.boat));
    final boat = s.assessment!.days[1].score;
    expect(boat, lessThan(jetty!));
    await s.selectSpot(
      Spot(name: 'Elsewhere', latitude: -33.9, longitude: 151.2, method: FishingMethod.boat, lastUsed: now),
    );
    expect(s.spot!.name, 'Elsewhere');
    expect(s.assessment!.days[1].score, greaterThan(boat!));
  });
}
