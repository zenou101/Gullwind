import 'dart:convert';

import 'package:fishmate/data/api.dart';
import 'package:fishmate/data/db.dart';
import 'package:fishmate/data/grid.dart';
import 'package:fishmate/data/observed.dart';
import 'package:fishmate/data/shore.dart';
import 'package:fishmate/data/wind.dart';
import 'package:fishmate/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

ModelWind model(double? speed, {double weight = 0.25, double? direction = 270, double? gust}) =>
    (weight: weight, speed: speed, direction: direction, gust: gust);

void main() {
  final start = DateTime.utc(2026, 12, 28);

  test('blend weights models, corrects low speeds and gives a range', () {
    final w = blendWind([model(20, weight: 0.75), model(10)], daysAhead: 1)!;
    expect(w.speed, closeTo(17.5 * 1.188 + 1.71, 0.001));
    expect(w.low, lessThan(w.speed));
    expect(w.high, greaterThan(w.speed));
    expect(blendWind([model(17.5)], daysAhead: 1, correct: false)!.speed, 17.5);
  });

  test('missing models are left out, and none means no forecast', () {
    expect(blendWind([model(null), model(20)], daysAhead: 1, correct: false)!.speed, 20);
    expect(blendWind([model(20)], daysAhead: 1)!.agreement, isNull);
    expect(blendWind([model(null)], daysAhead: 1), isNull);
  });

  test('directions either side of north average to north', () {
    final d = blendWind([model(20, direction: 350), model(20, direction: 10)], daysAhead: 1)!.direction!;
    expect(d > 180 ? 360 - d : d, closeTo(0, 0.001));
  });

  test('disagreement widens the range and says so', () {
    final same = blendWind([model(20), model(20)], daysAhead: 1)!;
    final apart = blendWind([model(8), model(32)], daysAhead: 1)!;
    expect(same.agreement, Agreement.close);
    expect(apart.agreement, Agreement.poor);
    expect(apart.high - apart.low, greaterThan(same.high - same.low));
    expect(same.gust, isNull);
    expect(blendWind([model(20, gust: 10)], daysAhead: 1, correct: false)!.gust, 26);
  });

  test('the forecast uses the blend, and the main forecast when it is missing', () {
    final base = raw(start);
    final hours = (jsonDecode(base.weather) as Map)['hourly'] as Map;
    final n = (hours['time'] as List).length;
    final wind = jsonEncode({
      'hourly': {
        'time': hours['time'],
        for (final m in windModels.keys) ...{
          'wind_speed_10m_$m': List.filled(n, 30),
          'wind_direction_10m_$m': List.filled(n, 180),
          'wind_gusts_10m_$m': List.filled(n, 60),
        },
      },
    });
    final blended = parseForecast(RawForecast(base.weather, base.marine, wind), start, lat, lon).hours[24];
    expect(blended.windSpeed, closeTo(30 * 1.188 + 1.71, 0.001));
    expect(blended.windGusts, 60);
    expect(blended.windAgreement, Agreement.close);
    final plain = parseForecast(RawForecast(base.weather, base.marine), start, lat, lon).hours[24];
    expect(plain.windSpeed, closeTo(8 * 1.188 + 1.71, 0.001));
    expect(plain.windAgreement, isNull);
    expect(parseForecast(RawForecast(base.weather, null, '<html>'), start, lat, lon).hours[24].windSpeed, isNotNull);
  });

  group('at the coast', () {
    HourData hour({double from = 270, String? shore, bool sea = true}) {
      final r = raw(
        start,
        weather: {'wind_speed_10m': (_) => 10, 'wind_direction_10m': (_) => from, 'wind_gusts_10m': (_) => 20},
        windAtSea: (_) => 40,
        shore: shore,
      );
      return parseForecast(
        sea ? r : RawForecast(r.weather, r.marine, r.wind, null, r.shore),
        start,
        lat,
        lon,
      ).hours[24];
    }

    test('wind off the water is the wind at sea, wind off the land is not', () {
      expect(hour().windSpeed, closeTo(40, 0.01));
      expect(hour(from: 90).windSpeed, closeTo(10, 0.01));
      expect(hour(from: 180).windSpeed, inExclusiveRange(12, 38));
      expect(hour(from: 90).windOpenWater, closeTo(40, 0.01));
    });

    test('it knows which way the wind meets the shore', () {
      expect(hour().windSide, WindSide.onshore);
      expect(hour(from: 90).windSide, WindSide.offshore);
      expect(hour(from: 0).windSide, WindSide.across);
      expect(hour(shore: coast((_, _) => true)).windSide, isNull, reason: 'water all around');
    });

    test('gusts are at least 40% above the wind', () => expect(hour().windGusts, closeTo(56, 0.01)));

    test('inland spots ignore the sea', () {
      final h = hour(shore: coast((_, _) => false));
      expect(h.windSpeed, closeTo(10 * 1.188 + 1.71, 0.01));
      expect(h.windOpenWater, isNull);
    });

    test('without the wind at sea the land forecast is used, never zero', () {
      expect(hour(sea: false).windSpeed, closeTo(10 * 1.188 + 1.71, 0.01));
      expect(hour(sea: false).windOpenWater, isNull);
    });

    test('an unreadable coast is unknown, not dry land', () {
      expect(Shore.parse('{"elevation":[0,1]}'), isNull);
      expect(Shore.parse('<html>'), isNull);
      expect(Shore.parse(null), isNull);
    });

    test('anyone afloat gets the wind on the water', () {
      final h = hour(from: 90);
      expect(h.afloat.windSpeed, closeTo(40, 0.01));
      expect(h.afloat.windHigh! - h.windHigh!, closeTo(30, 0.01));
      expect(h.afloat.waveHeight, h.waveHeight);
      expect(h.afloat.time, h.time);
    });
  });

  test('the map corrects land but not open sea', () {
    Grid at(num elevation) => parseGrid(
      MapLayer.wind,
      const GridBounds(-31, -33, 114, 116),
      jsonEncode([
        for (var p = 0; p < 4; p++)
          {
            'elevation': elevation,
            'hourly': {
              'time': [3600],
              for (final m in windModels.keys) ...{
                'wind_speed_10m_$m': [20],
                'wind_direction_10m_$m': [270],
              },
            },
          },
      ]),
      columns: 2,
      rows: 2,
    );
    expect(at(0).sample(0, 0.5, 0.5), closeTo(20, 0.001));
    expect(at(12).sample(0, 0.5, 0.5), closeTo(20 * 1.188 + 1.71, 0.001));
    expect(at(0).flow(0, 0.5, 0.5)!.east, closeTo(20, 0.001));
  });

  group('measured wind', () {
    Map<String, Object?> metar(String name, double y, double x, {int minutes = 10, Object? wdir = 220}) => {
      'name': name,
      'lat': y,
      'lon': x,
      'wspd': 19,
      'wdir': wdir,
      'obsTime': start.subtract(Duration(minutes: minutes)).millisecondsSinceEpoch ~/ 1000,
    };

    test('picks the nearest recent airport', () {
      final o = parseObserved(
        jsonEncode([metar('Far', -31.6, 116), metar('Perth/Jandakot Arpt, WA, AU', -32.1, 115.88)]),
        lat,
        lon,
        start,
      )!;
      expect(o.station, 'Perth/Jandakot Airport');
      expect(o.speed, closeTo(35.2, 0.1));
      expect(o.direction, 220);
    });

    test('ignores old, distant and unreadable readings', () {
      expect(parseObserved(jsonEncode([metar('Old', -32.1, 115.88, minutes: 200)]), lat, lon, start), isNull);
      expect(parseObserved(jsonEncode([metar('Far', -35, 118)]), lat, lon, start), isNull);
      expect(parseObserved('', lat, lon, start), isNull);
      expect(parseObserved('<html>', lat, lon, start), isNull);
      expect(parseObserved(jsonEncode([metar('A', -32.1, 115.88, wdir: 'VRB')]), lat, lon, start)!.direction, isNull);
    });
  });

  test('an existing install keeps its spots when storage is upgraded', () async {
    sqfliteFfiInit();
    final path = '${await databaseFactoryFfiNoIsolate.getDatabasesPath()}/upgrade_test.db';
    await databaseFactoryFfiNoIsolate.deleteDatabase(path);
    final old = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, v) async {
          await createSchema(db, v);
          for (final c in ['wind', 'wind_sea', 'shore']) {
            await db.execute('ALTER TABLE forecasts DROP COLUMN $c');
          }
        },
      ),
    );
    await Store(old).saveSpot(spot(id: null));
    await old.close();
    final db = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(version: dbVersion, onCreate: createSchema, onUpgrade: upgradeSchema),
    );
    final store = Store(db);
    expect((await store.spots()).single.name, 'Favourite Jetty');
    await store.cacheForecast('k', const RawForecast('{}', null, 'w', 's', 'c'), start);
    final kept = (await store.cachedForecast('k'))!.raw;
    expect([kept.wind, kept.windSea, kept.shore], ['w', 's', 'c']);
    await db.close();
    await databaseFactoryFfiNoIsolate.deleteDatabase(path);
  });
}
