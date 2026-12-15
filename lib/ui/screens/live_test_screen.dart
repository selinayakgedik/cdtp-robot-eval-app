import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../models/telemetry_packet.dart';
import '../../models/test_report.dart';
import '../../models/test_task.dart';
import '../../services/evaluation/task_evaluator.dart';
import '../../services/reporting/report_repository.dart';
import '../../services/settings/settings_repository.dart';
import '../../services/telemetry/ble_telemetry_source.dart';
import '../../services/telemetry/telemetry_source.dart';
import '../../services/telemetry/udp_telemetry_source.dart';
import '../../services/vision/aruco_vision_tracker.dart';
import '../../services/vision/vision_frame_state.dart';
import '../widgets/camera_tracking_panel.dart';
import '../widgets/pitch_chart.dart';

class LiveTestScreen extends StatefulWidget {
  const LiveTestScreen({
    super.key,
    required this.reportRepository,
    required this.settingsRepository,
    required this.onReportSaved,
  });

  final ReportRepository reportRepository;
  final SettingsRepository settingsRepository;
  final VoidCallback onReportSaved;

  @override
  State<LiveTestScreen> createState() => _LiveTestScreenState();
}

class _LiveTestScreenState extends State<LiveTestScreen> {
  final ArucoVisionTracker _visionTracker = ArucoVisionTracker();
  final CameraSessionController _cameraSession = CameraSessionController();

  TelemetrySource? _telemetrySource;
  TelemetryProtocol? _activeProtocol;
  int? _activeUdpPort;

  StreamSubscription<TelemetryConnectionStatus>? _statusSub;
  StreamSubscription<TelemetryPacket>? _packetSub;
  StreamSubscription<VisionFrameState>? _visionSub;
  Timer? _stopwatchTimer;

  TelemetryConnectionStatus _connectionStatus =
      TelemetryConnectionStatus.disconnected;
  TelemetryPacket? _latestPacket;
  VisionFrameState _visionState = VisionFrameState.initial;

  final List<double> _pitchHistory = [];
  TestTask _selectedTask = TestTask.staticBalance;

  // Aktif test oturumu metrikleri
  bool _isTestRunning = false;
  bool _isFinalizing = false;
  DateTime? _testStartedAt;
  Duration _elapsed = Duration.zero;
  double _maxAbsPitch = 0.0;
  double _minBatteryVoltage = 99.0;
  double _maxDistanceM = 0.0;
  double _latestRotationDeg = 0.0;
  RobotDirection _dominantDirection = RobotDirection.none;
  bool _boxIntactDuringTest = true;
  bool _inDockDuringTest = false;
  DateTime? _dockEnteredAt;
  double? _chargingDetectedInSeconds;
  int _sampleCountDuringTest = 0;
  DateTime? _lastDisconnectAt;
  int _maxDisconnectMs = 0;
  final List<String> _eventLog = [];

  @override
  void initState() {
    super.initState();
    widget.settingsRepository.addListener(_onSettingsChanged);
    _visionTracker.applySettings(widget.settingsRepository.settings);
    _visionSub = _visionTracker.stateStream.listen(_onVisionUpdate);
    _syncTelemetrySource(widget.settingsRepository.settings);
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    final settings = widget.settingsRepository.settings;
    _visionTracker.applySettings(settings);
    if (!_isTestRunning) {
      _syncTelemetrySource(settings);
    }
    setState(() {});
  }

  void _syncTelemetrySource(AppSettings settings) {
    if (_activeProtocol == settings.protocol &&
        (_activeProtocol != TelemetryProtocol.udp ||
            _activeUdpPort == settings.udpPort) &&
        _telemetrySource != null) {
      return;
    }

    _statusSub?.cancel();
    _packetSub?.cancel();
    _telemetrySource?.dispose();

    final source = settings.protocol == TelemetryProtocol.ble
        ? BleTelemetrySource()
        : UdpTelemetrySource(port: settings.udpPort);

    _telemetrySource = source;
    _activeProtocol = settings.protocol;
    _activeUdpPort = settings.udpPort;
    _connectionStatus = source.currentStatus;
    _latestPacket = null;
    _pitchHistory.clear();

    _statusSub = source.statusStream.listen(_onConnectionStatus);
    _packetSub = source.packetStream.listen(_onTelemetryPacket);
  }

