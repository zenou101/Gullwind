/// The wind at a glance: strength, direction, likely range and what is coming.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/grid.dart' show MapLayer;
import '../data/observed.dart';
import '../engine/scoring.dart';
import '../models/models.dart';
import '../services/assessment.dart';
import '../services/format.dart';
import '../services/settings.dart';
import 'common.dart';
import 'map_screen.dart' show layerColor;
import 'sea_panel.dart' show HourScrubber;

/// Sailors' names for wind strength, the way they are used on Australian coasts.
String windName(double kmh) {
  if (kmh < 2) return 'Calm';
  if (kmh < 20) return 'Light';
  if (kmh < 30) return 'Moderate';
  if (kmh < 40) return 'Fresh';
  if (kmh < 62) return 'Strong';
  return 'Gale force';
}

class WindPanel extends StatefulWidget {
  const WindPanel({super.key, required this.a, required this.hours, required this.settings, this.observed, this.start});
  final Assessment a;

  /// Consecutive hours, the first being the one shown until another is touched.
  final List<HourData> hours;
  final Settings settings;
  final ObservedWind? observed;

  /// The hour to open on, instead of the first.
  final DateTime? start;

  @override
  State<WindPanel> createState() => _WindPanelState();
}

class _WindPanelState extends State<WindPanel> {
  late DateTime? _picked = widget.start;

  @override
  Widget build(BuildContext context) {
    final hours = widget.hours.where((h) => h.windSpeed != null).toList();
    if (hours.isEmpty) return const Panel(child: Text('There is no wind forecast here at the moment.'));
    var index = hours.indexWhere((h) => h.time == _picked);
    if (index < 0) index = 0;
    final h = hours[index], s = widget.settings, zone = widget.a.location;
    final speed = h.windSpeed!;
    final t = local(h.time, zone);
    final current = !h.time.isAfter(widget.a.now);
    final from = h.windDirection == null ? '' : ' from the ${compassName(h.windDirection!)}';
    final top = hours.reduce((x, y) => y.windSpeed! > x.windSpeed! ? y : x);
    final o = widget.observed;
    final afloat = widget.a.spot.method.afloat;
    final out = h.windOpenWater;
    const soft = TextStyle(color: textSoft, fontSize: 16);

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        current
                            ? (afloat ? 'Wind on the water now' : 'Wind now')
                            : 'Wind ${whenName(t, widget.a.today)} at ${shortClock(t)}',
                        style: soft,
                      ),
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(
                          text: s.windNumber(speed),
                          children: [
                            TextSpan(
                              text: ' ${s.windUnit.label}',
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: 0),
                            ),
                          ],
                        ),
                        // Already the largest thing here, so it grows less.
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                        style: const TextStyle(
                          fontSize: 56,
                          fontWeight: FontWeight.w800,
                          height: 1.05,
                          letterSpacing: -2,
                        ),
                      ),
                      Text('${windName(speed)}$from', style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
              if (h.windDirection != null)
                WindDial(direction: h.windDirection!, color: layerColor(MapLayer.wind, speed)),
            ],
          ),
          const SizedBox(height: 10),
          if (h.windLow != null && h.windHigh != null)
            Text(
              'Likely ${s.windNumber(h.windLow!)} to ${s.wind(h.windHigh)}, gusts ${s.windNumber(h.windGusts ?? speed)}',
            ),
          const SizedBox(height: 16),
          HourScrubber(
            count: hours.length,
            onPick: (i) => setState(() => _picked = hours[i].time),
            painter: _WindPainter(hours, index),
            label:
                'Wind over the next ${hours.length} hours, strongest ${s.wind(top.windSpeed)} '
                '${dayName(local(top.time, zone), widget.a.today)} at ${shortClock(local(top.time, zone))}',
            times: [for (var i = 0; i < 3; i++) shortClock(local(hours[(hours.length - 1) * i ~/ 2].time, zone))],
          ),
          const SizedBox(height: 12),
          if (h.windSide != null) Text('${h.windSide!.label}.', style: soft),
          if (!afloat && out != null && out >= speed + 5)
            Text('Stronger out on the open water: about ${s.wind(out)}.', style: soft),
          if (h.windAgreement != null) Text('${h.windAgreement!.label}.', style: soft),
          if (o != null && o.isCurrent(widget.a.now))
            Text(
              'Measured ${s.wind(o.speed)}${o.direction == null ? '' : ' from the ${compassName(o.direction!)}'} '
              'at ${o.station}, ${o.distanceKm.round()} km away, at ${clock(local(o.time, zone))}.'
              '${widget.a.forecast.coastal && o.distanceKm > 3 ? ' It is often windier by the water.' : ''}',
              style: soft,
            ),
        ],
      ),
    );
  }
}

