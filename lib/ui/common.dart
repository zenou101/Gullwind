/// Theme, colours and the shared building blocks of every screen.
library;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/scoring.dart';

const background = Color(0xFF000000);
const card = Color(0xFF121212);
const cardAlt = Color(0xFF1C1C1E);
const textMain = Color(0xFFF2F2F7);
const textSoft = Color(0xFFAEAEB2);
const emerald = Color(0xFF34D399);
const good = Color(0xFF4ADE80);
const amber = Color(0xFFFBBF24);
const bad = Color(0xFFF87171);

ThemeData appTheme() {
  const scheme = ColorScheme.dark(
    primary: emerald,
    onPrimary: Color(0xFF00210F),
    secondary: emerald,
    onSecondary: Color(0xFF00210F),
    secondaryContainer: Color(0xFF0F3D2C),
    onSecondaryContainer: textMain,
    surface: background,
    onSurface: textMain,
    onSurfaceVariant: textSoft,
    surfaceContainerLow: card,
    surfaceContainer: card,
    surfaceContainerHigh: cardAlt,
    surfaceContainerHighest: cardAlt,
    error: bad,
    outline: Color(0xFF48484A),
  );
  final button = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(64, 56)),
    textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
    shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    textTheme: const TextTheme(
      headlineLarge: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, height: 1.15, letterSpacing: -0.5),
      headlineMedium: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, height: 1.2),
      titleLarge: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      titleMedium: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(fontSize: 18, height: 1.4),
      bodyMedium: TextStyle(fontSize: 17, height: 1.4),
      labelLarge: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: background,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: textMain),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Color(0xFF0F3D2C),
      height: 80,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
    ),
    filledButtonTheme: FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(style: button),
    textButtonTheme: TextButtonThemeData(style: button),
    listTileTheme: const ListTileThemeData(minVerticalPadding: 14, iconColor: emerald),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: card, showDragHandle: true),
    dialogTheme: const DialogThemeData(backgroundColor: cardAlt),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: cardAlt,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
    ),
  );
}

Color ratingColor(Rating r) => switch (r) {
  Rating.excellent || Rating.good => good,
  Rating.fair => amber,
  Rating.poor || Rating.veryPoor => bad,
  Rating.insufficient => textSoft,
};

/// A rounded card.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.color = card, this.border, this.onTap, this.padding = 20});
  final Widget child;
  final Color color;
  final Color? border;
  final VoidCallback? onTap;
  final double padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: color,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: border == null ? BorderSide.none : BorderSide(color: border!, width: 2),
        ),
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
          Icon(icon, color: emerald, size: 26),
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
    final fill = Paint()..color = emerald;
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
