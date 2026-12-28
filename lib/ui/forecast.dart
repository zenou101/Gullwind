/// Seven-day forecast.
library;

import 'package:material_ui/material_ui.dart';

import '../engine/profiles.dart';
import '../engine/scoring.dart';
import '../engine/windows.dart';
import '../services/app_state.dart';
import '../services/assessment.dart';
import '../services/format.dart';
import 'common.dart';
import 'day_detail.dart';

class ForecastScreen extends StatelessWidget {
  const ForecastScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final a = state.assessment;
    if (a == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            state.spot == null ? 'Choose a location on the Home screen first.' : state.error ?? 'Loading the forecast…',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final updated = stamp(local(a.forecast.fetchedAt, a.location));
    return RefreshIndicator(
      onRefresh: state.refresh,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          SectionTitle('${state.spot!.name}: next 7 days'),
          if (a.stale) Notice('Saved forecast downloaded $updated.', icon: Icons.history_rounded),
          for (final day in a.days) _DayCard(state: state, a: a, day: day),
          Text('Downloaded $updated. Times are local to the fishing spot.', style: const TextStyle(color: textSoft)),
          TextButton(
            onPressed: () => openLink(context, 'https://open-meteo.com/'),
            child: const Text('Weather data by Open-Meteo.com'),
          ),
        ],
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.state, required this.a, required this.day});
  final AppState state;
  final Assessment a;
  final DaySummary day;

  String _range(Iterable<double?> values, String Function(double) format) {
    final v = values.whereType<double>().toList();
    if (v.isEmpty) return 'not available';
    v.sort();
    final lo = format(v.first), hi = format(v.last);
    return lo == hi ? lo : '$lo to $hi';
  }

  @override
  Widget build(BuildContext context) {
    if (day.hours.isEmpty) return const SizedBox.shrink();
    final s = state.settings;
    final lightHours = day.hours.where((h) => h.daylight).toList();
    final hours = lightHours.isEmpty ? day.hours : lightHours;
    final w = day.best;
    final hazard = day.worstHazard;
    final marine = methodProfiles[state.spot!.method]!.weights.containsKey(Factor.waves);
    return Panel(
      onTap: () => openDay(context, state, day.date),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(dayName(day.date, a.today), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          a.expired
              ? const Text('Forecast expired', style: TextStyle(color: bad))
              : RatingBadge(day.rating, score: day.score),
          const SizedBox(height: 10),
          if (!a.expired)
            Text(
              w == null ? 'No favourable fishing time' : 'Best: ${timeRange(w.start, w.end, a.location)}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
            ),
          if (hazard != HazardLevel.none)
            Text(
              '⚠ ${day.hazardMessages.join('. ')}',
              style: TextStyle(color: hazard == HazardLevel.hazardous ? bad : amber),
            ),
          Fact(Icons.thermostat_rounded, 'Temperature', _range(hours.map((h) => h.data.airTemp), (v) => s.temp(v))),
          Fact(Icons.air_rounded, 'Wind', _range(hours.map((h) => h.data.windSpeed), (v) => s.wind(v))),
          Fact(
            Icons.water_drop_outlined,
            'Rain chance',
            _range(hours.map((h) => h.data.rainProbability), (v) => '${v.round()}%'),
          ),
          if (marine)
            Fact(
              Icons.waves_rounded,
              'Waves',
              _range(hours.map((h) => h.data.waveHeight), (v) => '${v.toStringAsFixed(1)} m'),
            ),
          const Text(
            'Tap for hour by hour',
            style: TextStyle(color: lagoon, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
