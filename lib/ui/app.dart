/// The app's frame: a map with the other pages one tap away.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import 'common.dart';
import 'forecast.dart';
import 'home.dart';
import 'logbook.dart';
import 'map_screen.dart';
import 'scene.dart';
import 'settings_screen.dart';
import 'spots.dart';

class NagiApp extends StatelessWidget {
  const NagiApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'nagi',
    debugShowCheckedModeBanner: false,
    theme: appTheme(),
    // The in-app text size multiplies the phone's own font setting.
    builder: (context, child) => ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final media = MediaQuery.of(context);
        final system = media.textScaler.scale(16) / 16;
        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(system * state.settings.textScale)),
          child: child!,
        );
      },
    ),
    home: Shell(state: state),
  );
}

class Shell extends StatefulWidget {
  const Shell({super.key, required this.state});
  final AppState state;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;

  /// Moves an open app on to the next hour.
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock = Timer.periodic(const Duration(minutes: 5), (_) {
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused) widget.state.refreshIfOld();
    });
  }

  @override
  void dispose() {
    _clock.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) widget.state.refreshIfOld();
    if (s == AppLifecycleState.paused) widget.state.voice.stop();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _tab = 0);
      },
      child: ListenableBuilder(
        listenable: state,
        builder: (context, _) =>
            AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.light, child: _phone()),
      ),
    );
  }

  Widget _phone() {
    final state = widget.state;
    return Scaffold(
      extendBody: true,
      // The map and Today paint right up to the status bar.
      appBar: _tab < 2
          ? null
          : AppBar(
              // In line with the page below, which is narrower on wide screens.
              titleSpacing: gutter(context, 20),
              title: Text(_places[_tab].title),
              actions: [
                SettingsButton(state: state),
                SizedBox(width: gutter(context, 12)),
              ],
            ),
      // Lists scroll on under the glass bar; the builder passes its height down.
      body: Builder(
        builder: (context) => Stack(
          children: [
            // Kept while other tabs are open, so coming back is instant.
            Offstage(
              offstage: _tab != 0,
              child: TickerMode(
                enabled: _tab == 0,
                child: MapScreen(state: state, active: _tab == 0),
              ),
            ),
            if (_tab != 0)
              SafeArea(
                top: _tab != 1,
                bottom: false,
                child: switch (_tab) {
                  1 => StatusStrip(child: HomeScreen(state: state)),
                  2 => ForecastScreen(state: state),
                  3 => SpotsScreen(state: state, onChosen: () => setState(() => _tab = 0)),
                  _ => LogbookScreen(state: state),
                },
              ),
          ],
        ),
      ),
      bottomNavigationBar: _bottomBar(context),
    );
  }

  static const _places = [
    (label: 'Map', title: 'Map', icon: Icons.map_outlined, chosen: Icons.map),
    (label: 'Today', title: 'Today', icon: Icons.phishing_rounded, chosen: Icons.phishing_rounded),
    (label: 'Week', title: 'The week ahead', icon: Icons.calendar_month_outlined, chosen: Icons.calendar_month),
    (label: 'Spots', title: 'Fishing spots', icon: Icons.place_outlined, chosen: Icons.place),
    (label: 'Logbook', title: 'Logbook', icon: Icons.menu_book_outlined, chosen: Icons.menu_book),
  ];

  void _go(int i) => setState(() => _tab = i);

  Widget _bottomBar(BuildContext context) => SafeArea(
    minimum: const EdgeInsets.fromLTRB(10, 0, 10, 8),
    child: Align(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Glass(
          radius: 34,
          // Room for the outer labels inside the rounded ends.
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: true,
              // Without this the bar reserves room for the status bar.
              removeTop: true,
              // Keeps the five labels on one line at very large font sizes.
              // Inside removePadding, which would otherwise undo it.
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.05,
                child: NavigationBarTheme(
                  data: NavigationBarTheme.of(context).copyWith(
                    height: 66,
                    labelTextStyle: WidgetStatePropertyAll(
                      TextStyle(
                        fontSize: MediaQuery.sizeOf(context).width < 350 ? 11.5 : 13,
                        fontWeight: FontWeight.w600,
                        color: textMain,
                      ),
                    ),
                  ),
                  child: NavigationBar(
                    selectedIndex: _tab,
                    onDestinationSelected: _go,
                    destinations: [
                      for (final p in _places)
                        NavigationDestination(icon: Icon(p.icon), selectedIcon: Icon(p.chosen), label: p.label),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
