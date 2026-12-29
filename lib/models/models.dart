/// Core value types shared by the data, engine and UI layers.
library;

import 'dart:math' as math;

import '../data/shore.dart' show WindSide;
import '../data/wind.dart' show Agreement;

enum FishingMethod {
  beach('Beach fishing'),
  jetty('Jetty fishing'),
  river('River fishing'),
  estuary('Estuary fishing'),
  rock('Rock fishing'),
  lake('Lake fishing'),
  freshwater('Freshwater fishing'),
  boat('Boat fishing'),
  offshore('Offshore fishing'),
  kayak('Kayak fishing');

  const FishingMethod(this.label);
  final String label;

  /// Out on the water, where the wind is stronger than on the shore.
  bool get afloat => this == boat || this == offshore || this == kayak;

  static FishingMethod parse(String? name) => values.firstWhere((m) => m.name == name, orElse: () => jetty);
}

class Spot {
  const Spot({
    this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.region = '',
    this.timezone,
    this.method = FishingMethod.jetty,
    this.speciesId = 'general',
    this.favourite = true,
    this.notify = false,
    required this.lastUsed,
  });

  final int? id;
  final String name;
  final double latitude;
  final double longitude;
  final String region;

  /// IANA name such as `Australia/Perth`. Null until the first forecast.
  final String? timezone;
  final FishingMethod method;
  final String speciesId;
  final bool favourite;
  final bool notify;
  final DateTime lastUsed;

  Spot copyWith({
    int? id,
    String? name,
    double? latitude,
    double? longitude,
    String? region,
    String? timezone,
    FishingMethod? method,
    String? speciesId,
    bool? favourite,
    bool? notify,
    DateTime? lastUsed,
  }) => Spot(
    id: id ?? this.id,
    name: name ?? this.name,
    latitude: latitude ?? this.latitude,
    longitude: longitude ?? this.longitude,
    region: region ?? this.region,
    timezone: timezone ?? this.timezone,
    method: method ?? this.method,
    speciesId: speciesId ?? this.speciesId,
    favourite: favourite ?? this.favourite,
    notify: notify ?? this.notify,
    lastUsed: lastUsed ?? this.lastUsed,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'lat': latitude,
    'lon': longitude,
    'region': region,
    'timezone': timezone,
    'method': method.name,
    'species': speciesId,
    'favourite': favourite ? 1 : 0,
    'notify': notify ? 1 : 0,
    'last_used': lastUsed.millisecondsSinceEpoch,
  };

  factory Spot.fromMap(Map<String, Object?> m) => Spot(
    id: m['id'] as int?,
    name: m['name'] as String,
    latitude: (m['lat'] as num).toDouble(),
    longitude: (m['lon'] as num).toDouble(),
    region: m['region'] as String? ?? '',
    timezone: m['timezone'] as String?,
    method: FishingMethod.parse(m['method'] as String?),
    speciesId: m['species'] as String? ?? 'general',
    favourite: m['favourite'] == 1,
    notify: m['notify'] == 1,
    lastUsed: DateTime.fromMillisecondsSinceEpoch(m['last_used'] as int? ?? 0, isUtc: true),
  );
}

/// One forecast hour. Every environmental value is nullable: a missing value
/// stays missing and is never replaced by a guess. All values are modelled
/// forecasts in metric units (°C, km/h, mm, hPa, m, s).
class HourData {
  const HourData({
    required this.time,
    this.airTemp,
    this.apparentTemp,
    this.windSpeed,
    this.windDirection,
    this.windGusts,
    this.windLow,
    this.windHigh,
    this.windAgreement,
    this.windSide,
    this.windOpenWater,
    this.gustOpenWater,
    this.precipitation,
    this.rainProbability,
    this.cloudCover,
    this.pressure,
    this.weatherCode,
    this.cape,
    this.waveHeight,
    this.waveDirection,
    this.wavePeriod,
    this.wavePeakPeriod,
    this.waveHeightSecond,
    this.swellHeight,
    this.swellDirection,
    this.swellPeriod,
    this.seaTemp,
    this.seaLevel,
    this.currentSpeed,
    this.currentDirection,
  });

  /// Start of the hour, UTC.
  final DateTime time;
  final double? airTemp;
  final double? apparentTemp;
  final double? windSpeed;
  final double? windDirection;
  final double? windGusts;

  /// Likely range around [windSpeed], and how closely the models agree.
  final double? windLow;
  final double? windHigh;
  final Agreement? windAgreement;

  /// How the wind meets the shore. Null inland and where water is all around.
  final WindSide? windSide;

  /// Wind out on the open water, usually stronger than at the shore.
  final double? windOpenWater;
  final double? gustOpenWater;

  /// Total expected during this hour.
  final double? precipitation;
  final double? rainProbability;
  final double? cloudCover;
  final double? pressure;
  final int? weatherCode;
  final double? cape;
  final double? waveHeight;
  final double? waveDirection;
  final double? wavePeriod;

  /// Seconds between the most powerful waves, from the second wave model.
  final double? wavePeakPeriod;

