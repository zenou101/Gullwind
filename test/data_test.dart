import 'dart:async';
import 'dart:convert';

import 'package:fishmate/data/api.dart';
import 'package:fishmate/data/db.dart';
import 'package:fishmate/data/update.dart';
import 'package:fishmate/engine/personal.dart';
import 'package:fishmate/engine/scoring.dart';
import 'package:fishmate/models/models.dart';
import 'package:fishmate/services/alerts.dart';
import 'package:fishmate/services/app_state.dart';
import 'package:fishmate/services/assessment.dart';
import 'package:fishmate/services/export.dart';
import 'package:fishmate/services/notifications.dart';
import 'package:fishmate/services/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

import 'support.dart';

final start = DateTime.utc(2026, 12, 27, 16);
final now = DateTime.utc(2026, 12, 27, 18);

class FakeNotifier extends Notifier {
  final shown = <Alert>[];
  bool allow = true;
  bool scheduled = false;
  @override
  Future<bool> requestPermission() async => allow;
  @override
  Future<void> show(Alert alert) async => shown.add(alert);
  @override
  Future<void> schedule(bool enabled) async => scheduled = enabled;
}

/// Serves synthetic forecasts, or fails when [offline].
class FakeServer {
  bool offline = false;
  int requests = 0;
  late final api = OpenMeteoApi(
    delay: (_) async {},
    client: MockClient((r) async {
      requests++;
      if (offline) throw http.ClientException('offline');
      final f = raw(start);
      return http.Response(r.url.host.startsWith('marine') ? f.marine! : f.weather, 200);
    }),
  );
}

Trip trip(int count, {int hourUtc = 21, int day = 1}) => Trip(
  spotName: 'Jetty',
  start: DateTime.utc(2026, 12, day, hourUtc),
  end: DateTime.utc(2026, 12, day, hourUtc + 1),
  method: FishingMethod.jetty,
  count: count,
);

LogStats statsOf(List<Trip> trips) => LogStats(trips, latitude: (_) => lat, longitude: (_) => lon);

