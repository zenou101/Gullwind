/// Choosing, searching, saving and editing fishing spots.
library;

import 'package:material_ui/material_ui.dart';

import '../data/api.dart';
import '../data/species.dart';
import '../models/models.dart';
import '../services/app_state.dart';
import 'common.dart';
import 'scene.dart';
import 'settings_screen.dart' show SettingsButton;

/// Offered on first run so nothing has to be typed. Coordinates come from the
/// place search when tapped.
const popularPlaces = [
  'Fremantle',
  'Mandurah',
  'Glenelg',
  'St Kilda',
  'Port Stephens',
  'Hervey Bay',
  'Darwin',
  'Hobart',
];

bool inAustralia(double lat, double lon) => lat <= -9 && lat >= -55 && lon >= 72 && lon <= 169;

/// Uses GPS and saves the position as a spot. Returns true on success.
Future<bool> addCurrentLocation(BuildContext context, AppState state) async {
  showMessage(context, 'Finding your location…');
  final found = await state.locate();
  if (!context.mounted) return false;
  if (found.problem != null) {
    showMessage(context, found.problem!);
    return false;
  }
  if (!inAustralia(found.lat!, found.lon!)) {
    showMessage(context, 'Gullwind covers Australian waters only. Search for an Australian place instead.');
    return false;
  }
  final existing = state.spots
      .where((s) => distanceKm(s.latitude, s.longitude, found.lat!, found.lon!) < 0.3)
      .firstOrNull;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  await state.selectSpot(
    existing ??
        Spot(name: 'My location', latitude: found.lat!, longitude: found.lon!, favourite: false, lastUsed: state.now()),
  );
  return true;
}

Future<void> _selectPlace(AppState state, Place p) async {
  final existing = state.spots
      .where((s) => distanceKm(s.latitude, s.longitude, p.latitude, p.longitude) < 0.3)
      .firstOrNull;
  await state.selectSpot(
    existing ??
        Spot(
          name: p.name,
          region: p.region,
          latitude: p.latitude,
          longitude: p.longitude,
          timezone: p.timezone,
          favourite: false,
          lastUsed: state.now(),
        ),
  );
}

/// The quick location sheet on the home screen.
Future<void> chooseSpot(BuildContext context, AppState state) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (sheet) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
    children: [
      const SectionTitle('Where are you fishing?'),
      for (final s in state.spots)
        ListTile(
          leading: Icon(s.favourite ? Icons.star_rounded : Icons.history_rounded),
          title: Text(s.name),
          subtitle: Text(s.favourite ? 'Saved spot' : 'Recently visited'),
          selected: s.id == state.spot?.id,
          onTap: () {
            Navigator.pop(sheet);
            state.selectSpot(s);
          },
        ),
      const SizedBox(height: 8),
      FilledButton.icon(
        icon: const Icon(Icons.my_location_rounded),
        label: const Text('Use my location'),
        onPressed: () async {
          Navigator.pop(sheet);
          await addCurrentLocation(context, state);
        },
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        icon: const Icon(Icons.search_rounded),
        label: const Text('Search for a place'),
        onPressed: () {
          Navigator.pop(sheet);
          openSearch(context, state);
        },
      ),
    ],
  ),
);

/// [onChosen] runs once a place has been picked.
void openSearch(BuildContext context, AppState state, [VoidCallback? onChosen]) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SearchScreen(state: state, onChosen: onChosen),
    ),
  );
}

class Welcome extends StatefulWidget {
  const Welcome({super.key, required this.state});
  final AppState state;

  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  /// The place being opened, so a slow connection does not look like nothing.
  String? _opening;

