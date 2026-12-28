import 'dart:convert';

import 'package:fishmate/data/api.dart';
import 'package:fishmate/data/grid.dart';
import 'package:fishmate/data/sea.dart';
import 'package:fishmate/services/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

import 'data_test.dart' show FakeNotifier, now, start;
import 'support.dart';

/// A sea cell north of the spot. 0.1 degrees is about 11 km.
Map<String, Object?> cell(double north, Object? wave) => {
  'latitude': lat + north,
  'longitude': lon,
  'hourly': {
    'time': [for (var i = 0; i < 48; i++) start.millisecondsSinceEpoch ~/ 1000 + i * 3600],
    for (final v in waveVars.split(',')) v: List.filled(48, wave),
  },
};

/// The spot's own cell: tide and temperature but no waves.
final harbour = raw(start, marine: {for (final v in waveVars.split(',')) v: (_) => null}).marine!;

void main() {
  setUpAll(tzdata.initializeTimeZones);

  test('a spot without waves takes them from the nearest water that has them', () {
    final merged = addNearestWaves(harbour, jsonEncode([cell(0.4, 3), cell(0.1, null), cell(0.25, 1.5)]), lat, lon);
    final f = parseForecast(RawForecast(raw(start).weather, merged), start, lat, lon);
    expect(f.hours.first.waveHeight, 1.5);
    expect(f.hours.first.swellHeight, 1.5);
    expect(f.hours.first.seaTemp, 23, reason: 'the spot keeps its own temperature');
    expect(f.waveDistanceKm, closeTo(27.8, 0.5));
    expect(f.wavesFromAfar, isTrue);
    expect(f.hours[50].waveHeight, isNull, reason: 'hours without a match stay empty');
  });

  test('water too far off is not used', () {
    expect(addNearestWaves(harbour, jsonEncode([cell(0.7, 2)]), lat, lon), harbour);
  });

  test('looks further out only when the nearest cell has no waves', () async {
    final asked = <Uri>[];
    OpenMeteoApi api(String marine) => OpenMeteoApi(
      delay: (_) async {},
      client: MockClient((r) async {
        if (!r.url.host.startsWith('marine')) return http.Response(raw(start).weather, 200);
        asked.add(r.url);
        final many = r.url.queryParameters['latitude']!.contains(',');
        return http.Response(many ? jsonEncode([cell(0.25, 1.5)]) : marine, 200);
      }),
    );
    final found = await api(harbour).fetch(lat, lon);
    expect(asked, hasLength(2));
    expect(hasWaves(found.marine!), isTrue);
    asked.clear();
    await api(raw(start).marine!).fetch(lat, lon);
    expect(asked, hasLength(1));
  });

  group('when the sea download fails', () {
    late bool down;
    late DateTime clock;
    late AppState state;

    setUp(() async {
      down = false;
      clock = now;
      state = AppState(
        store: await memoryStore(),
        api: OpenMeteoApi(
          delay: (_) async {},
          client: MockClient((r) async {
            final sea = r.url.host.startsWith('marine');
            if (sea && down) return http.Response('', 503);
            final f = raw(start);
            return http.Response(sea ? f.marine! : f.weather, 200);
          }),
        ),
        notifier: FakeNotifier(),
        clock: () => clock,
      );
      await state.start();
      await state.selectSpot(spot(id: null));
    });

    test('the earlier sea forecast is kept, labelled, and retried soon', () async {
      final first = clock;
      down = true;
      clock = clock.add(const Duration(hours: 2));
      await state.refresh();
      expect(state.error, isNull);
      expect(state.forecast!.marineAvailable, isTrue);
      expect(state.forecast!.seaKeptFrom, first);
      down = false;
      clock = clock.add(const Duration(minutes: 6));
      await state.refreshIfOld();
      expect(state.forecast!.seaKeptFrom, isNull);
      expect(state.forecast!.seaIncomplete, isFalse);
    });

    test('a sea forecast over a day old is dropped, however often it was kept', () async {
      down = true;
      for (var i = 0; i < 3; i++) {
        clock = clock.add(const Duration(hours: 10));
        await state.refresh();
      }
      expect(state.forecast!.marineAvailable, isFalse);
      expect(state.forecast!.seaIncomplete, isTrue);
    });
  });

  test('an unexpected answer is reported, not swallowed', () async {
    final state = AppState(
      store: await memoryStore(),
      api: OpenMeteoApi(
        delay: (_) async {},
        client: MockClient((_) async => http.Response('{"hourly":{"time":["oops"]}}', 200)),
      ),
      notifier: FakeNotifier(),
      clock: () => now,
    );
    await state.start();
    await state.selectSpot(spot(id: null));
    expect(state.error, isNotNull);
    expect(state.loading, isFalse);
  });

  test('the map keeps shore points beside water and drops those far from it', () {
    const bounds = GridBounds(-32, -32.4, 115.4, 115.8);
    Grid at(double shift) => parseGrid(
      MapLayer.swell,
      bounds,
      jsonEncode([
        for (final p in gridPoints(bounds, columns: 2, rows: 2))
          {
            'latitude': p.lat + shift,
            'longitude': p.lon,
            'elevation': 25,
            'hourly': {
              'time': [3600],
              'swell_wave_height': [2],
              'swell_wave_direction': [200],
            },
          },
      ]),
      columns: 2,
      rows: 2,
    );
    expect(at(0.05).sample(0, 0.5, 0.5), 2);
    expect(at(0.5).sample(0, 0.5, 0.5), isNull);
  });
}