  /// Wave height from the second model, for comparison.
  final double? waveHeightSecond;
  final double? swellHeight;
  final double? swellDirection;
  final double? swellPeriod;
  final double? seaTemp;
  final double? seaLevel;
  final double? currentSpeed;
  final double? currentDirection;

  /// The same hour with the open-water wind in place of the shore's, for
  /// anyone going out on the water. Never lowers the wind.
  HourData get afloat {
    final out = windOpenWater, here = windSpeed;
    if (out == null || here == null || out <= here) return this;
    final gust = gustOpenWater ?? out * 1.4;
    return HourData(
      time: time,
      airTemp: airTemp,
      apparentTemp: apparentTemp,
      windSpeed: out,
      windDirection: windDirection,
      windGusts: math.max(gust, windGusts ?? 0),
      windLow: windLow == null ? null : windLow! + out - here,
      windHigh: windHigh == null ? null : windHigh! + out - here,
      windAgreement: windAgreement,
      windSide: windSide,
      windOpenWater: windOpenWater,
      gustOpenWater: gustOpenWater,
      precipitation: precipitation,
      rainProbability: rainProbability,
      cloudCover: cloudCover,
      pressure: pressure,
      weatherCode: weatherCode,
      cape: cape,
      waveHeight: waveHeight,
      waveDirection: waveDirection,
      wavePeriod: wavePeriod,
      wavePeakPeriod: wavePeakPeriod,
      waveHeightSecond: waveHeightSecond,
      swellHeight: swellHeight,
      swellDirection: swellDirection,
      swellPeriod: swellPeriod,
      seaTemp: seaTemp,
      seaLevel: seaLevel,
      currentSpeed: currentSpeed,
      currentDirection: currentDirection,
    );
  }
}

class Forecast {
  const Forecast({
    required this.hours,
    required this.timezone,
    required this.fetchedAt,
    required this.marineAvailable,
    this.waveDistanceKm,
    this.waveLandKm,
    this.exposed = true,
    this.coastal = false,
    this.coastKnown = false,
    this.openWaterWind = false,
    this.seaKeptFrom,
    this.seaIncomplete = false,
  });

  final List<HourData> hours;
  final String timezone;
  final DateTime fetchedAt;
  final bool marineAvailable;

  /// How far away the water is that the waves are forecast for.
  final double? waveDistanceKm;

  /// Land between the spot and that water, where it is known.
  final double? waveLandKm;

  /// The spot looks straight out on open water. The model's grid square can be
  /// centred inland even on a surf beach, so land on the way there is not enough.
  final bool exposed;

  /// The spot is on the sea, and whether that was read from a map of the coast.
  final bool coastal, coastKnown;

  /// Wind over open water was available as well as over land.
  final bool openWaterWind;

  /// When the sea forecast was downloaded, if older than the rest.
  final DateTime? seaKeptFrom;

  /// The latest sea download failed, so it is worth trying again soon.
  final bool seaIncomplete;

  /// Part of what makes the forecast trustworthy did not arrive.
  bool get incomplete => seaIncomplete || (coastal && !openWaterWind);

  /// Too far off to speak for the spot itself: sheltered water differs.
  bool get wavesFromAfar => (waveDistanceKm ?? 0) > 15;

  /// Land stands between the spot and the open sea, as in a harbour or river.
  bool get sheltered => !exposed && (waveLandKm ?? 0) > 2;

  /// Older than this and the app labels the forecast as out of date.
  static const staleAfter = Duration(hours: 6);

  /// Older than this and no recommendation is made from it.
  static const expiredAfter = Duration(hours: 24);

  bool isStale(DateTime now) => now.difference(fetchedAt) > staleAfter;
  bool isExpired(DateTime now) => now.difference(fetchedAt) > expiredAfter;

  /// This forecast as it matters for [method].
  Forecast forMethod(FishingMethod method) => !method.afloat
      ? this
      : Forecast(
          hours: [for (final h in hours) h.afloat],
          timezone: timezone,
          fetchedAt: fetchedAt,
          marineAvailable: marineAvailable,
          waveDistanceKm: waveDistanceKm,
          waveLandKm: waveLandKm,
          exposed: exposed,
          coastal: coastal,
          coastKnown: coastKnown,
          openWaterWind: openWaterWind,
          seaKeptFrom: seaKeptFrom,
          seaIncomplete: seaIncomplete,
        );
}

class Trip {
  const Trip({
    this.id,
    required this.spotName,
    this.spotId,
    required this.start,
    required this.end,
    required this.method,
    this.targetSpeciesId = 'general',
    this.caughtSpecies = '',
    this.count = 0,
    this.size = '',
    this.notes = '',
    this.photos = const [],
    this.conditions,
  });

  final int? id;
  final String spotName;
  final int? spotId;
  final DateTime start;
  final DateTime end;
  final FishingMethod method;
  final String targetSpeciesId;
  final String caughtSpecies;
  final int count;
  final String size;
  final String notes;
  final List<String> photos;

  /// Snapshot of the forecast for the trip hours, or null if none was held.
  final Map<String, Object?>? conditions;

  double get hours => end.difference(start).inMinutes / 60;
}
