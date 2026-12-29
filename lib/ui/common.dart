/// Theme, colours and the shared building blocks of every screen.
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/scoring.dart';

/// Below the surface: deep water, foam-white type, and a float's coral.
const background = Color(0xFF0A2236);
const card = Color(0xFF16304A);
const cardAlt = Color(0xFF1E3B57);
const textMain = Color(0xFFF6FBFF);
const textSoft = Color(0xFFBFD1DF);
const ink = Color(0xFF08202F);
const lagoon = Color(0xFF86DEEA);
const dawn = Color(0xFFFFA184);
const good = Color(0xFF7BEBA9);
const amber = Color(0xFFFFCF70);
const bad = Color(0xFFFF9490);

ThemeData appTheme() {
  const scheme = ColorScheme.dark(
    primary: textMain,
    onPrimary: ink,
    secondary: lagoon,
    onSecondary: ink,
    secondaryContainer: Color(0x2EFFFFFF),
    onSecondaryContainer: textMain,
    surface: background,
    onSurface: textMain,
    onSurfaceVariant: textSoft,
    surfaceContainerLow: card,
    surfaceContainer: card,
    surfaceContainerHigh: cardAlt,
    surfaceContainerHighest: cardAlt,
    error: bad,
    outline: Color(0x55FFFFFF),
  );
  const pill = WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder());
  const button = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(64, 56)),
    textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
    shape: pill,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    // Pages are see-through so the sea behind them shows.
    scaffoldBackgroundColor: Colors.transparent,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: _SeaTransitions(), TargetPlatform.iOS: _SeaTransitions()},
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(fontSize: 38, fontWeight: FontWeight.w800, height: 1.1, letterSpacing: -1),
      headlineMedium: TextStyle(fontSize: 27, fontWeight: FontWeight.w700, height: 1.2, letterSpacing: -0.4),
      titleLarge: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.2),
      titleMedium: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(fontSize: 18, height: 1.4),
      bodyMedium: TextStyle(fontSize: 17, height: 1.4),
      labelLarge: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: textMain),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Color(0x33FFFFFF),
      height: 76,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textMain)),
    ),
    filledButtonTheme: const FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button.copyWith(
        backgroundColor: const WidgetStatePropertyAll(Color(0x24FFFFFF)),
        foregroundColor: const WidgetStatePropertyAll(textMain),
        side: const WidgetStatePropertyAll(BorderSide.none),
      ),
    ),
    textButtonTheme: const TextButtonThemeData(style: button),
    listTileTheme: const ListTileThemeData(minVerticalPadding: 14, iconColor: lagoon),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: card,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: cardAlt),
    sliderTheme: const SliderThemeData(inactiveTrackColor: Color(0x4DFFFFFF)),
    // A clear on and off, unlike two shades of the same colour.
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(textMain),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? const Color(0xFF2E9E63) : const Color(0x33FFFFFF),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: const Color(0x1FFFFFFF),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
    ),
  );
}

/// Gives every page its own sea backdrop and an iOS-style slide.
class _SeaTransitions extends PageTransitionsBuilder {
  const _SeaTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => const CupertinoPageTransitionsBuilder().buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    SeaBackground(child: child),
  );
}

class SeaBackground extends StatelessWidget {
  const SeaBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(color: background, child: child);
}

/// Frosted glass that blurs whatever moves behind it. Use only over changing
/// content (bars and map controls): blur is costly on older phones.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 28, this.tint = const Color(0xA60C2438)});
  final Widget child;
  final double radius;
  final Color tint;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tint,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: const Color(0x2EFFFFFF)),
        ),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    ),
  );
}

Color ratingColor(Rating r) => switch (r) {
  Rating.excellent || Rating.good => good,
  Rating.fair => amber,
  Rating.poor || Rating.veryPoor => bad,
  Rating.insufficient => textSoft,
};

/// A pane of glass: one soft fill, no outline.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.tint, this.onTap, this.padding = 20});
  final Widget child;

  /// Colours the glass for warnings.
  final Color? tint;
  final VoidCallback? onTap;
  final double padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Material(
      color: tint?.withValues(alpha: 0.16) ?? const Color(0x14FFFFFF),
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(padding),
          child: SizedBox(width: double.infinity, child: child),
        ),
      ),
    ),
  );
}

/// The score as a ring, with the number inside.
class ScoreRing extends StatelessWidget {
  const ScoreRing(this.score, this.rating, {super.key, this.size = 74});
  final int score;
  final Rating rating;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${rating.label}, score $score out of 100',
    excludeSemantics: true,
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _RingPainter(score / 100, ratingColor(rating)),
          child: Center(
            child: Text(
              '$score',
              style: TextStyle(fontSize: size * 0.36, fontWeight: FontWeight.w800, letterSpacing: -1),
            ),
          ),
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color);
  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(5);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(rect.inflate(4), Paint()..color = const Color(0x59061826));
    canvas.drawArc(rect, 0, 6.2832, false, paint..color = const Color(0x40FFFFFF));
    canvas.drawArc(rect, -1.5708, 6.2832 * value, false, paint..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color;
}

