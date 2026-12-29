/// The forecast shown under the map: the current spot, or a pin dropped
/// anywhere, with the extra tabs fetched only when they are opened.
library;

import 'package:flutter/foundation.dart';

import '../data/api.dart';
import '../data/extras.dart';
import '../models/models.dart';
import 'app_state.dart';
import 'assessment.dart';

enum Extra { models, levels, air }

class PlaceForecast extends ChangeNotifier {
  /// [pin] is a place that has not been chosen as a spot. Without it, this
  /// follows the app's current spot.
  PlaceForecast(this.state, [this.pin]) {
    if (pin != null) load();
  }

  final AppState state;
  final Spot? pin;

  Assessment? _own;
  String? _error;
  bool _loading = false, _disposed = false;
  final _extras = <Extra, Series>{};
  final _problems = <Extra, String>{};
  final _busy = <Extra>{};

  Spot? get spot => pin ?? state.spot;
  Assessment? get assessment => pin == null ? state.assessment : _own;
  bool get loading => pin == null ? state.loading : _loading;
  String? get error => pin == null ? state.error : _error;

  Series? extra(Extra e) => _extras[e];
  String? problem(Extra e) => _problems[e];

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> load() async {
    final p = pin;
    if (p == null) return state.refresh();
    _loading = true;
    _error = null;
    _tell();
    try {
      final now = state.now();
      final forecast = parseForecast(await state.api.fetch(p.latitude, p.longitude), now, p.latitude, p.longitude);
      _own = assess(spot: p, forecast: forecast, now: now, settings: state.settings);
    } on ApiException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'The forecast could not be read. Please try again.';
    }
    _loading = false;
    _tell();
  }

  /// Fetches [e] unless it is held or on its way.
  Future<void> want(Extra e, {bool again = false}) async {
    final s = spot;
    if (s == null || _extras.containsKey(e) || _busy.contains(e) || (_problems.containsKey(e) && !again)) return;
    _busy.add(e);
    _problems.remove(e);
    try {
      final uri = switch (e) {
        Extra.models => modelsUri(s.latitude, s.longitude),
        Extra.levels => levelsUri(s.latitude, s.longitude),
        Extra.air => airUri(s.latitude, s.longitude),
      };
      _extras[e] = Series.parse(await state.api.get(uri));
    } on ApiException catch (x) {
      _problems[e] = x.message;
    }
    _busy.remove(e);
    _tell();
  }
}
