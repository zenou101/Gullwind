/// Animated weather map: colour shows strength, moving streaks show direction.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../data/grid.dart';
import '../engine/scoring.dart' show compassName;
import '../services/app_state.dart';
import '../services/assessment.dart';
import '../services/format.dart';
import 'common.dart';

/// Colour stops for each layer: value, then ARGB.
const _scales = <MapLayer, List<(double, int)>>{
  MapLayer.wind: [
    (0, 0xFF2D5FB0),
    (10, 0xFF1FA6B8),
    (20, 0xFF45C87A),
    (30, 0xFFD9D84E),
    (40, 0xFFF29E45),
    (55, 0xFFE5546B),
    (75, 0xFFB05BD8),
  ],
  MapLayer.waves: [
    (0, 0xFF2D5FB0),
    (0.5, 0xFF1FA6B8),
    (1, 0xFF45C87A),
    (1.5, 0xFFD9D84E),
    (2.5, 0xFFF29E45),
    (4, 0xFFE5546B),
    (6, 0xFFB05BD8),
  ],
  MapLayer.swell: [
    (0, 0xFF2D5FB0),
    (0.5, 0xFF1FA6B8),
    (1, 0xFF45C87A),
    (1.5, 0xFFD9D84E),
    (2.5, 0xFFF29E45),
    (4, 0xFFE5546B),
    (6, 0xFFB05BD8),
  ],
  MapLayer.rain: [
    (0, 0x001FA6B8),
    (0.1, 0x001FA6B8),
    (0.5, 0xB34FC3F7),
    (2, 0xFF2979FF),
    (6, 0xFF7E57C2),
    (12, 0xFFE5546B),
  ],
  MapLayer.temperature: [
    (0, 0xFF5C6BC0),
    (10, 0xFF26A6C9),
    (18, 0xFF45C87A),
    (24, 0xFFD9D84E),
    (30, 0xFFF29E45),
    (38, 0xFFE5546B),
    (45, 0xFF8E2C48),
  ],
};

Color layerColor(MapLayer layer, double value) {
  final stops = _scales[layer]!;
  if (value <= stops.first.$1) return Color(stops.first.$2);
  for (var i = 1; i < stops.length; i++) {
    final (at, argb) = stops[i];
    if (value <= at) {
      final (from, before) = stops[i - 1];
      return Color.lerp(Color(before), Color(argb), (value - from) / (at - from))!;
    }
  }
  return Color(stops.last.$2);
}

