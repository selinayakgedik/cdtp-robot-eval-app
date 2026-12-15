import 'package:material_ui/material_ui.dart';

import '../services/reporting/report_repository.dart';
import '../services/settings/settings_repository.dart';
import 'screens/live_test_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/settings_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.settingsRepository,
  });

  final SettingsRepository settingsRepository;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final ReportRepository _reportRepository = ReportRepository();
  int _tabIndex = 0;
  int _reportsRefreshToken = 0;

  @override
  Widget build(BuildContext context) {
    final titles = [
      'ÇDTP · Robot Değerlendirme',
      'Değiştirilemez Test Raporları',
      'Ayarlar ve Kalibrasyon',
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tabIndex]),
        centerTitle: false,
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          LiveTestScreen(
            reportRepository: _reportRepository,
            settingsRepository: widget.settingsRepository,
            onReportSaved: () => setState(() => _reportsRefreshToken++),
          ),
          ReportsScreen(
            reportRepository: _reportRepository,
            refreshToken: _reportsRefreshToken,
          ),
          SettingsScreen(
            settingsRepository: widget.settingsRepository,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.radar_outlined),
            selectedIcon: Icon(Icons.radar),
            label: 'Canlı Test',
          ),
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment_turned_in),
            label: 'Raporlar',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune),
            label: 'Ayarlar',
          ),
        ],
      ),
    );
  }
}
