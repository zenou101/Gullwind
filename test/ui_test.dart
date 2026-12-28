import 'package:fishmate/models/models.dart';
import 'package:fishmate/services/app_state.dart';
import 'package:fishmate/ui/app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

import 'data_test.dart' show FakeNotifier, FakeServer, now;
import 'support.dart';

Future<AppState> ready(WidgetTester tester, {bool withSpot = true}) async {
  late AppState state;
  await tester.runAsync(() async {
    state = AppState(store: await memoryStore(), api: FakeServer().api, notifier: FakeNotifier(), clock: () => now);
    await state.start();
    if (withSpot) await state.selectSpot(spot(id: null));
  });
  return state;
}

/// Lets database and mock network futures finish, then draws the result.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  const sizes = {'small': Size(320, 568), 'typical': Size(393, 851), 'large': Size(480, 1000)};

  for (final entry in sizes.entries) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('every screen lays out on a ${entry.key} phone at text scale $scale', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = entry.value;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final state = await ready(tester);
        await tester.pumpWidget(GullwindApp(state: state));
        await settle(tester);
        expect(tester.takeException(), isNull);

        Future<void> scroll() async {
          for (var i = 0; i < 8; i++) {
            await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
            await tester.pump(const Duration(milliseconds: 300));
            expect(tester.takeException(), isNull);
          }
        }

        await scroll();
        for (final tab in ['Forecast', 'Spots', 'Logbook']) {
          await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
          await settle(tester);
          await scroll();
        }
        await tester.tap(find.byTooltip('Settings'));
        await settle(tester);
        await scroll();
      });
    }
  }

  testWidgets('first run offers location, search and popular places', (tester) async {
    final state = await ready(tester, withSpot: false);
    await tester.pumpWidget(GullwindApp(state: state));
    await tester.pump();
    expect(find.text('Use my location'), findsOneWidget);
    expect(find.text('Search for a place'), findsOneWidget);
    expect(find.text('Fremantle'), findsOneWidget);
  });

  testWidgets('home answers when to go, and method and species can be changed', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 4000);
    addTearDown(tester.view.reset);
    final state = await ready(tester);
    await tester.pumpWidget(GullwindApp(state: state));
    await settle(tester);
    expect(find.text('Best time to go'), findsOneWidget);
    expect(find.text('Hear the forecast'), findsOneWidget);
    expect(find.text('Wind now'), findsOneWidget);
    expect(find.textContaining('Likely'), findsOneWidget);
    expect(find.textContaining('Check official warnings before you leave'), findsOneWidget);
    expect(find.text('Weather data by Open-Meteo.com'), findsOneWidget);

    await tester.tap(find.text('Jetty fishing'));
    await settle(tester);
    await tester.tap(find.text('Beach fishing'));
    await settle(tester);
    expect(state.spot!.method, FishingMethod.beach);

    await tester.tap(find.text('Any fish (general)'));
    await settle(tester);
    await tester.tap(find.text('Tailor'));
    await settle(tester);
    expect(state.spot!.speciesId, 'tailor');

    await tester.tap(find.text('Best time to go'));
    await settle(tester);
    expect(find.text('Hour by hour'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tab labels stay small enough at very large text', (tester) async {
    final state = await ready(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(GullwindApp(state: state));
    await settle(tester);
    final label = find.descendant(of: find.byType(NavigationBar), matching: find.text('Logbook'));
    expect(MediaQuery.textScalerOf(tester.element(label)).scale(10), lessThanOrEqualTo(10.5));
  });

  testWidgets('a refused location permission explains what to do', (tester) async {
    late AppState state;
    await tester.runAsync(() async {
      state = AppState(
        store: await memoryStore(),
        api: FakeServer().api,
        notifier: FakeNotifier(),
        clock: () => now,
        locator: () async => (lat: null, lon: null, problem: 'No permission. Search instead.'),
      );
      await state.start();
    });
    await tester.pumpWidget(GullwindApp(state: state));
    await tester.tap(find.text('Use my location'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No permission. Search instead.'), findsOneWidget);
    expect(state.spot, isNull);
  });

  testWidgets('a granted location becomes the current spot', (tester) async {
    late AppState state;
    await tester.runAsync(() async {
      state = AppState(
        store: await memoryStore(),
        api: FakeServer().api,
        notifier: FakeNotifier(),
        clock: () => now,
        locator: () async => (lat: lat, lon: lon, problem: null),
      );
      await state.start();
    });
    await tester.pumpWidget(GullwindApp(state: state));
    await tester.tap(find.text('Use my location'));
    await settle(tester);
    expect(state.spot!.name, 'My location');
    expect(state.assessment, isNotNull);
  });
}
