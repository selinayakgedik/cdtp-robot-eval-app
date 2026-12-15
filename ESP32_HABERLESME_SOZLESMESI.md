# ESP32 ↔ Mobil Uygulama Haberleşme Sözleşmesi

Bu belge, **Modül D (Mobil Değerlendirme Uygulaması)** ile **Modül A (ESP32 Denge Robotu)** taraflarının birbirini beklemeden paralel geliştirilmesi için ortak veri arayüzünü tanımlar.

## 1. Ana Bağlantı: Bluetooth Low Energy (BLE)
- **Cihaz Adı Ön Eki:** `CDTP-DengeRobot`
- **Service UUID:** `4fafc201-1fb5-459e-8fcc-c5c9c331914b`
- **Telemetry Notify Characteristic UUID:** `beb5483e-36e1-4688-b7f5-ea07361b26a8`
- **Gönderim Sıklığı:** En az **1 Hz** (saniyede 1 bildirim / `notify`)
- **Bağlantı Kopma Toleransı:** `< 2 saniye` (mobil uygulama koptuğunda otomatik yeniden bağlanır)

## 2. Veri Paketi Formatı (UTF-8 JSON)

```json
{"pitch": 1.4, "v": 11.82, "pct": 78, "chg": 0, "seq": 42}
```

| Alan | Tip | Açıklama |
| --- | --- | --- |
| `pitch` | `float` | BNO055 mutlak gövde eğim açısı (derece). `|pitch| > 30°` devrilme kabul edilir. |
| `v` | `float` | INA219 3S batarya gerilimi (Volt). `< 10.5 V` olduğunda uygulama düşük batarya uyarısı verir. |
| `pct` | `int` | Batarya doluluk oranı (`0–100`). |
| `chg` | `0` veya `1` | Şarj durumu bayrağı (`1`: şarj oluyor, `0`: bataryadan çalışıyor). |
| `seq` | `int` | Her pakette 1 artan sayaç (kopma ve 1 Hz doğrulaması için). |

## 3. Yedek Bağlantı: Wi-Fi UDP
Entegrasyon testlerinde ESP-NOW (eldiven) ile BLE aynı anda çakışırsa yedek olarak aynı JSON paketi **UDP Port `4210`** üzerinden yayınlanır.

## 4. Entegrasyonda Değişecek Tek Dosya
ESP32 tarafında farklı UUID veya cihaz adı seçilirse mobil uygulamada yalnızca şu dosyanın güncellenmesi yeterlidir:
- `lib/services/telemetry/telemetry_config.dart`
