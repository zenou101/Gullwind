/// Seven-day forecast.
library;

import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/format.dart';
import 'common.dart';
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
        padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          SectionTitle('${state.spot!.name}: next 7 days'),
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
