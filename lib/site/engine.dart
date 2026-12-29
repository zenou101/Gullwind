/// The app's own forecast and scoring, compiled for the website. The page asks
/// for a place and gets back everything it shows, already worked out.
library;

import 'dart:convert';
import 'dart:js_interop';

import 'package:timezone/data/latest_10y.dart' as tzdata;

import '../data/api.dart';
import '../data/extras.dart';
import '../data/species.dart';
import '../engine/astro.dart';
import '../engine/scoring.dart';
import '../engine/windows.dart';
import '../models/models.dart';
import '../services/assessment.dart';
import '../services/format.dart';
import '../services/settings.dart';

@JS('nagiEngine')
external set _engine(JSObject o);

extension type _Engine._(JSObject _) implements JSObject {
  external factory _Engine({
    JSFunction search,
    JSFunction fetch,
    JSFunction assess,
    JSFunction extra,
    JSFunction choices,
  });
}

final _api = OpenMeteoApi();

void main() {
  tzdata.initializeTimeZones();
  _engine = _Engine(
    search: ((JSString words) => _answer(() async {
      return [
        for (final p in await _api.search(words.toDart))
          {'name': p.name, 'region': p.region, 'lat': p.latitude, 'lon': p.longitude},
      ];
    })).toJS,
    fetch: ((JSNumber lat, JSNumber lon, JSString? shore) => _answer(() async {
      final r = await _api.fetch(lat.toDartDouble, lon.toDartDouble, shore: shore?.toDart);
      return [r.weather, r.marine, r.wind, r.windSea, r.shore];
    })).toJS,
    assess: ((JSString raw, JSString options) => jsonEncode(_assess(raw.toDart, options.toDart)).toJS).toJS,
    extra: ((JSString kind, JSNumber lat, JSNumber lon) => _answer(() async {
      final uri = switch (kind.toDart) {
        'models' => modelsUri,
        'levels' => levelsUri,
        _ => airUri,
      }(lat.toDartDouble, lon.toDartDouble);
      return (jsonDecode(await _api.get(uri)) as Map)['hourly'];
    })).toJS,
    choices: (() => jsonEncode({
      'methods': [
        for (final m in FishingMethod.values) {'id': m.name, 'label': m.label},
      ],
      'species': [
        for (final s in speciesList)
          {
            'id': s.id,
            'name': s.name,
            'habitat': s.habitat,
            'where': s.distribution,
            'season': s.seasonNote,
            'sources': [
              for (final x in s.sources) [x.title, x.url],
            ],
          },
      ],
      'models': [
        for (final m in WeatherModel.values) {'id': m.id, 'label': m.label, 'km': m.gridKm},
      ],
      'levels': [
        for (final (hpa, height) in airLevels) [hpa, height],
      ],
    }).toJS).toJS,
  );
}

/// JSON text, with failures in the app's own plain words.
JSPromise<JSString> _answer(Future<Object?> Function() work) => () async {
  Object? out;
  try {
    out = {'ok': await work()};
  } on ApiException catch (e) {
    out = {'error': e.message};
  } catch (_) {
    out = {'error': 'The forecast could not be read. Please try again.'};
  }
  return jsonEncode(out).toJS;
}().toJS;

