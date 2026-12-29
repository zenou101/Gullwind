/// A forecast laid out like a timetable: hours across, measurements down.
library;

import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../engine/scoring.dart';
import '../../services/format.dart';
import '../common.dart';
import 'layers.dart';

/// One row. Everything is asked for by column number.
class TableLine {
  const TableLine(
    this.label, {
    this.unit = '',
    this.height = 36,
    this.text,
    this.small,
    this.fill,
    this.arrow,
    this.icon,
    this.pill = false,
    this.curve,
    this.strong = false,
  });
  final String label, unit;
  final double height;
  final String? Function(int i)? text;

  /// A second, smaller line under [text].
  final String? Function(int i)? small;
  final Color? Function(int i)? fill;

  /// Degrees the arrow comes from.
  final double? Function(int i)? arrow;
  final ({IconData icon, String words, Color color})? Function(int i)? icon;

  /// Draws the fill as a rounded badge instead of a full cell.
  final bool pill;
  final CurveLine? curve;
  final bool strong;

  String? say(int i) {
    final parts = [
      ?text?.call(i),
      if (icon != null) ?icon!(i)?.words,
      if (arrow?.call(i) case final from?) 'from the ${compassName(from)}',
    ];
    return parts.isEmpty ? null : '$label ${parts.join(' ')} $unit'.trim();
  }
}

/// A chart drawn piece by piece, one piece to a column.
class CurveLine {
  const CurveLine(
    this.value, {
    required this.low,
    required this.high,
    required this.color,
    this.bars = false,
    this.second,
  });
  final double? Function(int i) value;

  /// A fainter line over the first, such as gusts over wind.
  final double? Function(int i)? second;
  final double low, high;
  final Color color;
  final bool bars;
}

class ForecastTable extends StatefulWidget {
  const ForecastTable({
    super.key,
    required this.times,
    required this.location,
    required this.lines,
    required this.selected,
    required this.onSelect,
    this.best = const {},
    this.night = const {},
  });

  final List<DateTime> times;
  final tz.Location location;
  final List<TableLine> lines;

  /// Column shown on the map.
  final int? selected;
  final ValueChanged<int> onSelect;

  /// Columns inside a recommended window, and those after dark.
  final Set<int> best, night;

  @override
  State<ForecastTable> createState() => _ForecastTableState();
}