void main() {
  setUpAll(tzdata.initializeTimeZones);

  group('network', () {
    test('retries server errors with backoff, then succeeds', () async {
      var calls = 0;
      final waits = <Duration>[];
      final api = OpenMeteoApi(
        delay: (d) async => waits.add(d),
        client: MockClient(
          (_) async => ++calls < 3 ? http.Response('', 503) : http.Response(jsonEncode({'results': []}), 200),
        ),
      );
      expect(await api.search('Perth'), isEmpty);
      expect(calls, 3);
      expect(waits, [const Duration(seconds: 2), const Duration(seconds: 4)]);
    });

    test('gives up on rate limiting with a plain message', () async {
      final api = OpenMeteoApi(delay: (_) async {}, client: MockClient((_) async => http.Response('', 429)));
      await expectLater(api.fetch(lat, lon), throwsA(predicate((e) => '$e'.contains('busy'))));
    });

    test('does not retry a rejected request', () async {
      final calls = <Uri>[];
      final api = OpenMeteoApi(
        delay: (_) async {},
        client: MockClient((r) async {
          calls.add(r.url);
          return http.Response('', 400);
        }),
      );
      await expectLater(api.fetch(lat, lon), throwsA(isA<ApiException>()));
      expect(calls.toSet(), hasLength(calls.length));
    });

    test('keeps the weather when only the marine service fails', () async {
      final api = OpenMeteoApi(
        delay: (_) async {},
        client: MockClient(
          (r) async =>
              r.url.host.startsWith('marine') ? http.Response('', 500) : http.Response(raw(start).weather, 200),
        ),
      );
      final got = await api.fetch(lat, lon);
      expect(got.marine, isNull);
    });

    test('rounds coordinates before sending them', () async {
      final seen = <String>[];
      final api = OpenMeteoApi(
        delay: (_) async {},
        client: MockClient((r) async {
          seen.addAll(r.url.queryParameters['latitude']!.split(','));
          return http.Response(raw(start).weather, 200);
        }),
      );
      await api.fetch(-32.0567891, 115.7456789);
      expect(seen, contains('-32.057'));
      // The search for the nearest open water starts from the rounded spot too.
      expect(seen, everyElement(matches(r'^-\d+\.\d{1,3}$')));
      expect(seen, isNot(contains(startsWith('-32.0567'))));
    });
  });

  group('offline and persistence', () {
    test('cached forecast is shown with its real download time when offline', () async {
      final store = await memoryStore();
      final server = FakeServer();
      var clock = now;
      final state = AppState(store: store, api: server.api, notifier: FakeNotifier(), clock: () => clock);
      await state.start();
      await state.selectSpot(spot(id: null));
      expect(state.assessment, isNotNull);

      server.offline = true;
      clock = now.add(const Duration(hours: 8));
      final restarted = AppState(store: store, api: server.api, notifier: FakeNotifier(), clock: () => clock);
      await restarted.start();
      expect(restarted.spot!.name, 'Favourite Jetty');
      expect(restarted.forecast!.fetchedAt, now);
      expect(restarted.assessment!.stale, isTrue);
      expect(restarted.error, contains('internet'));
    });

    test('a stuck airport service never holds up the forecast', () async {
      final state = AppState(
        store: await memoryStore(),
        api: OpenMeteoApi(
          delay: (_) async {},
          client: MockClient((r) {
            if (r.url.host == 'aviationweather.gov') return Completer<http.Response>().future;
            final f = raw(start);
            return Future.value(http.Response(r.url.host.startsWith('marine') ? f.marine! : f.weather, 200));
          }),
        ),
        notifier: FakeNotifier(),
        clock: () => now,
      );
      await state.start();
      await state.selectSpot(spot(id: null)).timeout(const Duration(seconds: 5));
      expect(state.assessment, isNotNull);
      expect(state.loading, isFalse);
      expect(state.observed, isNull);
    });

    test('a recent cache avoids another request', () async {
      final store = await memoryStore();
      final server = FakeServer();
      final state = AppState(store: store, api: server.api, notifier: FakeNotifier(), clock: () => now);
      await state.start();
      await state.selectSpot(spot(id: null));
      final before = server.requests;
      await state.refreshIfOld();
      expect(server.requests, before);
    });

    test('settings and spots survive a restart, and delete-all removes them', () async {
      final store = await memoryStore();
      final state = AppState(store: store, api: FakeServer().api, notifier: FakeNotifier(), clock: () => now);
      await state.start();
      await state.selectSpot(spot(id: null, method: FishingMethod.rock));
      await state.set('windUnit', 'knots');
      expect(Settings(await store.settings()).windUnit, WindUnit.knots);
      expect((await store.spots()).single.method, FishingMethod.rock);
      await state.deleteEverything();
      expect(await store.spots(), isEmpty);
      expect(await store.settings(), isEmpty);
    });

    test('refused notification permission leaves alerts off', () async {
      final store = await memoryStore();
      final notifier = FakeNotifier()..allow = false;
      final state = AppState(store: store, api: FakeServer().api, notifier: notifier, clock: () => now);
      await state.start();
      expect(await state.setNotifications(true), isFalse);
      expect(state.settings.notifications, isFalse);
      expect(notifier.scheduled, isFalse);
    });
  });

  group('logbook', () {
    test('creates, edits and deletes, including a trip with no fish', () async {
      final store = await memoryStore();
      final id = await store.saveTrip(trip(0), lat, lon);
      expect((await store.trips()).single.trip.count, 0);
      final t = (await store.trips()).single.trip;
      await store.saveTrip(
        Trip(
          id: t.id,
          spotName: t.spotName,
          start: t.start,
          end: t.end,
          method: t.method,
          count: 3,
          notes: 'Good',
          photos: const ['a.jpg'],
          conditions: const {'wind': 8.0},
        ),
        lat,
        lon,
      );
      final edited = (await store.trips()).single.trip;
      expect(edited.count, 3);
      expect(edited.photos, ['a.jpg']);
      expect(edited.conditions!['wind'], 8.0);
      await store.deleteTrip(id);
      expect(await store.trips(), isEmpty);
    });

    test('attaches forecast conditions only when they were held', () async {
      final store = await memoryStore();
      final state = AppState(store: store, api: FakeServer().api, notifier: FakeNotifier(), clock: () => now);
      await state.start();
      await state.selectSpot(spot(id: null));
      final got = await state.conditionsFor(state.spot!, DateTime.utc(2026, 12, 27, 22), DateTime.utc(2026, 12, 28));
      expect(got!['wind'], 11.2); // 8 km/h in the model, corrected.
      expect(await state.conditionsFor(state.spot!, DateTime.utc(2025), DateTime.utc(2025, 1, 2)), isNull);
    });

    test('export escapes quotes and spreadsheet formulas', () {
      expect(csvCell('=1+1'), '"\'=1+1"');
      expect(csvCell('say "hi"'), '"say ""hi"""');
      expect(csvCell(-32.05), '"-32.05"');
      expect(tripsToCsv([TripRecord(trip(2), lat, lon)]).split('\r\n'), hasLength(2));
    });
  });

  group('personalisation', () {
    test('claims nothing from a couple of trips', () {
      final s = statsOf([trip(10), trip(12, day: 2)]);
      expect(s.enough, isFalse);
      for (final p in DayPart.values) {
        expect(s.adjustment(p), 0);
      }
    });

    test('moves a score by at most five points once there is history', () {
      // 21:00 UTC is just after sunrise in Fremantle; 04:00 UTC is midday.
      final s = statsOf([
        for (var i = 1; i <= 5; i++) trip(9, day: i),
        for (var i = 6; i <= 10; i++) trip(0, hourUtc: 4, day: i),
      ]);
      expect(s.enough, isTrue);
      expect(s.adjustment(DayPart.dawn), 5);
      expect(s.adjustment(DayPart.day), -5);
      expect(s.adjustment(DayPart.dusk), 0);
    });

    test('never removes a hazard', () {
      final s = statsOf([for (var i = 1; i <= 9; i++) trip(9, day: i), trip(0, hourUtc: 4, day: 10)]);
      final f = parseForecast(raw(start, weather: {'weather_code': (_) => 95}), now, lat, lon);
      final a = assess(spot: spot(), forecast: f, now: now, settings: Settings(), history: s);
      expect(a.days.every((d) => d.windows.isEmpty), isTrue);
    });
  });

  group('alerts', () {
    Assessment assessed({DateTime? at, Map<String, Object? Function(int)> weather = const {}}) => assess(
      spot: spot(),
      forecast: parseForecast(raw(start, weather: weather), now, lat, lon),
      now: at ?? now,
      settings: Settings(),
    );

    test('fires for excellent conditions within two days', () {
      final a = alertFor(assessed(), Settings({'threshold': '70'}));
      expect(a, isNotNull);
      expect(a!.body, contains('between'));
    });

    test('not from stale, hazardous or below-threshold forecasts', () {
      final easy = Settings({'threshold': '70'});
      expect(alertFor(assessed(at: now.add(const Duration(hours: 7))), easy), isNull);
      expect(alertFor(assessed(weather: {'weather_code': (_) => 96}), easy), isNull);
      expect(alertFor(assessed(), Settings({'threshold': '101'})), isNull);
    });

    test('quiet hours wrap past midnight', () {
      expect(inQuietHours(DateTime(2026, 1, 1, 23), 21, 7), isTrue);
      expect(inQuietHours(DateTime(2026, 1, 1, 6), 21, 7), isTrue);
      expect(inQuietHours(DateTime(2026, 1, 1, 7), 21, 7), isFalse);
      expect(inQuietHours(DateTime(2026, 1, 1, 13), 12, 14), isTrue);
      expect(inQuietHours(DateTime(2026, 1, 1, 3), 0, 0), isFalse);
    });

    test('the same alert is sent once, and nothing is sent offline', () async {
      final store = await memoryStore();
      await store.saveSpot(spot(id: null, notify: true));
      await store.setSetting('notifications', 'true');
      await store.setSetting('threshold', '70');
      await store.setSetting('quietStart', '0');
      await store.setSetting('quietEnd', '0');
      final server = FakeServer()..offline = true;
      final notifier = FakeNotifier();
      await checkSpots(store, server.api, notifier, now);
      expect(notifier.shown, isEmpty);
      server.offline = false;
      await checkSpots(store, server.api, notifier, now);
      await checkSpots(store, server.api, notifier, now);
      expect(notifier.shown, hasLength(1));
    });
  });

  group('updates', () {
    MockClient github(String asset, {String? url}) => MockClient(
      (_) async => http.Response(
        jsonEncode({
          'tag_name': 'v1.2.0',
          'body': 'Notes',
          'assets': [
            {
              'name': asset,
              'browser_download_url': url ?? 'https://github.com/$repository/releases/download/v1.2.0/$asset',
            },
          ],
        }),
        200,
      ),
    );

    test('compares versions numerically', () {
      expect(isNewer('1.0.10', '1.0.9'), isTrue);
      expect(isNewer('v1.1.0', '1.1.0'), isFalse);
      expect(isNewer('1.0.0', '1.0.1'), isFalse);
      expect(isNewer('2.0', '1.9.9'), isTrue);
    });

    test('accepts only the expected asset from the expected repository', () async {
      expect((await latestRelease(github('Gullwind-1.2.0.apk')))!.apkUrl, isNotNull);
      expect((await latestRelease(github('other.apk')))!.apkUrl, isNull);
      expect((await latestRelease(github('Gullwind-1.2.0.apk', url: 'https://example.com/x.apk')))!.apkUrl, isNull);
    });

    test('no release and server errors are distinguished', () async {
      expect(await latestRelease(MockClient((_) async => http.Response('', 404))), isNull);
      await expectLater(latestRelease(MockClient((_) async => http.Response('', 500))), throwsA(isA<ApiException>()));
    });
  });

  test('rating of a personalised hour follows its new score', () {
    expect(Rating.of(84 + maxAdjustment), Rating.excellent);
  });
}
