import 'package:flutter_test/flutter_test.dart';
import 'package:robot_eval_app/models/telemetry_packet.dart';
import 'package:robot_eval_app/models/test_report.dart';
import 'package:robot_eval_app/models/test_task.dart';
import 'package:robot_eval_app/services/evaluation/task_evaluator.dart';
import 'package:robot_eval_app/services/reporting/report_repository.dart';

void main() {
  test('TelemetryPacket JSON ayrıştırma ve güvenlik eşikleri', () {
    final packet = TelemetryPacket.fromJsonString(
      '{"pitch": 1.4, "v": 10.3, "pct": 14, "chg": 1, "seq": 9}',
    );
    expect(packet.pitchDeg, 1.4);
    expect(packet.batteryVoltage, 10.3);
    expect(packet.batteryPercent, 14);
    expect(packet.isCharging, isTrue);
    expect(packet.isLowBattery, isTrue);
    expect(packet.isFallen, isFalse);
  });

  test('TaskEvaluator statik denge (30±2 sn) ve yönlendirme (0.8-1.2 m)', () {
    final passBalance = TaskEvaluator.evaluate(
      task: TestTask.staticBalance,
      durationSeconds: 30.0,
      measuredDistanceMeters: 0.02,
      dominantDirection: RobotDirection.none,
      maxAbsPitchDeg: 3.2,
      boxIntact: true,
      inChargingDock: false,
      chargingDetectedInSeconds: null,
      telemetrySampleCount: 30,
      maxDisconnectMs: 0,
    );
    expect(passBalance.passed, isTrue);

    final failBoxDropped = TaskEvaluator.evaluate(
      task: TestTask.robotGuidance,
      durationSeconds: 12.0,
      measuredDistanceMeters: 1.0,
      dominantDirection: RobotDirection.forward,
      maxAbsPitchDeg: 4.0,
      boxIntact: false,
      inChargingDock: false,
      chargingDetectedInSeconds: null,
      telemetrySampleCount: 12,
      maxDisconnectMs: 0,
    );
    expect(failBoxDropped.passed, isFalse);
  });

  test('TestReport SHA-256 ve hash zinciri değiştirmeyi yakalar', () {
    final now = DateTime.now();
    final first = TestReport.createSigned(
      id: 'RPT-1',
      task: TestTask.charging,
      startedAt: now,
      endedAt: now.add(const Duration(seconds: 6)),
      durationSeconds: 6.0,
      passed: false,
      evaluationSummary: 'Şarj başlamadı.',
      measuredDistanceMeters: 0.2,
      detectedDirection: RobotDirection.forward,
      rotationDegrees: 0.0,
      maxAbsPitchDeg: 2.1,
      minBatteryVoltage: 11.7,
      chargingDetectedInSeconds: null,
      boxIntact: true,
      telemetrySampleCount: 6,
      maxDisconnectMs: 0,
      connectionLabel: 'BLE (CDTP-DengeRobot)',
      videoPath: null,
      videoSha256: null,
      eventLog: const ['+0.0s | Görev başlatıldı'],
      previousHash: TestReport.genesisHash,
    );
    expect(first.verifyIntegrity(), isTrue);

    final second = TestReport.createSigned(
      id: 'RPT-2',
      task: TestTask.staticBalance,
      startedAt: now.add(const Duration(minutes: 1)),
      endedAt: now.add(const Duration(minutes: 1, seconds: 30)),
      durationSeconds: 30.0,
      passed: true,
      evaluationSummary: 'Statik Denge başarılı.',
      measuredDistanceMeters: 0.01,
      detectedDirection: RobotDirection.none,
      rotationDegrees: 0.0,
      maxAbsPitchDeg: 1.9,
      minBatteryVoltage: 11.6,
      chargingDetectedInSeconds: null,
      boxIntact: true,
      telemetrySampleCount: 30,
      maxDisconnectMs: 0,
      connectionLabel: 'BLE (CDTP-DengeRobot)',
      videoPath: null,
      videoSha256: null,
      eventLog: const ['+0.0s | Görev başlatıldı', '+30.0s | Bitti'],
      previousHash: first.sha256Hash,
    );

    expect(ReportRepository.verifyChain([second, first]), isTrue);

    // Sonradan elle "passed: true" yapılırsa bütünlük doğrulaması false döner
    final tamperedJson = Map<String, dynamic>.from(first.toJson())
      ..['passed'] = true;
    final tampered = TestReport.fromJson(tamperedJson);
    expect(tampered.verifyIntegrity(), isFalse);
    // İlk kayıt arşivden silinirse zincir bozulur
    expect(ReportRepository.verifyChain([second]), isFalse);
  });
}
