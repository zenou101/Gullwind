/// A painted view of the sea at the spot, driven by its own forecast: the sky
/// follows the sun, moon and cloud, and the swell grows with the waves.
library;

import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/astro.dart';
import '../models/models.dart';
import 'common.dart';

class SeaLook {
  const SeaLook({
    this.sun = 40,
    this.moon = -10,
    this.moonPhase = 0.5,
    this.cloud = 0.2,
    this.rain = 0,
    this.wave = 0.8,
    this.period = 9,
    this.wind = 12,
  });

  /// The look of [h] at a place. Missing values fall back to a calm, fair day.
  factory SeaLook.at(DateTime time, double lat, double lon, [HourData? h]) => SeaLook(
    sun: sunAltitude(time, lat, lon),
    moon: moonAltitude(time, lat, lon),
    moonPhase: moonInfo(time).phase,
    cloud: ((h?.cloudCover ?? 20) / 100).clamp(0, 1),
    rain: h?.precipitation ?? 0,
    wave: h?.waveHeight ?? 0.5,
    period: h?.wavePeriod ?? 8,
    wind: h?.windSpeed ?? 12,
  );

  /// Degrees above the horizon.
  final double sun, moon;

  /// 0 new, 0.5 full.
  final double moonPhase;

  /// 0 clear to 1 overcast.
  final double cloud;

  /// Millimetres in the hour, metres, seconds and km/h.
  final double rain, wave, period, wind;

  double get night => ((-sun - 6) / 8).clamp(0, 1).toDouble();

  /// Top, middle and horizon. The middle stays dark enough for white text.
  List<Color> get sky {
    const stops = [
      (-14.0, [Color(0xFF040A1A), Color(0xFF0A1A35), Color(0xFF1C3C5C)]),
      (-6.0, [Color(0xFF13204A), Color(0xFF46406F), Color(0xFFDB8A74)]),
      (2.0, [Color(0xFF1B3F72), Color(0xFF6A5C84), Color(0xFFFFB98A)]),
      (14.0, [Color(0xFF0E4682), Color(0xFF226CA6), Color(0xFF9FD3E6)]),
    ];
    var clear = sun <= stops.first.$1 ? stops.first.$2 : stops.last.$2;
    for (var i = 1; i < stops.length; i++) {
      final (from, a) = stops[i - 1];
      final (to, b) = stops[i];
      if (sun > from && sun <= to) {
        clear = [for (var c = 0; c < 3; c++) Color.lerp(a[c], b[c], (sun - from) / (to - from))!];
      }
    }
    const overcast = [Color(0xFF33475B), Color(0xFF4C6073), Color(0xFFA9B8C2)];
    const darkCloud = [Color(0xFF070D18), Color(0xFF111D2E), Color(0xFF24364A)];
    final grey = ((cloud - 0.5) * 1.7).clamp(0, 0.85).toDouble();
    return [for (var c = 0; c < 3; c++) Color.lerp(clear[c], Color.lerp(overcast[c], darkCloud[c], night), grey)!];
  }
}

/// [child] sits on the sky; the bottom [sea] pixels are open water that ends
/// in the page colour, so whatever follows reads as below the surface.
class SeaScene extends StatefulWidget {
  const SeaScene({super.key, required this.look, required this.child, this.sea = 84, this.gap = 76});
  final SeaLook look;
  final Widget child;
  final double sea;

  /// Empty sky kept above the horizon for the sun or moon.
  final double gap;

  @override
  State<SeaScene> createState() => _SeaSceneState();
}

class _SeaSceneState extends State<SeaScene> with SingleTickerProviderStateMixin {
  final _seconds = ValueNotifier(4.0);
  late final Ticker _ticker = createTicker((elapsed) {
    final t = 4 + elapsed.inMicroseconds / 1e6;
    // 30 frames a second is smooth enough and easier on the battery.
    if (t - _seconds.value >= 0.033) _seconds.value = t;
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still && _ticker.isActive) _ticker.stop();
    if (!still && !_ticker.isActive) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: RepaintBoundary(
          child: CustomPaint(painter: _ScenePainter(widget.look, widget.sea, widget.gap, _seconds)),
        ),
      ),
      Padding(
        padding: EdgeInsets.only(bottom: widget.sea + widget.gap),
        child: DefaultTextStyle.merge(
          style: const TextStyle(shadows: [Shadow(blurRadius: 14, color: Color(0x73000000))]),
          child: widget.child,
        ),
      ),
    ],
  );
}

/// Fades a dark strip in behind the clock and battery once [child] scrolls.
class StatusStrip extends StatefulWidget {
  const StatusStrip({super.key, required this.child});
  final Widget child;

