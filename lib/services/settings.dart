/// User preferences and unit formatting.
library;

enum WindUnit {
  kmh('km/h', 1),
  knots('knots', 0.539957),
  ms('m/s', 0.277778);

  const WindUnit(this.label, this.factor);
  final String label;
  final double factor;
}

class Settings {
  Settings([Map<String, String>? values]) : values = values ?? {};
  final Map<String, String> values;

  bool flag(String key, [bool fallback = false]) => values[key] == null ? fallback : values[key] == 'true';
  int integer(String key, int fallback) => int.tryParse(values[key] ?? '') ?? fallback;
  double number(String key, double fallback) => double.tryParse(values[key] ?? '') ?? fallback;

  WindUnit get windUnit => WindUnit.values.firstWhere((u) => u.name == values['windUnit'], orElse: () => WindUnit.kmh);
  bool get fahrenheit => flag('fahrenheit');
  double get textScale => number('textScale', 1);
  double get speechRate => number('speechRate', 0.45);
  bool get advanced => flag('advanced');
  bool get solunar => flag('solunar');
  bool get nightFishing => flag('nightFishing');
  bool get notifications => flag('notifications');
  int get threshold => integer('threshold', 85);
  int get quietStart => integer('quietStart', 21);
  int get quietEnd => integer('quietEnd', 7);
  int? get defaultSpot => int.tryParse(values['defaultSpot'] ?? '');

  String wind(double? kmh) => kmh == null ? 'not available' : '${(kmh * windUnit.factor).round()} ${windUnit.label}';

  String windNumber(double kmh) => '${(kmh * windUnit.factor).round()}';

  String tempNumber(double c) => '${(fahrenheit ? c * 9 / 5 + 32 : c).round()}';

  String temp(double? c) =>
      c == null ? 'not available' : (fahrenheit ? '${(c * 9 / 5 + 32).round()}°F' : '${c.round()}°C');
}
