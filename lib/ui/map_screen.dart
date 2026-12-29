/// The full-screen weather map, with every control floating over it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../data/api.dart';
import '../data/extras.dart';
import '../data/grid.dart';
import '../data/site_maps.dart';
import '../data/wind.dart';
import '../engine/scoring.dart' show compassName;
import '../models/models.dart';
import '../services/app_state.dart';
import '../services/assessment.dart';
import '../services/place.dart';
import 'common.dart';
import 'map/coast.dart';
import 'map/dock.dart';
import 'map/layers.dart';
import 'map/time_bar.dart';
import 'map/weather_layer.dart';
import 'settings_screen.dart' show SettingsButton;
import 'spots.dart';

/// Where map pictures come from. Tests replace it so nothing is downloaded.
TileProvider Function() mapTiles = NetworkTileProvider.new;

/// Turns the pale street map into dark ink on glass: the lighter a pixel, the
/// clearer it becomes, so coasts, roads and names sit over the weather colours.
const _inkOnGlass = ColorFilter.matrix([
  0, 0, 0, 0, 6, //
  0, 0, 0, 0, 24, //
  0, 0, 0, 0, 38, //
  // By the pixel's own alpha, or a tile still loading would be solid ink.
  -0.42, -1.05, -0.2, 1.6, 0,
]);