  Future<void> _open(String name) async {
    setState(() => _opening = name);
    try {
      final found = await widget.state.api.search(name);
      if (found.isNotEmpty) {
        await _selectPlace(widget.state, found.first);
      } else if (mounted) {
        showMessage(context, '$name could not be found. Please search for it instead.');
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return ListView(
      padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        SeaScene(
          // The middle of the country stands in until a spot is chosen.
          look: SeaLook.at(state.now(), -30, 134),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              gutter(context, 20),
              MediaQuery.paddingOf(context).top + 6,
              gutter(context, 12),
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Logo(size: 46),
                    const SizedBox(width: 12),
                    Expanded(child: Text('Gullwind', style: Theme.of(context).textTheme.titleLarge)),
                    SettingsButton(state: state),
                  ],
                ),
                const SizedBox(height: 40),
                Text('Where do you fish?', style: Theme.of(context).textTheme.headlineLarge),
                const SizedBox(height: 6),
                const Text('See the best time to go, with wind, waves and swell.'),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter(context, 20)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                icon: const Icon(Icons.my_location_rounded),
                label: const Text('Use my location'),
                onPressed: () => addCurrentLocation(context, state),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                icon: const Icon(Icons.search_rounded),
                label: const Text('Search for a place'),
                onPressed: () => openSearch(context, state),
              ),
              const SectionTitle('Or tap a popular place'),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final name in popularPlaces)
                    OutlinedButton(
                      onPressed: _opening == null ? () => _open(name) : null,
                      child: Text(_opening == name ? 'Opening $name' : name),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.state, this.onChosen});
  final AppState state;
  final VoidCallback? onChosen;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _query = TextEditingController();
  List<Place> _results = const [];
  String? _message;
  bool _busy = false;

