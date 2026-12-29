/// The separate assessments behind a score, each with its reason.
library;

import 'package:material_ui/material_ui.dart';

import '../engine/scoring.dart';
import '../services/assessment.dart';
import '../services/format.dart';
import 'common.dart';

class AssessmentPanel extends StatelessWidget {
  const AssessmentPanel({super.key, required this.a, required this.hour});
  final Assessment a;

  /// The hour being explained.
  final HourScore hour;

  @override
  Widget build(BuildContext context) {
    final t = local(hour.time, a.location);
    final held = heldBack(hour);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How ${shortClock(t)} ${whenName(t, a.today)} looks', style: Theme.of(context).textTheme.titleLarge),
          if (held != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(held, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          for (final j in judgements(hour)) _row(j),
          const SizedBox(height: 14),
          Text(
            'From Open-Meteo, updated ${stamp(local(a.forecast.fetchedAt, a.location))}. '
            'These are estimates, not a chance of catching fish.',
            style: const TextStyle(color: textSoft, fontSize: 16),
          ),
        ],
      ),
    );
  }

  Widget _row(Judgement j) {
    final color = switch (j.hazard) {
      HazardLevel.hazardous => bad,
      HazardLevel.caution => amber,
      _ => j.score == null ? textMain : ratingColor(Rating.of(j.score)),
    };
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              // Falls onto two lines rather than squeeze when text is large.
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text(j.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  Text(
                    j.verdict,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: color),
                  ),
                ],
              ),
            ),
            if (j.score != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: ExcludeSemantics(
                  child: LinearProgressIndicator(
                    value: j.score! / 100,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(8),
                    color: color,
                    backgroundColor: const Color(0x2EFFFFFF),
                  ),
                ),
              ),
            if (j.why.isNotEmpty) Text(j.why, style: const TextStyle(color: textSoft, fontSize: 16)),
          ],
        ),
      ),
    );
  }
}
