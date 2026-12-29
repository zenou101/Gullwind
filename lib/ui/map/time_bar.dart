/// The week along the bottom of the map: play it, tap it or drag it.
library;

import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../services/format.dart';
import '../common.dart';

class TimeBar extends StatelessWidget {
  const TimeBar({
    super.key,
    required this.times,
    required this.index,
    required this.location,
    required this.playing,
    required this.loading,
    required this.onChanged,
    required this.onPlay,
    required this.title,
  });

  final List<DateTime> times;
  final int index;
  final tz.Location location;
  final bool playing, loading;
  final ValueChanged<int> onChanged;
  final VoidCallback onPlay;

  /// What the map is showing, such as "Wind".
  final String title;

  @override
  Widget build(BuildContext context) {
    final ready = times.length > 1;
    final at = ready ? local(times[index], location) : null;
    final today = local(DateTime.now().toUtc(), location);
    final when = at == null
        ? (loading ? 'Loading the map' : 'No map data')
        : '${dayName(DateTime.utc(at.year, at.month, at.day), today)} ${clock(at)}';
    return Row(
      children: [
        IconButton.filled(
          tooltip: playing ? 'Pause forecast' : 'Play forecast',
          iconSize: 30,
          onPressed: ready ? onPlay : null,
          icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      when,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (loading)
                    const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2.5))
                  else
                    Text(title, style: const TextStyle(fontSize: 15, color: textSoft)),
                ],
              ),
              const SizedBox(height: 2),
              Semantics(
                slider: true,
                label: 'Forecast time',
                value: when,
                increasedValue: 'later',
                decreasedValue: 'earlier',
                onIncrease: ready && index < times.length - 1 ? () => onChanged(index + 1) : null,
                onDecrease: ready && index > 0 ? () => onChanged(index - 1) : null,
                child: LayoutBuilder(
                  builder: (context, box) {
                    void pick(double x) {
                      if (ready) onChanged((x / box.maxWidth * (times.length - 1)).round().clamp(0, times.length - 1));
                    }

                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) => pick(d.localPosition.dx),
                      onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
                      child: SizedBox(
                        height: 46,
                        width: double.infinity,
                        child: CustomPaint(painter: _TrackPainter(times, index, location, box.maxWidth > 640)),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TrackPainter extends CustomPainter {
  _TrackPainter(this.times, this.index, this.location, this.wide);
  final List<DateTime> times;
  final int index;
  final tz.Location location;
  final bool wide;

  @override
  void paint(Canvas canvas, Size size) {
    const y = 13.0;
    final track = Paint()
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..color = const Color(0x40FFFFFF);
    canvas.drawLine(const Offset(3, y), Offset(size.width - 3, y), track);
    if (times.length < 2) return;
    double x(num i) => 3 + (size.width - 6) * i / (times.length - 1);
    canvas.drawLine(const Offset(3, y), Offset(x(index), y), track..color = dawn);

    final starts = [
      0,
      for (var i = 1; i < times.length; i++)
        if (local(times[i], location).day != local(times[i - 1], location).day) i,
      times.length - 1,
    ];
    // Radar covers two hours, so it is marked by time rather than by day.
    final days = starts.length > 3;
    void word(String s, double left, double right) {
      final p = TextPainter(
        text: TextSpan(
          text: s,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textMain),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      if (p.width <= right - left) p.paint(canvas, Offset((left + right - p.width) / 2, 25));
    }

    if (!days) {
      word(shortClock(local(times.first, location)), 0, 80);
      word(shortClock(local(times.last, location)), size.width - 80, size.width);
    } else {
      for (var k = 0; k + 1 < starts.length; k++) {
        final left = x(starts[k]), right = x(starts[k + 1]);
        if (k > 0) {
          canvas.drawLine(
            Offset(left, y - 8),
            Offset(left, 42),
            Paint()
              ..color = const Color(0x59FFFFFF)
              ..strokeWidth = 1,
          );
        }
        final t = local(times[starts[k]], location);
        final name = weekdays[t.weekday - 1];
        word(wide ? '$name ${t.day}' : name.substring(0, 3), left, right);
      }
    }
    canvas.drawCircle(Offset(x(index), y), 11, Paint()..color = const Color(0x66000000));
    canvas.drawCircle(Offset(x(index), y), 10, Paint()..color = textMain);
    canvas.drawCircle(Offset(x(index), y), 5, Paint()..color = dawn);
  }

  @override
  bool shouldRepaint(_TrackPainter old) => true;
}
