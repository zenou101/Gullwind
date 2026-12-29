import 'dart:convert';

import 'package:fishmate/data/api.dart';
import 'package:fishmate/models/models.dart';
import 'package:fishmate/services/app_state.dart';
import 'package:fishmate/ui/app.dart';
import 'package:fishmate/ui/assessment_panel.dart';
import 'package:fishmate/ui/map_screen.dart';
import 'package:flutter_map/flutter_map.dart' show TileProvider, TileCoordinates, TileLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

import 'data_test.dart' show FakeNotifier, FakeServer, now, start;
import 'sea_test.dart' show cell, harbour;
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

/// Map pictures that are never fetched.
class BlankTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) => MemoryImage(TileProvider.transparentImage);
}

/// The app opens on the map; most of these look at another page.
Future<void> openPage(WidgetTester tester, String page) async {
  await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(page)));
  await settle(tester);
}

void main() {
  setUpAll(() {
    tzdata.initializeTimeZones();
    mapTiles = BlankTiles.new;
  });

  const sizes = {
    'small': Size(320, 568),
    'typical': Size(393, 851),
    'large': Size(480, 1000),
    'tablet-sized': Size(800, 1280),
    'desktop-sized': Size(1280, 800),
  };

  for (final entry in sizes.entries) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('every screen lays out on a ${entry.key} phone at text scale $scale', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = entry.value;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final state = await ready(tester);
        await tester.pumpWidget(NagiApp(state: state));
        await settle(tester);
        expect(tester.takeException(), isNull);

        Future<void> scroll() async {
          for (var i = 0; i < 8; i++) {
            await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
            await tester.pump(const Duration(milliseconds: 300));
            expect(tester.takeException(), isNull);
          }
        }

        for (final page in ['Today', 'Week', 'Spots', 'Logbook']) {
          await openPage(tester, page);
          await scroll();
        }
        await tester.tap(find.byTooltip('Settings'));
        await settle(tester);
        await scroll();
      });
    }
  }

  testWidgets('wide screens keep the content and the tab bar to a readable width', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(NagiApp(state: await ready(tester)));
    await settle(tester);
    await openPage(tester, 'Today');
    expect(tester.getSize(find.byType(NavigationBar)).width, lessThanOrEqualTo(560));
    expect(tester.getSize(find.byType(AssessmentPanel)).width, lessThanOrEqualTo(680));
    expect(tester.getCenter(find.byType(AssessmentPanel)).dx, closeTo(640, 1));
  });

  testWidgets('first run offers location, search and popular places', (tester) async {
    final state = await ready(tester, withSpot: false);
    await tester.pumpWidget(NagiApp(state: state));
    await tester.pump();
    expect(find.text('Use my location'), findsOneWidget);
    expect(find.text('Search for a place'), findsOneWidget);
    await openPage(tester, 'Today');
    expect(find.text('Fremantle'), findsOneWidget);
  });

  testWidgets('home answers when to go, and method and species can be changed', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 4000);
    addTearDown(tester.view.reset);
    final state = await ready(tester);
    await tester.pumpWidget(NagiApp(state: state));
    await settle(tester);
    await openPage(tester, 'Today');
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

  /// Home on a tall screen, with [marine] answering every sea request.
  Future<AppState> homeWith(WidgetTester tester, http.Response Function(http.Request) marine) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 4000);
    addTearDown(tester.view.reset);
    late AppState state;
    await tester.runAsync(() async {
      state = AppState(
        store: await memoryStore(),
        api: OpenMeteoApi(
          delay: (_) async {},
          client: MockClient((r) async => r.url.host.startsWith('marine') ? marine(r) : answer(r.url, raw(start))),
        ),
        notifier: FakeNotifier(),
        clock: () => now,
      );
      await state.start();
      await state.selectSpot(spot(id: null));
    });
    await tester.pumpWidget(NagiApp(state: state));
    await settle(tester);
    await openPage(tester, 'Today');
    return state;
  }

  testWidgets('home shows waves and swell, and any hour can be read', (tester) async {
    final semantics = tester.ensureSemantics();
    await homeWith(tester, (_) => http.Response(raw(start).marine!, 200));
    expect(find.text('Sea now'), findsOneWidget);
    expect(find.text('Swell'), findsNWidgets(2));
    expect(find.textContaining('Swell from the'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('^Waves and swell over the next')));
    await tester.pump();
    expect(find.text('Sea now'), findsNothing);
    expect(find.textContaining(RegExp(r'^Sea (today|tomorrow) at ')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('borrowed waves say how far off they are', (tester) async {
    await homeWith(
      tester,
      (r) => http.Response(
        r.url.queryParameters['latitude']!.contains(',') ? jsonEncode([cell(0.25, 1.5)]) : harbour,
        200,
      ),
    );
    expect(find.textContaining('nearest open water, about 28 km away'), findsOneWidget);
  });

  testWidgets('a failed sea download can be tried again', (tester) async {
    var down = true;
    await homeWith(tester, (_) => down ? http.Response('', 503) : http.Response(raw(start).marine!, 200));
    expect(find.text('The sea forecast could not be downloaded.'), findsOneWidget);
    down = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('Sea now'), findsOneWidget);
  });

  testWidgets('the painted sea holds still when animations are turned off', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final state = await ready(tester);
    await tester.pumpWidget(NagiApp(state: state));
    await settle(tester);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('tab labels stay small enough at very large text', (tester) async {
    final state = await ready(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(NagiApp(state: state));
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
    await tester.pumpWidget(NagiApp(state: state));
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
    await tester.pumpWidget(NagiApp(state: state));
    await tester.tap(find.text('Use my location'));
    await settle(tester);
    expect(state.spot!.name, 'My location');
    expect(state.assessment, isNotNull);
  });
}