  void _onConnectionStatus(TelemetryConnectionStatus status) {
    if (!mounted) return;
    final now = DateTime.now();
    if (_isTestRunning) {
      if (status == TelemetryConnectionStatus.disconnected ||
          status == TelemetryConnectionStatus.reconnecting) {
        _lastDisconnectAt ??= now;
        _logEvent('Bağlantı kesildi (${status.label})');
      } else if (status == TelemetryConnectionStatus.connected &&
          _lastDisconnectAt != null) {
        final gapMs = now.difference(_lastDisconnectAt!).inMilliseconds;
        if (gapMs > _maxDisconnectMs) _maxDisconnectMs = gapMs;
        _logEvent(
          'Bağlantı yeniden kuruldu (${(gapMs / 1000).toStringAsFixed(2)} sn)',
        );
        _lastDisconnectAt = null;
      }
    }
    setState(() => _connectionStatus = status);
  }

  Future<void> _toggleConnection() async {
    final source = _telemetrySource;
    if (source == null || _isTestRunning) return;

    if (_connectionStatus == TelemetryConnectionStatus.connected ||
        _connectionStatus == TelemetryConnectionStatus.connecting ||
        _connectionStatus == TelemetryConnectionStatus.reconnecting) {
      await source.disconnect();
      return;
    }

    try {
      await source.connect();
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Bad state: ', '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    }
  }

  void _logEvent(String message) {
    final start = _testStartedAt;
    if (start == null) return;
    final sec =
        (DateTime.now().difference(start).inMilliseconds / 1000.0).toStringAsFixed(1);
    _eventLog.add('+${sec}s | $message');
  }

  void _onTelemetryPacket(TelemetryPacket packet) {
    if (!mounted) return;
    var shouldAutoFinish = false;

    setState(() {
      _latestPacket = packet;
      _pitchHistory.add(packet.pitchDeg);
      if (_pitchHistory.length > 35) {
        _pitchHistory.removeAt(0);
      }

      if (_isTestRunning && !_isFinalizing) {
        _sampleCountDuringTest++;
        final absPitch = packet.pitchDeg.abs();
        if (absPitch > _maxAbsPitch) _maxAbsPitch = absPitch;
        if (packet.batteryVoltage < _minBatteryVoltage) {
          _minBatteryVoltage = packet.batteryVoltage;
        }

        if (_sampleCountDuringTest == 1 || _sampleCountDuringTest % 3 == 0) {
          _logEvent(
            'Eğim ${packet.pitchDeg.toStringAsFixed(1)}° | '
            'Pil ${packet.batteryVoltage.toStringAsFixed(2)}V (%${packet.batteryPercent}) | '
            'Şarj: ${packet.isCharging ? "EVET" : "HAYIR"}',
          );
        }

        if (packet.isCharging && _chargingDetectedInSeconds == null) {
          final referenceStart = _dockEnteredAt ?? _testStartedAt!;
          _chargingDetectedInSeconds =
              DateTime.now().difference(referenceStart).inMilliseconds / 1000.0;
          _logEvent(
            'Şarj başlangıcı tespit edildi '
            '(${_chargingDetectedInSeconds!.toStringAsFixed(1)} sn)',
          );
          if (_selectedTask == TestTask.charging && _inDockDuringTest) {
            shouldAutoFinish = true;
          }
        }
      }
    });

    if (shouldAutoFinish) {
      _finishTest(autoFinishedReason: 'Şarj başlangıcı otomatik tespit edildi');
    }
  }

  void _onVisionUpdate(VisionFrameState state) {
    if (!mounted) return;
    setState(() {
      _visionState = state;
      if (_isTestRunning && !_isFinalizing) {
        if (state.distanceMeters > _maxDistanceM) {
          _maxDistanceM = state.distanceMeters;
        }
        _latestRotationDeg = state.rotationDegrees;
        if (state.direction != RobotDirection.none) {
          _dominantDirection = state.direction;
        }
        if (!state.boxIntact && _boxIntactDuringTest) {
          _boxIntactDuringTest = false;
          _logEvent('UYARI: İlaç kutusu kayboldu / düştü');
        }
        if (state.inChargingDock && !_inDockDuringTest) {
          _inDockDuringTest = true;
          _dockEnteredAt ??= DateTime.now();
          _logEvent('Robot şarj istasyonu bölgesine yerleşti');
        }
      }
    });
  }

