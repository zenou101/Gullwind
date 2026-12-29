/// The fishing logbook and what it shows over time. Stored only on the phone.
library;

import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../data/db.dart';
import '../data/species.dart';
import '../engine/personal.dart';
import '../models/models.dart';
import '../services/app_state.dart';
import '../services/format.dart';
import 'common.dart';

class LogbookScreen extends StatelessWidget {
  const LogbookScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final stats = state.stats();
    return ListView(
      padding: EdgeInsets.fromLTRB(gutter(context), 4, gutter(context), 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64)),
          icon: const Icon(Icons.add_rounded, size: 30),
          label: const Text('Record a fishing trip'),
          onPressed: () {
            if (state.spot == null) {
              showMessage(context, 'Choose a fishing location on the Home screen first.');
            } else {
              editTrip(context, state, null);
            }
          },
        ),
        const SizedBox(height: 14),
        if (state.trips.isEmpty)
          const Panel(child: Text('No trips yet. Record every outing, including the ones where nothing bites.'))
        else ...[
          _Patterns(stats: stats),
          const SectionTitle('Your trips'),
          for (final r in state.trips)
            Panel(
              padding: 16,
              onTap: () => editTrip(context, state, r),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: r.trip.count == 0 ? const Color(0x1FFFFFFF) : lagoon,
                    foregroundColor: r.trip.count == 0 ? textSoft : ink,
                    child: ExcludeSemantics(
                      child: Text(
                        '${r.trip.count}',
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.trip.spotName, style: Theme.of(context).textTheme.titleMedium),
                        Text(stamp(r.trip.start.toLocal()), style: const TextStyle(color: textSoft)),
                        Text(
                          r.trip.count == 0
                              ? 'Nothing caught'
                              : '${r.trip.count} caught${r.trip.caughtSpecies.isEmpty ? '' : ': ${r.trip.caughtSpecies}'}',
                        ),
                        const Text('Tap to change or delete', style: TextStyle(color: lagoon, fontSize: 15)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _Patterns extends StatelessWidget {
  const _Patterns({required this.stats});
  final LogStats stats;

  String _rate(Rate r) =>
      '${r.fish} fish in ${r.hours.toStringAsFixed(1)} hours (${r.perHour.toStringAsFixed(1)} an hour)';

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[
      Wrap(
        spacing: 28,
        runSpacing: 8,
        children: [
          BigValue('${stats.total.fish}', 'fish', size: 44),
          if (stats.total.fish > 0) BigValue(stats.total.perHour.toStringAsFixed(1), 'an hour', size: 44),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        '${stats.total.trips} ${stats.total.trips == 1 ? 'trip' : 'trips'}, ${stats.successful} with fish, '
        '${stats.total.hours.toStringAsFixed(1)} hours fished.',
      ),
    ];
    if (!stats.enough) {
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            'Patterns appear after $minTripsForPatterns trips. A few trips are not enough to tell luck from habit.',
            style: const TextStyle(color: textSoft),
          ),
        ),
      );
    } else {
      void group(String title, Iterable<String> lines) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 4),
            child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        );
        rows.addAll(lines.map(Text.new));
      }

      group('Time of day', [for (final e in stats.byDayPart.entries) '${e.key.label}: ${_rate(e.value)}']);
      final spots = stats.bySpot.entries.toList()..sort((a, b) => b.value.perHour.compareTo(a.value.perHour));
      group('Locations', [for (final e in spots) '${e.key}: ${_rate(e.value)}']);
      group('Months', [
        for (final m in stats.byMonth.keys.toList()..sort()) '${months[m - 1]}: ${_rate(stats.byMonth[m]!)}',
      ]);
      if (stats.speciesBySpot.isNotEmpty) {
        group('Species by location', [
          for (final e in stats.speciesBySpot.entries)
            '${e.key}: ${e.value.entries.map((s) => '${s.key} (${s.value})').join(', ')}',
        ]);
      }
      String? mean(String key, String label, String unit) {
        final v = stats.successConditions[key];
        if (v == null || v.length < 3) return null;
        return '$label about ${(v.reduce((a, b) => a + b) / v.length).toStringAsFixed(key == 'wave' || key == 'swell' ? 1 : 0)} $unit';
      }

      final conditions = [
        mean('wind', 'Wind', 'km/h'),
        mean('wave', 'Waves', 'm'),
        mean('swell', 'Swell', 'm'),
        mean('sea', 'Water', '°C'),
        mean('pressure', 'Pressure', 'hPa'),
      ].whereType<String>();
      if (conditions.isNotEmpty) group('Forecast conditions on successful trips', conditions);
      rows.add(
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(
            'Your history can move a score by at most $maxAdjustment points. It never hides a weather hazard.',
            style: TextStyle(color: textSoft, fontSize: 15),
          ),
        ),
      );
    }
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows),
    );
  }
}

