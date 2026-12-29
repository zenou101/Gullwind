/// The moving weather drawn over the map: colour for strength, streaks for
/// direction.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/grid.dart';
import 'layers.dart';

/// Pixels drawn between two neighbouring grid points. Values are blended
/// before they are coloured, which gives clean bands instead of muddy ones.
const _coarse = 10;

Future<ui.Image> paintField(Grid g, int hour) {
  final detail = g.columns > 100 ? 1 : _coarse;
  final width = (g.columns - 1) * detail + 1, height = (g.rows - 1) * detail + 1;
  final pixels = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final value = g.sample(hour, x / (width - 1), y / (height - 1));
      if (value == null) continue;
      final c = layerColor(g.layer, value);
      final i = (y * width + x) * 4;
      // Premultiplied, as the decoder expects.
      pixels[i] = (c.r * c.a * 255).round();
      pixels[i + 1] = (c.g * c.a * 255).round();
      pixels[i + 2] = (c.b * c.a * 255).round();
      pixels[i + 3] = (c.a * 255).round();
    }
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(pixels, width, height, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// The colour field and, for wind and waves, the drifting streaks.
class WeatherLayer extends StatefulWidget {
  const WeatherLayer({super.key, required this.grid, required this.hour, required this.field, required this.still});
  final Grid grid;
  final int hour;
  final ui.Image field;
  final bool still;

  @override
  State<WeatherLayer> createState() => _WeatherLayerState();
}

class _Particle {
  final trail = <Offset>[];
  int age = 0;
}

class _WeatherLayerState extends State<WeatherLayer> with SingleTickerProviderStateMixin {
  static const _length = 14, _life = 90;
  final _random = math.Random();
  final _particles = <_Particle>[];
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
  void didUpdateWidget(WeatherLayer old) {
    super.didUpdateWidget(old);
    if (old.grid.layer != widget.grid.layer || old.grid.bounds != widget.grid.bounds) {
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
    // As dense on a desktop as on a phone, within reason.
    final wanted = (_screen.width * _screen.height / 1500).clamp(220, 1000).round();
    while (_particles.length < wanted) {
      _particles.add(_Particle());
    }
    if (_particles.length > wanted) _particles.length = wanted;
    final visible = Rect.fromLTRB(
      ((0 - _area.left) / _area.width).clamp(0, 1),
      ((0 - _area.top) / _area.height).clamp(0, 1),
      ((_screen.width - _area.left) / _area.width).clamp(0, 1),
      ((_screen.height - _area.top) / _area.height).clamp(0, 1),
    );
    // Screen pixels a second for each km/h of wind or metre of wave.
    final scale = widget.grid.layer == MapLayer.current
        ? 14.0
        : widget.grid.layer.marine
        ? 11.0
        : 1.4;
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
        ..color = const Color(0xF2000000),
    );
    Offset place(Offset f) => Offset(area.left + f.dx * area.width, area.top + f.dy * area.height);
    // Three strengths, tail to head, give each streak a sense of direction.
    final bands = [<Offset>[], <Offset>[], <Offset>[]];
    for (final p in particles) {
      final n = p.trail.length;
      for (var i = 1; i < n; i++) {
        bands[((i + 14 - n) * 3 ~/ 14).clamp(0, 2)]
          ..add(place(p.trail[i - 1]))
          ..add(place(p.trail[i]));
      }
    }
    for (var i = 0; i < 3; i++) {
      canvas.drawPoints(
        ui.PointMode.lines,
        bands[i],
        Paint()
          ..color = Colors.white.withValues(alpha: const [0.16, 0.4, 0.85][i])
          ..strokeWidth = 1.1 + i * 0.35
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_WeatherPainter old) => old.field != field || old.area != area;
}