const _attribution = 'Open-Meteo, © OpenStreetMap';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key, required this.state, this.active = true});
  final AppState state;

  /// False while another tab covers the map.
  final bool active;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _map = MapController();
  final _tiles = mapTiles(), _radarTiles = mapTiles();
  final _held = <GridSource, (GridData, DateTime)>{};

  /// The prepared maps, and the steps of them already read.
  SiteMaps? _maps;
  DateTime? _mapsChecked;
  final _steps = <String, Future<Grid>>{};
  bool _stepping = false;
  MapLayer _layer = MapLayer.wind;
  WeatherModel? _model;
  Grid? _grid;
  ui.Image? _field;
  DateTime? _time;
  bool _loading = false, _ready = false;
  String? _problem;
  LatLng? _picked;
  Timer? _debounce, _play;
  int _request = 0;
  bool _open = false;

  double _dockHeight = 0;

  /// Radar pictures of the last two hours: when, and where they are kept.
  List<(DateTime, String)> _radar = const [];
  int _frame = 0;

  late PlaceForecast _place = PlaceForecast(widget.state);
  int? _spot;

  @override
  void initState() {
    super.initState();
    _spot = widget.state.spot?.id;
    widget.state.addListener(_spotChanged);
  }

  @override
  void dispose() {
    widget.state.removeListener(_spotChanged);
    _debounce?.cancel();
    _play?.cancel();
    _field?.dispose();
    _map.dispose();
    _place.dispose();
    super.dispose();
  }

  void _spotChanged() {
    final s = widget.state.spot;
    if (s?.id == _spot) return;
    _spot = s?.id;
    _setPlace(null);
    if (s != null && _ready) _centre(LatLng(s.latitude, s.longitude), math.max(7, _map.camera.zoom));
  }

  void _setPlace(Spot? pin) {
    final old = _place;
    setState(() => _place = PlaceForecast(widget.state, pin));
    // Its listeners are still attached until this frame is over.
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  /// Centres [at] in the part of the map the panels leave clear.
  void _centre(LatLng at, double zoom) {
    final bottom = _dockHeight + MediaQuery.paddingOf(context).bottom;
    _map.move(at, zoom, offset: Offset(0, (60 - bottom) / 2));
  }

  /// More points where there is more screen, within the free service's limits.
  ({int columns, int rows}) get _shape {
    final size = _map.camera.nonRotatedSize;
    return size.width > size.height ? (columns: 14, rows: 9) : (columns: 8, rows: 12);
  }

  GridBounds _view(MapCamera camera, double pad) {
    final b = camera.visibleBounds;
    final dLat = (b.north - b.south) * pad, dLon = (b.east - b.west) * pad;
    return GridBounds(
      math.min(80, b.north + dLat),
      math.max(-80, b.south - dLat),
      math.max(-179, b.west - dLon),
      math.min(179, b.east + dLon),
    );
  }

  void _moved() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 900), _load);
  }

  /// Fetches only when the view has left the data or zoomed well inside it.
  Future<void> _load({bool force = false}) async {
    if (!mounted) return;
    final source = _layer.source;
    if (source == null) return _loadRadar(force: force);
    if (await _prepared(force: force)) return;
    if (!mounted || _layer.source != source) return;
    final visible = _view(_map.camera, 0);
    final held = _held[source];
    final fresh = held != null && DateTime.now().difference(held.$2) < const Duration(minutes: 30);
    if (!force && fresh && held.$1.bounds.covers(visible) && held.$1.bounds.width < visible.width * 2.6) {
      return _show(held.$1);
    }
    final request = ++_request;
    setState(() {
      _loading = true;
      _problem = null;
    });
    try {
      final bounds = _view(_map.camera, 0.25), shape = _shape;
      final body = await widget.state.api.get(gridUri(source, bounds, columns: shape.columns, rows: shape.rows));
      final data = GridData.parse(source, bounds, body, columns: shape.columns, rows: shape.rows);
      if (!mounted || request != _request) return;
      _held[source] = (data, DateTime.now());
      await _show(data);
    } catch (e) {
      if (mounted && request == _request) setState(() => _problem = '$e');
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  /// Shows the prepared map if there is one. A single model, air quality, or
  /// maps that failed to update fall back on asking the weather service.
  Future<bool> _prepared({bool force = false}) async {
    if (_mapModel != null || _layer.source == GridSource.air) return false;
    final now = DateTime.now(), checked = _mapsChecked;
    if (force || checked == null || now.difference(checked) > const Duration(minutes: 30)) {
      _mapsChecked = now;
      if (_maps == null) setState(() => _loading = true);
      try {
        final maps = SiteMaps.parse(await widget.state.api.get(Uri.parse('${siteMaps}manifest.json')));
        if (maps.version != _maps?.version) _steps.clear();
        _maps = maps;
      } on ApiException {
        // The set already held stays good for a while.
      }
      if (!mounted) return true;
    }
    final maps = _maps;
    if (maps == null || !maps.has(_layer) || now.difference(maps.generated) > const Duration(hours: 18)) return false;
    return _showStep(maps);
  }

  Future<Grid> _step(SiteMaps maps, MapLayer layer, int i) {
    final key = '${layer.name} $i';
    final known = _steps.remove(key);
    // Put back last, so the ones unused for longest go first.
    final step = _steps[key] =
        known ??
        () async {
          final body = await widget.state.api.bytes(maps.uri(layer, i));
          return maps.grid(layer, i, await decodeMap(body));
        }();
    if (_steps.length > 8) _steps.remove(_steps.keys.first);
    return step;
  }

  Future<bool> _showStep(SiteMaps maps) async {
    final layer = _layer, times = maps.times(layer), i = _nearest(times, _time ?? DateTime.now().toUtc());
    final request = ++_request;
    _stepping = true;
    try {
      final grid = await _step(maps, layer, i);
      if (!mounted || request != _request) return true;
      final image = await paintField(grid, i);
      if (!mounted || request != _request) {
        image.dispose();
        return true;
      }
      final old = _field;
      setState(() {
        _grid = grid;
        _field = image;
        _problem = null;
        _time ??= times[i];
      });
      old?.dispose();
      // The next one, so that playing does not wait.
      if (i + 1 < times.length) unawaited(_step(maps, layer, i + 1).then((_) {}, onError: (_) {}));
      return true;
    } on Object {
      _steps.clear();
      if (!mounted || request != _request) return true;
      final shown = _grid;
      if (shown?.only == null || shown!.layer != layer) return false;
      // Go back to the hour on screen, so the clock and the map agree.
      setState(() {
        _stop();
        _time = shown.times[shown.only!];
        _problem = 'That hour could not be downloaded. Check your connection and try again.';
      });
      return true;
    } finally {
      if (request == _request) {
        _stepping = false;
        if (mounted && _loading) setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadRadar({bool force = false}) async {
    if (!force && _radar.isNotEmpty && DateTime.now().toUtc().difference(_radar.last.$1).inMinutes < 12) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _problem = null;
    });
    try {
      final body = await widget.state.api.get(Uri.https('api.rainviewer.com', '/public/weather-maps.json'));
      if (!mounted || request != _request) return;
      final j = jsonDecode(body) as Map<String, dynamic>;
      final past = ((j['radar'] as Map)['past'] as List).cast<Map<String, dynamic>>();
      setState(() {
        _radar = [
          for (final f in past)
            (
              DateTime.fromMillisecondsSinceEpoch((f['time'] as num).toInt() * 1000, isUtc: true),
              '${j['host']}${f['path']}',
            ),
        ];
        _frame = _radar.length - 1;
      });
    } on ApiException catch (e) {
      if (mounted && request == _request) setState(() => _problem = e.message);
    } catch (_) {
      if (mounted && request == _request) setState(() => _problem = 'The radar could not be read.');
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  /// The wind map has only the four models that make up the mix.
  String? get _mapModel => windModels.containsKey(_model?.id) ? _model!.id : null;

  int _nearest(List<DateTime> times, DateTime? to) {
    if (to == null) return 0;
    var best = 0;
    for (var i = 1; i < times.length; i++) {
      if (times[i].difference(to).abs() < times[best].difference(to).abs()) best = i;
    }
    return best;
  }

  Future<void> _show(GridData data) async {
    if (data.source != _layer.source) return;
    final layer = _layer, model = _mapModel, grid = data.layer(layer, model);
    final hour = _nearest(grid.times, _time ?? DateTime.now().toUtc());
    final image = await paintField(grid, hour);
    if (!mounted || layer != _layer || model != _mapModel) return image.dispose();
    final old = _field;
    setState(() {
      _grid = grid;
      _field = image;
      _time ??= grid.times[hour];
    });
    old?.dispose();
  }

  void _setLayer(MapLayer layer) {
    if (layer == _layer) return;
    _stop();
    setState(() {
      _layer = layer;
      _grid = null;
      _problem = null;
    });
    _load();
  }

  void _setModel(WeatherModel? model) {
    setState(() => _model = model);
    _load();
  }

  void _setTime(DateTime time) {
    setState(() => _time = time);
    _load();
  }

  void _stop() {
    _play?.cancel();
    _play = null;
  }

  void _togglePlay() {
    if (_play != null) return setState(_stop);
    final radar = _layer == MapLayer.radar;
    setState(() {
      _play = Timer.periodic(Duration(milliseconds: radar ? 700 : 400), (_) {
        if (!widget.active) return;
        if (radar) {
          if (_radar.isNotEmpty) setState(() => _frame = (_frame + 1) % _radar.length);
          return;
        }
        final times = _grid?.times;
        // On a slow connection, wait for each hour instead of skipping it.
        if (times != null && !_stepping) _setTime(times[(_nearest(times, _time) + 1) % times.length]);
      });
    });
  }

  void _openPin(LatLng p) {
    if (!inAustralia(p.latitude, p.longitude)) {
      return showMessage(context, 'Fishing forecasts cover Australian waters only.');
    }
    final south = p.latitude.abs().toStringAsFixed(2), east = p.longitude.toStringAsFixed(2);
    _setPlace(
      Spot(
        name: 'Pin at $south° S, $east° E',
        latitude: p.latitude,
        longitude: p.longitude,
        favourite: false,
        method: widget.state.spot?.method ?? FishingMethod.beach,
        lastUsed: widget.state.now(),
      ),
    );
    setState(() {
      _open = true;
      _picked = null;
    });
  }

  Future<void> _allLayers() async {
    final chosen = await showModalBottomSheet<MapLayer>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle('Show on the map'),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final l in MapLayer.values)
                  ChoiceChip(
                    selected: l == _layer,
                    showCheckmark: false,
                    onSelected: (_) => Navigator.pop(sheet, l),
                    shape: const StadiumBorder(),
                    side: BorderSide.none,
                    backgroundColor: const Color(0x1FFFFFFF),
                    selectedColor: textMain,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                    avatar: Icon(l.icon, size: 22, color: l == _layer ? ink : lagoon),
                    label: Text(l.label),
                    labelStyle: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: l == _layer ? ink : textMain,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (chosen != null) _setLayer(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final spot = widget.state.spot, pin = _place.pin;
    final size = MediaQuery.sizeOf(context), safe = MediaQuery.paddingOf(context);
    final wide = size.width >= 760;
    final still = MediaQuery.disableAnimationsOf(context);
    final grid = _grid, radar = _layer == MapLayer.radar;
    final zone = locationFor(spot?.timezone ?? 'Australia/Perth');
    final edge = wide ? 14.0 : 8.0;
    final shown = _place.spot;
    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: spot == null ? const LatLng(-27, 134) : LatLng(spot.latitude, spot.longitude),
            initialZoom: spot == null ? (wide ? 4.4 : 3.6) : 7,
            minZoom: 3.2,
            maxZoom: 13,
            // Ink needs something under it until the colours arrive.
            backgroundColor: const Color(0xFF567A96),
            backgroundGridOptions: null,
            interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            onMapReady: () {
              _ready = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                if (spot != null) {
                  _centre(LatLng(spot.latitude, spot.longitude), 7);
                } else {
                  _centre(const LatLng(-27, 134), wide ? 4 : 3.2);
                }
                _load();
              });
            },
            onPositionChanged: (_, _) => _moved(),
            onTap: (_, point) => setState(() => _picked = point),
          ),
          children: [
            if (grid != null && _field != null && !radar)
              WeatherLayer(grid: grid, hour: _nearest(grid.times, _time), field: _field!, still: still),
            if (radar && _radar.isNotEmpty)
              TileLayer(
                urlTemplate: '${_radar[_frame].$2}/256/{z}/{x}/{y}/2/1_1.png',
                maxNativeZoom: 7,
                userAgentPackageName: 'au.fishmate.fishmate',
                tileProvider: _radarTiles,
                tileDisplay: const TileDisplay.instantaneous(opacity: 0.9),
              ),
            CoastLayer(
              value: grid == null || radar ? null : _valueAt,
              pin: shown == null ? null : (shown.latitude, shown.longitude),
            ),
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              minZoom: streetZoom,
              userAgentPackageName: 'au.fishmate.fishmate',
              tileProvider: _tiles,
              tileBuilder: (_, tile, _) => ColorFiltered(colorFilter: _inkOnGlass, child: tile),
            ),
            MarkerLayer(
              markers: [
                if (shown != null)
                  Marker(
                    point: LatLng(shown.latitude, shown.longitude),
                    width: 48,
                    height: 48,
                    alignment: Alignment.topCenter,
                    child: Semantics(
                      label: 'Your spot, ${shown.name}',
                      child: Icon(
                        Icons.location_on,
                        color: pin == null ? dawn : textMain,
                        size: 48,
                        shadows: const [Shadow(blurRadius: 10)],
                      ),
                    ),
                  ),
                if (_picked != null)
                  Marker(
                    point: _picked!,
                    width: 230,
                    height: 130,
                    alignment: Alignment.topCenter,
                    child: _bubble(_picked!),
                  ),
              ],
            ),
          ],
        ),
        ...[
          Positioned(
            top: safe.top + 8,
            left: edge,
            right: edge,
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: _search(spot)),
                  ),
                ),
                const SizedBox(width: 8),
                SettingsButton(state: widget.state),
              ],
            ),
          ),
          Positioned(
            top: safe.top + 74,
            right: edge,
            bottom: _dockHeight + safe.bottom + 14,
            child: LayoutBuilder(builder: (context, box) => _layerButtons(box.maxHeight, wide)),
          ),
          if (_problem != null)
            Positioned(
              top: safe.top + 78,
              left: edge,
              right: 90,
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Slab(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('The map could not be updated. $_problem', textAlign: TextAlign.center),
                          const SizedBox(height: 8),
                          FilledButton(onPressed: () => _load(force: true), child: const Text('Try again')),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: edge,
            right: edge,
            bottom: safe.bottom + (wide ? 12 : 6),
            child: _Measured(
              onHeight: (h) {
                if (mounted && (h - _dockHeight).abs() > 1) setState(() => _dockHeight = h);
              },
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _key(wide),
                    const SizedBox(height: 6),
                    ForecastDock(
                      state: widget.state,
                      place: _place,
                      open: _open,
                      onOpen: (v) => setState(() => _open = v),
                      onUnpin: () => _setPlace(null),
                      model: _model,
                      onModel: _setModel,
                      time: _time,
                      onTime: _setTime,
                      maxHeight: math.max(260, (size.height - safe.vertical) * (wide ? 0.62 : 0.6)),
                      timeBar: TimeBar(
                        times: radar ? [for (final f in _radar) f.$1] : grid?.times ?? const [],
                        index: radar ? _frame : (grid == null ? 0 : _nearest(grid.times, _time)),
                        location: zone,
                        playing: _play != null,
                        loading: _loading,
                        title: radar
                            ? 'Radar, past 2 hours'
                            : '${_layer.label}${_layer.isWind && _mapModel != null ? ', ${_model!.label}' : ''}',
                        onPlay: _togglePlay,
                        onChanged: (i) => radar ? setState(() => _frame = i) : _setTime(grid!.times[i]),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _search(Spot? spot) => Slab(
    child: InkWell(
      onTap: () => spot == null ? openSearch(context, widget.state) : chooseSpot(context, widget.state),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        child: Row(
          children: [
            const Icon(Icons.search_rounded, color: lagoon),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                spot == null ? 'Find a place' : spot.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            if (spot != null && MediaQuery.sizeOf(context).width >= 340)
              const Text('Change', style: TextStyle(fontSize: 15, color: textSoft)),
          ],
        ),
      ),
    ),
  );

  /// As many layers as fit, the chosen one always among them, then the rest.
  Widget _layerButtons(double room, bool wide) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.15,
    child: Builder(
      builder: (context) {
        const order = [
          MapLayer.wind,
          MapLayer.waves,
          MapLayer.radar,
          MapLayer.temperature,
          MapLayer.swell,
          MapLayer.gusts,
          MapLayer.rain,
          MapLayer.seaTemp,
          MapLayer.clouds,
          MapLayer.current,
          MapLayer.pressure,
          MapLayer.air,
        ];
        final each = wide ? 48.0 : 62.0;
        final fit = (room / each).floor().clamp(1, 20);
        final all = fit >= order.length;
        final shown = [...order.take(all ? order.length : math.max(0, fit - 1))];
        if (shown.isNotEmpty && !shown.contains(_layer)) shown.last = _layer;
        final column = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final l in shown) _layerButton(l.label, l.icon, l == _layer, wide, () => _setLayer(l)),
            if (!all) _layerButton('More', Icons.layers_rounded, false, wide, _allLayers),
          ],
        );
        // On a tiny screen with very large text even one button may not fit.
        if (room >= each) return column;
        return SizedBox(
          height: math.max(0, room),
          child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.topRight, child: column),
        );
      },
    ),
  );

  Widget _layerButton(String label, IconData icon, bool on, bool wide, VoidCallback tap) {
    final disc = Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? dawn : const Color(0xF00B2438),
        boxShadow: const [BoxShadow(blurRadius: 8, color: Color(0x4D000814))],
      ),
      child: Icon(icon, size: 24, color: on ? ink : textMain),
    );
    final words = Text(
      label,
      style: TextStyle(
        fontSize: wide ? 15.5 : 12,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: textMain,
        shadows: const [Shadow(blurRadius: 3), Shadow(blurRadius: 8)],
      ),
    );
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: SizedBox(
            height: wide ? 48 : 62,
            child: wide
                ? Row(mainAxisSize: MainAxisSize.min, children: [words, const SizedBox(width: 9), disc])
                : SizedBox(
                    width: 62,
                    child: Column(
                      children: [
                        disc,
                        Flexible(
                          child: FittedBox(fit: BoxFit.scaleDown, child: words),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  /// What the colours mean.
  Widget _key(bool wide) {
    final s = widget.state.settings, radar = _layer == MapLayer.radar;
    // Rain starts invisible, so its key starts at the first visible step.
    final stops = layerStops[_layer]!.sublist(_layer == MapLayer.rain ? 1 : 0);
    final bar = Container(
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: LinearGradient(colors: [for (final x in stops) Color(x.$2).withValues(alpha: 1)]),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          height: 1.6,
          color: textMain,
          shadows: [Shadow(blurRadius: 3), Shadow(blurRadius: 3)],
        ),
        child: MediaQuery.withNoTextScaling(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final word
                  in radar
                      ? const ['Light rain', 'Heavy']
                      : [_layer.unitFor(s), for (final x in stops.skip(1)) _layer.number(x.$1, s)])
                Flexible(
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(word)),
                ),
            ],
          ),
        ),
      ),
    );
    final credit = Text(
      radar ? 'RainViewer, © OpenStreetMap' : _attribution,
      textAlign: TextAlign.right,
      textScaler: TextScaler.noScaling,
      style: const TextStyle(fontSize: 11.5, color: textMain, shadows: [Shadow(blurRadius: 3), Shadow(blurRadius: 5)]),
    );
    if (!wide) {
      return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [credit, const SizedBox(height: 4), bar]);
    }
    return Row(
      children: [
        SizedBox(width: 380, child: bar),
        const SizedBox(width: 12),
        Expanded(child: credit),
      ],
    );
  }

  /// What the map shows at a town, for writing under its name.
  String? _valueAt(double lat, double lon) {
    final g = _grid;
    if (g == null) return null;
    final at = g.bounds.locate(lat, lon), value = g.sample(_nearest(g.times, _time), at.u, at.v);
    if (value == null || (g.layer == MapLayer.rain && value < 0.1)) return null;
    return g.layer.number(value, widget.state.settings);
  }

  Widget _bubble(LatLng p) {
    final g = _grid, s = widget.state.settings;
    var text = 'No value here';
    if (_layer == MapLayer.radar) {
      text = 'Chosen place';
    } else if (g != null) {
      final at = g.bounds.locate(p.latitude, p.longitude), hour = _nearest(g.times, _time);
      final value = g.sample(hour, at.u, at.v);
      if (value != null) {
        text = '${_layer.number(value, s)} ${_layer.unitFor(s)}';
        final flow = g.flow(hour, at.u, at.v);
        if (flow != null) {
          final from = math.atan2(-flow.east, flow.south) * 180 / math.pi;
          text += _layer.goesTowards ? ' towards ${compassName(from + 180)}' : ' from ${compassName(from)}';
        }
      }
    }
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Slab(
            radius: 20,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  FilledButton(
                    style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(150, 44))),
                    onPressed: () => _openPin(p),
                    child: const Text('Forecast here'),
                  ),
                ],
              ),
            ),
          ),
          Container(width: 3, height: 10, color: textMain),
          Container(
            width: 10,
            height: 10,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: textMain),
          ),
        ],
      ),
    );
  }
}

/// Reports its height after each layout, so the map knows what is covered.
class _Measured extends StatefulWidget {
  const _Measured({required this.child, required this.onHeight});
  final Widget child;
  final ValueChanged<double> onHeight;

  @override
  State<_Measured> createState() => _MeasuredState();
}

class _MeasuredState extends State<_Measured> {
  void _report() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) widget.onHeight(context.size?.height ?? 0);
  });

  @override
  Widget build(BuildContext context) {
    _report();
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _report();
        return true;
      },
      child: SizeChangedLayoutNotifier(child: widget.child),
    );
  }
}
