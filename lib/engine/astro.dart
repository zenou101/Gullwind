/// Local sun and moon calculations. No network needed.
///
/// Formulas follow the low-precision algorithms in Meeus, "Astronomical
/// Algorithms", in the compact form published by the SunCalc project
/// (Vladimir Agafonkin, BSD-2-Clause). Expect rise and set times within a few
/// minutes and moon illumination within a few percent.
library;

import 'dart:math' as math;

const _rad = math.pi / 180;
const _obliquity = _rad * 23.4397;

double _days(DateTime t) => t.toUtc().millisecondsSinceEpoch / 86400000 - 0.5 + 2440588 - 2451545;

double _ra(double l, double b) =>
    math.atan2(math.sin(l) * math.cos(_obliquity) - math.tan(b) * math.sin(_obliquity), math.cos(l));
double _dec(double l, double b) =>
    math.asin(math.sin(b) * math.cos(_obliquity) + math.cos(b) * math.sin(_obliquity) * math.sin(l));

({double ra, double dec}) _sun(double d) {
  final m = _rad * (357.5291 + 0.98560028 * d);
  final c = _rad * (1.9148 * math.sin(m) + 0.02 * math.sin(2 * m) + 0.0003 * math.sin(3 * m));
  final l = m + c + _rad * 102.9372 + math.pi;
  return (ra: _ra(l, 0), dec: _dec(l, 0));
}

({double ra, double dec, double dist}) _moon(double d) {
  final l = _rad * (218.316 + 13.176396 * d);
  final m = _rad * (134.963 + 13.064993 * d);
  final f = _rad * (93.272 + 13.229350 * d);
  final lon = l + _rad * 6.289 * math.sin(m);
  final lat = _rad * 5.128 * math.sin(f);
  return (ra: _ra(lon, lat), dec: _dec(lon, lat), dist: 385001 - 20905 * math.cos(m));
}

double _altitude(double d, double lat, double lon, double ra, double dec) {
  final h = _rad * (280.16 + 360.9856235 * d) + _rad * lon - ra;
  final phi = _rad * lat;
  return math.asin(math.sin(phi) * math.sin(dec) + math.cos(phi) * math.cos(dec) * math.cos(h));
}

double sunAltitude(DateTime t, double lat, double lon) {
  final d = _days(t);
  final s = _sun(d);
  return _altitude(d, lat, lon, s.ra, s.dec) / _rad;
}

double _moonAltitude(DateTime t, double lat, double lon) {
  final d = _days(t);
  final m = _moon(d);
  return _altitude(d, lat, lon, m.ra, m.dec) / _rad;
}

/// First upward and first downward crossing of [threshold] within 24 hours.
({DateTime? rise, DateTime? set}) _crossings(DateTime start, double threshold, double Function(DateTime) altitude) {
  DateTime? rise, set;
  const step = Duration(minutes: 10);
  var a = altitude(start) - threshold;
  for (var i = 1; i <= 144; i++) {
    final t = start.add(step * i);
    final b = altitude(t) - threshold;
    if ((a < 0) != (b < 0)) {
      final at = t.subtract(step).add(Duration(seconds: (600 * a / (a - b)).round()));
      if (a < 0) {
        rise ??= at;
      } else {
        set ??= at;
      }
    }
    a = b;
  }
  return (rise: rise, set: set);
}

/// [localMidnight] is the UTC instant at which the local day starts.
({DateTime? rise, DateTime? set}) sunTimes(DateTime localMidnight, double lat, double lon) =>
    _crossings(localMidnight, -0.833, (t) => sunAltitude(t, lat, lon));

({DateTime? rise, DateTime? set}) moonTimes(DateTime localMidnight, double lat, double lon) =>
    _crossings(localMidnight, 0.133, (t) => _moonAltitude(t, lat, lon));

class MoonInfo {
  const MoonInfo(this.illumination, this.phase);

  /// Lit fraction, 0 to 1.
  final double illumination;

  /// Position in the lunar cycle: 0 new, 0.5 full, approaching 1 new again.
  final double phase;

  double get ageDays => phase * 29.530589;

  String get name {
    const names = [
      'New moon',
      'Waxing crescent',
      'First quarter',
      'Waxing gibbous',
      'Full moon',
      'Waning gibbous',
      'Last quarter',
      'Waning crescent',
    ];
    return names[((phase * 8) + 0.5).floor() % 8];
  }
}

MoonInfo moonInfo(DateTime t) {
  final d = _days(t);
  final s = _sun(d);
  final m = _moon(d);
  const sunDistance = 149598000.0;
  final phi = math.acos(math.sin(s.dec) * math.sin(m.dec) + math.cos(s.dec) * math.cos(m.dec) * math.cos(s.ra - m.ra));
  final inc = math.atan2(sunDistance * math.sin(phi), m.dist - sunDistance * math.cos(phi));
  final angle = math.atan2(
    math.cos(s.dec) * math.sin(s.ra - m.ra),
    math.sin(s.dec) * math.cos(m.dec) - math.cos(s.dec) * math.sin(m.dec) * math.cos(s.ra - m.ra),
  );
  return MoonInfo((1 + math.cos(inc)) / 2, 0.5 + 0.5 * inc * (angle < 0 ? -1 : 1) / math.pi);
}

/// Traditional solunar periods: "major" around the moon overhead and
/// underfoot, "minor" around moonrise and moonset. This is folklore with weak
/// evidence, so it is shown for interest only and never affects the score.
List<({DateTime time, bool major})> solunarPeriods(DateTime localMidnight, double lat, double lon) {
  final out = <({DateTime time, bool major})>[];
  const step = Duration(minutes: 10);
  var prev = _moonAltitude(localMidnight.subtract(step), lat, lon);
  var cur = _moonAltitude(localMidnight, lat, lon);
  for (var i = 1; i <= 144; i++) {
    final next = _moonAltitude(localMidnight.add(step * i), lat, lon);
    if ((cur > prev && cur >= next) || (cur < prev && cur <= next)) {
      out.add((time: localMidnight.add(step * (i - 1)), major: true));
    }
    prev = cur;
    cur = next;
  }
  final m = moonTimes(localMidnight, lat, lon);
  if (m.rise != null) out.add((time: m.rise!, major: false));
  if (m.set != null) out.add((time: m.set!, major: false));
  out.sort((a, b) => a.time.compareTo(b.time));
  return out;
}