class MapScreen extends StatefulWidget {
  const MapScreen({super.key, required this.state});
  final AppState state;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _map = MapController();
  final _cache = <MapLayer, (Grid, DateTime)>{};
  MapLayer _layer = MapLayer.wind;
  Grid? _grid;
  ui.Image? _field;
  int _hour = 0;
  bool _loading = false;
  String? _problem;
  LatLng? _picked;
  Timer? _debounce;
  Timer? _play;
  int _request = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _play?.cancel();
    _field?.dispose();
    _map.dispose();
    super.dispose();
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
    final visible = _view(_map.camera, 0);
    final held = _cache[_layer];
    final fresh = held != null && DateTime.now().difference(held.$2) < const Duration(minutes: 30);
    if (!force && fresh && held.$1.bounds.covers(visible) && held.$1.bounds.width < visible.width * 2.6) {
      if (_grid != held.$1) await _show(held.$1);
      return;
    }
    final request = ++_request;
    final layer = _layer;
    setState(() {
      _loading = true;
      _problem = null;
    });
    try {
      final bounds = _view(_map.camera, 0.3);
      final grid = parseGrid(layer, bounds, await widget.state.api.get(gridUri(layer, bounds)));
      if (!mounted || request != _request) return;
      _cache[layer] = (grid, DateTime.now());
      await _show(grid);
    } catch (e) {
      if (mounted && request == _request) setState(() => _problem = '$e');
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _show(Grid grid) async {
    _hour = math.min(_hour, grid.times.length - 1);
    final image = await _paintField(grid, _hour);
    if (!mounted || grid.layer != _layer) return image.dispose();
    final old = _field;
    setState(() {
      _grid = grid;
      _field = image;
    });
    old?.dispose();
  }

  /// One pixel per grid point; drawing it stretched blends the colours.
  Future<ui.Image> _paintField(Grid g, int hour) {
    final pixels = Uint8List(g.columns * g.rows * 4);
    for (var i = 0; i < g.columns * g.rows; i++) {
      final value = g.values[hour][i];
      if (value == null) continue;
      final c = layerColor(g.layer, value);
      // Premultiplied, as the decoder expects.
      pixels[i * 4] = (c.r * c.a * 255).round();
      pixels[i * 4 + 1] = (c.g * c.a * 255).round();
      pixels[i * 4 + 2] = (c.b * c.a * 255).round();
      pixels[i * 4 + 3] = (c.a * 255).round();
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(pixels, g.columns, g.rows, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  void _setLayer(MapLayer layer) {
    setState(() {
      _layer = layer;
      _grid = null;
      _problem = null;
    });
    _load();
  }

  void _setHour(int hour) {
    final g = _grid;
    if (g == null) return;
    _hour = hour;
    _show(g);
    setState(() {});
  }

  void _togglePlay() {
    if (_play != null) {
      setState(() {
        _play!.cancel();
        _play = null;
      });
      return;
    }
    setState(() {
      _play = Timer.periodic(const Duration(milliseconds: 450), (_) {
        final count = _grid?.times.length ?? 0;
        if (count > 0) _setHour((_hour + 1) % count);
      });
    });
  }

  String _format(double value) => switch (_layer) {
    MapLayer.wind => widget.state.settings.wind(value),
    MapLayer.waves || MapLayer.swell => '${value.toStringAsFixed(1)} m',
    MapLayer.rain => '${value.toStringAsFixed(1)} mm in the hour',
    MapLayer.temperature => widget.state.settings.temp(value),
  };

  String? _readout() {
    final g = _grid, p = _picked;
    if (g == null || p == null) return null;
    final at = g.bounds.locate(p.latitude, p.longitude);
    final value = g.sample(_hour, at.u, at.v);
    if (value == null) return '${_layer.label}: no forecast at this point';
    final flow = g.flow(_hour, at.u, at.v);
    var from = '';
    if (flow != null) {
      final degrees = math.atan2(-flow.east, flow.south) * 180 / math.pi;
      from = ' from the ${compassName(degrees)}';
    }
    return '${_layer.label}: ${_format(value)}$from';
  }

  @override
  Widget build(BuildContext context) {
    final spot = widget.state.spot;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final still = MediaQuery.disableAnimationsOf(context);
    final grid = _grid;
    final readout = _readout();
    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: spot == null ? const LatLng(-27, 134) : LatLng(spot.latitude, spot.longitude),
            initialZoom: spot == null ? 3.6 : 7,
            minZoom: 3.5,
            maxZoom: 12,
            backgroundColor: background,
            interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            onMapReady: () {
              // Centre the spot in the part of the map the panels leave clear:
              // about 60 above and 200 plus the tab bar below.
              if (spot != null) {
                _map.move(LatLng(spot.latitude, spot.longitude), 7, offset: Offset(0, (60 - 200 - bottom) / 2));
              }
              _load();
            },
            onPositionChanged: (_, _) => _moved(),
            onTap: (_, point) => setState(() => _picked = point),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'au.fishmate.fishmate',
              tileBuilder: darkModeTileBuilder,
            ),
            if (grid != null && _field != null) _WeatherLayer(grid: grid, hour: _hour, field: _field!, still: still),
            MarkerLayer(
              markers: [
                if (spot != null)
                  Marker(
                    point: LatLng(spot.latitude, spot.longitude),
                    width: 48,
                    height: 48,
                    alignment: Alignment.topCenter,
                    child: Semantics(
                      label: 'Your spot, ${spot.name}',
                      child: const Icon(Icons.location_on, color: dawn, size: 48, shadows: [Shadow(blurRadius: 8)]),
                    ),
                  ),
                if (_picked != null)
                  Marker(
                    point: _picked!,
                    width: 18,
                    height: 18,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: textMain,
                        boxShadow: [BoxShadow(blurRadius: 6, color: Colors.black)],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        Positioned(
          top: 4,
          left: 10,
          right: 10,
          child: Column(
            children: [
              _LayerPicker(selected: _layer, onSelected: _setLayer),
              if (_problem != null) ...[
                const SizedBox(height: 8),
                Glass(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        Text('The map could not be updated. $_problem', textAlign: TextAlign.center),
                        const SizedBox(height: 8),
                        FilledButton(onPressed: () => _load(force: true), child: const Text('Try again')),
                      ],
                    ),
                  ),
                ),
              ] else if (readout != null) ...[
                const SizedBox(height: 8),
                Glass(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    child: Text(readout, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ],
          ),
        ),
        Positioned(
          left: 10,
          right: 10,
          bottom: bottom + 8,
          child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.4, child: _timeBar(grid)),
        ),
      ],
    );
  }

  Widget _timeBar(Grid? grid) {
    var when = _loading ? 'Loading the map' : 'No map data';
    if (grid != null) {
      final spot = widget.state.spot;
      final zone = locationFor(spot?.timezone);
      final t = local(grid.times[_hour], zone);
      when = '${dayName(DateTime.utc(t.year, t.month, t.day), local(DateTime.now().toUtc(), zone))} ${clock(t)}';
    }
    // Rain starts invisible, so its key starts at the first visible step.
    final stops = _scales[_layer]!.sublist(_layer == MapLayer.rain ? 1 : 0);
    return Glass(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton.filled(
                  tooltip: _play == null ? 'Play forecast' : 'Pause forecast',
                  iconSize: 30,
                  onPressed: grid == null ? null : _togglePlay,
                  icon: Icon(_play == null ? Icons.play_arrow_rounded : Icons.pause_rounded),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(when, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                ),
                if (_loading)
                  const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 3))
                else
                  Text(_layer.unit, style: const TextStyle(color: textSoft)),
              ],
            ),
            Slider(
              value: _hour.toDouble(),
              max: math.max(1, (grid?.times.length ?? gridHours) - 1).toDouble(),
              semanticFormatterCallback: (_) => when,
              onChanged: grid == null ? null : (v) => _setHour(v.round()),
            ),
            Container(
              height: 10,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                gradient: LinearGradient(colors: [for (final s in stops) Color(s.$2)]),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final s in stops.indexed.where((s) => s.$1.isEven).map((s) => s.$2))
                  Text(
                    s.$1 == s.$1.roundToDouble() ? '${s.$1.round()}' : '${s.$1}',
                    style: const TextStyle(fontSize: 13),
                  ),
              ],
            ),
            const Text(
              'Modelled forecast from Open-Meteo. Map © OpenStreetMap contributors.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: textSoft),
            ),
          ],
        ),
      ),
    );
  }
}

