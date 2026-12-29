/// SQLite storage. Everything the app remembers lives here, on the device.
library;

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/models.dart';
import 'api.dart';

const dbVersion = 3;

Future<void> createSchema(Database db, int version) async {
  await db.execute('''CREATE TABLE spots(
    id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, lat REAL NOT NULL, lon REAL NOT NULL,
    region TEXT, timezone TEXT, method TEXT, species TEXT, favourite INTEGER, notify INTEGER, last_used INTEGER)''');
  await db.execute('''CREATE TABLE trips(
    id INTEGER PRIMARY KEY AUTOINCREMENT, spot_id INTEGER, spot_name TEXT NOT NULL, start INTEGER NOT NULL,
    finish INTEGER NOT NULL, method TEXT, target TEXT, caught TEXT, count INTEGER, size TEXT, notes TEXT,
    photos TEXT, conditions TEXT, lat REAL, lon REAL)''');
  await db.execute('''CREATE TABLE forecasts(
    key TEXT PRIMARY KEY, weather TEXT NOT NULL, marine TEXT, wind TEXT, wind_sea TEXT, shore TEXT,
    fetched_at INTEGER NOT NULL)''');
  await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT)');
  await db.execute('CREATE TABLE sent(key TEXT PRIMARY KEY, sent_at INTEGER NOT NULL)');
}

/// Version 2 keeps the per-model wind beside each cached forecast, version 3
/// the wind over open water and the shape of the coast.
Future<void> upgradeSchema(Database db, int from, int to) async {
  if (from < 2) await db.execute('ALTER TABLE forecasts ADD COLUMN wind TEXT');
  if (from < 3) {
    await db.execute('ALTER TABLE forecasts ADD COLUMN wind_sea TEXT');
    await db.execute('ALTER TABLE forecasts ADD COLUMN shore TEXT');
  }
}

String forecastKey(double lat, double lon) => '${lat.toStringAsFixed(3)},${lon.toStringAsFixed(3)}';

class TripRecord {
  const TripRecord(this.trip, this.latitude, this.longitude);
  final Trip trip;
  final double latitude;
  final double longitude;
}

class Store {
  Store(this.db);
  final Database db;

  static Future<Store> open([String? path]) async {
    final dir = path ?? '${await getDatabasesPath()}/fishmate.db';
    return Store(await openDatabase(dir, version: dbVersion, onCreate: createSchema, onUpgrade: upgradeSchema));
  }

  Future<List<Spot>> spots() async => (await db.query('spots', orderBy: 'last_used DESC')).map(Spot.fromMap).toList();

  Future<Spot> saveSpot(Spot spot) async {
    if (spot.id == null) return spot.copyWith(id: await db.insert('spots', spot.toMap()));
    await db.update('spots', spot.toMap(), where: 'id = ?', whereArgs: [spot.id]);
    return spot;
  }

  Future<void> deleteSpot(int id) => db.delete('spots', where: 'id = ?', whereArgs: [id]);

  Future<List<TripRecord>> trips() async {
    final rows = await db.query('trips', orderBy: 'start DESC');
    DateTime at(Object? ms) => DateTime.fromMillisecondsSinceEpoch(ms as int, isUtc: true);
    return [
      for (final m in rows)
        TripRecord(
          Trip(
            id: m['id'] as int,
            spotId: m['spot_id'] as int?,
            spotName: m['spot_name'] as String,
            start: at(m['start']),
            end: at(m['finish']),
            method: FishingMethod.parse(m['method'] as String?),
            targetSpeciesId: m['target'] as String? ?? 'general',
            caughtSpecies: m['caught'] as String? ?? '',
            count: m['count'] as int? ?? 0,
            size: m['size'] as String? ?? '',
            notes: m['notes'] as String? ?? '',
            photos: (jsonDecode(m['photos'] as String? ?? '[]') as List).cast<String>(),
            conditions: m['conditions'] == null
                ? null
                : (jsonDecode(m['conditions'] as String) as Map).cast<String, Object?>(),
          ),
          (m['lat'] as num?)?.toDouble() ?? -32,
          (m['lon'] as num?)?.toDouble() ?? 116,
        ),
    ];
  }

  Future<int> saveTrip(Trip t, double lat, double lon) async {
    final values = <String, Object?>{
      'spot_id': t.spotId,
      'spot_name': t.spotName,
      'start': t.start.millisecondsSinceEpoch,
      'finish': t.end.millisecondsSinceEpoch,
      'method': t.method.name,
      'target': t.targetSpeciesId,
      'caught': t.caughtSpecies,
      'count': t.count,
      'size': t.size,
      'notes': t.notes,
      'photos': jsonEncode(t.photos),
      'conditions': t.conditions == null ? null : jsonEncode(t.conditions),
      'lat': lat,
      'lon': lon,
    };
    if (t.id == null) return db.insert('trips', values);
    await db.update('trips', values, where: 'id = ?', whereArgs: [t.id]);
    return t.id!;
  }

  Future<void> deleteTrip(int id) => db.delete('trips', where: 'id = ?', whereArgs: [id]);

  Future<({RawForecast raw, DateTime fetchedAt})?> cachedForecast(String key) async {
    final rows = await db.query('forecasts', where: 'key = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    final r = rows.first;
    return (
      raw: RawForecast(
        r['weather'] as String,
        r['marine'] as String?,
        r['wind'] as String?,
        r['wind_sea'] as String?,
        r['shore'] as String?,
      ),
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(r['fetched_at'] as int, isUtc: true),
    );
  }

  Future<void> cacheForecast(String key, RawForecast raw, DateTime at) async {
    await db.insert('forecasts', {
      'key': key,
      'weather': raw.weather,
      'marine': raw.marine,
      'wind': raw.wind,
      'wind_sea': raw.windSea,
      'shore': raw.shore,
      'fetched_at': at.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await db.delete(
      'forecasts',
      where: 'fetched_at < ?',
      whereArgs: [at.subtract(const Duration(days: 14)).millisecondsSinceEpoch],
    );
  }

  Future<Map<String, String>> settings() async => {
    for (final r in await db.query('settings')) r['key'] as String: r['value'] as String,
  };

  Future<void> setSetting(String key, String value) =>
      db.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  /// Returns true the first time a key is seen, false afterwards.
  Future<bool> markSent(String key, DateTime at) async {
    final existing = await db.query('sent', where: 'key = ?', whereArgs: [key]);
    if (existing.isNotEmpty) return false;
    await db.insert('sent', {'key': key, 'sent_at': at.millisecondsSinceEpoch});
    return true;
  }

  Future<void> deleteTrips() => db.delete('trips');

  Future<void> deleteEverything() async {
    for (final table in const ['spots', 'trips', 'forecasts', 'settings', 'sent']) {
      await db.delete(table);
    }
  }
}