Future<void> editTrip(BuildContext context, AppState state, TripRecord? record) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TripEditor(state: state, record: record),
    ),
  );
}

class TripEditor extends StatefulWidget {
  const TripEditor({super.key, required this.state, this.record});
  final AppState state;
  final TripRecord? record;

  @override
  State<TripEditor> createState() => _TripEditorState();
}

class _TripEditorState extends State<TripEditor> {
  late final Trip? _old = widget.record?.trip;
  late Spot? _spot = _old == null
      ? widget.state.spot
      : widget.state.spots.where((s) => s.id == _old.spotId).firstOrNull;
  late DateTime _date;
  late TimeOfDay _from;
  late TimeOfDay _to;
  late FishingMethod _method = _old?.method ?? _spot?.method ?? FishingMethod.jetty;
  late String _target = _old?.targetSpeciesId ?? _spot?.speciesId ?? 'general';
  late int _count = _old?.count ?? 0;
  late final _caught = TextEditingController(text: _old?.caughtSpecies ?? '');
  late final _size = TextEditingController(text: _old?.size ?? '');
  late final _notes = TextEditingController(text: _old?.notes ?? '');
  late final List<String> _photos = [...?_old?.photos];

  @override
  void initState() {
    super.initState();
    final now = widget.state.now().toLocal();
    final start = _old?.start.toLocal() ?? now.subtract(const Duration(hours: 2));
    final end = _old?.end.toLocal() ?? now;
    _date = DateTime(start.year, start.month, start.day);
    _from = TimeOfDay.fromDateTime(start);
    _to = TimeOfDay.fromDateTime(end);
  }

  @override
  void dispose() {
    _caught.dispose();
    _size.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _addPhoto(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 80);
      if (picked == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final path = '${dir.path}/trip_${DateTime.now().microsecondsSinceEpoch}.jpg';
      await File(picked.path).copy(path);
      if (mounted) setState(() => _photos.add(path));
    } catch (_) {
      if (mounted) showMessage(context, 'The photo could not be added.');
    }
  }

