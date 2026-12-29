/// Android notifications and the periodic background check.
library;

import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:workmanager/workmanager.dart';

import '../data/api.dart';
import '../data/db.dart';
import 'alerts.dart';
import 'assessment.dart';
import 'settings.dart';

const _task = 'fishmate.check';
final _plugin = FlutterLocalNotificationsPlugin();

/// The platform side of notifications, replaceable in tests.
class Notifier {
  bool _ready = false;

  Future<void> _init() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@drawable/ic_stat_fish')),
    );
    _ready = true;
  }

  /// Asks Android for permission. Returns false if the user refuses.
  Future<bool> requestPermission() async {
    await _init();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  Future<void> show(Alert alert) async {
    await _init();
    await _plugin.show(
      id: alert.id,
      title: alert.title,
      body: alert.body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'conditions',
          'Fishing conditions',
          channelDescription: 'Excellent fishing conditions at your favourite spots',
          styleInformation: BigTextStyleInformation(''),
        ),
      ),
    );
  }

  Future<void> schedule(bool enabled) async {
    await Workmanager().initialize(backgroundDispatcher);
    if (!enabled) {
      await Workmanager().cancelByUniqueName(_task);
      return;
    }
    await Workmanager().registerPeriodicTask(
      _task,
      _task,
      frequency: const Duration(hours: 6),
      constraints: Constraints(networkType: NetworkType.connected, requiresBatteryNotLow: true),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  }
}

/// Fetches fresh forecasts for notifying spots. A failed request produces no
/// alert: cached data is never used to announce good conditions.
Future<void> checkSpots(Store store, OpenMeteoApi api, Notifier notifier, DateTime now) async {
  final settings = Settings(await store.settings());
  if (!settings.notifications) return;
  if (inQuietHours(now.toLocal(), settings.quietStart, settings.quietEnd)) return;
  for (final spot in await store.spots()) {
    if (!spot.notify || !spot.favourite) continue;
    try {
      final key = forecastKey(spot.latitude, spot.longitude);
      final shore = (await store.cachedForecast(key))?.raw.shore;
      final raw = await api.fetch(spot.latitude, spot.longitude, shore: shore);
      final forecast = parseForecast(raw, now, spot.latitude, spot.longitude);
      await store.cacheForecast(key, raw, now);
      final alert = alertFor(assess(spot: spot, forecast: forecast, now: now, settings: settings), settings);
      if (alert != null && await store.markSent(alert.key, now)) await notifier.show(alert);
    } on ApiException {
      continue;
    }
  }
}

@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, data) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    tzdata.initializeTimeZones();
    final store = await Store.open();
    await checkSpots(store, OpenMeteoApi(), Notifier(), DateTime.now().toUtc());
    return true;
  });
}
