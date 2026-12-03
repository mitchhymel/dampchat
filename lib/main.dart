import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'matrix/client_setup.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Loads the vodozemac crypto library and opens the local database, then
  // restores any saved session so a returning user skips the login page.
  final client = await createMatrixClient();
  await client.init(waitForFirstSync: false);

  runApp(DampchatApp(client: client));
}
