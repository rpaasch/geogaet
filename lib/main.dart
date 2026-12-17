import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'screens/home_screen.dart';
import 'street_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await provideIosApiKey(Config.mapsApiKey);
  runApp(const GeoGaetApp());
}

class GeoGaetApp extends StatelessWidget {
  const GeoGaetApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2BC4A9);
    return MaterialApp(
      title: 'GeoGæt',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      themeMode: ThemeMode.dark,
      home: const HomeScreen(),
    );
  }
}
