/// Theme, colours and the shared building blocks of every screen.
library;

import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/scoring.dart';

/// The sea before sunrise: deep water below, first light above.
const background = Color(0xFF04121F);
const tideTeal = Color(0xFF0B4258);
const card = Color(0xFF0C2538);
const cardAlt = Color(0xFF133249);
const textMain = Color(0xFFF5FAFF);
const textSoft = Color(0xFFBCD0E0);
const lagoon = Color(0xFF6BEBDD);
const onLagoon = Color(0xFF032A2C);
const dawn = Color(0xFFFFA27F);
const good = Color(0xFF6FF0A8);
const amber = Color(0xFFFFCD6B);
const bad = Color(0xFFFF8A8A);

ThemeData appTheme() {
  const scheme = ColorScheme.dark(
    primary: lagoon,
    onPrimary: onLagoon,
    secondary: lagoon,
    onSecondary: onLagoon,
    secondaryContainer: Color(0x336BEBDD),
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
      headlineLarge: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, height: 1.1, letterSpacing: -1),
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
      indicatorColor: Color(0x3D6BEBDD),
      height: 76,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textMain)),
    ),
    filledButtonTheme: const FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button.copyWith(
        backgroundColor: const WidgetStatePropertyAll(Color(0x17FFFFFF)),
        foregroundColor: const WidgetStatePropertyAll(textMain),
        side: const WidgetStatePropertyAll(BorderSide(color: Color(0x33FFFFFF))),
      ),
    ),
    textButtonTheme: const TextButtonThemeData(style: button),
    listTileTheme: const ListTileThemeData(minVerticalPadding: 14, iconColor: lagoon),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Color(0xF20C2538),
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: cardAlt),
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
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF17365C), tideTeal, background],
        stops: [0, 0.32, 0.85],
      ),
    ),
    child: DecoratedBox(
      // First light, low on the right.
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(1.1, -0.85),
          radius: 0.9,
          colors: [Color(0x55FFA27F), Color(0x00FFA27F)],
        ),
      ),
      child: child,
    ),
  );
}

/// Frosted glass that blurs whatever moves behind it. Use only over changing
/// content (bars and map controls): blur is costly on older phones.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 28, this.tint = const Color(0x8A0A2033)});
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

/// A pane of glass: translucent, with light catching its top edge.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.border, this.onTap, this.padding = 20});
  final Widget child;
  final Color? border;
  final VoidCallback? onTap;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(28);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x26FFFFFF), Color(0x12FFFFFF)],
          ),
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: border ?? const Color(0x2EFFFFFF), width: border == null ? 1 : 1.5),
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.all(padding),
                child: SizedBox(width: double.infinity, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rating shown as words and colour, never colour alone.
class RatingBadge extends StatelessWidget {
  const RatingBadge(this.rating, {super.key, this.score});
  final Rating rating;
  final int? score;

  @override
  Widget build(BuildContext context) {
    final c = ratingColor(rating);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(30)),
      child: Text(
        score == null ? rating.label : '${rating.label} · $score/100',
        style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 17),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 10),
    child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleLarge)),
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
    border: color,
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

/// The FishMate mark: an original fish leaping over a wave.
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
    final fill = Paint()..color = lagoon;
    final fish = Path()
      ..moveTo(10, 21)
      ..quadraticBezierTo(24, 4, 41, 18)
      ..quadraticBezierTo(27, 34, 10, 21)
      ..lineTo(3, 28)
      ..lineTo(5, 20)
      ..lineTo(3, 12)
      ..close();
    canvas.drawPath(fish, fill);
    canvas.drawCircle(const Offset(33, 16), 2.2, Paint()..color = background);
    final wave = Path()
      ..moveTo(4, 39)
      ..quadraticBezierTo(10, 32, 16, 39)
      ..quadraticBezierTo(22, 46, 28, 39)
      ..quadraticBezierTo(34, 32, 44, 39);
    canvas.drawPath(
      wave,
      Paint()
        ..color = textMain
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
