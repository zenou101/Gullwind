/// App shell: four destinations and a settings button.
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

class GullwindApp extends StatelessWidget {
  const GullwindApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Gullwind',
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
        builder: (context, _) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Scaffold(
            extendBody: true,
            // Home paints its own sky right up to the status bar.
            appBar: _tab == 0
                ? null
                : AppBar(
                    // In line with the page below, which is narrower on wide screens.
                    titleSpacing: _tab == 2 ? null : gutter(context, 20),
                    title: Text(const ['', 'Forecast', 'Map', 'Fishing spots', 'Logbook'][_tab]),
                    actions: [
                      SettingsButton(state: state),
                      SizedBox(width: _tab == 2 ? 12 : gutter(context, 12)),
                    ],
                  ),
            // Lists scroll on under the glass bar; the builder passes its height down.
            body: Builder(
              builder: (context) => SafeArea(
                top: _tab != 0,
                bottom: false,
                child: switch (_tab) {
                  0 => StatusStrip(child: HomeScreen(state: state)),
                  1 => ForecastScreen(state: state),
                  2 => MapScreen(state: state),
                  3 => SpotsScreen(state: state, onChosen: () => setState(() => _tab = 0)),
                  _ => LogbookScreen(state: state),
                },
              ),
            ),
            bottomNavigationBar: SafeArea(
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
                              onDestinationSelected: (i) => setState(() => _tab = i),
                              destinations: const [
                                NavigationDestination(
                                  icon: Icon(Icons.home_outlined),
                                  selectedIcon: Icon(Icons.home_rounded),
                                  label: 'Home',
                                ),
                                NavigationDestination(icon: Icon(Icons.calendar_month_outlined), label: 'Forecast'),
                                NavigationDestination(
                                  icon: Icon(Icons.map_outlined),
                                  selectedIcon: Icon(Icons.map),
                                  label: 'Map',
                                ),
                                NavigationDestination(icon: Icon(Icons.place_outlined), label: 'Spots'),
                                NavigationDestination(icon: Icon(Icons.menu_book_outlined), label: 'Logbook'),
                              ],
                            ),
                          ),
                        ),
                      ),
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
}
