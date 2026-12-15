# YTÜ EEF ÇDTP — Mobil Değerlendirme Uygulaması (Modül D)

**Proje:** İki Tekerlekli Ev İçi Hasta Destek Robotu  
**Platform:** Flutter (iOS / Android / Windows / Web)

## Özellikler
- **Kablosuz Robot Telemetrisi (`1 Hz`):** Bluetooth Low Energy (**BLE**) ana bağlantısı (`< 2 sn` otomatik yeniden bağlanma) + yedek **Wi-Fi UDP** (`Port 4210`).
- **Canlı Güvenlik İzleme:** Eğim açısı grafiği (`±30°` devrilme sınırı), INA219 batarya yüzdesi/gerilimi ve `< 10.5 V` düşük batarya uyarısı.
- **Kamera + ArUco Görsel Takip (`DICT_4X4_50`):** Eşzamanlı video kaydı (iOS/Android), hareket durumu, yön, mesafe (`0.8–1.2 m`), dönüş açısı, ilaç kutusu ve şarj istasyonu doğrulaması.
- **Otomatik Değerlendirme ve Değiştirilemez Raporlama (Ö4):** 4 zorunlu görev için otomatik **GEÇTİ / KALDI** kararı, zaman damgalı olay günlüğü, video SHA-256 özeti ve hash zincirli salt-okunur arşiv.

## ESP32 Haberleşme Sözleşmesi
Detaylar için [ESP32_HABERLESME_SOZLESMESI.md](ESP32_HABERLESME_SOZLESMESI.md) dosyasına bakın.

- **BLE Cihaz Adı Ön Eki:** `CDTP-DengeRobot`
- **Service UUID:** `4fafc201-1fb5-459e-8fcc-c5c9c331914b`
- **Telemetry Notify Characteristic UUID:** `beb5483e-36e1-4688-b7f5-ea07361b26a8`
- **JSON Formatı (1 Hz, UTF-8):**
  ```json
  {"pitch": 1.4, "v": 11.82, "pct": 78, "chg": 0, "seq": 42}
  ```

## ArUco İşaretçileri (`aruco_markers/`)
Resmi OpenCV `DICT_4X4_50` PNG çıktıları `aruco_markers/` klasöründe hazırdır:
- `ID 0`: Zemin referans işaretçisi (`10×10 cm`)
- `ID 1`: Robot gövdesi (`8–10 cm`)
- `ID 2`: İlaç kutusu (isteğe bağlı)
- `ID 3`: Şarj istasyonu (alternatif olarak uygulama içi kamera üzerinden tek dokunuşla da işaretlenebilir)

## iPhone Kurulumu (Windows + GitHub Actions + Sideloadly)
1. Kodu `main` dalına gönderin (`git push`).
2. GitHub → **Actions** → **Build Unsigned iOS IPA (Sideloadly)** iş akışından `robot_eval_app_unsigned_ipa` çıktısını indirin.
3. İndirilen `.ipa` dosyasını Windows'ta **Sideloadly** ile USB üzerinden iPhone'a yükleyin (iPhone'da *Ayarlar → Genel → VPN ve Aygıt Yönetimi* altından güven onayı verin).
