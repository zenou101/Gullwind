import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

import 'data/api.dart';
import 'data/db.dart';
import 'services/app_state.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tzdata.initializeTimeZones();
  final state = AppState(store: await Store.open(), api: OpenMeteoApi());
  runApp(FishMateApp(state: state));
  await state.start();
  // Re-register the background check after reinstalls and updates.
  if (state.settings.notifications) await state.notifier.schedule(true);
}
