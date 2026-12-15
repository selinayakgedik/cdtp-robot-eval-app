import 'dart:convert';

/// Robot ana kontrolcüsünden (ESP32) en az 1 Hz sıklıkla gelen telemetri paketi.
///
/// Yönetim Planı (Bölüm 3.1.3) ve Teknik Şartname (Bölüm 5.2) ile uyumludur:
/// - [pitchDeg]: BNO055 mutlak gövde eğim açısı (derece).
/// - [batteryVoltage]: INA219 3S batarya gerilimi (Volt). < 10.5 V -> düşük batarya.
/// - [batteryPercent]: Batarya doluluk oranı (%0 - %100).
/// - [isCharging]: Donanımsal/INA219 şarj durumu bayrağı.
/// - [sequence]: Paket sayacı (kopma / 1 Hz kontrolü için).
class TelemetryPacket {
  const TelemetryPacket({
    required this.pitchDeg,
    required this.batteryVoltage,
    required this.batteryPercent,
    required this.isCharging,
    required this.sequence,
    required this.timestamp,
  });

  /// G5 Güvenlik sınırı: 3S Li-Ion paketi için düşük batarya eşiği (V).
  static const double lowBatteryThresholdVolts = 10.5;

  /// G5 Güvenlik sınırı: Devrilme (Fall Detection) eşiği (derece).
  static const double fallPitchThresholdDeg = 30.0;

  final double pitchDeg;
  final double batteryVoltage;
  final int batteryPercent;
  final bool isCharging;
  final int sequence;
  final DateTime timestamp;

  bool get isLowBattery => batteryVoltage < lowBatteryThresholdVolts;
  bool get isFallen => pitchDeg.abs() > fallPitchThresholdDeg;

  /// ESP32'den gelen JSON metnini [TelemetryPacket] nesnesine çevirir.
  ///
  /// Örnek JSON:
  /// `{"pitch": 1.4, "v": 11.8, "pct": 78, "chg": 0, "seq": 42}`
  factory TelemetryPacket.fromJsonString(String rawJson) {
    final map = jsonDecode(rawJson) as Map<String, dynamic>;
    return TelemetryPacket.fromJson(map);
  }

  factory TelemetryPacket.fromJson(Map<String, dynamic> json) {
    final rawChg = json['chg'];
    final charging = rawChg is bool
        ? rawChg
        : (rawChg is num ? rawChg != 0 : false);

    return TelemetryPacket(
      pitchDeg: (json['pitch'] as num?)?.toDouble() ?? 0.0,
      batteryVoltage: (json['v'] as num?)?.toDouble() ?? 0.0,
      batteryPercent: (json['pct'] as num?)?.toInt().clamp(0, 100) ?? 0,
      isCharging: charging,
      sequence: (json['seq'] as num?)?.toInt() ?? 0,
      timestamp: DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'pitch': double.parse(pitchDeg.toStringAsFixed(2)),
        'v': double.parse(batteryVoltage.toStringAsFixed(2)),
        'pct': batteryPercent,
        'chg': isCharging ? 1 : 0,
        'seq': sequence,
        'ts': timestamp.toIso8601String(),
      };
}
