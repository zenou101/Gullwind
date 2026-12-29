import 'package:fishmate/ui/map/coast.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the coastline and towns come with the app', () async {
    final (coast, towns) = await loadCoast();
    expect(coast.length, greaterThan(500));
    final sydney = towns.firstWhere((t) => t.name == 'Sydney');
    // Where web maps put it: 151.2 east is 0.92 of the way across.
    expect(sydney.at.dx, closeTo(0.92, 0.001));
    expect(sydney.at.dy, closeTo(0.6, 0.001));
    expect(coast.any((c) => c.box.inflate(0.0005).contains(sydney.at)), isTrue);
  });
}
