/// ESP32 <-> Mobil Uygulama haberleşme sözleşmesi.
///
/// ESP32 tarafını yazan ekip arkadaşın kodu tamamladığında SADECE bu dosyadaki
/// UUID / cihaz adı değerlerini onun koduna göre güncellemen yeterlidir.
class TelemetryConfig {
  const TelemetryConfig._();

  /// ESP32 BLE reklam (advertising) cihaz adı ön eki.
  static const String bleDeviceNamePrefix = 'CDTP-DengeRobot';

  /// Özel GATT Service UUID (ESP32 tarafında da birebir aynı tanımlanır).
  static const String bleServiceUuid = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';

  /// 1 Hz Notify Characteristic UUID (ESP32 -> Telefon telemetri yayını).
  static const String bleTelemetryCharUuid =
      'beb5483e-36e1-4688-b7f5-ea07361b26a8';

  /// Yedek protokol (Wi-Fi UDP) portu — BLE + ESP-NOW çakışması olursa kullanılır.
  static const int fallbackUdpPort = 4210;

  /// Şartname zorunlu telemetri hızı: en az 1 Hz (1 paket / saniye).
  static const Duration telemetryPeriod = Duration(seconds: 1);

  /// Şartname zorunlu kopma toleransı: uygulama çalışırken < 2 saniye.
  static const Duration maxAllowedDisconnect = Duration(seconds: 2);

  /// Örnek JSON paketi (ESP32 tarafındaki arkadaşa gönderilecek format).
  static const String sampleJsonPayload =
      '{"pitch": 1.4, "v": 11.82, "pct": 78, "chg": 0, "seq": 42}';
}
