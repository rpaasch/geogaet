import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'screens/home_screen.dart';
import 'street_view.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await provideIosApiKey(Config.mapsApiKey);
  runApp(const PlonkarooApp());
}

class PlonkarooApp extends StatelessWidget {
  const PlonkarooApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Plonkaroo',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const HomeScreen(),
    );
  }
}
