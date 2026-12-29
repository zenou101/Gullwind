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
    HourScore at(FishingMethod m, RawForecast r, [int hour = 10]) {
      final f = parse(r).forMethod(m);
      return engine(m).scoreAll(f.hours, forecast: f, now: now)[hour];
    }

    test('mixes its parts but never beats the practicality or its ceiling', () {
      for (final wind in [5, 15, 22, 28, 33, 38, 45, 60]) {
        for (final wave in [0.4, 1.2, 2.2, 3.4]) {
          for (final m in FishingMethod.values) {
            final h = at(
              m,
              raw(
                start,
                weather: {'wind_speed_10m': (_) => wind, 'wind_gusts_10m': (_) => wind * 1.5},
                marine: {'wave_height': (_) => wave},
              ),
              19, // Sunset, when fish activity is at its best.
            );
            final p = h.parts;
            for (final v in p.values) {
              expect(v, inInclusiveRange(0, 100));
            }
            final mix = 0.35 * p[Part.fish]! + 0.25 * p[Part.conditions]! + 0.4 * p[Part.practical]!;
            expect(h.score, [mix.round(), h.ceiling].reduce((a, b) => a < b ? a : b));
            expect(h.score, lessThanOrEqualTo(p[Part.practical]!));
            if (h.hazardLevel == HazardLevel.hazardous) expect(h.score, lessThanOrEqualTo(hazardCeiling));
            if (h.hazardLevel == HazardLevel.caution) expect(h.recommendable, isFalse);
          }
        }
      }
    });

    test('a perfect sunset for fish does not outvote a strong sea breeze', () {
      // The evening that exposed the old averaging: fresh wind off the water.
      final h = at(
        FishingMethod.beach,
        raw(
          start,
          weather: {'wind_speed_10m': (_) => 16, 'wind_direction_10m': (_) => 225, 'wind_gusts_10m': (_) => 40},
          windAtSea: (_) => 38,
        ),
        19,
      );
      expect(h.parts[Part.fish], greaterThan(65));
      expect(h.score, lessThan(50));
      expect(h.hazards, isNotEmpty);
      expect(h.recommendable, isFalse);
      expect(heldBack(h), isNotNull);
    });

    test('the same evening differs by method', () {
      final r = raw(
        start,
        weather: {'wind_speed_10m': (_) => 14, 'wind_direction_10m': (_) => 90, 'wind_gusts_10m': (_) => 22},
        windAtSea: (_) => 38,
      );
      final jetty = at(FishingMethod.jetty, r), boat = at(FishingMethod.boat, r), kayak = at(FishingMethod.kayak, r);
      expect(jetty.score, greaterThanOrEqualTo(70), reason: 'sheltered by the land');
      expect(boat.hazardLevel, HazardLevel.hazardous, reason: 'windy where a boat goes');
      expect(kayak.hazards.map((z) => z.message).join(), contains('carry a kayak out'));
    });

    test('wind onto the shore is harder to fish than wind behind you', () {
      double practical(double from) => at(
        FishingMethod.beach,
        raw(
          start,
          weather: {'wind_speed_10m': (_) => 25, 'wind_direction_10m': (_) => from, 'wind_gusts_10m': (_) => 30},
        ),
      ).factors.firstWhere((f) => f.id == Factor.wind && f.part == Part.practical).score;
      expect(practical(90), greaterThan(practical(0)));
      expect(practical(0), greaterThan(practical(270)));
    });

    test('either wave forecast is enough for a caution, and long swell for beaches', () {
      HourData h({double? second, double? peak}) =>
          HourData(time: start, windSpeed: 8, waveHeight: 1.4, waveHeightSecond: second, wavePeakPeriod: peak);
      List<String> warned(HourData d) => [
        for (final z in assessHazards(d, methodProfiles[FishingMethod.beach]!, method: FishingMethod.beach)) z.message,
      ];
      expect(warned(h()), isEmpty);
      expect(warned(h(second: 2.1)).single, contains('Large waves'));
      expect(warned(h(peak: 14)).single, contains('Long-period'));
    });

    test('sheltered water is not judged on open-sea waves, except afloat', () {
      final r = raw(start, marine: {'wave_height': (_) => 3.2}, shore: coast((b, km) => b > 180 && (km < 1 || km > 4)));
      // The wave cell sits well out, with land between.
      final moved = RawForecast(
        r.weather,
        raw(start, marine: {'wave_height': (_) => 3.2}, longitude: lon - 0.1).marine,
        r.wind,
        r.windSea,
        r.shore,
      );
      expect(parse(moved).sheltered, isTrue);
      expect(at(FishingMethod.jetty, moved).hazardLevel, HazardLevel.none);
      expect(at(FishingMethod.jetty, moved).doubts.join(), contains('sheltered water'));
      expect(at(FishingMethod.boat, moved).hazardLevel, HazardLevel.hazardous);
    });

    test('confidence falls with distance, disagreement and missing data', () {
      final good = at(FishingMethod.beach, raw(start));
      expect(good.confidence, Confidence.high);
      expect(good.doubts, isEmpty);
      final f = parse(raw(start));
      final hours = engine(FishingMethod.beach).scoreAll(f.hours, forecast: f, now: now);
      expect(hours[24 * 6 + 10].confidence, isNot(Confidence.high));
      final bare = parse(RawForecast(raw(start).weather, null));
      final h = engine(FishingMethod.beach).scoreAll(bare.hours, forecast: bare, now: now)[10];
      expect(h.confidence, Confidence.low);
      expect(h.recommendable, isFalse);
      expect(h.doubts.length, greaterThan(1));
    });

    test('every assessment is explained', () {
      for (final m in FishingMethod.values) {
        final j = judgements(at(m, raw(start)));
        expect(j, hasLength(5));
        for (final x in j) {
          expect(x.why, isNotEmpty, reason: '${m.name} ${x.title}');
        }
        expect(j.map((x) => x.why).join().toLowerCase(), isNot(contains('safe')));
      }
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

  test('a firmer warning replaces the weaker one of its kind', () {
    final h = assessHazards(
      parse(
        raw(
          start,
          weather: {'wind_speed_10m': (_) => 55, 'wind_gusts_10m': (_) => 80},
          marine: {'wave_height': (_) => 4.0},
        ),
      ).hours[12],
      methodProfiles[FishingMethod.beach]!,
    );
    final all = distinctWarnings(h);
    expect(all.where((m) => m.contains('ind')), hasLength(1));
    expect(all.where((m) => m.contains('waves')), hasLength(1));
    expect(all, everyElement(startsWith('Dangerous')));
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
