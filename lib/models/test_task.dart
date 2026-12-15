/// Teknik Şartname Bölüm 5.2'deki 4 zorunlu test görevi.
enum TestTask {
  staticBalance(
    code: 'Modül A',
    title: 'Statik Denge',
    shortTitle: 'Statik Denge',
    successMetric: '30 sn boyunca düşmeden dengede kalmak (±2 sn tolerans)',
    targetDurationSeconds: 30,
  ),
  robotGuidance(
    code: 'Modül B',
    title: 'Robot Yönlendirmesi',
    shortTitle: 'Yönlendirme',
    successMetric: 'Doğru yön ve 0.8 – 1.2 m aralığında kat edilen mesafe',
    targetDurationSeconds: 20,
  ),
  charging(
    code: 'Modül C',
    title: 'Şarj Etme',
    shortTitle: 'Şarj Etme',
    successMetric: 'Yerleşme sonrası şarj başlangıcının 5 sn içinde tespiti',
    targetDurationSeconds: 15,
  ),
  integratedMission(
    code: 'Modül E',
    title: 'Bütünleşik Görev',
    shortTitle: 'Bütünleşik',
    successMetric:
        '5 sn denge → 0.8–1.2 m taşıma (kutu düşmeden) → otonom şarj (≤ 5 sn)',
    targetDurationSeconds: 45,
  );

  const TestTask({
    required this.code,
    required this.title,
    required this.shortTitle,
    required this.successMetric,
    required this.targetDurationSeconds,
  });

  final String code;
  final String title;
  final String shortTitle;
  final String successMetric;
  final int targetDurationSeconds;

  static TestTask fromName(String name) => TestTask.values.firstWhere(
        (t) => t.name == name,
        orElse: () => TestTask.staticBalance,
      );
}

/// Şartname Bölüm 5.2: Kameradan canlı tespit edilecek hareket durumu.
enum RobotMotionState {
  staticBalance('Statik Denge'),
  moving('Hareket Ediyor'),
  turning('Dönüyor'),
  recovering('Toparlanma / Denge Bulma');

  const RobotMotionState(this.label);
  final String label;
}

/// Şartname Bölüm 5.2: Kameradan canlı tespit edilecek yön bilgisi.
enum RobotDirection {
  none('Sabit'),
  forward('İleri'),
  backward('Geri'),
  left('Sol'),
  right('Sağ');

  const RobotDirection(this.label);
  final String label;

  static RobotDirection fromName(String name) => RobotDirection.values.firstWhere(
        (d) => d.name == name,
        orElse: () => RobotDirection.none,
      );
}
