/// Dates and times in Australian English, without extra dependencies.
library;

import 'package:timezone/timezone.dart' as tz;

const weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

tz.TZDateTime local(DateTime t, tz.Location location) => tz.TZDateTime.from(t, location);

/// "6:00 AM"
String clock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// "6 AM"
String shortClock(DateTime t) => clock(t).replaceFirst(':00', '');

String timeRange(DateTime start, DateTime end, tz.Location location) =>
    '${clock(local(start, location))} to ${clock(local(end, location))}';

/// "4 to 6 AM" or "10 AM to 1 PM", for headings.
String briefRange(DateTime start, DateTime end, tz.Location location) {
  final a = shortClock(local(start, location)), b = shortClock(local(end, location));
  final same = a.substring(a.length - 2) == b.substring(b.length - 2);
  return '${same ? a.substring(0, a.length - 3) : a} to $b';
}

/// [dayName] for use inside a sentence: "today", "tomorrow", "on Saturday 2 January".
String whenName(DateTime date, DateTime today) {
  final name = dayName(date, today);
  return name == 'Today' || name == 'Tomorrow' ? name.toLowerCase() : 'on $name';
}

/// "Today", "Tomorrow" or "Saturday 2 January". [date] is a calendar date.
String dayName(DateTime date, DateTime today) {
  final d = DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  if (d == 0) return 'Today';
  if (d == 1) return 'Tomorrow';
  return '${weekdays[date.weekday - 1]} ${date.day} ${months[date.month - 1]}';
}

/// "Monday 28 December, 9:15 AM"
String stamp(DateTime t) => '${weekdays[t.weekday - 1]} ${t.day} ${months[t.month - 1]}, ${clock(t)}';