class _LayerPicker extends StatelessWidget {
  const _LayerPicker({required this.selected, required this.onSelected});
  final MapLayer selected;
  final ValueChanged<MapLayer> onSelected;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: Glass(
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Row(
          children: [
            for (final layer in MapLayer.values)
              Expanded(
                child: Semantics(
                  selected: layer == selected,
                  button: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => onSelected(layer),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: layer == selected ? textMain : Colors.transparent,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          layer.label,
                          style: TextStyle(fontWeight: FontWeight.w700, color: layer == selected ? ink : textMain),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// The colour field and, for wind and waves, the drifting streaks.
class _WeatherLayer extends StatefulWidget {
  const _WeatherLayer({required this.grid, required this.hour, required this.field, required this.still});
  final Grid grid;
  final int hour;
  final ui.Image field;
  final bool still;

  @override
  State<_WeatherLayer> createState() => _WeatherLayerState();
}

class _Particle {
  final trail = <Offset>[];
  int age = 0;
}

class _WeatherLayerState extends State<_WeatherLayer> with SingleTickerProviderStateMixin {
  static const _count = 240, _length = 12, _life = 90;
  final _random = math.Random();
  final _particles = List.generate(_count, (_) => _Particle());
  final _frame = ValueNotifier(0);
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  Rect _area = Rect.zero;
  Size _screen = Size.zero;

  bool get _moves => !widget.still && widget.grid.directions.isNotEmpty;

  /// What the motionless streaks were last drawn for.
  (Grid, int, Rect)? _drawn;

  @override
  void initState() {
    super.initState();
    if (_moves) _ticker.start();
  }

  @override
  void didUpdateWidget(_WeatherLayer old) {
    super.didUpdateWidget(old);
    if (old.grid != widget.grid) {
      for (final p in _particles) {
        p.trail.clear();
      }
    }
    if (_moves && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!_moves && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    // 30 frames a second is smooth enough and easier on the battery.
    if (elapsed - _last < const Duration(milliseconds: 33)) return;
    final seconds = math.min(0.1, (elapsed - _last).inMicroseconds / 1e6);
    _last = elapsed;
    _advance(seconds);
    _frame.value++;
  }

  /// Particles live in grid fractions so they stay put while the map moves.
  void _advance(double seconds) {
    if (_area.isEmpty) return;
    final visible = Rect.fromLTRB(
      ((0 - _area.left) / _area.width).clamp(0, 1),
      ((0 - _area.top) / _area.height).clamp(0, 1),
      ((_screen.width - _area.left) / _area.width).clamp(0, 1),
      ((_screen.height - _area.top) / _area.height).clamp(0, 1),
    );
    // Screen pixels a second for each km/h of wind or metre of wave.
    final scale = widget.grid.layer.marine ? 11.0 : 1.4;
    for (final p in _particles) {
      final at = p.trail.isEmpty ? null : p.trail.last;
      final flow = at == null ? null : widget.grid.flow(widget.hour, at.dx, at.dy);
      if (at == null || flow == null || ++p.age > _life) {
        p.trail
          ..clear()
          ..add(
            Offset(
              visible.left + _random.nextDouble() * visible.width,
              visible.top + _random.nextDouble() * visible.height,
            ),
          );
        p.age = _random.nextInt(_life ~/ 2);
        continue;
      }
      p.trail.add(at + Offset(flow.east * scale * seconds / _area.width, flow.south * scale * seconds / _area.height));
      if (p.trail.length > _length) p.trail.removeAt(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final b = widget.grid.bounds;
    _area = Rect.fromPoints(
      camera.latLngToScreenOffset(LatLng(b.north, b.west)),
      camera.latLngToScreenOffset(LatLng(b.south, b.east)),
    );
    _screen = camera.nonRotatedSize;
    final wanted = (widget.grid, widget.hour, _area);
    if (!_moves && widget.grid.directions.isNotEmpty && _drawn != wanted) {
      _drawn = wanted;
      for (final p in _particles) {
        p.trail.clear();
      }
      for (var i = 0; i < _length; i++) {
        _advance(0.09);
      }
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(size: Size.infinite, painter: _WeatherPainter(widget.field, _area, _particles, _frame)),
      ),
    );
  }
}

class _WeatherPainter extends CustomPainter {
  _WeatherPainter(this.field, this.area, this.particles, Listenable frame) : super(repaint: frame);
  final ui.Image field;
  final Rect area;
  final List<_Particle> particles;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    // Pixel centres are the grid points, hence the half-pixel inset.
    canvas.drawImageRect(
      field,
      Rect.fromLTWH(0.5, 0.5, field.width - 1, field.height - 1),
      area,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = const Color(0x99000000),
    );
    Offset place(Offset f) => Offset(area.left + f.dx * area.width, area.top + f.dy * area.height);
    // Three strengths, tail to head, give each streak a sense of direction.
    final bands = [<Offset>[], <Offset>[], <Offset>[]];
    for (final p in particles) {
      final n = p.trail.length;
      for (var i = 1; i < n; i++) {
        bands[((i + 12 - n) * 3 ~/ 12).clamp(0, 2)]
          ..add(place(p.trail[i - 1]))
          ..add(place(p.trail[i]));
      }
    }
    for (var i = 0; i < 3; i++) {
      canvas.drawPoints(
        ui.PointMode.lines,
        bands[i],
        Paint()
          ..color = Colors.white.withValues(alpha: const [0.12, 0.3, 0.65][i])
          ..strokeWidth = 1 + i * 0.4
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_WeatherPainter old) => old.field != field || old.area != area;
}