/// A compass whose arrow points the way the wind is blowing.
class WindDial extends StatelessWidget {
  const WindDial({super.key, required this.direction, required this.color, this.size = 104});
  final double direction;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: _DialPainter(direction, color)),
  );
}

class _DialPainter extends CustomPainter {
  _DialPainter(this.direction, this.color);
  final double direction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    canvas.translate(r, r);
    for (var i = 0; i < 24; i++) {
      final main = i % 6 == 0;
      final a = i * math.pi / 12;
      final out = Offset(math.sin(a), -math.cos(a));
      canvas.drawLine(
        out * (r - (main ? 9 : 5)),
        out * (r - 1),
        Paint()
          ..color = Colors.white.withValues(alpha: main ? 0.7 : 0.25)
          ..strokeWidth = main ? 2.5 : 1.5
          ..strokeCap = StrokeCap.round,
      );
    }
    final north = TextPainter(
      text: const TextSpan(
        text: 'N',
        style: TextStyle(color: textSoft, fontSize: 13, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    north.paint(canvas, Offset(-north.width / 2, -r + 10));
    canvas.rotate((direction + 180) * math.pi / 180);
    final l = r * 0.52;
    canvas.drawPath(
      Path()
        ..moveTo(0, -l)
        ..lineTo(l * 0.62, l * 0.8)
        ..lineTo(0, l * 0.42)
        ..lineTo(-l * 0.62, l * 0.8)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.direction != direction || old.color != color;
}

/// The forecast line inside its likely range, coloured by strength.
class _WindPainter extends CustomPainter {
  _WindPainter(this.hours, this.selected);
  final List<HourData> hours;
  final int selected;

  @override
  void paint(Canvas canvas, Size size) {
    if (hours.length < 2) return;
    final top = math.max(30.0, hours.map((h) => h.windHigh ?? h.windSpeed!).reduce(math.max) * 1.05);
    double x(int i) => size.width * i / (hours.length - 1);
    double y(double v) => size.height - (size.height - 4) * v / top;

    final band = Path()..moveTo(0, y(hours.first.windHigh ?? hours.first.windSpeed!));
    for (var i = 1; i < hours.length; i++) {
      band.lineTo(x(i), y(hours[i].windHigh ?? hours[i].windSpeed!));
    }
    for (var i = hours.length - 1; i >= 0; i--) {
      band.lineTo(x(i), y(hours[i].windLow ?? hours[i].windSpeed!));
    }
    canvas.drawPath(band..close(), Paint()..color = const Color(0x1FFFFFFF));

    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), Paint()..color = const Color(0x33FFFFFF));
    for (var i = 1; i < hours.length; i++) {
      final a = hours[i - 1].windSpeed!, b = hours[i].windSpeed!;
      canvas.drawLine(
        Offset(x(i - 1), y(a)),
        Offset(x(i), y(b)),
        Paint()
          ..color = layerColor(MapLayer.wind, (a + b) / 2)
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      );
    }
    final at = Offset(x(selected), y(hours[selected].windSpeed!));
    canvas.drawLine(
      Offset(at.dx, 0),
      Offset(at.dx, size.height),
      Paint()
        ..color = const Color(0x66FFFFFF)
        ..strokeWidth = 1.5,
    );
    canvas.drawCircle(at, 8, Paint()..color = textMain);
    canvas.drawCircle(at, 5, Paint()..color = layerColor(MapLayer.wind, hours[selected].windSpeed!));
  }

  @override
  bool shouldRepaint(_WindPainter old) => old.hours != hours || old.selected != selected;
}

/// A day's wind as one coloured bar, so days can be compared at a glance.
class WindStrip extends StatelessWidget {
  const WindStrip({super.key, required this.hours});
  final List<HourData> hours;

  @override
  Widget build(BuildContext context) {
    final colors = [
      for (final h in hours) h.windSpeed == null ? const Color(0x22FFFFFF) : layerColor(MapLayer.wind, h.windSpeed!),
    ];
    if (colors.isEmpty) return const SizedBox(height: 10);
    // One gradient, because separate boxes show hairline seams between them.
    return ExcludeSemantics(
      child: Container(
        height: 10,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          gradient: LinearGradient(colors: colors.length == 1 ? [colors.first, colors.first] : colors),
        ),
      ),
    );
  }
}
