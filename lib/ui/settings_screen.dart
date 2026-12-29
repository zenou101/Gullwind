/// Settings, data controls, regulations, privacy and updates.
library;

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

import '../data/api.dart';
import '../data/species.dart';
import '../data/update.dart';
import '../models/models.dart';
import '../services/app_state.dart';
import '../services/export.dart';
import '../services/settings.dart';
import 'common.dart';

/// Official fisheries pages. Rules are never copied into the app because they change.
const regulationLinks = {
  'Western Australia': 'https://www.dpird.wa.gov.au/individuals/recreational-fishing/recreational-fishing-rules/',
  'South Australia': 'https://pir.sa.gov.au/recreational_fishing/rules',
  'Victoria': 'https://vfa.vic.gov.au/recreational-fishing/recreational-fishing-guide',
  'New South Wales': 'https://www.dpi.nsw.gov.au/fishing/recreational/fishing-rules-and-regs',
  'Queensland': 'https://www.qld.gov.au/recreation/activities/boating-fishing/rec-fishing/rules',
  'Tasmania': 'https://fishing.tas.gov.au/',
  'Northern Territory': 'https://nt.gov.au/marine/recreational-fishing',
  'Australian Capital Territory': 'https://www.act.gov.au/environment/animals-and-plants/animals/wildlife-management/fish/recreational-fishing-in-the-act',
};

const privacyText = '''
nagi has no accounts, no advertising and no tracking. Your spots, logbook, photos and settings stay on this phone.

To get a forecast, the coordinates of the selected spot, rounded to about 100 metres, are sent to Open-Meteo (open-meteo.com). The four-model wind forecast uses the same coordinates. To see which way the spot faces and what the wind is doing at sea, points up to about 25 km around it are sent too. If the spot has no wave forecast of its own, 40 points within 60 km around it are sent too. To show measured wind, a box about 200 km across around the spot is sent to the United States National Weather Service (aviationweather.gov). Place searches send the words you type to Open-Meteo. The map downloads ready-made weather pictures of all Australia from this project's website on GitHub Pages. If they are not available, or you pick a single forecast model or air quality, it sends the corners of the area you are looking at to Open-Meteo instead. It also downloads map pictures from OpenStreetMap (openstreetmap.org) and, for the radar, RainViewer (rainviewer.com), which can tell roughly which area you are viewing. A forecast for a pin sends the pin's coordinates. Checking for updates contacts GitHub. Those services see your internet address, as any website does.

Opening Windy, the Bureau of Meteorology or a fisheries website hands you to your web browser, and that site's own privacy policy applies. A Windy link contains the spot's coordinates.

Background alerts, if you turn them on, request forecasts for the spots you chose.

Nothing leaves the phone otherwise unless you export your logbook yourself. Android's own backup is turned off for this app.
''';

const sourcesText = '''
Weather and marine forecasts, and place search: Open-Meteo.com (CC BY 4.0). Place data from GeoNames. Marine models include those of Copernicus Marine, ECMWF, NOAA NCEP, DWD and Copernicus C3S (ERA5-Ocean).

Wind blends the ECMWF, DWD ICON, UK Met Office and NOAA GFS models. Inland it is corrected against airport measurements; on the coast it is mixed with the wind at sea. Measured airport wind: aviationweather.gov.

Single-model, upper-air and air quality forecasts: Open-Meteo.com, the last from Copernicus CAMS. Rain radar: RainViewer.com, past two hours only.

Everything except the measured airport wind is a modelled forecast. Wave heights are for open water, not breaking surf. Sea level and currents are coarse ocean model output and are not tide predictions. Nothing here is suitable for navigation.

Sun and moon times are calculated on your phone.

Official warnings are not fetched by nagi. Use the Bureau of Meteorology links.
''';

