import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'test_task.dart';

/// Şartname Bölüm 5.2 ve Ö4-4:
/// "Her test video veya zaman damgalı kayıtla otomatik sonuç raporu üretir;
/// sonuç sonradan elle 'geçti' olarak değiştirilemez."
///
/// Bütünlük koruması:
/// - Raporun tüm alanlarından kanonik bir SHA-256 özeti üretilir.
/// - Video dosyasının SHA-256 özeti rapora gömülür.
/// - Her rapor bir önceki raporun özetini içerir (hash zinciri); arşivden
///   kayıt silinmesi veya araya kayıt eklenmesi de tespit edilir.
class TestReport {
  const TestReport({
    required this.id,
    required this.task,
    required this.startedAt,
    required this.endedAt,
    required this.durationSeconds,
    required this.passed,
    required this.evaluationSummary,
    required this.measuredDistanceMeters,
    required this.detectedDirection,
    required this.rotationDegrees,
    required this.maxAbsPitchDeg,
    required this.minBatteryVoltage,
    required this.chargingDetectedInSeconds,
    required this.boxIntact,
    required this.telemetrySampleCount,
    required this.maxDisconnectMs,
    required this.connectionLabel,
    required this.videoPath,
    required this.videoSha256,
    required this.eventLog,
    required this.previousHash,
    required this.sha256Hash,
  });

  final String id;
  final TestTask task;
  final DateTime startedAt;
  final DateTime endedAt;
  final double durationSeconds;
  final bool passed;
  final String evaluationSummary;
  final double measuredDistanceMeters;
  final RobotDirection detectedDirection;
  final double rotationDegrees;
  final double maxAbsPitchDeg;
  final double minBatteryVoltage;
  final double? chargingDetectedInSeconds;
  final bool boxIntact;
  final int telemetrySampleCount;
  final int maxDisconnectMs;
  final String connectionLabel;
  final String? videoPath;
  final String? videoSha256;

  /// Zaman damgalı olay ve telemetri kaydı (ör. "+3.0 sn | eğim 1.2° ...").
  final List<String> eventLog;
  final String previousHash;
  final String sha256Hash;

  static const String genesisHash = 'GENESIS';

  factory TestReport.createSigned({
    required String id,
    required TestTask task,
    required DateTime startedAt,
    required DateTime endedAt,
    required double durationSeconds,
    required bool passed,
    required String evaluationSummary,
    required double measuredDistanceMeters,
    required RobotDirection detectedDirection,
    required double rotationDegrees,
    required double maxAbsPitchDeg,
    required double minBatteryVoltage,
    required double? chargingDetectedInSeconds,
    required bool boxIntact,
    required int telemetrySampleCount,
    required int maxDisconnectMs,
    required String connectionLabel,
    required String? videoPath,
    required String? videoSha256,
    required List<String> eventLog,
    required String previousHash,
  }) {
    final unsigned = TestReport(
      id: id,
      task: task,
      startedAt: startedAt,
      endedAt: endedAt,
      durationSeconds: durationSeconds,
      passed: passed,
      evaluationSummary: evaluationSummary,
      measuredDistanceMeters: measuredDistanceMeters,
      detectedDirection: detectedDirection,
      rotationDegrees: rotationDegrees,
      maxAbsPitchDeg: maxAbsPitchDeg,
      minBatteryVoltage: minBatteryVoltage,
      chargingDetectedInSeconds: chargingDetectedInSeconds,
      boxIntact: boxIntact,
      telemetrySampleCount: telemetrySampleCount,
      maxDisconnectMs: maxDisconnectMs,
      connectionLabel: connectionLabel,
      videoPath: videoPath,
      videoSha256: videoSha256,
      eventLog: List.unmodifiable(eventLog),
      previousHash: previousHash,
      sha256Hash: '',
    );
    return unsigned._withHash(unsigned.computeHash());
  }

  TestReport _withHash(String hash) => TestReport(
        id: id,
        task: task,
        startedAt: startedAt,
        endedAt: endedAt,
        durationSeconds: durationSeconds,
        passed: passed,
        evaluationSummary: evaluationSummary,
        measuredDistanceMeters: measuredDistanceMeters,
        detectedDirection: detectedDirection,
        rotationDegrees: rotationDegrees,
        maxAbsPitchDeg: maxAbsPitchDeg,
        minBatteryVoltage: minBatteryVoltage,
        chargingDetectedInSeconds: chargingDetectedInSeconds,
        boxIntact: boxIntact,
        telemetrySampleCount: telemetrySampleCount,
        maxDisconnectMs: maxDisconnectMs,
        connectionLabel: connectionLabel,
        videoPath: videoPath,
        videoSha256: videoSha256,
        eventLog: eventLog,
        previousHash: previousHash,
        sha256Hash: hash,
      );

