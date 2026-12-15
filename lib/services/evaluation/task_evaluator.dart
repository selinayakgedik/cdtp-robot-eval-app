import '../../models/telemetry_packet.dart';
import '../../models/test_task.dart';

class EvaluationResult {
  const EvaluationResult({
    required this.passed,
    required this.summary,
  });

  final bool passed;
  final String summary;
}

/// Teknik Şartname Bölüm 5.2 ve Bölüm 8 (Ö4) başarı metriklerine göre
/// otomatik GEÇTİ / KALDI kararı üreten değerlendirme motoru.
class TaskEvaluator {
  const TaskEvaluator._();

  static const double durationToleranceSec = 2.0;
  static const double minTargetDistanceM = 0.8;
  static const double maxTargetDistanceM = 1.2;
  static const double maxChargingStartSec = 5.0;
  static const int maxAllowedDisconnectMs = 2000;

  static EvaluationResult evaluate({
    required TestTask task,
    required double durationSeconds,
    required double measuredDistanceMeters,
    required RobotDirection dominantDirection,
    required double maxAbsPitchDeg,
    required bool boxIntact,
    required bool inChargingDock,
    required double? chargingDetectedInSeconds,
    required int telemetrySampleCount,
    required int maxDisconnectMs,
  }) {
    final reasons = <String>[];

    // Ortak zorunlu koşullar (Bölüm 5.2 & Bölüm 7)
    if (!boxIntact) {
      reasons.add('İlaç kutusu görev sırasında düştü / kayboldu.');
    }
    if (maxAbsPitchDeg > TelemetryPacket.fallPitchThresholdDeg) {
      reasons.add(
        'Robot devrilme sınırını (±${TelemetryPacket.fallPitchThresholdDeg.toStringAsFixed(0)}°) aştı '
        '(maks: ${maxAbsPitchDeg.toStringAsFixed(1)}°).',
      );
    }
    if (telemetrySampleCount == 0) {
      reasons.add('Robottan hiç 1 Hz telemetri verisi alınamadı.');
    }
    if (maxDisconnectMs > maxAllowedDisconnectMs) {
      reasons.add(
        'Kablosuz bağlantı 2 sn sınırından uzun koptu (${(maxDisconnectMs / 1000).toStringAsFixed(1)} sn).',
      );
    }

    // Göreve özel başarı ölçütleri
    switch (task) {
      case TestTask.staticBalance:
        const minDuration = 30.0 - durationToleranceSec; // 28 sn
        if (durationSeconds < minDuration) {
          reasons.add(
            'Statik denge süresi yetersiz (${durationSeconds.toStringAsFixed(1)} sn < 30±2 sn).',
          );
        }
      case TestTask.robotGuidance:
        if (measuredDistanceMeters < minTargetDistanceM ||
            measuredDistanceMeters > maxTargetDistanceM) {
          reasons.add(
            'Kat edilen mesafe 0.8–1.2 m aralığı dışında (${measuredDistanceMeters.toStringAsFixed(2)} m).',
          );
        }
        if (dominantDirection == RobotDirection.none) {
          reasons.add('Kameradan geçerli bir hareket yönü tespit edilemedi.');
        }
      case TestTask.charging:
        if (!inChargingDock) {
          reasons.add('Kameradan şarj istasyonuna yerleşme doğrulanamadı.');
        }
        if (chargingDetectedInSeconds == null) {
          reasons.add('Robottan şarj başlangıç sinyali alınamadı.');
        } else if (chargingDetectedInSeconds > maxChargingStartSec) {
          reasons.add(
            'Şarj başlangıcı 5 sn sınırını aştı (${chargingDetectedInSeconds.toStringAsFixed(1)} sn).',
          );
        }
      case TestTask.integratedMission:
        if (measuredDistanceMeters < minTargetDistanceM ||
            measuredDistanceMeters > maxTargetDistanceM) {
          reasons.add(
            'Taşıma mesafesi 0.8–1.2 m aralığı dışında (${measuredDistanceMeters.toStringAsFixed(2)} m).',
          );
        }
        if (!inChargingDock || chargingDetectedInSeconds == null) {
          reasons.add('Görev sonunda otonom şarj başlangıcı doğrulanamadı.');
        } else if (chargingDetectedInSeconds > maxChargingStartSec) {
          reasons.add(
            'Şarj başlangıcı 5 sn sınırını aştı (${chargingDetectedInSeconds.toStringAsFixed(1)} sn).',
          );
        }
    }

    if (reasons.isEmpty) {
      return EvaluationResult(
        passed: true,
        summary: '${task.title} tüm şartname kriterlerini başarıyla sağladı.',
      );
    }

    return EvaluationResult(
      passed: false,
      summary: reasons.join(' '),
    );
  }
}
