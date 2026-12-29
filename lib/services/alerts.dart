/// Decides which spots deserve a notification. Pure logic, no plugins.
library;

import '../engine/scoring.dart';
import '../engine/windows.dart';
import '../models/models.dart';
import 'assessment.dart';
import 'format.dart';
import 'settings.dart';

class Alert {
  const Alert(this.key, this.id, this.title, this.body);

  /// One alert per spot per local day.
  final String key;
  final int id;
  final String title;
  final String body;
}

/// Quiet hours use the phone's own clock and may wrap past midnight.
bool inQuietHours(DateTime phoneLocal, int start, int end) {
  if (start == end) return false;
  final h = phoneLocal.hour;
  return start < end ? h >= start && h < end : h >= start || h < end;
}

/// Alerts only from a fresh forecast, complete data and no warnings at all.
Alert? alertFor(Assessment a, Settings settings) {
  final Spot spot = a.spot;
  if (a.stale) return null;
  final limit = a.now.add(const Duration(hours: 48));
  for (final day in a.days) {
    for (final FishingWindow w in day.windows) {
      if (w.start.isAfter(limit)) continue;
      if (w.score < settings.threshold || w.cautions.isNotEmpty) continue;
      if (day.worstHazard == HazardLevel.hazardous || w.hours.any((h) => h.confidence == Confidence.low)) continue;
      final when = dayName(day.date, a.today);
      final start = local(w.start, a.location), end = local(w.end, a.location);
      return Alert(
        '${spot.id}-${day.date.year}-${day.date.month}-${day.date.day}',
        (spot.id ?? 0) * 100 + day.date.day,
        'Gullwind: ${spot.name}',
        '${w.rating.label} fishing conditions are forecast ${when == 'Today' || when == 'Tomorrow' ? when.toLowerCase() : 'on $when'} '
            'between ${shortClock(start)} and ${shortClock(end)}. Check weather warnings before leaving.',
      );
    }
  }
  return null;
}
