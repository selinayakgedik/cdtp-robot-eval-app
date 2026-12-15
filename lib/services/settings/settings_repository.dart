import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

enum TelemetryProtocol {
  ble('Bluetooth (BLE)'),
  udp('Wi-Fi (UDP)');

  const TelemetryProtocol(this.label);
  final String label;

  static TelemetryProtocol fromName(String? name) => TelemetryProtocol.values
      .firstWhere((p) => p.name == name, orElse: () => TelemetryProtocol.ble);
}

/// Kullanıcının kurulum sırasında bir kez yaptığı ayarlar ve kalibrasyonlar.
class AppSettings {
  const AppSettings({
    this.protocol = TelemetryProtocol.ble,
    this.udpPort = 4210,
    this.robotMarkerSizeCm = 10.0,
    this.referenceMarkerSizeCm = 10.0,
    this.dockToleranceCm = 10.0,
    this.boxTrackingEnabled = true,
    this.flipOverlay180 = false,
    this.dockXNorm,
    this.dockYNorm,
  });

  final TelemetryProtocol protocol;
  final int udpPort;

  /// Robot üzerindeki ArUco (ID 1) siyah karesinin kenar uzunluğu.
  final double robotMarkerSizeCm;

  /// Zemindeki referans ArUco (ID 0) siyah karesinin kenar uzunluğu.
  final double referenceMarkerSizeCm;

  /// Robotun kalibre edilmiş şarj konumuna bu mesafeden yakınsa "dock içinde" sayılır.
  final double dockToleranceCm;

  /// İlaç kutusu üzerindeki ArUco (ID 2) ile düşme takibi.
  final bool boxTrackingEnabled;

  /// Kamera görüntüsü üzerindeki çizimler ters görünürse 180° çevirir.
  final bool flipOverlay180;

  /// Robot şarj istasyonundayken kaydedilen kamera konumu (0..1).
  final double? dockXNorm;
  final double? dockYNorm;

  bool get isDockCalibrated => dockXNorm != null && dockYNorm != null;

  AppSettings copyWith({
    TelemetryProtocol? protocol,
    int? udpPort,
    double? robotMarkerSizeCm,
    double? referenceMarkerSizeCm,
    double? dockToleranceCm,
    bool? boxTrackingEnabled,
    bool? flipOverlay180,
    double? dockXNorm,
    double? dockYNorm,
    bool clearDock = false,
  }) {
    return AppSettings(
      protocol: protocol ?? this.protocol,
      udpPort: udpPort ?? this.udpPort,
      robotMarkerSizeCm: robotMarkerSizeCm ?? this.robotMarkerSizeCm,
      referenceMarkerSizeCm:
          referenceMarkerSizeCm ?? this.referenceMarkerSizeCm,
      dockToleranceCm: dockToleranceCm ?? this.dockToleranceCm,
      boxTrackingEnabled: boxTrackingEnabled ?? this.boxTrackingEnabled,
      flipOverlay180: flipOverlay180 ?? this.flipOverlay180,
      dockXNorm: clearDock ? null : (dockXNorm ?? this.dockXNorm),
      dockYNorm: clearDock ? null : (dockYNorm ?? this.dockYNorm),
    );
  }

  Map<String, dynamic> toJson() => {
        'protocol': protocol.name,
        'udpPort': udpPort,
        'robotMarkerSizeCm': robotMarkerSizeCm,
        'referenceMarkerSizeCm': referenceMarkerSizeCm,
        'dockToleranceCm': dockToleranceCm,
        'boxTrackingEnabled': boxTrackingEnabled,
        'flipOverlay180': flipOverlay180,
        'dockXNorm': dockXNorm,
        'dockYNorm': dockYNorm,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        protocol: TelemetryProtocol.fromName(json['protocol'] as String?),
        udpPort: (json['udpPort'] as num?)?.toInt() ?? 4210,
        robotMarkerSizeCm:
            (json['robotMarkerSizeCm'] as num?)?.toDouble() ?? 10.0,
        referenceMarkerSizeCm:
            (json['referenceMarkerSizeCm'] as num?)?.toDouble() ?? 10.0,
        dockToleranceCm: (json['dockToleranceCm'] as num?)?.toDouble() ?? 10.0,
        boxTrackingEnabled: json['boxTrackingEnabled'] as bool? ?? true,
        flipOverlay180: json['flipOverlay180'] as bool? ?? false,
        dockXNorm: (json['dockXNorm'] as num?)?.toDouble(),
        dockYNorm: (json['dockYNorm'] as num?)?.toDouble(),
      );
}

/// Ayarları uygulama belgeler klasöründe JSON olarak saklar.
class SettingsRepository extends ChangeNotifier {
  static const String _fileName = 'cdtp_settings.json';

  AppSettings _settings = const AppSettings();
  AppSettings get settings => _settings;

  Future<File?> _file() async {
    if (kIsWeb) return null;
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<void> load() async {
    try {
      final file = await _file();
      if (file != null && await file.exists()) {
        final map =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        _settings = AppSettings.fromJson(map);
        notifyListeners();
      }
    } catch (_) {
      _settings = const AppSettings();
    }
  }

  Future<void> update(AppSettings next) async {
    _settings = next;
    notifyListeners();
    try {
      final file = await _file();
      await file?.writeAsString(jsonEncode(next.toJson()), flush: true);
    } catch (_) {
      // Ayar kaydedilemezse uygulama bellekteki değerle çalışmaya devam eder.
    }
  }
}