  Future<void> _startTest() async {
    if (_connectionStatus != TelemetryConnectionStatus.connected) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Testi başlatmadan önce ESP32 robotuna kablosuz bağlanın.',
          ),
        ),
      );
      return;
    }

    setState(() {
      _isTestRunning = true;
      _isFinalizing = false;
      _testStartedAt = DateTime.now();
      _elapsed = Duration.zero;
      _maxAbsPitch = _latestPacket?.pitchDeg.abs() ?? 0.0;
      _minBatteryVoltage = _latestPacket?.batteryVoltage ?? 99.0;
      _maxDistanceM = 0.0;
      _latestRotationDeg = 0.0;
      _dominantDirection = RobotDirection.none;
      _boxIntactDuringTest = true;
      _inDockDuringTest = _visionState.inChargingDock;
      _dockEnteredAt = _visionState.inChargingDock ? DateTime.now() : null;
      _chargingDetectedInSeconds = null;
      _sampleCountDuringTest = _latestPacket != null ? 1 : 0;
      _lastDisconnectAt = null;
      _maxDisconnectMs = 0;
      _eventLog
        ..clear()
        ..add('+0.0s | Görev başlatıldı: ${_selectedTask.code} · ${_selectedTask.title}');
    });

    _visionTracker.startTracking(_selectedTask);
    await _cameraSession.startRecording();

    _stopwatchTimer?.cancel();
    _stopwatchTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted || _testStartedAt == null || _isFinalizing) return;
      final elapsed = DateTime.now().difference(_testStartedAt!);
      setState(() => _elapsed = elapsed);

      // Şartname Bölüm 5.2: Statik denge 30 sn tamamlandığında otomatik sonlandır
      if (_selectedTask == TestTask.staticBalance &&
          elapsed.inMilliseconds >= 30000) {
        _finishTest(autoFinishedReason: '30 sn statik denge süresi doldu');
      }
    });
  }

  Future<void> _finishTest({String? autoFinishedReason}) async {
    if (!_isTestRunning || _isFinalizing || _testStartedAt == null) return;
    setState(() => _isFinalizing = true);

    _stopwatchTimer?.cancel();
    _visionTracker.stopTracking();

    final endedAt = DateTime.now();
    if (_lastDisconnectAt != null) {
      final gapMs = endedAt.difference(_lastDisconnectAt!).inMilliseconds;
      if (gapMs > _maxDisconnectMs) _maxDisconnectMs = gapMs;
    }

    if (autoFinishedReason != null) {
      _logEvent('Otomatik bitiş: $autoFinishedReason');
    } else {
      _logEvent('Kullanıcı testi sonlandırdı');
    }

    final durationSec =
        endedAt.difference(_testStartedAt!).inMilliseconds / 1000.0;
    final reportId = 'RPT-${endedAt.millisecondsSinceEpoch}';

    final tempVideoPath = await _cameraSession.stopRecording();
    final archivedVideo = tempVideoPath != null
        ? await widget.reportRepository.archiveVideo(tempVideoPath, reportId)
        : null;

    final evaluation = TaskEvaluator.evaluate(
      task: _selectedTask,
      durationSeconds: durationSec,
      measuredDistanceMeters: _maxDistanceM,
      dominantDirection: _dominantDirection,
      maxAbsPitchDeg: _maxAbsPitch,
      boxIntact: _boxIntactDuringTest,
      inChargingDock: _inDockDuringTest,
      chargingDetectedInSeconds: _chargingDetectedInSeconds,
      telemetrySampleCount: _sampleCountDuringTest,
      maxDisconnectMs: _maxDisconnectMs,
    );

    final prevHash = await widget.reportRepository.latestHash();

    final report = TestReport.createSigned(
      id: reportId,
      task: _selectedTask,
      startedAt: _testStartedAt!,
      endedAt: endedAt,
      durationSeconds: durationSec,
      passed: evaluation.passed,
      evaluationSummary: evaluation.summary,
      measuredDistanceMeters: _maxDistanceM,
      detectedDirection: _dominantDirection,
      rotationDegrees: _latestRotationDeg,
      maxAbsPitchDeg: _maxAbsPitch,
      minBatteryVoltage: _minBatteryVoltage == 99.0 ? 0.0 : _minBatteryVoltage,
      chargingDetectedInSeconds: _chargingDetectedInSeconds,
      boxIntact: _boxIntactDuringTest,
      telemetrySampleCount: _sampleCountDuringTest,
      maxDisconnectMs: _maxDisconnectMs,
      connectionLabel: _telemetrySource?.sourceName ?? '',
      videoPath: archivedVideo?.path,
      videoSha256: archivedVideo?.sha256,
      eventLog: List<String>.from(_eventLog),
      previousHash: prevHash,
    );

    await widget.reportRepository.append(report);
    widget.onReportSaved();

    if (!mounted) return;
    setState(() {
      _isTestRunning = false;
      _isFinalizing = false;
    });

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              report.passed ? Icons.verified : Icons.cancel,
              color: report.passed ? Colors.green : Colors.red,
            ),
            const SizedBox(width: 8),
            Text(report.passed ? 'SONUÇ: GEÇTİ' : 'SONUÇ: KALDI'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(report.evaluationSummary),
            const SizedBox(height: 12),
            Text(
              'Süre: ${report.durationSeconds.toStringAsFixed(1)} sn\n'
              'Mesafe: ${report.measuredDistanceMeters.toStringAsFixed(2)} m\n'
              'Yön: ${report.detectedDirection.label}\n'
              'Maks. Eğim: ${report.maxAbsPitchDeg.toStringAsFixed(1)}°\n'
              'Video: ${report.videoPath != null ? "Kaydedildi (SHA-256 mühürlü)" : "Zaman damgalı kayıt"}\n'
              'SHA-256: ${report.sha256Hash.substring(0, 16)}...',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(
              'Değiştirilemez rapor Raporlar sekmesine kaydedildi.',
              style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                    color: Theme.of(ctx).colorScheme.primary,
                  ),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Tamam'),
          ),
        ],
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void dispose() {
    widget.settingsRepository.removeListener(_onSettingsChanged);
    _stopwatchTimer?.cancel();
    _statusSub?.cancel();
    _packetSub?.cancel();
    _visionSub?.cancel();
    _telemetrySource?.dispose();
    _visionTracker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final settings = widget.settingsRepository.settings;
    final packet = _latestPacket;
    final isConnected =
        _connectionStatus == TelemetryConnectionStatus.connected;
    final isBusyConnecting =
        _connectionStatus == TelemetryConnectionStatus.connecting;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Kablosuz bağlantı çubuğu
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.circle,
                        size: 12,
                        color: isConnected
                            ? Colors.green
                            : (_connectionStatus ==
                                        TelemetryConnectionStatus
                                            .reconnecting ||
                                    isBusyConnecting
                                ? Colors.orange
                                : Colors.red),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _connectionStatus.label,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            _telemetrySource?.sourceName ??
                                settings.protocol.label,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ],
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _isTestRunning ? null : _toggleConnection,
                    icon: Icon(
                      isConnected
                          ? Icons.link_off
                          : (settings.protocol == TelemetryProtocol.ble
                              ? Icons.bluetooth_searching
                              : Icons.wifi),
                    ),
                    label: Text(
                      isConnected
                          ? 'Bağlantıyı Kes'
                          : (isBusyConnecting ? 'Aranıyor...' : 'Robota Bağlan'),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Düşük Batarya Uyarısı (G5: < 10.5 V)
          if (packet != null && packet.isLowBattery) ...[
            const SizedBox(height: 10),
            MaterialBanner(
              backgroundColor: scheme.errorContainer,
              leading: Icon(Icons.battery_alert, color: scheme.error),
              content: Text(
                'DÜŞÜK BATARYA UYARISI: ${packet.batteryVoltage.toStringAsFixed(2)} V (< 10.5 V güvenlik sınırı)!',
                style: TextStyle(
                  color: scheme.onErrorContainer,
                  fontWeight: FontWeight.bold,
                ),
              ),
              actions: const [SizedBox.shrink()],
            ),
          ],

          const SizedBox(height: 12),

          // 2. Görev Seçimi (4 Zorunlu Görev)
          Text(
            'Test Görevi',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: TestTask.values.map((task) {
              return ChoiceChip(
                label: Text('${task.code} · ${task.shortTitle}'),
                selected: _selectedTask == task,
                onSelected: _isTestRunning
                    ? null
                    : (_) => setState(() => _selectedTask = task),
              );
            }).toList(),
          ),
          const SizedBox(height: 6),
          Text(
            'Başarı ölçütü: ${_selectedTask.successMetric}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),

          const SizedBox(height: 14),

          // 3. Canlı Kamera + ArUco Takip Alanı
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF101820),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _isTestRunning ? Colors.redAccent : scheme.outlineVariant,
                width: _isTestRunning ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CameraTrackingPanel(
                  tracker: _visionTracker,
                  settings: settings,
                  sessionController: _cameraSession,
                  isTestRunning: _isTestRunning,
                  onDockPointSelected: (xNorm, yNorm) {
                    widget.settingsRepository.update(
                      settings.copyWith(dockXNorm: xNorm, dockYNorm: yNorm),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Şarj istasyonu konumu kaydedildi.'),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _OverlayBadge(
                      label: 'Hareket',
                      value: _visionState.motionState.label,
                    ),
                    _OverlayBadge(
                      label: 'Yön',
                      value: _visionState.direction.label,
                    ),
                    _OverlayBadge(
                      label: 'Mesafe',
                      value:
                          '${_visionState.distanceMeters.toStringAsFixed(2)} m',
                    ),
                    _OverlayBadge(
                      label: 'Dönüş',
                      value:
                          '${_visionState.rotationDegrees.toStringAsFixed(0)}°',
                    ),
                    _OverlayBadge(
                      label: 'Robot ID 1',
                      value: _visionState.robotMarkerVisible
                          ? 'Görülüyor'
                          : 'Aranıyor',
                      danger: !_visionState.robotMarkerVisible,
                    ),
                    _OverlayBadge(
                      label: 'İlaç Kutusu',
                      value: _visionState.boxIntact ? 'Güvende' : 'DÜŞTÜ!',
                      danger: !_visionState.boxIntact,
                    ),
                    _OverlayBadge(
                      label: 'İstasyon',
                      value: _visionState.inChargingDock
                          ? 'Dock İçinde'
                          : (_visionState.dockCalibrated
                              ? 'Dışarıda'
                              : 'İşaretlenmedi'),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // 4. Canlı Telemetri Kartları
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 620;
              final cards = [
                _MetricCard(
                  icon: Icons.battery_charging_full,
                  title: 'Batarya / Şarj',
                  value: packet == null
                      ? '--'
                      : '%${packet.batteryPercent} · ${packet.batteryVoltage.toStringAsFixed(2)} V',
                  subtitle: packet == null
                      ? 'Veri bekleniyor'
                      : (packet.isCharging
                          ? 'Şarj Oluyor'
                          : 'Batarya Kullanımda'),
                  highlightError: packet?.isLowBattery == true,
                ),
                _MetricCard(
                  icon: Icons.screen_rotation_alt,
                  title: 'Eğim Açısı (Pitch)',
                  value: packet == null
                      ? '--'
                      : '${packet.pitchDeg.toStringAsFixed(1)}°',
                  subtitle: packet == null
                      ? 'Veri bekleniyor'
                      : (packet.isFallen
                          ? 'DEVRİLME (> ±30°)'
                          : 'Aktif Denge Aralığında'),
                  highlightError: packet?.isFallen == true,
                ),
                _MetricCard(
                  icon: Icons.timer_outlined,
                  title: 'Test Süresi',
                  value: _formatDuration(_elapsed),
                  subtitle: 'Hedef: ${_selectedTask.targetDurationSeconds} sn',
                ),
                _MetricCard(
                  icon: Icons.sensors,
                  title: 'Telemetri (1 Hz)',
                  value: packet == null ? '--' : '#${packet.sequence}',
                  subtitle:
                      'Maks. kopma: ${(_maxDisconnectMs / 1000).toStringAsFixed(1)} sn',
                  highlightError: _maxDisconnectMs > 2000,
                ),
              ];

              return GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: isWide ? 4 : 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: isWide ? 1.6 : 1.5,
                children: cards,
              );
            },
          ),

          const SizedBox(height: 12),

          // 5. Canlı Eğim Grafiği
          PitchChart(samples: _pitchHistory),

          const SizedBox(height: 16),

          // 6. Testi Başlat / Testi Bitir Butonu
          SizedBox(
            width: double.infinity,
            height: 52,
            child: _isTestRunning
                ? FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.red.shade700,
                    ),
                    onPressed: _isFinalizing ? null : () => _finishTest(),
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: Text(
                      _isFinalizing
                          ? 'Rapor İmzalanıyor...'
                          : 'Testi Bitir ve Rapor Üret',
                      style: const TextStyle(fontSize: 15),
                    ),
                  )
                : FilledButton.icon(
                    onPressed: _startTest,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(
                      'Testi Başlat (${_selectedTask.title})',
                      style: const TextStyle(fontSize: 15),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _OverlayBadge extends StatelessWidget {
  const _OverlayBadge({
    required this.label,
    required this.value,
    this.danger = false,
  });

  final String label;
  final String value;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: danger
            ? Colors.red.withValues(alpha: 0.25)
            : Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: danger ? Colors.redAccent : Colors.white24,
        ),
      ),
      child: RichText(
        text: TextSpan(
          style: const TextStyle(fontSize: 12, color: Colors.white),
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(color: Colors.white70),
            ),
            TextSpan(
              text: value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: danger ? Colors.redAccent.shade100 : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.subtitle,
    this.highlightError = false,
  });

  final IconData icon;
  final String title;
  final String value;
  final String subtitle;
  final bool highlightError;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: highlightError ? scheme.errorContainer : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: highlightError ? scheme.error : scheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
              ],
            ),
            Text(
              value,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: highlightError
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