class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Settings',
    iconSize: 28,
    style: IconButton.styleFrom(backgroundColor: const Color(0x29FFFFFF), minimumSize: const Size.square(52)),
    icon: const Icon(Icons.settings_outlined, color: textMain),
    onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SettingsScreen(state: state))),
  );
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: SafeArea(
      child: ListenableBuilder(listenable: state, builder: (context, _) => _body(context)),
    ),
  );

  Widget _body(BuildContext context) {
    final s = state.settings;
    final spot = state.spot;

    Widget choice(String title, String value, VoidCallback onTap) => ListTile(
      title: Text(title),
      subtitle: Text(value, style: const TextStyle(color: lagoon)),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
    Widget toggle(String title, String key, bool value, [String? subtitle]) => SwitchListTile(
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      value: value,
      onChanged: (v) => state.set(key, v),
    );
    Future<void> number<T>(String title, String key, List<T> options, String Function(T) label, T selected) async {
      final v = await pickOne(context, title, options, label, selected);
      if (v != null) await state.set(key, v is Enum ? v.name : v as Object);
    }

    String hour(int h) => '${h % 12 == 0 ? 12 : h % 12} ${h < 12 ? 'AM' : 'PM'}';
    final sizes = {1.0: 'Normal', 1.15: 'Large', 1.3: 'Extra large'};
    final speeds = {0.35: 'Slow', 0.45: 'Normal', 0.55: 'Fast'};
    final favourites = state.spots.where((x) => x.favourite).toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(gutter(context), 0, gutter(context), 32),
      children: [
        Group('Fishing', [
          if (spot != null) ...[
            choice('Fishing method for ${spot.name}', spot.method.label, () async {
              final m = await pickOne(context, 'Fishing method', FishingMethod.values, (m) => m.label, spot.method);
              if (m != null) await state.updateSpot(spot.copyWith(method: m));
            }),
            choice('Target species for ${spot.name}', speciesById(spot.speciesId).name, () async {
              final x = await pickOne(
                context,
                'Target species',
                speciesList,
                (x) => x.name,
                speciesById(spot.speciesId),
              );
              if (x != null) await state.updateSpot(spot.copyWith(speciesId: x.id));
            }),
          ],
          if (state.spots.isNotEmpty)
            choice(
              'Location shown when the app opens',
              state.spots.where((x) => x.id == s.defaultSpot).firstOrNull?.name ?? 'Last one used',
              () async {
                final v = await pickOne<int>(
                  context,
                  'Default location',
                  [0, ...state.spots.map((x) => x.id!)],
                  (id) => id == 0 ? 'Last one used' : state.spots.firstWhere((x) => x.id == id).name,
                  s.defaultSpot ?? 0,
                );
                if (v != null) await state.set('defaultSpot', v);
              },
            ),
          toggle(
            'Include night-time fishing',
            'nightFishing',
            s.nightFishing,
            'Otherwise only times from an hour before sunrise to an hour after sunset are suggested.',
          ),
        ]),
        Group('Notifications', [
          SwitchListTile(
            title: const Text('Tell me about excellent conditions'),
            subtitle: const Text('Checked about every 6 hours. Android may delay checks, so timing is not exact.'),
            value: s.notifications,
            onChanged: (v) async {
              if (!await state.setNotifications(v) && context.mounted) {
                showMessage(context, 'Android did not allow notifications. You can allow them in your phone settings.');
              }
            },
          ),
          if (s.notifications) ...[
            if (favourites.isEmpty)
              const ListTile(title: Text('Save a fishing spot to receive alerts.'))
            else
              for (final f in favourites)
                SwitchListTile(
                  title: Text('Alerts for ${f.name}'),
                  subtitle: Text('${f.method.label}, ${speciesById(f.speciesId).name.toLowerCase()}'),
                  value: f.notify,
                  onChanged: (v) => state.updateSpot(f.copyWith(notify: v)),
                ),
            choice(
              'Alert me when the score is at least',
              '${s.threshold}',
              () => number('Minimum score', 'threshold', [70, 80, 85, 90], (v) => '$v', s.threshold),
            ),
            choice(
              'Quiet from',
              hour(s.quietStart),
              () => number('Quiet from', 'quietStart', List.generate(24, (i) => i), hour, s.quietStart),
            ),
            choice(
              'Quiet until',
              hour(s.quietEnd),
              () => number('Quiet until', 'quietEnd', List.generate(24, (i) => i), hour, s.quietEnd),
            ),
          ],
        ]),
        Group('Reading and listening', [
          choice(
            'Text size',
            sizes[s.textScale] ?? 'Normal',
            () => number('Text size', 'textScale', sizes.keys.toList(), (v) => sizes[v]!, s.textScale),
          ),
          choice(
            'Voice speed',
            speeds[s.speechRate] ?? 'Normal',
            () => number('Voice speed', 'speechRate', speeds.keys.toList(), (v) => speeds[v]!, s.speechRate),
          ),
          choice(
            'Wind speed in',
            s.windUnit.label,
            () => number('Wind speed in', 'windUnit', WindUnit.values, (u) => u.label, s.windUnit),
          ),
          choice(
            'Temperature in',
            s.fahrenheit ? 'Fahrenheit' : 'Celsius',
            () => number(
              'Temperature in',
              'fahrenheit',
              [false, true],
              (v) => v ? 'Fahrenheit' : 'Celsius',
              s.fahrenheit,
            ),
          ),
        ]),
        Group('Advanced', [
          toggle('Open charts automatically', 'advanced', s.advanced),
          toggle('Show solunar periods', 'solunar', s.solunar, 'An uncertain fishing indicator. Never affects scores.'),
          ListTile(
            leading: const Icon(Icons.refresh_rounded),
            title: const Text('Refresh the forecast now'),
            onTap: () async {
              await state.refresh();
              if (context.mounted) showMessage(context, state.error ?? 'Forecast refreshed.');
            },
          ),
        ]),
        Group('Fishing rules', [
          const ListTile(
            title: Text(
              'Bag limits, size limits, licences, protected species and closed seasons. Check before you fish.',
            ),
          ),
          for (final e in regulationLinks.entries)
            ListTile(
              leading: const Icon(Icons.gavel_rounded),
              title: Text(e.key),
              trailing: const Icon(Icons.open_in_new_rounded),
              onTap: () => openLink(context, e.value),
            ),
        ]),
        Group('Species information', [
          ListTile(
            leading: const Icon(Icons.set_meal_outlined),
            title: const Text('Fish guide and sources'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SpeciesScreen())),
          ),
        ]),
        Group('Your data', [
          ListTile(
            leading: const Icon(Icons.ios_share_rounded),
            title: const Text('Export fishing log'),
            subtitle: const Text('A spreadsheet file, without photos'),
            onTap: () async {
              if (state.trips.isEmpty) return showMessage(context, 'There are no trips to export yet.');
              try {
                final csv = XFile.fromData(utf8.encode(tripsToCsv(state.trips)), mimeType: 'text/csv');
                await SharePlus.instance.share(
                  ShareParams(files: [csv], fileNameOverrides: ['nagi-log.csv'], downloadFallbackEnabled: true),
                );
              } catch (_) {
                if (context.mounted) showMessage(context, 'The log could not be exported.');
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline_rounded),
            title: const Text('Delete the fishing log'),
            onTap: () async {
              if (await confirm(
                context,
                'Delete every trip?',
                'This cannot be undone. Export first if unsure.',
                'Delete',
              )) {
                await state.deleteAllTrips();
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_forever_outlined),
            title: const Text('Delete all my data'),
            subtitle: const Text('Spots, trips, settings and saved forecasts'),
            onTap: () async {
              if (await confirm(context, 'Delete everything?', 'This cannot be undone.', 'Delete')) {
                await state.deleteEverything();
                if (context.mounted) Navigator.pop(context);
              }
            },
          ),
        ]),
        Group('About', [
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Privacy'),
            onTap: () => _page(context, 'Privacy', privacyText),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline_rounded),
            title: const Text('Data sources and limits'),
            onTap: () => _page(context, 'Data sources', sourcesText),
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Open source licences'),
            onTap: () => showLicensePage(context: context, applicationName: 'nagi'),
          ),
          const _UpdateTile(),
        ]),
      ],
    );
  }

  void _page(BuildContext context, String title, String body) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: Text(body.trim())),
        ),
      ),
    ),
  );
}

