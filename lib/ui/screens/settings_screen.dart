import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/settings/settings_repository.dart';
import '../../services/telemetry/telemetry_config.dart';

/// Kalibrasyon, kablosuz protokol ve ESP32 bağlantı bilgisi ekranı.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.settingsRepository,
  });

  final SettingsRepository settingsRepository;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _udpPortController;

  @override
  void initState() {
    super.initState();
    _udpPortController = TextEditingController(
      text: widget.settingsRepository.settings.udpPort.toString(),
    );
    widget.settingsRepository.addListener(_onChanged);
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    widget.settingsRepository.removeListener(_onChanged);
    _udpPortController.dispose();
    super.dispose();
  }

  String get _esp32Summary => '''
Cihaz Adı: ${TelemetryConfig.bleDeviceNamePrefix}
Service UUID: ${TelemetryConfig.bleServiceUuid}
Characteristic UUID (Notify): ${TelemetryConfig.bleTelemetryCharUuid}
Yedek Wi-Fi UDP Portu: ${widget.settingsRepository.settings.udpPort}
JSON (1 Hz): ${TelemetryConfig.sampleJsonPayload}''';

  @override
  Widget build(BuildContext context) {
    final s = widget.settingsRepository.settings;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Robot Bağlantı Protokolü',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 10),
                SegmentedButton<TelemetryProtocol>(
                  segments: TelemetryProtocol.values
                      .map(
                        (p) => ButtonSegment(
                          value: p,
                          label: Text(p.label),
                        ),
                      )
                      .toList(),
                  selected: {s.protocol},
                  onSelectionChanged: (sel) => widget.settingsRepository
                      .update(s.copyWith(protocol: sel.first)),
                ),
                if (s.protocol == TelemetryProtocol.udp) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _udpPortController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Wi-Fi UDP Portu',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: () {
                          final parsed = int.tryParse(_udpPortController.text);
                          if (parsed != null &&
                              parsed >= 1024 &&
                              parsed <= 65535) {
                            widget.settingsRepository
                                .update(s.copyWith(udpPort: parsed));
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('UDP portu $parsed kaydedildi.'),
                              ),
                            );
                          }
                        },
                        child: const Text('Kaydet'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kamera ve ArUco Kalibrasyonu (DICT_4X4_50)',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 12),
                _SliderSetting(
                  label: 'Robot İşaretçisi (ID 1) Boyutu',
                  valueText: '${s.robotMarkerSizeCm.toStringAsFixed(1)} cm',
                  value: s.robotMarkerSizeCm.clamp(4.0, 15.0),
                  min: 4.0,
                  max: 15.0,
                  divisions: 22,
                  onChanged: (v) => widget.settingsRepository
                      .update(s.copyWith(robotMarkerSizeCm: v)),
                ),
                _SliderSetting(
                  label: 'Zemin Referans İşaretçisi (ID 0) Boyutu',
                  valueText: '${s.referenceMarkerSizeCm.toStringAsFixed(1)} cm',
                  value: s.referenceMarkerSizeCm.clamp(5.0, 20.0),
                  min: 5.0,
                  max: 20.0,
                  divisions: 30,
                  onChanged: (v) => widget.settingsRepository
                      .update(s.copyWith(referenceMarkerSizeCm: v)),
                ),
                _SliderSetting(
                  label: 'Şarj İstasyonu Yakınlık Eşiği',
                  valueText: '${s.dockToleranceCm.toStringAsFixed(0)} cm',
                  value: s.dockToleranceCm.clamp(5.0, 25.0),
                  min: 5.0,
                  max: 25.0,
                  divisions: 20,
                  onChanged: (v) => widget.settingsRepository
                      .update(s.copyWith(dockToleranceCm: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('İlaç Kutusu İşaretçi Takibi (ID 2)'),
                  subtitle: const Text(
                    'Kutu üzerinde ID 2 varsa düşme durumunda testi otomatik durdurur',
                  ),
                  value: s.boxTrackingEnabled,
                  onChanged: (v) => widget.settingsRepository
                      .update(s.copyWith(boxTrackingEnabled: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Kamera Çizimlerini 180° Çevir'),
                  subtitle: const Text(
                    'Telefon yatay/ters konumlandırıldığında çerçeve hizasını düzeltir',
                  ),
                  value: s.flipOverlay180,
                  onChanged: (v) => widget.settingsRepository
                      .update(s.copyWith(flipOverlay180: v)),
                ),
                if (s.isDockCalibrated) ...[
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    onPressed: () => widget.settingsRepository
                        .update(s.copyWith(clearDock: true)),
                    icon: const Icon(Icons.clear),
                    label: const Text('İşaretlenen Şarj İstasyonu Konumunu Sil'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ESP32 Bağlantı Parametreleri',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    _esp32Summary,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _esp32Summary));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('ESP32 parametreleri panoya kopyalandı.'),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Parametreleri Kopyala'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SliderSetting extends StatelessWidget {
  const _SliderSetting({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label),
            Text(
              valueText,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