  Future<void> _save() async {
    DateTime at(TimeOfDay t) => DateTime(_date.year, _date.month, _date.day, t.hour, t.minute);
    final start = at(_from);
    var end = at(_to);
    // A finish earlier than the start means fishing went past midnight.
    if (!end.isAfter(start)) end = end.add(const Duration(days: 1));
    final spotName = _spot?.name ?? _old?.spotName ?? 'Unknown spot';
    final lat = _spot?.latitude ?? widget.record?.latitude ?? -32;
    final lon = _spot?.longitude ?? widget.record?.longitude ?? 116;
    final sameTime = _old != null && _old.start == start.toUtc() && _old.end == end.toUtc();
    final conditions = sameTime && _old.spotId == _spot?.id
        ? _old.conditions
        : _spot == null
        ? null
        : await widget.state.conditionsFor(_spot!, start.toUtc(), end.toUtc());
    await widget.state.saveTrip(
      Trip(
        id: _old?.id,
        spotId: _spot?.id ?? _old?.spotId,
        spotName: spotName,
        start: start.toUtc(),
        end: end.toUtc(),
        method: _method,
        targetSpeciesId: _target,
        caughtSpecies: _caught.text.trim(),
        count: _count,
        size: _size.text.trim(),
        notes: _notes.text.trim(),
        photos: _photos,
        conditions: conditions,
      ),
      lat,
      lon,
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    Widget choice(String title, String value, VoidCallback onTap) => ListTile(
      title: Text(title, style: const TextStyle(color: textSoft, fontSize: 15)),
      subtitle: Text(
        value,
        style: const TextStyle(color: textMain, fontSize: 19, fontWeight: FontWeight.w600),
      ),
      trailing: const Icon(Icons.expand_more_rounded),
      onTap: onTap,
    );
    return Scaffold(
      appBar: AppBar(title: Text(_old == null ? 'New trip' : 'Edit trip')),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.symmetric(horizontal: gutter(context), vertical: 16),
          children: [
            choice('Location', _spot?.name ?? _old?.spotName ?? 'Choose', () async {
              if (widget.state.spots.isEmpty) return;
              final s = await pickOne(
                context,
                'Location',
                widget.state.spots,
                (s) => s.name,
                _spot ?? widget.state.spots.first,
              );
              if (s != null) setState(() => _spot = s);
            }),
            choice(
              'Date',
              '${weekdays[_date.weekday - 1]} ${_date.day} ${months[_date.month - 1]} ${_date.year}',
              () async {
                final last = widget.state.now().toLocal();
                final d = await showDatePicker(
                  context: context,
                  initialDate: _date.isAfter(last) ? last : _date,
                  firstDate: DateTime(2000),
                  lastDate: last,
                );
                if (d != null) setState(() => _date = d);
              },
            ),
            choice('Started', _from.format(context), () async {
              final t = await showTimePicker(context: context, initialTime: _from);
              if (t != null) setState(() => _from = t);
            }),
            choice('Finished', _to.format(context), () async {
              final t = await showTimePicker(context: context, initialTime: _to);
              if (t != null) setState(() => _to = t);
            }),
            choice('Method', _method.label, () async {
              final m = await pickOne(context, 'Method', FishingMethod.values, (m) => m.label, _method);
              if (m != null) setState(() => _method = m);
            }),
            choice('Aiming for', speciesById(_target).name, () async {
              final s = await pickOne(context, 'Target species', speciesList, (s) => s.name, speciesById(_target));
              if (s != null) setState(() => _target = s.id);
            }),
            const SectionTitle('How many fish?'),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(
                  tooltip: 'One less fish',
                  iconSize: 36,
                  onPressed: _count == 0 ? null : () => setState(() => _count--),
                  icon: const Icon(Icons.remove_rounded),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Text('$_count', style: Theme.of(context).textTheme.headlineLarge),
                ),
                IconButton.filledTonal(
                  tooltip: 'One more fish',
                  iconSize: 36,
                  onPressed: () => setState(() => _count++),
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _caught,
              decoration: const InputDecoration(labelText: 'Species caught (optional)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _size,
              decoration: const InputDecoration(labelText: 'Fish size (optional)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Notes (optional)'),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _addPhoto(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Take photo'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _addPhoto(ImageSource.gallery),
                  icon: const Icon(Icons.photo_outlined),
                  label: const Text('Choose photo'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final p in _photos)
                  Column(
                    children: [
                      Image.file(
                        File(p),
                        width: 130,
                        height: 130,
                        fit: BoxFit.cover,
                        semanticLabel: 'Trip photo',
                        errorBuilder: (_, _, _) => const SizedBox(width: 130, child: Text('Photo missing')),
                      ),
                      TextButton(onPressed: () => setState(() => _photos.remove(p)), child: const Text('Remove')),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _save, child: const Text('Save trip')),
            if (_old != null)
              TextButton(
                onPressed: () async {
                  if (await confirm(context, 'Delete this trip?', 'This cannot be undone.', 'Delete')) {
                    await widget.state.deleteTrip(_old.id!);
                    if (context.mounted) Navigator.pop(context);
                  }
                },
                child: const Text('Delete trip', style: TextStyle(color: bad)),
              ),
          ],
        ),
      ),
    );
  }
}
