/// Waves, swell and tide for the hours ahead.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/scoring.dart' show compassName;
import '../models/models.dart';
import '../services/assessment.dart';
import '../services/format.dart';
import 'common.dart';

const waveColor = lagoon;
const swellColor = dawn;

/// Turning points of the modelled sea level. Not a tide table.
List<({DateTime time, double level, bool high})> turningPoints(List<HourData> hours) {
  final out = <({DateTime time, double level, bool high})>[];
  for (var i = 1; i + 1 < hours.length; i++) {
    final a = hours[i - 1].seaLevel, b = hours[i].seaLevel, c = hours[i + 1].seaLevel;
    if (a == null || b == null || c == null) continue;
    if (b > a && b >= c) out.add((time: hours[i].time, level: b, high: true));
    if (b < a && b <= c) out.add((time: hours[i].time, level: b, high: false));
  }
  return out;
}

/// Touch or drag to read any hour. Shared by the wind and sea charts.
class HourScrubber extends StatelessWidget {
  const HourScrubber({
    super.key,
    required this.count,
    required this.onPick,
    required this.painter,
    required this.label,
    required this.times,
    this.height = 132,
  });
  final int count;
  final ValueChanged<int> onPick;
  final CustomPainter painter;

  /// What a screen reader says instead of the picture.
  final String label;

  /// Written under the start, middle and end.
  final List<String> times;
  final double height;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Semantics(
        container: true,
        label: label,
        child: LayoutBuilder(
          builder: (context, box) {
            void pick(double x) => onPick((x / box.maxWidth * (count - 1)).round().clamp(0, count - 1));
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => pick(d.localPosition.dx),
              onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
              child: SizedBox(
                height: height,
                width: double.infinity,
                child: CustomPaint(painter: painter),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 6),
      ExcludeSemantics(
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [for (final t in times) Text(t, style: const TextStyle(color: textSoft, fontSize: 14))],
          ),
        ),
      ),
    ],
  );
}

class SeaPanel extends StatefulWidget {
  const SeaPanel({super.key, required this.a, required this.hours, this.start, this.onRetry});
  final Assessment a;
  final List<HourData> hours;

  /// The hour to open on, instead of the first.
  final DateTime? start;
  final VoidCallback? onRetry;

  @override
  State<SeaPanel> createState() => _SeaPanelState();
}

class _SeaPanelState extends State<SeaPanel> {
  late DateTime? _picked = widget.start;

  @override
  Widget build(BuildContext context) {
    final a = widget.a, f = a.forecast;
    final hours = widget.hours.where((h) => h.waveHeight != null || h.swellHeight != null).toList();
    if (hours.isEmpty) return _missing(f);
    var index = hours.indexWhere((h) => h.time == _picked);
    if (index < 0) index = 0;
    final h = hours[index];
    final t = local(h.time, a.location);
    final current = !h.time.isAfter(a.now);
    final second = h.waveHeightSecond;
    String metres(double? v) => v == null ? '–' : v.toStringAsFixed(1);
    final top = hours.reduce((x, y) => (y.waveHeight ?? 0) > (x.waveHeight ?? 0) ? y : x);
    final turns = turningPoints(widget.hours).take(2).toList();
    String at(DateTime time) => shortClock(local(time, a.location));

    Widget value(String label, Color color, double? v, double? period) => MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(label, style: const TextStyle(color: textSoft, fontSize: 17)),
            ],
          ),
          BigValue(metres(v), 'm', size: 42),
          if (period != null) Text('${period.round()} seconds apart', style: const TextStyle(fontSize: 16)),
        ],
      ),
    );

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            current ? 'Sea now' : 'Sea ${whenName(t, a.today)} at ${shortClock(t)}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 34,
            runSpacing: 14,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              value('Waves', waveColor, h.waveHeight, h.wavePeakPeriod ?? h.wavePeriod),
              value('Swell', swellColor, h.swellHeight, h.swellPeriod),
            ],
          ),
          if (h.swellDirection != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  FlowArrow(h.swellDirection!, size: 24, color: swellColor),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Swell from the ${compassName(h.swellDirection!)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          HourScrubber(
            count: hours.length,
            onPick: (i) => setState(() => _picked = hours[i].time),
            painter: _SeaPainter(hours, index),
            label:
                'Waves and swell over the next ${hours.length} hours, highest ${metres(top.waveHeight)} metres '
                '${dayName(local(top.time, a.location), a.today)} at ${at(top.time)}',
            times: [at(hours.first.time), at(hours[(hours.length - 1) ~/ 2].time), at(hours.last.time)],
          ),
          if (turns.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Modelled tide: ${turns.map((p) => '${p.high ? 'high' : 'low'} around ${at(p.time)}').join(', ')}.',
              style: const TextStyle(fontSize: 17),
            ),
          ],
          _note(
            f.sheltered
                ? 'These waves are for the open sea, about ${f.waveDistanceKm!.round()} km away with land in between. '
                      'There is no forecast for the sheltered water here, which is usually much calmer.'
                : f.wavesFromAfar
                ? 'These waves are for the nearest open water, about ${f.waveDistanceKm!.round()} km away. '
                      'Sheltered water is usually calmer.'
                : 'Height in open water, not surf: waves can stand up higher where they break.',
          ),
          if (second != null && h.waveHeight != null && (second - h.waveHeight!).abs() >= 0.3)
            _note('A second wave forecast says ${metres(second)} m.'),
          if (f.seaKeptFrom != null)
            _note(
              'The sea forecast could not be updated. This one is from ${stamp(local(f.seaKeptFrom!, a.location))}.',
            ),
        ],
      ),
    );
  }

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Text(text, style: const TextStyle(color: textSoft, fontSize: 16)),
  );

  Widget _missing(Forecast f) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Waves and swell', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          f.seaIncomplete
              ? 'The sea forecast could not be downloaded.'
              : 'There is no open water with a wave forecast within 65 km of this spot.',
        ),
        const SizedBox(height: 6),
        const Text(
          'Nothing has been guessed in its place, and the rating is held down because of it.',
          style: TextStyle(color: textSoft, fontSize: 16),
        ),
        if (f.seaIncomplete && widget.onRetry != null) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: widget.onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ],
      ],
    ),
  );
}

