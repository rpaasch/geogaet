import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'insets.dart';
import 'push.dart';
import 'screens/home_screen.dart';
import 'street_view.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await provideIosApiKey(Config.mapsApiKey);
  // Notifikationer (gør intet uden Firebase-oplysninger). Må ikke holde appen tilbage.
  await Push.init().timeout(const Duration(seconds: 5), onTimeout: () {});
  runApp(const PlonkadonkApp());
}

class PlonkadonkApp extends StatelessWidget {
  const PlonkadonkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Plonkadonk',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: (context, child) => PillInset.wrap(context, child!),
      home: const HomeScreen(),
    );
  }
}
