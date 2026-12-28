/// Logbook export. Only ever runs when the user asks for it.
library;

import '../data/db.dart';
import '../data/species.dart';

/// Quotes a CSV cell and neutralises values a spreadsheet would run as formulas.
String csvCell(Object? value) {
  var s = '${value ?? ''}';
  if (s.startsWith(RegExp(r'[=+\-@\t\r]')) && num.tryParse(s) == null) s = "'$s";
  return '"${s.replaceAll('"', '""')}"';
}

String tripsToCsv(List<TripRecord> trips) {
  final rows = <List<Object?>>[
    [
      'Location',
      'Start',
      'Finish',
      'Method',
      'Target',
      'Caught',
      'Count',
      'Size',
      'Notes',
      'Latitude',
      'Longitude',
      'Wind km/h',
      'Wave m',
      'Swell m',
      'Pressure hPa',
      'Sea temp C',
    ],
    for (final r in trips)
      [
        r.trip.spotName,
        r.trip.start.toLocal().toIso8601String(),
        r.trip.end.toLocal().toIso8601String(),
        r.trip.method.label,
        speciesById(r.trip.targetSpeciesId).name,
        r.trip.caughtSpecies,
        r.trip.count,
        r.trip.size,
        r.trip.notes,
        r.latitude,
        r.longitude,
        r.trip.conditions?['wind'],
        r.trip.conditions?['wave'],
        r.trip.conditions?['swell'],
        r.trip.conditions?['pressure'],
        r.trip.conditions?['sea'],
      ],
  ];
  return rows.map((r) => r.map(csvCell).join(',')).join('\r\n');
}