  Future<void> _search() async {
    if (_query.text.trim().length < 2) {
      setState(() => _message = 'Type at least two letters.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final found = await widget.state.api.search(_query.text);
      if (!mounted) return;
      setState(() {
        _results = found;
        _message = found.isEmpty ? 'No Australian place found by that name.' : null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Search')),
    body: SafeArea(
      child: ListView(
        padding: EdgeInsets.symmetric(horizontal: gutter(context), vertical: 16),
        children: [
          TextField(
            controller: _query,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(labelText: 'Town, suburb or postcode'),
            onSubmitted: (_) => _search(),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _search,
            icon: const Icon(Icons.search_rounded),
            label: Text(_busy ? 'Searching…' : 'Search'),
          ),
          if (_message != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(_message!)),
          for (final p in _results)
            ListTile(
              title: Text(p.name),
              subtitle: Text(p.region),
              leading: const Icon(Icons.place_outlined),
              onTap: () async {
                Navigator.pop(context);
                widget.onChosen?.call();
                await _selectPlace(widget.state, p);
              },
            ),
        ],
      ),
    ),
  );
}

class SpotsScreen extends StatelessWidget {
  const SpotsScreen({super.key, required this.state, required this.onChosen});
  final AppState state;

  /// Called after a spot is picked, to show the home screen.
  final VoidCallback onChosen;

  @override
  Widget build(BuildContext context) {
    final saved = state.spots.where((s) => s.favourite).toList();
    final recent = state.spots.where((s) => !s.favourite).take(8).toList();
    Widget tile(Spot s) => Panel(
      padding: 8,
      tint: s.id == state.spot?.id ? lagoon : null,
      child: Column(
        children: [
          ListTile(
            title: Text(s.name, style: Theme.of(context).textTheme.titleMedium),
            subtitle: Text(
              '${s.method.label}, ${speciesById(s.speciesId).name.toLowerCase()}'
              '${s.notify ? ', alerts on' : ''}',
            ),
            trailing: s.id == state.spot?.id
                ? const Icon(Icons.check_circle_rounded, color: lagoon, semanticLabel: 'Shown on Home')
                : const Icon(Icons.chevron_right_rounded),
            onTap: () {
              state.selectSpot(s);
              onChosen();
            },
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton.icon(
                icon: Icon(s.favourite ? Icons.star_rounded : Icons.star_border_rounded),
                label: Text(s.favourite ? 'Saved' : 'Save spot'),
                onPressed: () => s.favourite
                    ? state.updateSpot(s.copyWith(favourite: false, notify: false))
                    : editSpot(context, state, s.copyWith(favourite: true)),
              ),
              TextButton.icon(
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit'),
                onPressed: () => editSpot(context, state, s),
              ),
              TextButton.icon(
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Remove'),
                onPressed: () async {
                  if (await confirm(
                    context,
                    'Remove ${s.name}?',
                    'Your logbook entries for this spot are kept.',
                    'Remove',
                  )) {
                    await state.deleteSpot(s);
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(gutter(context), 4, gutter(context), 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        FilledButton.icon(
          icon: const Icon(Icons.search_rounded),
          label: const Text('Search for a place'),
          onPressed: () => openSearch(context, state, onChosen),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.my_location_rounded),
          label: const Text('Use my location'),
          onPressed: () async {
            if (await addCurrentLocation(context, state)) onChosen();
          },
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.add_location_alt_outlined),
          label: const Text('Add by coordinates'),
          onPressed: () => editSpot(context, state, null),
        ),
        if (saved.isNotEmpty) const SectionTitle('Saved spots'),
        ...saved.map(tile),
        if (recent.isNotEmpty) const SectionTitle('Recently visited'),
        ...recent.map(tile),
      ],
    );
  }
}

/// Pass null to create a spot from typed coordinates.
Future<void> editSpot(BuildContext context, AppState state, Spot? spot) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SpotEditor(state: state, spot: spot),
    ),
  );
}

class SpotEditor extends StatefulWidget {
  const SpotEditor({super.key, required this.state, this.spot});
  final AppState state;
  final Spot? spot;

  @override
  State<SpotEditor> createState() => _SpotEditorState();
}

class _SpotEditorState extends State<SpotEditor> {
  late final _name = TextEditingController(text: widget.spot?.name ?? '');
  late final _lat = TextEditingController(text: widget.spot?.latitude.toStringAsFixed(4) ?? '');
  late final _lon = TextEditingController(text: widget.spot?.longitude.toStringAsFixed(4) ?? '');
  late FishingMethod _method = widget.spot?.method ?? FishingMethod.jetty;
  late String _species = widget.spot?.speciesId ?? 'general';
  late bool _notify = widget.spot?.notify ?? false;
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    _lat.dispose();
    _lon.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final lat = double.tryParse(_lat.text.trim()), lon = double.tryParse(_lon.text.trim());
    if (name.isEmpty) return setState(() => _problem = 'Give the spot a name.');
    if (lat == null || lon == null || !inAustralia(lat, lon)) {
      return setState(
        () => _problem =
            'Enter Australian coordinates. Latitude is a negative number such as -32.05, longitude such as 115.74.',
      );
    }
    if (_notify && !widget.state.settings.notifications && !await widget.state.setNotifications(true)) {
      if (!mounted) return;
      return setState(() {
        _notify = false;
        _problem = 'Android did not allow notifications, so alerts are off.';
      });
    }
    final old = widget.spot;
    final spot = (old ?? Spot(name: name, latitude: lat, longitude: lon, lastUsed: widget.state.now())).copyWith(
      name: name,
      latitude: lat,
      longitude: lon,
      method: _method,
      speciesId: _species,
      notify: _notify,
      favourite: true,
    );
    if (old?.id == null) {
      await widget.state.selectSpot(spot);
    } else {
      await widget.state.updateSpot(spot);
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.spot == null ? 'New spot' : 'Edit spot')),
    body: SafeArea(
      child: ListView(
        padding: EdgeInsets.symmetric(horizontal: gutter(context), vertical: 16),
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Name of the spot'),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final n in const ['Favourite Jetty', 'Local Beach', 'River Spot', 'Weekend Boat Spot'])
                ActionChip(label: Text(n), onPressed: () => setState(() => _name.text = n)),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _lat,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: const InputDecoration(labelText: 'Latitude'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _lon,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: const InputDecoration(labelText: 'Longitude'),
          ),
          const SizedBox(height: 12),
          ListTile(
            title: const Text('Usual way of fishing here'),
            subtitle: Text(_method.label),
            trailing: const Icon(Icons.expand_more_rounded),
            onTap: () async {
              final m = await pickOne(context, 'Fishing method', FishingMethod.values, (m) => m.label, _method);
              if (m != null) setState(() => _method = m);
            },
          ),
          ListTile(
            title: const Text('Usual target'),
            subtitle: Text(speciesById(_species).name),
            trailing: const Icon(Icons.expand_more_rounded),
            onTap: () async {
              final s = await pickOne(context, 'Target species', speciesList, (s) => s.name, speciesById(_species));
              if (s != null) setState(() => _species = s.id);
            },
          ),
          SwitchListTile(
            title: const Text('Tell me when conditions are excellent'),
            value: _notify,
            onChanged: (v) => setState(() => _notify = v),
          ),
          if (_problem != null) Notice(_problem!),
          const SizedBox(height: 8),
          FilledButton(onPressed: _save, child: const Text('Save spot')),
        ],
      ),
    ),
  );
}