/// A large number with its unit set smaller beside it.
class BigValue extends StatelessWidget {
  const BigValue(this.value, this.unit, {super.key, this.size = 34});
  final String value;
  final String unit;
  final double size;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: value,
      children: [
        TextSpan(
          text: ' $unit',
          style: TextStyle(fontSize: math.max(17, size * 0.42), fontWeight: FontWeight.w600, letterSpacing: 0),
        ),
      ],
    ),
    // Already large, so it grows less than the words around it.
    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35),
    style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -1),
  );
}

/// An arrow pointing the way wind or swell travels.
class FlowArrow extends StatelessWidget {
  const FlowArrow(this.from, {super.key, this.size = 22, this.color = textMain});

  /// Degrees it comes from.
  final double from;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: (from + 180) * math.pi / 180,
    child: Icon(Icons.navigation_rounded, size: size, color: color),
  );
}

/// Icon and words for a WMO weather code.
({IconData icon, String words}) skyWords(int? code, {bool night = false}) => switch (code) {
  null => (icon: Icons.remove_rounded, words: 'no sky forecast'),
  0 => (icon: night ? Icons.nightlight_round : Icons.wb_sunny_rounded, words: 'clear'),
  1 || 2 => (icon: night ? Icons.nights_stay_rounded : Icons.wb_cloudy_outlined, words: 'partly cloudy'),
  3 => (icon: Icons.cloud_rounded, words: 'cloudy'),
  45 || 48 => (icon: Icons.foggy, words: 'fog'),
  >= 95 => (icon: Icons.thunderstorm_rounded, words: 'thunderstorms'),
  _ => (icon: Icons.water_drop_rounded, words: 'rain'),
};

/// Side margin that keeps lines readable on tablets and wide windows.
double gutter(BuildContext context, [double least = 16]) =>
    math.max(least, (MediaQuery.sizeOf(context).width - 680) / 2 + least);

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 10),
    child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleLarge)),
  );
}

/// A titled group of rows on one pane, as in phone settings.
class Group extends StatelessWidget {
  const Group(this.title, this.rows, {super.key});
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SectionTitle(title),
      Panel(padding: 6, child: Column(children: rows)),
    ],
  );
}

/// A coloured notice with an icon, for warnings and data-state messages.
class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.color = amber, this.icon = Icons.warning_amber_rounded});
  final String text;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Panel(
    tint: color,
    padding: 16,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 30),
        const SizedBox(width: 14),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

/// A label and value that stack rather than clip when text is large.
class Fact extends StatelessWidget {
  const Fact(this.icon, this.label, this.value, {super.key});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: lagoon, size: 26),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(color: textSoft, fontSize: 15)),
                Text(value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: cardAlt,
        duration: const Duration(seconds: 6),
        content: Text(text, style: const TextStyle(color: textMain, fontSize: 17)),
      ),
    );
}

Future<void> openLink(BuildContext context, String url) async {
  var opened = false;
  try {
    opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!opened && context.mounted) showMessage(context, 'Could not open the link: $url');
}

Future<bool> confirm(BuildContext context, String title, String body, String yes) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(body)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(yes)),
        ],
      ),
    ) ??
    false;

/// Lets the user choose one value from a full-height list of large rows.
Future<T?> pickOne<T>(BuildContext context, String title, List<T> options, String Function(T) label, T selected) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
        children: [
          SectionTitle(title),
          for (final o in options)
            ListTile(
              title: Text(label(o)),
              selected: o == selected,
              trailing: o == selected ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(context, o),
            ),
        ],
      ),
    );

/// The Gullwind mark: a gull riding the wind.
class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 40});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size(size, size), painter: _LogoPainter()),
  );
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48);
    final gull = Path()
      ..moveTo(3, 17)
      ..quadraticBezierTo(14, 8, 22, 20)
      ..lineTo(24, 23)
      ..lineTo(26, 20)
      ..quadraticBezierTo(34, 8, 45, 17)
      ..quadraticBezierTo(34, 14, 28, 26)
      ..quadraticBezierTo(24, 32, 20, 26)
      ..quadraticBezierTo(14, 14, 3, 17)
      ..close();
    canvas.drawPath(gull, Paint()..color = textMain);
    final wind = Path()
      ..moveTo(10, 39)
      ..quadraticBezierTo(17, 33, 24, 39)
      ..quadraticBezierTo(31, 45, 38, 39);
    canvas.drawPath(
      wind,
      Paint()
        ..color = lagoon
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