class SpeciesScreen extends StatelessWidget {
  const SpeciesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Fish guide')),
    body: SafeArea(
      child: ListView(
        padding: EdgeInsets.symmetric(horizontal: gutter(context), vertical: 16),
        children: [
          for (final s in speciesList.skip(1))
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.name, style: Theme.of(context).textTheme.titleMedium),
                  if (!s.verified)
                    const Text('Details not yet verified from an official source.', style: TextStyle(color: textSoft)),
                  if (s.habitat != null) Text('Habitat: ${s.habitat}'),
                  if (s.distribution != null) Text('Where: ${s.distribution}'),
                  if (s.seasonNote != null) Text('Season: ${s.seasonNote}'),
                  for (final src in s.sources)
                    TextButton(onPressed: () => openLink(context, src.url), child: Text('Source: ${src.title}')),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

class _UpdateTile extends StatefulWidget {
  const _UpdateTile();

  @override
  State<_UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends State<_UpdateTile> {
  late final Future<PackageInfo> _info = PackageInfo.fromPlatform();
  bool _busy = false;

  Future<void> _check(String installed) async {
    setState(() => _busy = true);
    try {
      final release = await latestRelease();
      if (!mounted) return;
      if (release == null) {
        showMessage(context, 'No published release was found.');
      } else if (!isNewer(release.version, installed)) {
        showMessage(context, 'You have the latest version ($installed).');
      } else {
        final url = release.apkUrl ?? release.pageUrl;
        final go = await confirm(
          context,
          'Update available',
          'Installed version: $installed\nAvailable version: ${release.version}\n\n${release.notes}\n\n'
              'Your browser downloads the file. Android then asks you to confirm the installation.',
          'Download update',
        );
        if (go && mounted) await openLink(context, url);
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _info,
    builder: (context, snapshot) {
      final version = snapshot.data?.version;
      return ListTile(
        leading: const Icon(Icons.system_update_rounded),
        title: Text(_busy ? 'Checking…' : 'Check for updates'),
        subtitle: Text('App version ${version ?? '…'}'),
        onTap: version == null || _busy ? null : () => _check(version),
      );
    },
  );
}
