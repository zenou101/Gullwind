import 'package:fishmate/data/api.dart';
import 'package:fishmate/data/species.dart';
import 'package:fishmate/engine/astro.dart';
import 'package:fishmate/engine/profiles.dart';
import 'package:fishmate/engine/scoring.dart';
import 'package:fishmate/engine/windows.dart';
import 'package:fishmate/models/models.dart';
import 'package:fishmate/services/assessment.dart';
import 'package:fishmate/services/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'support.dart';

// 28 December 2026 00:00 in Perth.
final start = DateTime.utc(2026, 12, 27, 16);
final now = DateTime.utc(2026, 12, 27, 18); // 2 AM local

Forecast parse(RawForecast r) => parseForecast(r, now, lat, lon);

Assessment run(RawForecast r, {FishingMethod method = FishingMethod.jetty, DateTime? at, Settings? settings}) => assess(
  spot: spot(method: method),
  forecast: parse(r),
  now: at ?? now,
  settings: settings ?? Settings(),
);

ScoringEngine engine(FishingMethod m, [String species = 'general']) =>
    ScoringEngine(method: m, species: speciesById(species), latitude: lat, longitude: lon);

void main() {
  setUpAll(tzdata.initializeTimeZones);

  group('rating bands', () {
    test('match the specification at every boundary', () {
      expect(Rating.of(100), Rating.excellent);
      expect(Rating.of(85), Rating.excellent);
      expect(Rating.of(84), Rating.good);
      expect(Rating.of(70), Rating.good);
      expect(Rating.of(69), Rating.fair);
      expect(Rating.of(50), Rating.fair);
      expect(Rating.of(49), Rating.poor);
      expect(Rating.of(30), Rating.poor);
      expect(Rating.of(29), Rating.veryPoor);
      expect(Rating.of(null), Rating.insufficient);
    });
  });

  group('score', () {
    test('is the weighted mean of the applicable factors', () {
      final h = engine(FishingMethod.jetty).scoreAll(parse(raw(start)).hours)[10];
      var sum = 0.0, weight = 0.0;
      for (final f in h.factors) {
        expect(f.score, inInclusiveRange(0, 100));
        sum += f.score * f.weight;
        weight += f.weight;
      }
      expect(h.score, (sum / weight).round());
    });

    test('is deterministic', () {
      final hours = parse(raw(start)).hours;
      expect(
        engine(FishingMethod.beach).scoreAll(hours).map((h) => h.score),
        engine(FishingMethod.beach).scoreAll(hours).map((h) => h.score),
      );
    });

    test('falls when the wind rises', () {
      final calm = engine(FishingMethod.boat).scoreAll(parse(raw(start)).hours)[10].score!;
      final windy = engine(FishingMethod.boat)
          .scoreAll(parse(raw(start, weather: {'wind_speed_10m': (_) => 32, 'wind_gusts_10m': (_) => 45})).hours)[10]
          .score!;
      expect(windy, lessThan(calm - 20));
    });

    test('profiles differ: waves matter offshore and not inland', () {
      final hours = parse(raw(start, marine: {'wave_height': (_) => 2.4})).hours;
      final offshore = engine(FishingMethod.offshore).scoreAll(hours)[10];
      final lake = engine(FishingMethod.lake).scoreAll(hours)[10];
      expect(offshore.factors.map((f) => f.id), contains(Factor.waves));
      expect(lake.factors.map((f) => f.id), isNot(contains(Factor.waves)));
      expect(lake.score, greaterThan(offshore.score!));
      expect(methodProfiles.keys.toSet(), FishingMethod.values.toSet());
    });
  });

  group('missing data', () {
    test('without sea data the score rests on weather and says so', () {
      final f = parse(raw(start, withMarine: false));
      expect(f.marineAvailable, isFalse);
      final h = engine(FishingMethod.beach).scoreAll(f.hours)[10];
      expect(h.score, isNotNull);
      expect(h.weatherOnly, isTrue);
      expect(h.missingEssential, containsAll([Factor.waves, Factor.tide]));
      expect(h.hazards.map((z) => z.message).join(), contains('No wave forecast'));
    });

    test('unknown waves are never good enough for open water or rocks', () {
      final hours = parse(raw(start, withMarine: false)).hours;
      for (final m in [FishingMethod.rock, FishingMethod.boat, FishingMethod.offshore, FishingMethod.kayak]) {
        expect(engine(m).scoreAll(hours).every((h) => h.score! < 70 && !h.recommendable), isTrue, reason: m.name);
      }
    });

    test('inland methods still score without marine data', () {
      final h = engine(FishingMethod.freshwater).scoreAll(parse(raw(start, withMarine: false)).hours)[10];
      expect(h.score, isNotNull);
    });

    test('river reports the missing tide rather than hiding it', () {
      final h = engine(FishingMethod.river).scoreAll(parse(raw(start, withMarine: false)).hours)[10];
      expect(h.missingOptional, contains(Factor.tide));
      expect(h.score, isNotNull);
    });

    test('nulls stay null', () {
      final f = parse(raw(start, weather: {'wind_speed_10m': (_) => null}));
      expect(f.hours[5].windSpeed, isNull);
      expect(engine(FishingMethod.lake).scoreAll(f.hours)[5].score, isNull);
    });

    test('a variable absent from the response is treated as missing', () {
      final f = parseForecast(
        const RawForecast('{"timezone":"Australia/Perth","hourly":{"time":[0,3600]}}', null),
        now,
        lat,
        lon,
      );
      expect(f.hours.first.airTemp, isNull);
    });

    test('a marine grid cell far from the spot is ignored', () {
      final far = raw(start);
      final moved = RawForecast(far.weather, raw(start, latitude: -33.5).marine);
      expect(parse(moved).marineAvailable, isFalse);
    });

    test('unreadable responses raise a clear error', () {
      expect(() => parseForecast(const RawForecast('<html>', null), now, lat, lon), throwsA(isA<ApiException>()));
      expect(() => parseForecast(const RawForecast('{}', null), now, lat, lon), throwsA(isA<ApiException>()));
    });

    test('preceding-hour rain and gusts are attributed to the right hour', () {
      final f = parse(
        raw(start, weather: {'precipitation': (i) => i == 11 ? 4 : 0, 'wind_gusts_10m': (i) => i == 11 ? 50 : 10}),
      );
      expect(f.hours[10].precipitation, 4);
      expect(f.hours[11].precipitation, 0);
      expect(f.hours[10].windGusts, 50);
    });
  });

  group('windows', () {
    test('never start in the past and last two to four hours', () {
      final at = DateTime.utc(2026, 12, 28, 0, 30); // 8:30 AM local
      final a = run(raw(start), at: at);
      for (final d in a.days) {
        for (final w in d.windows) {
          expect(w.start.isBefore(at), isFalse);
          expect(w.end.difference(w.start).inHours, inInclusiveRange(2, 4));
        }
      }
      expect(a.days, hasLength(7));
      expect(a.nextBest, isNotNull);
    });

    test('stay in daylight unless night fishing is chosen', () {
      for (final d in run(raw(start)).days) {
        for (final w in d.windows) {
          expect(w.hours.every((h) => h.daylight), isTrue);
        }
      }
    });

    test('prefer the calm part of a windy day', () {
      // Calm only 7 AM to 10 AM local on the first day.
      final a = run(
        raw(
          start,
          weather: {
            'wind_speed_10m': (i) => i >= 7 && i < 10 ? 6 : 34,
            'wind_gusts_10m': (i) => i >= 7 && i <= 10 ? 10 : 50,
          },
        ),
      );
      final best = a.days.first.best!;
      expect(tz.TZDateTime.from(best.start, a.location).hour, 7);
      expect(best.hours, hasLength(3));
    });

    test('say so when nothing is favourable', () {
      final a = run(raw(start, weather: {'wind_speed_10m': (_) => 44, 'wind_gusts_10m': (_) => 58}));
      expect(a.days.every((d) => d.windows.isEmpty), isTrue);
      expect(a.nextBest, isNull);
      expect(a.days.first.score, lessThan(70));
      expect(a.days.first.drawbacks.join(' '), contains('winds'));
      expect(spokenForecast(a), contains('no favourable fishing times'));
    });

    test('a thunderstorm overrides an otherwise excellent day', () {
      final clear = run(raw(start));
      expect(clear.days.first.best, isNotNull);
      final storm = run(raw(start, weather: {'weather_code': (_) => 95}));
      expect(storm.days.first.windows, isEmpty);
      expect(storm.days.first.worstHazard, HazardLevel.hazardous);
    });

    test('open water without waves yields no recommendation', () {
      final a = run(raw(start, withMarine: false), method: FishingMethod.offshore);
      expect(a.nextBest, isNull);
      expect(a.days[1].drawbacks.first, contains('sea data is missing'));
    });

    test('an expired forecast recommends nothing', () {
      final a = run(raw(start), at: now.add(const Duration(hours: 25)));
      expect(a.expired, isTrue);
      expect(a.nextBest, isNull);
      expect(spokenForecast(a), contains('too old'));
    });
  });

  group('timezones and daylight saving', () {
    void checkDay(String zone, DateTime utcStart, DateTime at, int expectedHours) {
      final location = tz.getLocation(zone);
      final f = parseForecast(raw(utcStart, timezone: zone), at, lat, lon);
      final days = planDays(scores: engine(FishingMethod.lake).scoreAll(f.hours), location: location, now: at);
      expect(days[1].hours, hasLength(expectedHours), reason: zone);
    }

    test('the day daylight saving ends in Sydney has 25 hours', () {
      // 3 April 2027 00:00 AEDT; clocks go back on 4 April.
      checkDay('Australia/Sydney', DateTime.utc(2027, 4, 2, 13), DateTime.utc(2027, 4, 2, 13), 25);
    });

    test('the day it starts has 23 hours', () {
      checkDay('Australia/Sydney', DateTime.utc(2027, 10, 1, 14), DateTime.utc(2027, 10, 1, 14), 23);
    });

    test('Lord Howe shifts by half an hour without breaking', () {
      final f = parseForecast(raw(DateTime.utc(2027, 4, 2, 13), timezone: 'Australia/Lord_Howe'), now, lat, lon);
      final days = planDays(
        scores: engine(FishingMethod.lake).scoreAll(f.hours),
        location: tz.getLocation('Australia/Lord_Howe'),
        now: DateTime.utc(2027, 4, 2, 13),
      );
      expect(days[1].hours.length, inInclusiveRange(24, 25));
    });

    test('Perth has no daylight saving', () {
      checkDay('Australia/Perth', DateTime.utc(2027, 4, 2, 16), DateTime.utc(2027, 4, 2, 16), 24);
    });

    test('an unknown zone falls back instead of crashing', () {
      expect(locationFor('Nowhere/Else').name, 'Australia/Sydney');
    });
  });

  group('astronomy', () {
    test('Perth midsummer sunrise and sunset are about right', () {
      // Published almanac values for late December are about 5:12 AM and 7:23 PM AWST.
      final midnight = DateTime.utc(2026, 12, 27, 16);
      final s = sunTimes(midnight, -31.95, 115.86);
      final rise = s.rise!.add(const Duration(hours: 8)), set = s.set!.add(const Duration(hours: 8));
      expect(rise.hour * 60 + rise.minute, closeTo(5 * 60 + 12, 6));
      expect(set.hour * 60 + set.minute, closeTo(19 * 60 + 24, 6));
    });

    test('moon phase matches known new and full moons', () {
      // New moon 6 January 2000 18:14 UTC; full moon 21 January 2000 04:41 UTC.
      expect(moonInfo(DateTime.utc(2000, 1, 6, 18, 14)).illumination, lessThan(0.02));
      expect(moonInfo(DateTime.utc(2000, 1, 6, 18, 14)).name, 'New moon');
      expect(moonInfo(DateTime.utc(2000, 1, 21, 4, 41)).illumination, greaterThan(0.98));
      expect(moonInfo(DateTime.utc(2000, 1, 21, 4, 41)).name, 'Full moon');
    });

    test('solunar periods exist but are not a scoring factor', () {
      expect(solunarPeriods(DateTime.utc(2026, 12, 27, 16), lat, lon), isNotEmpty);
      expect(Factor.labels.keys, isNot(contains('solunar')));
    });
  });

  test('species preferences are only configured where a source is recorded', () {
    for (final s in speciesList.where((s) => !s.verified)) {
      expect([s.habitat, s.distribution, s.seasonNote, s.waterTempMin], everyElement(isNull), reason: s.name);
      expect(s.methods, isEmpty);
    }
  });
}