  @override
  State<StatusStrip> createState() => _StatusStripState();
}

class _StatusStripState extends State<StatusStrip> {
  bool _scrolled = false;

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
    onNotification: (n) {
      final scrolled = n.metrics.pixels > 4;
      if (n.depth == 0 && n.metrics.axis == Axis.vertical && scrolled != _scrolled) {
        setState(() => _scrolled = scrolled);
      }
      return false;
    },
    child: Stack(
      children: [
        widget.child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: MediaQuery.paddingOf(context).top,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _scrolled ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: const ColoredBox(color: background),
            ),
          ),
        ),
      ],
    ),
  );
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.look, this.sea, this.gap, this.seconds) : super(repaint: seconds);
  final SeaLook look;
  final double sea, gap;
  final ValueNotifier<double> seconds;

  static double _noise(int seed) {
    final v = math.sin(seed * 127.1) * 43758.5453;
    return v - v.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = seconds.value, w = size.width, horizon = size.height - sea;
    final sky = look.sky;
    // Two pixels over the edge, so no seam shows against the page below.
    canvas.clipRect(Rect.fromLTRB(0, 0, w, size.height + 2));
    // Two plain fades that overlap. A single three-colour one leaves a hairline
    // at its middle stop on some phones.
    final middle = (horizon * 0.66).roundToDouble();
    void fade(double top, double bottom, double to, Color a, Color b) {
      canvas.drawRect(
        Rect.fromLTRB(0, top, w, to),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [a, b],
          ).createShader(Rect.fromLTRB(0, top, w, bottom)),
      );
    }

    fade(0, middle, middle + 2, sky[0], sky[1]);
    fade(middle, horizon + 6, horizon + 30, sky[1], sky[2]);
    _stars(canvas, w, horizon);
    _sunAndMoon(canvas, w, horizon);
    _clouds(canvas, w, horizon, t);
    _rain(canvas, w, horizon, t);
    _water(canvas, w, horizon, size.height, t, sky[2]);
  }

  void _stars(Canvas canvas, double w, double horizon) {
    final alpha = look.night * (1 - look.cloud) * 0.8;
    if (alpha <= 0.02) return;
    for (var i = 0; i < 30; i++) {
      canvas.drawCircle(
        // Kept to the open sky: behind words they read as stray full stops.
        Offset(_noise(i) * w, horizon - 14 - _noise(i + 90) * gap),
        0.6 + _noise(i + 40),
        Paint()..color = Colors.white.withValues(alpha: alpha * (0.35 + 0.65 * _noise(i + 7))),
      );
    }
  }

  void _sunAndMoon(Canvas canvas, double w, double horizon) {
    final x = w * 0.78, clear = 1 - look.cloud * 0.75;
    void glow(Offset at, double r, Color c, double alpha) => canvas.drawCircle(
      at,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            c.withValues(alpha: alpha),
            c.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: at, radius: r)),
    );
    if (look.sun > 24) {
      // High sun is above the picture: only its light shows.
      glow(Offset(w * 0.95, 0), w * 0.8, Colors.white, 0.28 * clear);
    } else if (look.sun > -4) {
      final at = Offset(x, horizon - look.sun * 2.4 - 4);
      glow(at, 150, const Color(0xFFFFD9A0), 0.6 * clear);
      canvas.drawCircle(at, 25, Paint()..color = const Color(0xFFFFF1D0).withValues(alpha: 0.25 + 0.75 * clear));
    }
    if (look.moon > 0 && look.sun < -2) {
      final at = Offset(x, horizon - 16 - math.min(24, look.moon) * 1.6);
      glow(at, 80, const Color(0xFFDDE9FF), 0.22 * clear);
      _moon(canvas, at, 17, clear);
    }
  }

  /// Lit on the left while waxing, as seen from Australia.
  void _moon(Canvas canvas, Offset at, double r, double clear) {
    final waxing = look.moonPhase < 0.5;
    final lit = (1 - math.cos(look.moonPhase * 2 * math.pi)) / 2;
    final bulge = r * (1 - 2 * lit).abs();
    final disc = Rect.fromCircle(center: at, radius: r);
    canvas.drawCircle(at, r, Paint()..color = Colors.white.withValues(alpha: 0.1));
    final half = Path()..addArc(disc, waxing ? math.pi / 2 : -math.pi / 2, math.pi);
    final oval = Path()..addOval(Rect.fromCenter(center: at, width: bulge * 2, height: r * 2));
    canvas.drawPath(
      Path.combine(lit > 0.5 ? PathOperation.union : PathOperation.difference, half, oval),
      Paint()..color = const Color(0xFFF2F6FF).withValues(alpha: 0.3 + 0.7 * clear),
    );
  }

  void _clouds(Canvas canvas, double w, double horizon, double t) {
    final count = (look.cloud * 7).round();
    final color = Color.lerp(
      Colors.white,
      const Color(0xFF3A4C62),
      look.night * 0.8,
    )!.withValues(alpha: 0.10 + look.cloud * 0.06);
    final paint = Paint()
      ..color = color
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    for (var i = 0; i < count; i++) {
      final span = w + 260, s = 0.7 + _noise(i + 20) * 0.7;
      final x = (_noise(i + 3) * span + t * (1 + look.wind * 0.12)) % span - 130;
      final y = horizon * (0.08 + 0.8 * _noise(i + 11));
      for (final (dx, dy, rw, rh) in const [
        (0.0, 0.0, 130.0, 26.0),
        (-28.0, -12.0, 66.0, 34.0),
        (24.0, -9.0, 76.0, 30.0),
      ]) {
        canvas.drawOval(Rect.fromCenter(center: Offset(x + dx * s, y + dy * s), width: rw * s, height: rh * s), paint);
      }
    }
  }

  void _rain(Canvas canvas, double w, double horizon, double t) {
    if (look.rain < 0.2) return;
    final count = (30 + look.rain * 18).clamp(30, 130).round();
    final lean = (look.wind * 0.35).clamp(2, 16).toDouble();
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.24)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < count; i++) {
      final y = (_noise(i) + t * (1.1 + _noise(i + 5) * 0.5)) % 1 * horizon;
      final x = (_noise(i + 60) * (w + 40) + y * lean / 40) % (w + 40) - 20;
      canvas.drawLine(Offset(x, y), Offset(x + lean / 2, y + 15), paint);
    }
  }

  void _water(Canvas canvas, double w, double horizon, double bottom, double t, Color light) {
    final height = look.wave.clamp(0, 4).toDouble();
    final length = (look.period / 9).clamp(0.6, 1.5).toDouble();
    final far = Color.lerp(
      Color.lerp(const Color(0xFF1D7C94), light, 0.28),
      const Color(0xFF0B2A40),
      look.night * 0.8,
    )!;
    double surface(int k, double x) {
      final amp = (2.2 + 4.2 * height) * (0.45 + 0.2 * k);
      final wave = 2 * math.pi / ((120 + 62 * k) * length);
      final run = x * wave - t * (0.5 + 0.12 * k) / length + k * 1.9;
      // The second harmonic narrows the crests, as in real swell.
      return horizon + 8 + sea * 0.21 * k - amp * (math.sin(run) + 0.22 * math.cos(2 * run));
    }

    for (var k = 0; k < 4; k++) {
      // Only the last wave, in the page colour, reaches the edge.
      final end = k == 3 ? bottom + 2 : bottom - 6;
      final top = Path()..moveTo(0, surface(k, 0));
      for (var x = 6.0; x < w + 6; x += 6) {
        top.lineTo(x, surface(k, x));
      }
      final body = Path.from(top)
        ..lineTo(w + 6, end)
        ..lineTo(0, end)
        ..close();
      if (k == 3) {
        final x = w * 0.2;
        _float(canvas, Offset(x, surface(2, x)), surface(2, x + 8) - surface(2, x - 8));
      }
      canvas.drawPath(body, Paint()..color = Color.lerp(far, background, k / 3)!);
      canvas.drawPath(
        top,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = Colors.white.withValues(alpha: 0.26 - k * 0.055),
      );
    }
  }

  /// A fishing float riding the swell.
  void _float(Canvas canvas, Offset at, double slope) {
    canvas
      ..save()
      ..translate(at.dx, at.dy + 1)
      ..rotate(math.atan2(slope, 16) * 0.8 + 0.12);
    final stem = Paint()
      ..color = const Color(0xFFFFF4E8)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(0, -10), const Offset(0, -25), stem);
    canvas.drawCircle(const Offset(0, -26), 3.4, Paint()..color = dawn);
    final ball = Rect.fromCircle(center: Offset.zero, radius: 11);
    canvas.drawArc(ball, math.pi, math.pi, true, Paint()..color = const Color(0xFFFF6A4D));
    canvas.drawArc(ball, 0, math.pi, true, Paint()..color = const Color(0xFFFFF4E8));
    canvas.drawLine(
      const Offset(-11, 0),
      const Offset(11, 0),
      Paint()
        ..color = const Color(0xFF3B1D18)
        ..strokeWidth = 1.6,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.look != look || old.sea != sea;
}