  /// İmza dışındaki tüm alanların sabit biçimli (kanonik) gösterimi.
  String _canonicalPayload() => jsonEncode({
        'id': id,
        'task': task.name,
        'startedAt': startedAt.toUtc().toIso8601String(),
        'endedAt': endedAt.toUtc().toIso8601String(),
        'durationSeconds': durationSeconds.toStringAsFixed(2),
        'passed': passed,
        'evaluationSummary': evaluationSummary,
        'measuredDistanceMeters': measuredDistanceMeters.toStringAsFixed(3),
        'detectedDirection': detectedDirection.name,
        'rotationDegrees': rotationDegrees.toStringAsFixed(1),
        'maxAbsPitchDeg': maxAbsPitchDeg.toStringAsFixed(2),
        'minBatteryVoltage': minBatteryVoltage.toStringAsFixed(2),
        'chargingDetectedInSeconds':
            chargingDetectedInSeconds?.toStringAsFixed(2),
        'boxIntact': boxIntact,
        'telemetrySampleCount': telemetrySampleCount,
        'maxDisconnectMs': maxDisconnectMs,
        'connectionLabel': connectionLabel,
        'videoPath': videoPath,
        'videoSha256': videoSha256,
        'eventLog': eventLog,
        'previousHash': previousHash,
      });

  String computeHash() =>
      sha256.convert(utf8.encode(_canonicalPayload())).toString();

  /// Raporun oluşturulduktan sonra değiştirilip değiştirilmediğini doğrular.
  bool verifyIntegrity() => computeHash() == sha256Hash;

  Map<String, dynamic> toJson() => {
        'id': id,
        'task': task.name,
        'startedAt': startedAt.toUtc().toIso8601String(),
        'endedAt': endedAt.toUtc().toIso8601String(),
        'durationSeconds': durationSeconds,
        'passed': passed,
        'evaluationSummary': evaluationSummary,
        'measuredDistanceMeters': measuredDistanceMeters,
        'detectedDirection': detectedDirection.name,
        'rotationDegrees': rotationDegrees,
        'maxAbsPitchDeg': maxAbsPitchDeg,
        'minBatteryVoltage': minBatteryVoltage,
        'chargingDetectedInSeconds': chargingDetectedInSeconds,
        'boxIntact': boxIntact,
        'telemetrySampleCount': telemetrySampleCount,
        'maxDisconnectMs': maxDisconnectMs,
        'connectionLabel': connectionLabel,
        'videoPath': videoPath,
        'videoSha256': videoSha256,
        'eventLog': eventLog,
        'previousHash': previousHash,
        'sha256Hash': sha256Hash,
      };

  factory TestReport.fromJson(Map<String, dynamic> json) => TestReport(
        id: json['id'] as String,
        task: TestTask.fromName(json['task'] as String),
        startedAt: DateTime.parse(json['startedAt'] as String),
        endedAt: DateTime.parse(json['endedAt'] as String),
        durationSeconds: (json['durationSeconds'] as num).toDouble(),
        passed: json['passed'] as bool,
        evaluationSummary: json['evaluationSummary'] as String,
        measuredDistanceMeters:
            (json['measuredDistanceMeters'] as num).toDouble(),
        detectedDirection:
            RobotDirection.fromName(json['detectedDirection'] as String),
        rotationDegrees: (json['rotationDegrees'] as num?)?.toDouble() ?? 0.0,
        maxAbsPitchDeg: (json['maxAbsPitchDeg'] as num).toDouble(),
        minBatteryVoltage: (json['minBatteryVoltage'] as num).toDouble(),
        chargingDetectedInSeconds:
            (json['chargingDetectedInSeconds'] as num?)?.toDouble(),
        boxIntact: json['boxIntact'] as bool,
        telemetrySampleCount: (json['telemetrySampleCount'] as num).toInt(),
        maxDisconnectMs: (json['maxDisconnectMs'] as num).toInt(),
        connectionLabel: json['connectionLabel'] as String? ?? '',
        videoPath: json['videoPath'] as String?,
        videoSha256: json['videoSha256'] as String?,
        eventLog: List<String>.unmodifiable(
          (json['eventLog'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        previousHash: json['previousHash'] as String? ?? genesisHash,
        sha256Hash: json['sha256Hash'] as String,
      );
}
