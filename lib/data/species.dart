/// Species database.
///
/// Rule: a preference is only configured when an official page that was
/// actually read states it. Everything else is left null or empty, and the
/// engine then applies no species adjustment for it. Add entries here; nothing
/// else needs to change.
library;

import '../models/models.dart';

class SpeciesSource {
  const SpeciesSource(this.title, this.url);
  final String title;
  final String url;
}

class Species {
  const Species({
    required this.id,
    required this.name,
    this.habitat,
    this.distribution,
    this.seasonNote,
    this.seasonMonths = const {},
    this.waterTempMin,
    this.waterTempMax,
    this.preferredDayParts = const {},
    this.tidalMovementMatters,
    this.methods = const {},
    this.weightAdjust = const {},
    this.sources = const [],
  });

  final String id;
  final String name;
  final String? habitat;
  final String? distribution;
  final String? seasonNote;
  final Set<int> seasonMonths;
  final double? waterTempMin;
  final double? waterTempMax;
  final Set<String> preferredDayParts;
  final bool? tidalMovementMatters;

  /// Empty means unconfigured (any method may be chosen).
  final Set<FishingMethod> methods;

  /// Multipliers applied to method weights, keyed by factor id.
  final Map<String, double> weightAdjust;
  final List<SpeciesSource> sources;

  bool get verified => sources.isNotEmpty;
}

const _estuaryShore = {
  FishingMethod.jetty,
  FishingMethod.estuary,
  FishingMethod.river,
  FishingMethod.boat,
  FishingMethod.kayak,
};

const speciesList = <Species>[
  Species(id: 'general', name: 'Any fish (general)'),
  Species(
    id: 'herring',
    name: 'Australian herring',
    distribution: 'Shark Bay (WA) to Forster (NSW); uncommon east of Bass Strait.',
    seasonNote: 'Spawns late May to early June in south-west WA.',
    sources: [
      SpeciesSource(
        'Status of Australian Fish Stocks: Australian Herring',
        'https://www.fish.gov.au/reports/species/australian-herring',
      ),
    ],
  ),
  Species(
    id: 'snapper',
    name: 'Pink snapper',
    distribution: 'Northern WA, around southern Australia, to northern Queensland.',
    seasonNote: 'Eastern Victoria: spawning groups on inshore reefs late spring to early summer.',
    sources: [
      SpeciesSource('Status of Australian Fish Stocks: Snapper', 'https://www.fish.gov.au/reports/species/snapper'),
    ],
  ),
  Species(
    id: 'black_bream',
    name: 'Black bream',
    habitat: 'Mainly estuaries.',
    distribution: 'Central NSW around southern Australia to central WA, including Tasmania.',
    methods: _estuaryShore,
    sources: [
      SpeciesSource(
        'Status of Australian Fish Stocks: Black Bream',
        'https://www.fish.gov.au/reports/species/black-bream',
      ),
    ],
  ),
  Species(
    id: 'yellowfin_bream',
    name: 'Yellowfin bream',
    habitat: 'Estuaries and nearshore coastal water.',
    distribution: 'East coast: Queensland, NSW and Victoria.',
    sources: [
      SpeciesSource(
        'Status of Australian Fish Stocks: Yellowfin Bream',
        'https://www.fish.gov.au/reports/species/yellowfin-bream',
      ),
    ],
  ),
  Species(
    id: 'tailor',
    name: 'Tailor',
    habitat: 'Estuaries and inshore waters; prefers warmer temperate water.',
    distribution: 'East and west coasts of mainland Australia; less common in northern Tasmania.',
    seasonNote: 'Moves south from subtropical areas in spring and north again in autumn.',
    sources: [SpeciesSource('Fishing Tasmania: Tailor', 'https://fishing.tas.gov.au/Pages/Tailor.aspx')],
  ),
  Species(
    id: 'kingfish',
    name: 'Yellowtail kingfish',
    habitat: 'Rocky reefs and nearby coastal water.',
    distribution: 'Queensland to south-west WA, including eastern Tasmania.',
    sources: [
      SpeciesSource(
        'Status of Australian Fish Stocks: Yellowtail Kingfish',
        'https://www.fish.gov.au/reports/species/yellowtail-kingfish',
      ),
    ],
  ),
  // Not yet verified against an official page: names only, no preferences.
  Species(id: 'flathead', name: 'Flathead'),
  Species(id: 'whiting', name: 'Whiting'),
  Species(id: 'kg_whiting', name: 'King George whiting'),
  Species(id: 'salmon', name: 'Australian salmon'),
  Species(id: 'mulloway', name: 'Mulloway'),
  Species(id: 'barramundi', name: 'Barramundi'),
  Species(id: 'dhufish', name: 'WA dhufish'),
  Species(id: 'bass', name: 'Australian bass'),
  Species(id: 'murray_cod', name: 'Murray cod'),
  Species(id: 'golden_perch', name: 'Golden perch'),
  Species(id: 'squid', name: 'Squid'),
  Species(id: 'trevally', name: 'Silver trevally'),
  Species(id: 'mangrove_jack', name: 'Mangrove jack'),
];

Species speciesById(String id) => speciesList.firstWhere((s) => s.id == id, orElse: () => speciesList.first);
