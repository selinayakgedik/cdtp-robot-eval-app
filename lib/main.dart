import 'package:material_ui/material_ui.dart';

import 'services/settings/settings_repository.dart';
import 'ui/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settingsRepository = SettingsRepository();
  await settingsRepository.load();
  runApp(RobotEvalApp(settingsRepository: settingsRepository));
}

class RobotEvalApp extends StatelessWidget {
  const RobotEvalApp({
    super.key,
    required this.settingsRepository,
  });

  final SettingsRepository settingsRepository;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'YTÜ ÇDTP · Hasta Destek Robotu',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0E6BA8),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0E6BA8),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      themeMode: ThemeMode.system,
      home: HomeShell(settingsRepository: settingsRepository),
    );
  }
}