Map<String, Object?> _assess(String raw, String options) {
  final r = (jsonDecode(raw) as List).cast<String?>(), o = jsonDecode(options) as Map<String, dynamic>;
  final lat = (o['lat'] as num).toDouble(), lon = (o['lon'] as num).toDouble();
  final fetchedAt = DateTime.fromMillisecondsSinceEpoch((o['fetchedAt'] as num).toInt(), isUtc: true);
  final now = DateTime.fromMillisecondsSinceEpoch((o['now'] as num).toInt(), isUtc: true);
  final night = o['night'] == true;
  final spot = Spot(
    name: '',
    latitude: lat,
    longitude: lon,
    method: FishingMethod.values.asNameMap()[o['method']] ?? FishingMethod.beach,
    speciesId: speciesById('${o['species']}').id,
    favourite: false,
    lastUsed: now,
  );
  final a = assess(
    spot: spot,
    forecast: parseForecast(RawForecast(r[0]!, r[1], r[2], r[3], r[4]), fetchedAt, lat, lon),
    now: now,
    settings: Settings({'nightFishing': '$night'}),
  );
  final f = a.forecast;

  /// The clock at the place, written as if it were UTC.
  int wall(DateTime t) {
    final l = local(t, a.location);
    return DateTime.utc(l.year, l.month, l.day, l.hour, l.minute).millisecondsSinceEpoch;
  }

  final scores = {
    for (final d in a.days)
      for (final h in d.hours) h.time: h,
    if (a.current != null) a.current!.time: a.current!,
  };
  double? tidy(double? v) => v == null ? null : (v * 100).round() / 100;
  Map<String, Object?> window(FishingWindow w) => {
    'start': w.start.millisecondsSinceEpoch,
    'end': w.end.millisecondsSinceEpoch,
    'from': wall(w.start),
    'to': wall(w.end),
    'score': w.score,
    'rating': w.rating.name,
    'when': briefRange(w.start, w.end, a.location),
    'reasons': w.reasons,
  };

  /// The pick of a day with nothing good in it, if it is at least fair.
  Map<String, Object?>? passable(DaySummary d) {
    FishingWindow? top;
    for (var i = 0; i + 3 <= d.hours.length; i++) {
      final run = d.hours.sublist(i, i + 3);
      bool wrong(HourScore h) =>
          (h.score ?? 0) < 55 || h.hazardLevel == HazardLevel.hazardous || !(night || h.daylight);
      if (run.any(wrong)) continue;
      if (run.last.time.difference(run.first.time) != const Duration(hours: 2)) continue;
      final w = FishingWindow(run);
      if (top == null || w.rank > top.rank) top = w;
    }
    return top == null ? null : window(top);
  }

  Map<String, Object?> why(HourScore h) => {
    'time': h.time.millisecondsSinceEpoch,
    'held': heldBack(h),
    'confidence': h.confidence.label,
    'doubts': h.doubts,
    'parts': [
      for (final j in judgements(h))
        {'title': j.title, 'score': j.score, 'word': j.verdict, 'reason': j.why, 'hazard': j.hazard?.index ?? 0},
    ],
  };
  final best = a.nextBest;
  final example = best?.window.middle ?? a.days.first.example ?? a.days.elementAtOrNull(1)?.example;
  final midnight = DateTime.utc(a.today.year, a.today.month, a.today.day).subtract(a.today.timeZoneOffset);
  return {
    'fetchedAt': fetchedAt.millisecondsSinceEpoch,
    'zone': f.timezone,
    'today': wall(now),
    'stale': a.stale,
    'expired': a.expired,
    'marine': f.marineAvailable,
    'sheltered': f.sheltered,
    'waveKm': f.waveDistanceKm?.round(),
    'coastal': f.coastal,
    'method': spot.method.label,
    'hours': [
      for (final h in f.hours)
        if (h.time.isAfter(now.subtract(const Duration(hours: 1))))
          {
            't': h.time.millisecondsSinceEpoch,
            'l': wall(h.time),
            'score': scores[h.time]?.score,
            'rating': scores[h.time]?.rating.name,
            'day': scores[h.time]?.daylight ?? sunAltitude(h.time, lat, lon) > -6,
            'hazards': [for (final x in distinctWarnings(scores[h.time]?.hazards ?? const [])) x],
            'wind': tidy(h.windSpeed),
            'gust': tidy(h.windGusts),
            'dir': tidy(h.windDirection),
            'low': tidy(h.windLow),
            'high': tidy(h.windHigh),
            'open': tidy(h.windOpenWater),
            'agree': h.windAgreement?.name,
            'temp': tidy(h.airTemp),
            'feels': tidy(h.apparentTemp),
            'rain': tidy(h.precipitation),
            'chance': tidy(h.rainProbability),
            'cloud': tidy(h.cloudCover),
            'press': tidy(h.pressure),
            'code': h.weatherCode,
            'wave': tidy(h.waveHeight),
            'waveDir': tidy(h.waveDirection),
            'swell': tidy(h.swellHeight),
            'swellDir': tidy(h.swellDirection),
            'swellGap': tidy(h.swellPeriod),
            'sea': tidy(h.seaTemp),
            'tide': tidy(h.seaLevel),
          },
    ],
    'days': [
      for (final d in a.days)
        if (d.hours.isNotEmpty)
          {
            'date': DateTime.utc(d.date.year, d.date.month, d.date.day).millisecondsSinceEpoch,
            'name': dayName(d.date, a.today),
            'score': d.score,
            'rating': d.rating.name,
            'best': d.best == null ? null : window(d.best!),
            'fair': d.best == null && !a.expired ? passable(d) : null,
            'example': d.example?.time.millisecondsSinceEpoch,
            'drawbacks': d.best == null ? d.drawbacks : const <String>[],
          },
    ],
    'best': best == null ? null : {...window(best.window), 'day': dayName(best.day.date, a.today)},
    'cautions': [
      for (final x in distinctWarnings([for (final d in a.days.take(2)) ...d.hazards])) x,
    ],
    'hazardous': a.days.take(2).any((d) => d.worstHazard == HazardLevel.hazardous),
    'why': example == null ? null : why(example),
    'sun': [
      for (var i = 0; i < 7; i++)
        switch (sunTimes(midnight.add(Duration(days: i)), lat, lon)) {
          final s => {'rise': s.rise == null ? null : wall(s.rise!), 'set': s.set == null ? null : wall(s.set!)},
        },
    ],
    'moon': {'name': moonInfo(now).name, 'lit': (moonInfo(now).illumination * 100).round()},
  };
}