class _SeaPainter extends CustomPainter {
  _SeaPainter(this.hours, this.selected);
  final List<HourData> hours;
  final int selected;

  @override
  void paint(Canvas canvas, Size size) {
    if (hours.length < 2) return;
    final peak = hours.map((h) => math.max(h.waveHeight ?? 0, h.swellHeight ?? 0)).reduce(math.max);
    final top = math.max(1.0, peak * 1.15);
    double x(int i) => size.width * i / (hours.length - 1);
    double y(double v) => size.height - (size.height - 4) * v / top;

    /// Unbroken runs only: a gap in the data stays a gap.
    void series(double? Function(HourData) of, Color color, {bool fill = false}) {
      var i = 0;
      while (i < hours.length) {
        if (of(hours[i]) == null) {
          i++;
          continue;
        }
        final from = i;
        final line = Path()..moveTo(x(i), y(of(hours[i])!));
        while (i + 1 < hours.length && of(hours[i + 1]) != null) {
          final mid = (x(i) + x(i + 1)) / 2, a = y(of(hours[i])!), b = y(of(hours[i + 1])!);
          line.cubicTo(mid, a, mid, b, x(i + 1), b);
          i++;
        }
        if (fill) {
          canvas.drawPath(
            Path.from(line)
              ..lineTo(x(i), size.height)
              ..lineTo(x(from), size.height)
              ..close(),
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [color.withValues(alpha: 0.42), color.withValues(alpha: 0.04)],
              ).createShader(Offset.zero & size),
          );
        }
        canvas.drawPath(
          line,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.5
            ..strokeCap = StrokeCap.round,
        );
        i++;
      }
    }

    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), Paint()..color = const Color(0x33FFFFFF));
    series((h) => h.waveHeight, waveColor, fill: true);
    series((h) => h.swellHeight, swellColor);
    canvas.drawLine(
      Offset(x(selected), 0),
      Offset(x(selected), size.height),
      Paint()
        ..color = const Color(0x66FFFFFF)
        ..strokeWidth = 1.5,
    );
    for (final (v, c) in [(hours[selected].waveHeight, waveColor), (hours[selected].swellHeight, swellColor)]) {
      if (v == null) continue;
      canvas.drawCircle(Offset(x(selected), y(v)), 7, Paint()..color = textMain);
      canvas.drawCircle(Offset(x(selected), y(v)), 4.5, Paint()..color = c);
    }
  }

  @override
  bool shouldRepaint(_SeaPainter old) => old.hours != hours || old.selected != selected;
}
