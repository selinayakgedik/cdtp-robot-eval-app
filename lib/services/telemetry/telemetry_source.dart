import '../../models/telemetry_packet.dart';

enum TelemetryConnectionStatus {
  disconnected('Bağlı Değil'),
  connecting('Bağlanıyor...'),
  connected('Bağlı · 1 Hz'),
  reconnecting('Yeniden Bağlanıyor (<2s)...');

  const TelemetryConnectionStatus(this.label);
  final String label;
}

/// Robot telemetri kaynağı soyut arayüzü.
///
/// Uygulamanın geri kalanı (UI, değerlendirme motoru, raporlama) yalnızca bu
/// arayüzü bilir; verinin [MockTelemetrySource]'tan mı yoksa gerçek
/// [BleTelemetrySource]'tan mı geldiği diğer katmanları etkilemez.
abstract class TelemetrySource {
  String get sourceName;

  TelemetryConnectionStatus get currentStatus;

  Stream<TelemetryConnectionStatus> get statusStream;

  Stream<TelemetryPacket> get packetStream;

  Future<void> connect();

  Future<void> disconnect();

  void dispose();
}
