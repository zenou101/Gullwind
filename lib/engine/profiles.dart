/// Method profiles: what each kind of fishing can put up with.
///
/// The limits are judgements for an ordinary angler or a small boat, informed
/// by the Bureau of Meteorology's strong wind level (26 knots, about 48 km/h).
/// No published study sets them for fishing. They are not catch probabilities
/// and not safe limits for any vessel or place.
library;

import '../models/models.dart';

/// Factor identifiers.
class Factor {
  static const wind = 'wind';
  static const gusts = 'gusts';
  static const tide = 'tide';
  static const waves = 'waves';
  static const timeOfDay = 'time';
  static const waterTemp = 'water';
  static const pressure = 'pressure';
  static const rain = 'rain';
  static const airTemp = 'air';

  static const labels = {
    wind: 'Wind',
    gusts: 'Wind gusts',
    tide: 'Tide and water movement',
    waves: 'Waves and swell',
    timeOfDay: 'Time of day',
    waterTemp: 'Water temperature',
    pressure: 'Air pressure trend',
    rain: 'Rain',
    airTemp: 'Air temperature',
  };
}

class MethodProfile {
  const MethodProfile({
    required this.weights,
    required this.essential,
    required this.windGood,
    required this.windBad,
    required this.waveGood,
    required this.waveBad,
    required this.windCaution,
    required this.windHazard,
    required this.gustHazard,
    this.waveCaution,
    this.waveHazard,
  });

  /// How much each factor counts within its own assessment.
  final Map<String, double> weights;

  /// If any of these cannot be computed the score is marked "weather only".
  final Set<String> essential;

  /// Wind (km/h) that is no trouble at [windGood] and stops fishing at [windBad].
  final double windGood, windBad;

  /// Same for the larger of wave or swell height (m).
  final double waveGood, waveBad;
  final double windCaution, windHazard, gustHazard;
  final double? waveCaution, waveHazard;

  /// BOM says gusts run about 40% above the average wind; this is the same
  /// margin below the gust that is hazardous.
  double get gustCaution => gustHazard / 1.4;

  bool get usesMarine => weights.containsKey(Factor.waves) || weights.containsKey(Factor.tide);
}

const _surfEssential = {Factor.wind, Factor.gusts, Factor.waves, Factor.tide};
const _openWaterEssential = {Factor.wind, Factor.gusts, Factor.waves};
const _inlandEssential = {Factor.wind, Factor.gusts};

const _freshwater = MethodProfile(
  weights: {
    Factor.wind: 20,
    Factor.gusts: 8,
    Factor.timeOfDay: 30,
    Factor.pressure: 17,
    Factor.rain: 15,
    Factor.airTemp: 10,
  },
  essential: _inlandEssential,
  windGood: 14,
  windBad: 40,
  waveGood: 0,
  waveBad: 1,
  windCaution: 30,
  windHazard: 48,
  gustHazard: 63,
);

