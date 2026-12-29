/// The panel under the map: where, when is best, and the forecast in tabs.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../data/extras.dart';
import '../../data/grid.dart';
import '../../data/wind.dart';
import '../../models/models.dart';
import '../../services/app_state.dart';
import '../../services/format.dart';
import '../../services/place.dart';
import '../common.dart';
import '../spots.dart';
import 'forecast_table.dart';
import 'layers.dart';

enum DockTab {
  basic('Basic', Icons.wb_sunny_outlined),
  sea('Waves & tides', Icons.waves_rounded),
  wind('Wind', Icons.air_rounded),
  meteogram('Meteogram', Icons.show_chart_rounded),
  compare('Compare', Icons.compare_arrows_rounded),
  air('Air quality', Icons.masks_outlined),
  airgram('Airgram', Icons.height_rounded);

  const DockTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// What the comparison lines up.
enum Compared { wind, gusts, temperature, rain }

/// A solid pane. Blur over a moving map is costly, most of all in a browser.
class Slab extends StatelessWidget {
  const Slab({super.key, required this.child, this.radius = 26, this.color = const Color(0xF00B2438)});
  final Widget child;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      boxShadow: const [BoxShadow(blurRadius: 18, color: Color(0x4D000814), offset: Offset(0, 4))],
    ),
    child: Material(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

class ForecastDock extends StatefulWidget {
  const ForecastDock({
    super.key,
    required this.state,
    required this.place,
    required this.open,
    required this.onOpen,
    required this.onUnpin,
    required this.model,
    required this.onModel,
    required this.time,
    required this.onTime,
    required this.timeBar,
    required this.maxHeight,
  });

  final AppState state;
  final PlaceForecast place;
  final bool open;
  final ValueChanged<bool> onOpen;
  final VoidCallback onUnpin;

  /// Whose forecast to show; null is the app's own mix.
  final WeatherModel? model;
  final ValueChanged<WeatherModel?> onModel;

  /// The moment shown on the map.
  final DateTime? time;
  final ValueChanged<DateTime> onTime;
  final Widget timeBar;
  final double maxHeight;

  @override
  State<ForecastDock> createState() => _ForecastDockState();
}

class _ForecastDockState extends State<ForecastDock> {
  DockTab _tab = DockTab.basic;
  Compared _compared = Compared.wind;
  bool _hourly = false;

  PlaceForecast get _place => widget.place;

  void _need() {
    if (!widget.open || _place.assessment == null) return;
    final extra = switch (_tab) {
      DockTab.compare => Extra.models,
      DockTab.air => Extra.air,
      DockTab.airgram => Extra.levels,
      DockTab.basic || DockTab.wind || DockTab.meteogram => widget.model == null ? null : Extra.models,
      DockTab.sea => null,
    };
    if (extra != null) _place.want(extra);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_place, widget.state]),
    builder: (context, _) {
      _need();
      final wide = MediaQuery.sizeOf(context).width >= 760;
      return Slab(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_place.spot == null)
                Flexible(
                  child: SingleChildScrollView(child: _Start(state: widget.state)),
                )
              else if (widget.open)
                _header(context, wide)
              else
                Flexible(child: SingleChildScrollView(child: _header(context, wide))),
              if (widget.open && _place.assessment != null) ...[
                _tabs(wide),
                Flexible(child: SingleChildScrollView(child: _table())),
              ],
              // The table picks the time on a phone, where room is short.
              if (!widget.open || wide || _place.assessment == null)
                Padding(padding: const EdgeInsets.fromLTRB(12, 4, 16, 4), child: widget.timeBar),
            ],
          ),
        ),
      );
    },
  );

  Widget _header(BuildContext context, bool wide) {
    final a = _place.assessment, spot = _place.spot!, best = a?.nextBest;
    final pinned = _place.pin != null;
    final (line, color) = a == null
        ? _place.loading
              ? ('Getting the forecast', textSoft)
              : (_place.error ?? 'No forecast yet', amber)
        : a.expired
        ? ('This forecast is too old to use. Please refresh.', amber)
        : best == null
        ? ('No favourable time this week', amber)
        : (
            'Best time to go: ${whenName(best.day.date, a.today)}, '
                '${briefRange(best.window.start, best.window.end, a.location)}',
            textMain,
          );
    return InkWell(
      onTap: a == null ? (_place.loading ? null : _place.load) : () => widget.onOpen(!widget.open),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
        child: Row(
          children: [
            if (best != null)
              ScoreRing(best.window.score, best.window.rating, size: 54)
            else if (_place.loading && a == null)
              const SizedBox.square(dimension: 30, child: CircularProgressIndicator(strokeWidth: 3))
            else
              const Icon(Icons.info_outline_rounded, size: 34, color: amber),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    spot.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.2),
                  ),
                  Text(line, style: TextStyle(fontSize: 15.5, height: 1.25, color: color)),
                  if (a != null && a.stale && !a.expired)
                    Text(
                      'Saved ${stamp(local(a.forecast.fetchedAt, a.location))}',
                      style: const TextStyle(fontSize: 13.5, color: amber),
                    ),
                ],
              ),
            ),
            if (pinned && a != null)
              wide
                  ? FilledButton.icon(
                      onPressed: _fishHere,
                      icon: const Icon(Icons.bookmark_add_outlined),
                      label: const Text('Fish here'),
                    )
                  : IconButton.filled(
                      tooltip: 'Fish here',
                      onPressed: _fishHere,
                      icon: const Icon(Icons.bookmark_add_outlined),
                    ),
            if (pinned)
              IconButton(tooltip: 'Back to my spot', onPressed: widget.onUnpin, icon: const Icon(Icons.close_rounded)),
            if (a != null)
              IconButton(
                tooltip: widget.open ? 'Hide the forecast table' : 'Show the forecast table',
                iconSize: 32,
                onPressed: () => widget.onOpen(!widget.open),
                icon: Icon(widget.open ? Icons.expand_more_rounded : Icons.expand_less_rounded),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _fishHere() async {
    final p = _place.pin!;
    await widget.state.selectSpot(p.copyWith(lastUsed: widget.state.now()));
    widget.onUnpin();
  }

  Widget _choice(String label, bool on, VoidCallback tap, [IconData? icon]) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? textMain : const Color(0x1FFFFFFF),
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: tap,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                if (icon != null) ...[Icon(icon, size: 19, color: on ? ink : lagoon), const SizedBox(width: 7)],
                Text(
                  label,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: on ? ink : textMain),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _source(Widget button) => PopupMenuButton<WeatherModel?>(
    tooltip: 'Choose a source',
    // A null value would read as a dismissed menu, so taps are handled here.
    itemBuilder: (_) => [
      for (final m in [null, ...WeatherModel.values])
        PopupMenuItem(
          onTap: () => widget.onModel(m),
          child: ListTile(
            title: Text(m?.label ?? 'nagi mix'),
            subtitle: Text(m == null ? 'Four models, adjusted for the coast' : '${m.country}, ${m.gridKm} km'),
            trailing: m == widget.model ? const Icon(Icons.check_rounded) : null,
          ),
        ),
    ],
    child: IgnorePointer(child: button),
  );

  Widget _tabs(bool wide) {
    final tabs = [
      for (final t in DockTab.values)
        _choice(t.label, t == _tab, () {
          setState(() => _tab = t);
        }, t.icon),
    ];
    final controls = [
      _choice(_hourly ? 'Every hour' : 'Every 3 hours', false, () {
        setState(() => _hourly = !_hourly);
      }, Icons.schedule_rounded),
      if (_tab == DockTab.compare)
        for (final c in Compared.values)
          _choice(const ['Wind', 'Gusts', 'Temp', 'Rain'][c.index], c == _compared, () => setState(() => _compared = c))
      else if (_tab == DockTab.basic || _tab == DockTab.wind || _tab == DockTab.meteogram)
        _source(_choice('Source: ${widget.model?.label ?? 'nagi mix'}', false, () {}, Icons.hub_outlined)),
    ];
    Widget row(List<Widget> children) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 2, 8, 6),
      child: Row(children: children),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: MediaQuery.sizeOf(context).width >= 1180
          ? Row(
              children: [
                Expanded(child: row(tabs)),
                row(controls),
              ],
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [row(tabs), row(controls)]),
    );
  }

  Widget _table() {
    final a = _place.assessment!, s = widget.state.settings, zone = a.location;
    final now = widget.state.now(), all = a.forecast.hours;
    final step = _hourly ? 1 : 3;
    final starts = [
      for (final (i, h) in all.indexed)
        if (h.time.isAfter(now.subtract(const Duration(hours: 1))) && local(h.time, zone).hour % step == 0) i,
    ];
    final scores = {
      for (final d in a.days)
        for (final h in d.hours) h.time: h,
      if (a.current != null) a.current!.time: a.current!,
    };
    final times = [for (final i in starts) all[i].time];
    HourData at(int c) => all[starts[c]];
    Iterable<HourData> span(int c) => all.skip(starts[c]).take(step);
    double? most(Iterable<double?> v) =>
        v.whereType<double>().fold<double?>(null, (m, x) => m == null ? x : math.max(m, x));

    // The chosen model's own numbers, or the app's mix.
    final m = widget.model, series = m == null ? null : _place.extra(Extra.models);
    double? of(HourData h, String variable, double? ours) =>
        m == null ? ours : series?.at(h.time, '${variable}_${m.id}');
    double? wind(HourData h) => of(h, 'wind_speed_10m', h.windSpeed);
    double? gust(HourData h) => of(h, 'wind_gusts_10m', h.windGusts);
    double? from(HourData h) => of(h, 'wind_direction_10m', h.windDirection);
    double? temp(HourData h) => of(h, 'temperature_2m', h.airTemp);
    double? rain(HourData h) => of(h, 'precipitation', h.precipitation);
    double? wet(int c) {
      final v = span(c).map(rain).whereType<double>();
      return v.isEmpty ? null : v.fold<double>(0, (t, x) => t + x);
    }

    String? speed(double? v) => v == null ? null : s.windNumber(v);
    Color? tone(MapLayer l, double? v) => v == null ? null : layerColor(l, v);
    final windUnit = s.windUnit.label, tempUnit = s.fahrenheit ? '°F' : '°C';
    ({double low, double high}) range(double? Function(int) v, double pad) {
      final x = [for (var c = 0; c < times.length; c++) v(c)].whereType<double>();
      if (x.isEmpty) return (low: 0, high: 1);
      return (low: x.reduce(math.min) - pad, high: x.reduce(math.max) + pad);
    }

    final fishing = TableLine(
      'Fishing',
      height: 42,
      strong: true,
      pill: true,
      text: (c) => scores[times[c]]?.score?.toString(),
      fill: (c) => switch (scores[times[c]]) {
        final h? when h.score != null => ratingColor(h.rating),
        _ => null,
      },
    );
    final windLine = TableLine(
      'Wind',
      unit: windUnit,
      strong: true,
      text: (c) => speed(wind(at(c))),
      fill: (c) => tone(MapLayer.wind, wind(at(c))),
    );
    final gustLine = TableLine(
      'Gusts',
      unit: windUnit,
      text: (c) => speed(most(span(c).map(gust))),
      fill: (c) => tone(MapLayer.wind, most(span(c).map(gust))),
    );
    final way = TableLine('Wind from', height: 34, arrow: (c) => from(at(c)));
    final rainLine = TableLine(
      'Rain',
      unit: 'mm',
      height: 32,
      text: (c) => switch (wet(c)) {
        null => null,
        < 0.05 => '0',
        final v => v.toStringAsFixed(1),
      },
      fill: (c) => (wet(c) ?? 0) < 0.1 ? null : const Color(0xFF2F6FB5),
    );

    var note = '';
    List<TableLine> lines;
    Extra? needs;
    switch (_tab) {
      case DockTab.basic:
        note = 'Fishing is this app\'s own score out of 100 for ${a.spot.method.label.toLowerCase()}.';
        lines = [
          fishing,
          TableLine(
            'Sky',
            height: 36,
            icon: (c) {
              final h = at(c);
              if (h.weatherCode == null) return null;
              final sky = skyWords(h.weatherCode, night: !(scores[h.time]?.daylight ?? true));
              return (
                icon: sky.icon,
                words: sky.words,
                color: switch (sky.icon) {
                  Icons.wb_sunny_rounded => amber,
                  Icons.water_drop_rounded || Icons.thunderstorm_rounded => lagoon,
                  _ => textMain,
                },
              );
            },
          ),
          TableLine('Temp', unit: tempUnit, text: (c) => temp(at(c)) == null ? null : s.tempNumber(temp(at(c))!)),
          rainLine,
          windLine,
          gustLine,
          way,
        ];
        if (m != null) needs = Extra.models;
      case DockTab.sea:
        final tide = range((c) => at(c).seaLevel, 0.05);
        note = !a.forecast.marineAvailable
            ? 'There is no wave forecast for this place.'
            : a.forecast.sheltered
            ? 'These waves are for the open sea about ${a.forecast.waveDistanceKm!.round()} km away. '
                  'Sheltered water is usually calmer.'
            : 'Waves are for open water, not breaking surf. Tide is an ocean model, not a tide table.';
        lines = [
          fishing,
          TableLine(
            'Waves',
            unit: 'm',
            strong: true,
            text: (c) => at(c).waveHeight?.toStringAsFixed(1),
            fill: (c) => tone(MapLayer.waves, at(c).waveHeight),
          ),
          TableLine('Waves from', height: 34, arrow: (c) => at(c).waveDirection),
          TableLine(
            'Swell',
            unit: 'm',
            text: (c) => at(c).swellHeight?.toStringAsFixed(1),
            fill: (c) => tone(MapLayer.swell, at(c).swellHeight),
          ),
          TableLine('Swell from', height: 34, arrow: (c) => at(c).swellDirection),
          TableLine('Swell gap', unit: 's', height: 32, text: (c) => at(c).swellPeriod?.round().toString()),
          TableLine(
            'Tide',
            unit: 'm',
            height: 64,
            text: (c) => at(c).seaLevel?.toStringAsFixed(1),
            curve: CurveLine((c) => at(c).seaLevel, low: tide.low, high: tide.high, color: lagoon),
          ),
          TableLine(
            'Water',
            unit: tempUnit,
            height: 32,
            text: (c) => at(c).seaTemp == null ? null : s.tempNumber(at(c).seaTemp!),
          ),
        ];
      case DockTab.wind:
        note = m == null
            ? 'Likely range covers about four hours in five. Open water is about 10 km out.'
            : 'Straight from ${m.label}, without this app\'s adjustment for the coast.';
        lines = [
          windLine,
          gustLine,
          way,
          if (m == null) ...[
            TableLine(
              'Likely from',
              unit: windUnit,
              height: 32,
              text: (c) => speed(at(c).windLow),
              fill: (c) => tone(MapLayer.wind, at(c).windLow)?.withValues(alpha: 0.45),
            ),
            TableLine(
              'Likely to',
              unit: windUnit,
              height: 32,
              text: (c) => speed(at(c).windHigh),
              fill: (c) => tone(MapLayer.wind, at(c).windHigh)?.withValues(alpha: 0.45),
            ),
            if (a.forecast.coastal)
              TableLine(
                'Open water',
                unit: windUnit,
                text: (c) => speed(at(c).windOpenWater),
                fill: (c) => tone(MapLayer.wind, at(c).windOpenWater),
              ),
            TableLine(
              'Models',
              height: 34,
              icon: (c) => switch (at(c).windAgreement) {
                Agreement.close => (icon: Icons.check_circle_rounded, words: 'agree closely', color: good),
                Agreement.fair => (icon: Icons.check_circle_outline_rounded, words: 'mostly agree', color: textMain),
                Agreement.poor => (icon: Icons.help_outline_rounded, words: 'disagree', color: amber),
                null => null,
              },
            ),
          ],
        ];
        if (m != null) needs = Extra.models;
      case DockTab.meteogram:
        final t = range((c) => temp(at(c)), 1), p = range((c) => at(c).pressure, 1);
        final top = most([for (var c = 0; c < times.length; c++) ...span(c).map(gust)]) ?? 1;
        lines = [
          TableLine(
            'Temp',
            unit: tempUnit,
            height: 76,
            text: (c) => temp(at(c)) == null ? null : s.tempNumber(temp(at(c))!),
            curve: CurveLine((c) => temp(at(c)), low: t.low, high: t.high, color: amber),
          ),
          TableLine(
            'Rain',
            unit: 'mm',
            height: 52,
            text: (c) => (wet(c) ?? 0) < 0.05 ? null : wet(c)!.toStringAsFixed(1),
            curve: CurveLine(wet, low: 0, high: math.max(4, step * 2), color: const Color(0xFF5AA9F0), bars: true),
          ),
          TableLine(
            'Cloud',
            unit: '%',
            height: 32,
            text: (c) => at(c).cloudCover?.round().toString(),
            fill: (c) => Color.lerp(const Color(0x00FFFFFF), const Color(0x66FFFFFF), (at(c).cloudCover ?? 0) / 100),
          ),
          TableLine(
            'Wind and gusts',
            unit: windUnit,
            height: 80,
            text: (c) => speed(wind(at(c))),
            curve: CurveLine(
              (c) => wind(at(c)),
              second: (c) => most(span(c).map(gust)),
              low: 0,
              high: top,
              color: lagoon,
            ),
          ),
          TableLine(
            'Pressure',
            unit: 'hPa',
            height: 64,
            text: (c) => at(c).pressure?.round().toString(),
            curve: CurveLine((c) => at(c).pressure, low: p.low, high: p.high, color: good),
          ),
        ];
        note = 'The fainter wind line is the gusts.';
        if (m != null) needs = Extra.models;
      case DockTab.compare:
        needs = Extra.models;
        final x = _place.extra(Extra.models);
        final variable = const ['wind_speed_10m', 'wind_gusts_10m', 'temperature_2m', 'precipitation'][_compared.index];
        final layer = const [MapLayer.wind, MapLayer.wind, MapLayer.temperature, MapLayer.rain][_compared.index];
        double? value(WeatherModel? w, HourData h) => w == null
            ? switch (_compared) {
                Compared.wind => h.windSpeed,
                Compared.gusts => h.windGusts,
                Compared.temperature => h.airTemp,
                Compared.rain => h.precipitation,
              }
            : x?.at(h.time, '${variable}_${w.id}');
        lines = [
          for (final w in [null, ...WeatherModel.values])
            TableLine(
              w?.label ?? 'nagi',
              unit: w == null ? layer.unitFor(s) : '${w.gridKm} km',
              height: 38,
              strong: w == null,
              text: (c) => value(w, at(c)) == null ? null : layer.number(value(w, at(c))!, s),
              fill: (c) => tone(layer, value(w, at(c))),
            ),
        ];
        note = 'When the rows differ, the forecast is less certain. Kilometres are the size of each model\'s grid.';
      case DockTab.air:
        needs = Extra.air;
        final x = _place.extra(Extra.air);
        TableLine row(String label, String unit, String v, [int digits = 0]) =>
            TableLine(label, unit: unit, height: 34, text: (c) => x?.at(times[c], v)?.toStringAsFixed(digits));
        lines = [
          TableLine(
            'Air quality',
            unit: 'AQI',
            height: 42,
            strong: true,
            text: (c) => x?.at(times[c], 'us_aqi')?.round().toString(),
            fill: (c) => tone(MapLayer.air, x?.at(times[c], 'us_aqi')),
          ),
          row('UV', 'index', 'uv_index'),
          row('Fine dust', 'PM2.5', 'pm2_5'),
          row('Coarse dust', 'PM10', 'pm10'),
          row('Desert dust', 'µg', 'dust'),
          row('Ozone', 'µg', 'ozone'),
        ];
        note =
            'Below 50 is good and above 100 is unhealthy for some people (United States index). '
            'No free pollen forecast covers Australia.';
      case DockTab.airgram:
        needs = Extra.levels;
        final x = _place.extra(Extra.levels);
        lines = [
          for (final (hpa, height) in airLevels)
            TableLine(
              height,
              unit: '$hpa hPa',
              height: 54,
              text: (c) => speed(x?.at(times[c], 'wind_speed_${hpa}hPa')),
              small: (c) => switch (x?.at(times[c], 'temperature_${hpa}hPa')) {
                null => null,
                final v => '${s.tempNumber(v)}°',
              },
              arrow: (c) => x?.at(times[c], 'wind_direction_${hpa}hPa'),
              fill: (c) => tone(MapLayer.wind, x?.at(times[c], 'wind_speed_${hpa}hPa')),
            ),
        ];
        note = 'Wind in $windUnit and temperature at each height above the sea.';
    }

    if (needs != null && _place.extra(needs) == null) {
      final problem = _place.problem(needs);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        child: Center(
          child: problem == null
              ? const CircularProgressIndicator()
              : Column(
                  children: [
                    Text(problem, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: () => _place.want(needs!, again: true), child: const Text('Try again')),
                  ],
                ),
        ),
      );
    }

    final target = widget.time;
    int? selected;
    if (target != null && times.isNotEmpty) {
      final near = times.indexed.reduce(
        (x, y) => y.$2.difference(target).abs() < x.$2.difference(target).abs() ? y : x,
      );
      if (near.$2.difference(target).abs() <= const Duration(hours: 2)) selected = near.$1;
    }
    final windows = [for (final d in a.days) ?d.best];
    final updated = stamp(local(a.forecast.fetchedAt, zone));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.35,
          child: ForecastTable(
            times: times,
            location: zone,
            lines: lines,
            selected: selected,
            onSelect: (c) => widget.onTime(times[c]),
            best: a.expired
                ? const {}
                : {
                    for (final (c, t) in times.indexed)
                      if (windows.any((w) => t.isBefore(w.end) && t.add(Duration(hours: step)).isAfter(w.start))) c,
                  },
            night: {
              for (final (c, t) in times.indexed)
                if (scores[t]?.daylight == false) c,
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Text(
            '$note Shaded columns in coral are recommended times. Updated $updated.',
            style: const TextStyle(fontSize: 13.5, color: textSoft, height: 1.3),
          ),
        ),
      ],
    );
  }
}

/// Shown until a place has been chosen.
class _Start extends StatelessWidget {
  const _Start({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Where do you fish?', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 2),
        const Text('Choose a place, or tap anywhere on the map.', style: TextStyle(fontSize: 16, color: textSoft)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              onPressed: () => addCurrentLocation(context, state),
              icon: const Icon(Icons.my_location_rounded),
              label: const Text('Use my location'),
            ),
            OutlinedButton.icon(
              onPressed: () => openSearch(context, state),
              icon: const Icon(Icons.search_rounded),
              label: const Text('Search for a place'),
            ),
          ],
        ),
      ],
    ),
  );
}
