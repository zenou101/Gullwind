/// Seven-day forecast.
library;

import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/assessment.dart';
import '../services/format.dart';
import 'common.dart';
import 'day_detail.dart' show openDay;
import 'home.dart';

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
        padding: EdgeInsets.fromLTRB(gutter(context), 4, gutter(context), 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          SectionTitle('${state.spot!.name}: next 7 days'),
          if (!a.expired) _Week(state: state, a: a),
          if (a.stale) Notice('Saved forecast downloaded $updated.', icon: Icons.history_rounded),
          for (final day in a.days)
            if (day.hours.isNotEmpty)
              Panel(
                padding: 8,
                child: DayRow(state: state, a: a, day: day),
              ),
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

/// The week's scores side by side; tap a day to open it.
class _Week extends StatelessWidget {
  const _Week({required this.state, required this.a});
  final AppState state;
  final Assessment a;

  @override
  Widget build(BuildContext context) => Panel(
    padding: 10,
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.25,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final d in a.days)
            Expanded(
              child: Semantics(
                button: true,
                label: '${weekdays[d.date.weekday - 1]}, ${d.rating.label}${d.score == null ? '' : ' ${d.score}'}',
                excludeSemantics: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: d.hours.isEmpty ? null : () => openDay(context, state, d.date),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [
                        Text('${d.score ?? '–'}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        Container(
                          width: 26,
                          height: 10 + (d.score ?? 0) * 0.9,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(13),
                            color: ratingColor(d.rating),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(weekdays[d.date.weekday - 1].substring(0, 3), style: const TextStyle(fontSize: 15)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