class _ForecastTableState extends State<ForecastTable> {
  final _scroll = ScrollController();
  static const _header = 50.0;
  double _width = 48;
  int _first = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final first = (_scroll.offset / _width).round().clamp(0, math.max(0, widget.times.length - 1)).toInt();
      if (first != _first) setState(() => _first = first);
    });
  }

  @override
  void didUpdateWidget(ForecastTable old) {
    super.didUpdateWidget(old);
    final at = widget.selected;
    if (at == null || at == old.selected || !_scroll.hasClients) return;
    final left = at * _width, view = _scroll.position.viewportDimension;
    if (left < _scroll.offset || left + _width > _scroll.offset + view) {
      _scroll.jumpTo((left - view / 3).clamp(0, _scroll.position.maxScrollExtent));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  String _day(int i) {
    final t = local(widget.times[i], widget.location);
    return '${weekdays[t.weekday - 1].substring(0, 3)} ${t.day}';
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    _width = 48 * scale;
    final labels = (MediaQuery.sizeOf(context).width < 600 ? 74 : 122) * scale;
    final height = (_header + widget.lines.fold(0.0, (a, l) => a + l.height)) * scale;
    if (widget.times.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: labels,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: _header * scale,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12, top: 2),
                    // Always says which day the first visible column is on.
                    child: Text(
                      _day(math.min(_first, widget.times.length - 1)),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: lagoon),
                    ),
                  ),
                ),
                for (final l in widget.lines)
                  SizedBox(
                    height: l.height * scale,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12, right: 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text.rich(
                          TextSpan(
                            text: l.label,
                            children: [
                              if (l.unit.isNotEmpty)
                                TextSpan(
                                  text: ' ${l.unit}',
                                  style: const TextStyle(color: textSoft, fontSize: 12, fontWeight: FontWeight.w400),
                                ),
                            ],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.15),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ScrollConfiguration(
              // A mouse can drag the table too, as a finger does.
              behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
              child: ListView.builder(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                itemExtent: _width,
                itemCount: widget.times.length,
                itemBuilder: (context, i) => _column(i, scale),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _column(int i, double scale) {
    final t = local(widget.times[i], widget.location);
    final newDay = i == 0 || local(widget.times[i - 1], widget.location).day != t.day;
    final chosen = i == widget.selected, best = widget.best.contains(i);
    final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return Semantics(
      button: true,
      selected: chosen,
      label: [
        '${_day(i)}, ${shortClock(t)}',
        if (best) 'recommended time',
        for (final l in widget.lines) ?l.say(i),
      ].join('. '),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => widget.onSelect(i),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: chosen
                ? const Color(0x38FFFFFF)
                : best
                ? const Color(0x2EFFA184)
                : widget.night.contains(i)
                ? const Color(0x33000814)
                : null,
            border: newDay && i > 0 ? const Border(left: BorderSide(color: Color(0x59FFFFFF))) : null,
          ),
          child: Column(
            children: [
              SizedBox(
                height: _header * scale,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (newDay && i > 0)
                      SizedBox(
                        height: 20 * scale,
                        child: OverflowBox(
                          maxWidth: 100 * scale,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            ' ${_day(i)}',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: lagoon),
                          ),
                        ),
                      ),
                    Text.rich(
                      TextSpan(
                        text: '$hour',
                        children: [TextSpan(text: t.hour < 12 ? ' am' : ' pm', style: const TextStyle(fontSize: 11))],
                      ),
                      maxLines: 1,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: best ? dawn : textMain),
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
              for (final l in widget.lines)
                SizedBox(height: l.height * scale, width: _width, child: _Cell(l, i, widget.times.length)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.line, this.i, this.count);
  final TableLine line;
  final int i, count;

  @override
  Widget build(BuildContext context) {
    final curve = line.curve;
    if (curve != null) {
      return CustomPaint(
        painter: _CurvePainter(
          curve,
          [for (var k = i - 1; k <= i + 1; k++) k < 0 || k >= count ? null : curve.value(k)],
          [for (var k = i - 1; k <= i + 1; k++) k < 0 || k >= count ? null : curve.second?.call(k)],
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: Text(
            line.text?.call(i) ?? '',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 4)]),
          ),
        ),
      );
    }
    final fill = line.fill?.call(i);
    final on = fill == null || fill.a < 0.5 ? textMain : inkOn(fill);
    final icon = line.icon?.call(i), from = line.arrow?.call(i), small = line.small?.call(i);
    final text = line.text?.call(i);
    final content = icon != null
        ? Icon(icon.icon, size: 23, color: icon.color)
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (from != null) FlowArrow(from, size: 18, color: on),
              if (text != null || from == null)
                Text(
                  text ?? '–',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: line.strong ? 16.5 : 15,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    height: 1.15,
                    fontWeight: line.strong ? FontWeight.w800 : FontWeight.w600,
                    color: text == null ? textSoft : on,
                  ),
                ),
              if (small != null) Text(small, maxLines: 1, style: TextStyle(fontSize: 12, height: 1.15, color: on)),
            ],
          );
    if (!line.pill) {
      return ColoredBox(
        color: fill ?? Colors.transparent,
        child: Center(child: content),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: DecoratedBox(
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(10)),
        child: Center(child: content),
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.line, this.values, this.seconds);
  final CurveLine line;

  /// Before, here and after.
  final List<double?> values, seconds;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    const top = 18.0;
    double y(double v) {
      final f = ((v - line.low) / math.max(1e-6, line.high - line.low)).clamp(0.0, 1.0);
      return size.height - 3 - f * (size.height - top - 3);
    }

    if (line.bars) {
      final v = values[1];
      if (v == null || v <= line.low) return;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(size.width * 0.2, y(v), size.width * 0.8, size.height),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        ),
        Paint()..color = line.color,
      );
      return;
    }
    void draw(List<double?> v, double alpha, bool fill) {
      for (var k = 0; k < 2; k++) {
        final a = v[k], b = v[k + 1];
        if (a == null || b == null) continue;
        final from = Offset(size.width * (k - 0.5), y(a)), to = Offset(size.width * (k + 0.5), y(b));
        if (fill) {
          canvas.drawPath(
            Path()
              ..moveTo(from.dx, from.dy)
              ..lineTo(to.dx, to.dy)
              ..lineTo(to.dx, size.height)
              ..lineTo(from.dx, size.height)
              ..close(),
            Paint()..color = line.color.withValues(alpha: 0.18),
          );
        }
        canvas.drawLine(
          from,
          to,
          Paint()
            ..color = line.color.withValues(alpha: alpha)
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    draw(seconds, 0.45, false);
    draw(values, 1, true);
  }

  @override
  bool shouldRepaint(_CurvePainter old) => true;
}