const methodProfiles = <FishingMethod, MethodProfile>{
  FishingMethod.beach: MethodProfile(
    weights: {
      Factor.wind: 25,
      Factor.gusts: 5,
      Factor.tide: 25,
      Factor.waves: 20,
      Factor.timeOfDay: 15,
      Factor.waterTemp: 10,
      Factor.pressure: 5,
      Factor.rain: 8,
      Factor.airTemp: 4,
    },
    essential: _surfEssential,
    windGood: 14,
    windBad: 45,
    waveGood: 1.0,
    waveBad: 2.8,
    windCaution: 30,
    windHazard: 48,
    gustHazard: 63,
    waveCaution: 2.0,
    waveHazard: 3.0,
  ),
  FishingMethod.jetty: MethodProfile(
    weights: {
      Factor.wind: 25,
      Factor.gusts: 5,
      Factor.tide: 25,
      Factor.waves: 10,
      Factor.timeOfDay: 20,
      Factor.waterTemp: 10,
      Factor.pressure: 5,
      Factor.rain: 8,
      Factor.airTemp: 4,
    },
    essential: _surfEssential,
    windGood: 15,
    windBad: 45,
    waveGood: 1.0,
    waveBad: 3.0,
    windCaution: 30,
    windHazard: 48,
    gustHazard: 63,
    waveCaution: 2.0,
    waveHazard: 3.5,
  ),
  FishingMethod.river: MethodProfile(
    weights: {
      Factor.wind: 15,
      Factor.gusts: 5,
      Factor.tide: 30,
      Factor.timeOfDay: 20,
      Factor.waterTemp: 25,
      Factor.pressure: 10,
      Factor.rain: 10,
      Factor.airTemp: 5,
    },
    essential: _inlandEssential,
    windGood: 15,
    windBad: 45,
    waveGood: 0,
    waveBad: 1,
    windCaution: 30,
    windHazard: 48,
    gustHazard: 63,
  ),
  FishingMethod.estuary: MethodProfile(
    weights: {
      Factor.wind: 18,
      Factor.gusts: 5,
      Factor.tide: 30,
      Factor.timeOfDay: 20,
      Factor.waterTemp: 17,
      Factor.pressure: 8,
      Factor.rain: 10,
      Factor.airTemp: 4,
    },
    essential: {Factor.wind, Factor.gusts, Factor.tide},
    windGood: 15,
    windBad: 45,
    waveGood: 0,
    waveBad: 1,
    windCaution: 30,
    windHazard: 48,
    gustHazard: 63,
  ),
  FishingMethod.rock: MethodProfile(
    weights: {
      Factor.wind: 22,
      Factor.gusts: 8,
      Factor.tide: 20,
      Factor.waves: 35,
      Factor.timeOfDay: 12,
      Factor.pressure: 5,
      Factor.rain: 8,
      Factor.airTemp: 3,
    },
    essential: _surfEssential,
    windGood: 12,
    windBad: 35,
    waveGood: 0.6,
    waveBad: 1.8,
    windCaution: 28,
    windHazard: 40,
    gustHazard: 55,
    waveCaution: 1.0,
    waveHazard: 1.5,
  ),
  FishingMethod.lake: _freshwater,
  FishingMethod.freshwater: _freshwater,
  FishingMethod.boat: MethodProfile(
    weights: {
      Factor.wind: 30,
      Factor.gusts: 10,
      Factor.tide: 15,
      Factor.waves: 30,
      Factor.timeOfDay: 10,
      Factor.waterTemp: 10,
      Factor.pressure: 5,
      Factor.rain: 6,
    },
    essential: _openWaterEssential,
    windGood: 12,
    windBad: 35,
    waveGood: 0.6,
    waveBad: 2.0,
    windCaution: 25,
    windHazard: 37,
    gustHazard: 52,
    waveCaution: 1.5,
    waveHazard: 2.5,
  ),
  FishingMethod.offshore: MethodProfile(
    weights: {
      Factor.wind: 30,
      Factor.gusts: 12,
      Factor.tide: 5,
      Factor.waves: 38,
      Factor.timeOfDay: 8,
      Factor.waterTemp: 10,
      Factor.pressure: 7,
      Factor.rain: 5,
    },
    essential: _openWaterEssential,
    windGood: 12,
    windBad: 35,
    waveGood: 0.9,
    waveBad: 2.5,
    windCaution: 25,
    windHazard: 37,
    gustHazard: 52,
    waveCaution: 1.8,
    waveHazard: 2.8,
  ),
  FishingMethod.kayak: MethodProfile(
    weights: {
      Factor.wind: 35,
      Factor.gusts: 15,
      Factor.tide: 15,
      Factor.waves: 30,
      Factor.timeOfDay: 10,
      Factor.pressure: 5,
      Factor.rain: 6,
    },
    essential: _openWaterEssential,
    windGood: 8,
    windBad: 25,
    waveGood: 0.3,
    waveBad: 1.2,
    windCaution: 20,
    windHazard: 30,
    gustHazard: 40,
    waveCaution: 0.8,
    waveHazard: 1.3,
  ),
};
