/// Coastline and towns that come with the app, so the map can be read before
/// any map picture arrives, or without internet.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

/// From here in, the street map takes over with its own names and roads.
const streetZoom = 9.0;

/// The world as a square of side one, as web maps lay it out.
Offset _unit(double lon, double lat) {
  final s = math.sin(lat * math.pi / 180);
  return Offset(lon / 360 + 0.5, 0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi));
}

/// Short runs of coast with their extents, so only those in view are drawn.
typedef Coast = List<({Rect box, Float64List points})>;
typedef Town = ({String name, double lat, double lon, Offset at, int rank});

Coast parseCoast(String body) {
  final shapes = ((jsonDecode(body) as Map)['geometry'] as Map)['coordinates'] as List;
  const run = 120;
  return [
    for (final shape in shapes.cast<List>())
      for (final ring in shape.cast<List>())
        for (var from = 0; from < ring.length - 1; from += run)
          () {
            final part = ring.sublist(from, math.min(from + run + 1, ring.length)).cast<List>();
            final points = Float64List(part.length * 2);
            var box = Rect.zero;
            for (var i = 0; i < part.length; i++) {
              final at = _unit((part[i][0] as num).toDouble(), (part[i][1] as num).toDouble());
              points[i * 2] = at.dx;
              points[i * 2 + 1] = at.dy;
              final dot = Rect.fromLTWH(at.dx, at.dy, 0, 0);
              box = i == 0 ? dot : box.expandToInclude(dot);
            }
            return (box: box, points: points);
          }(),
  ];
}

List<Town> parseTowns(String body) => [
  for (final t in (jsonDecode(body) as List).cast<List>())
    (
      name: t[0] as String,
      lon: (t[1] as num).toDouble(),
      lat: (t[2] as num).toDouble(),
      at: _unit((t[1] as num).toDouble(), (t[2] as num).toDouble()),
      rank: t[3] as int,
    ),
];

Future<(Coast, List<Town>)>? _loaded;
Future<(Coast, List<Town>)> loadCoast() => _loaded ??= () async {
  final land = await rootBundle.loadString('site/public/land.json');
  final towns = await rootBundle.loadString('site/src/towns.json');
  return (await compute(parseCoast, land), parseTowns(towns));
}();

class CoastLayer extends StatefulWidget {
  const CoastLayer({super.key, this.value, this.pin});

  /// The chosen place, which has a marker of its own.
  final (double, double)? pin;

  /// What the map shows at a place, written under its name.
  final String? Function(double lat, double lon)? value;

  @override
  State<CoastLayer> createState() => _CoastLayerState();
}

class _CoastLayerState extends State<CoastLayer> {
  (Coast, List<Town>)? _data;

  @override
  void initState() {
    super.initState();
    loadCoast().then((d) {
      if (mounted) setState(() => _data = d);
    });
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context), data = _data;
    if (data == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _CoastPainter(data.$1, data.$2, camera, widget.value, widget.pin),
      ),
    );
  }
}

class _CoastPainter extends CustomPainter {
  _CoastPainter(this.coast, this.towns, this.camera, this.value, this.pin);
  final Coast coast;
  final List<Town> towns;
  final MapCamera camera;
  final (double, double)? pin;
  final String? Function(double lat, double lon)? value;

  @override
  void paint(Canvas canvas, Size size) {
    final world = 256 * math.pow(2, camera.zoom).toDouble(), origin = camera.pixelOrigin;
    final view = Rect.fromLTWH(origin.dx / world, origin.dy / world, size.width / world, size.height / world);
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    final line = Paint()
      ..color = const Color(0xD9061826)
      ..style = PaintingStyle.stroke
      ..strokeWidth = camera.zoom < 5 ? 0.9 : 1.5
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final near = view.inflate(4 / world);
    final path = Path();
    for (final run in coast) {
      if (!run.box.overlaps(near)) continue;
      // Placed on the screen here, in pixels: a phone's graphics chip drops
      // lines this short if it is left to enlarge them. Points closer than
      // the eye can tell apart are skipped.
      final p = run.points;
      var x = p[0] * world - origin.dx, y = p[1] * world - origin.dy;
      path.moveTo(x, y);
      for (var i = 2; i < p.length; i += 2) {
        final nx = p[i] * world - origin.dx, ny = p[i + 1] * world - origin.dy;
        if ((nx - x).abs() + (ny - y).abs() < 1.5 && i < p.length - 2) continue;
        path.lineTo(x = nx, y = ny);
      }
    }
    canvas
      ..drawPath(path, line)
      ..restore();
    if (camera.zoom >= streetZoom) return;

    final rank = camera.zoom < 4.6
        ? 1
        : camera.zoom < 6
        ? 2
        : 9;
    final taken = <Rect>[];
    if (pin case (final lat, final lon)) {
      // The marker stands on its place, 48 pixels tall.
      final at = _unit(lon, lat) * world - Offset(origin.dx, origin.dy);
      taken.add(Rect.fromLTWH(at.dx - 18, at.dy - 46, 36, 48));
    }
    for (final t in towns) {
      if (t.rank > rank) continue;
      if (pin != null && (t.lat - pin!.$1).abs() + (t.lon - pin!.$2).abs() < 0.08) continue;
      final at = t.at * world - Offset(origin.dx, origin.dy);
      if (!(Offset.zero & size).contains(at)) continue;
      final said = value?.call(t.lat, t.lon);
      final words = _words(t.name, said);
      final box = Rect.fromLTWH(at.dx - words.width / 2, at.dy + 5, words.width, words.height);
      if (taken.any(box.inflate(5).overlaps)) continue;
      taken.add(box.expandToInclude(Rect.fromCircle(center: at, radius: 3)));
      canvas
        ..drawCircle(at, 3.6, Paint()..color = const Color(0xFF061826))
        ..drawCircle(at, 2.2, Paint()..color = Colors.white);
      words.paint(canvas, box.topLeft);
    }
  }

  static final _known = <(String, String?), TextPainter>{};
  static TextPainter _words(String name, String? said) {
    if (_known.length > 600) _known.clear();
    return _known.putIfAbsent(
      (name, said),
      () => TextPainter(
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        text: TextSpan(
          style: const TextStyle(
            fontFamily: 'Figtree',
            fontSize: 13.5,
            height: 1.15,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            shadows: [
              Shadow(color: Color(0xFF061826), blurRadius: 2),
              Shadow(color: Color(0xCC061826), blurRadius: 5),
            ],
          ),
          text: name,
          children: [
            if (said != null)
              TextSpan(
                text: '\n$said',
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
              ),
          ],
        ),
      )..layout(),
    );
  }

  @override
  bool shouldRepaint(_CoastPainter old) =>
      old.camera != camera || old.value != value || old.pin != pin || old.towns != towns;
}
