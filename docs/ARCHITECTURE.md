# Architecture

    lib/
      models/     plain value types
      data/       Open-Meteo client and parser, wind blend, measured wind, SQLite store, species, update check
      engine/     scoring, hazards, windows, sun and moon, personalisation (no Flutter)
      services/   app state, settings, alerts, background notifications, voice, export
      ui/         screens

`AppState` is a single `ChangeNotifier`; screens rebuild with `ListenableBuilder`. Raw provider responses are cached in SQLite and parsed on load, so offline display uses the same path as live data. Times are stored as UTC and shown in the spot's IANA timezone using the `timezone` database, which handles daylight saving.

SQLite tables: `spots`, `trips`, `forecasts`, `settings`, `sent` (alert de-duplication). Schema changes must bump `dbVersion` in `db.dart` and add an `onUpgrade` step so upgrades keep data.

## Dependencies

| Package | Use |
|---|---|
| material_ui | Flutter's Material widgets |
| http | Requests |
| sqflite, path, path_provider | Storage |
| geolocator | GPS |
| timezone | Local time and daylight saving |
| flutter_local_notifications, workmanager | Alerts and background checks |
| flutter_tts | Android speech |
| url_launcher | Windy, Bureau, fisheries and download links |
| image_picker | Logbook photos |
| share_plus | Log export |
| package_info_plus | Installed version |

Exact versions are locked in `pubspec.lock`.
