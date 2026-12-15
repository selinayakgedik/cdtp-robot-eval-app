import 'package:material_ui/material_ui.dart';

import '../../models/test_report.dart';
import '../../services/reporting/report_repository.dart';

/// Şartname Ö4-4: Değiştirilemez test raporları arşivi.
/// Rapor düzenleme veya silme seçeneği bilinçli olarak bulunmaz; her kayıt
/// SHA-256 özeti ve hash zinciri ile doğrulanır.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({
    super.key,
    required this.reportRepository,
    required this.refreshToken,
  });

  final ReportRepository reportRepository;
  final int refreshToken;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  List<TestReport> _reports = const [];
  Map<String, bool?> _videoIntegrity = const {};
  bool _chainValid = true;
  String _storagePath = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ReportsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) {
      _load();
    }
  }

  Future<void> _load() async {
    final reports = await widget.reportRepository.loadAll();
    final path = await widget.reportRepository.storageLocationLabel();
    final chainOk = ReportRepository.verifyChain(reports);

    final videoMap = <String, bool?>{};
    for (final r in reports) {
      videoMap[r.id] = await widget.reportRepository.verifyVideo(r);
    }

    if (!mounted) return;
    setState(() {
      _reports = reports;
      _videoIntegrity = videoMap;
      _chainValid = chainOk;
      _storagePath = path;
      _loading = false;
    });
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}.${two(local.month)}.${local.year} '
        '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_reports.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.assignment_outlined, size: 56),
              const SizedBox(height: 12),
              Text(
                'Henüz kayıtlı test raporu yok',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              const Text(
                'Canlı Test ekranından bir görevi başlatıp bitirdiğinizde '
                'SHA-256 imzalı sonuç raporu burada listelenir.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _reports.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              color: _chainValid
                  ? null
                  : Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                leading: Icon(
                  _chainValid ? Icons.verified_user : Icons.gpp_bad,
                  color: _chainValid ? Colors.teal : Colors.red,
                ),
                title: Text(
                  _chainValid
                      ? 'Toplam ${_reports.length} Değiştirilemez Kayıt · Zincir Doğrulandı'
                      : 'UYARI: Rapor arşiv zincirinde tutarsızlık tespit edildi!',
                ),
                subtitle: Text(
                  'Kayıt dosyası: $_storagePath',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          );
        }

        final report = _reports[index - 1];
        final intact = report.verifyIntegrity();
        final videoOk = _videoIntegrity[report.id];

        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Chip(
                      backgroundColor: report.passed
                          ? Colors.green.withValues(alpha: 0.16)
                          : Colors.red.withValues(alpha: 0.16),
                      side: BorderSide(
                        color: report.passed ? Colors.green : Colors.red,
                      ),
                      label: Text(
                        report.passed ? 'GEÇTİ' : 'KALDI',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: report.passed
                              ? Colors.green.shade800
                              : Colors.red.shade800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${report.task.code} · ${report.task.title}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            _formatDate(report.startedAt),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      intact ? Icons.lock : Icons.gpp_bad,
                      color: intact ? Colors.teal : Colors.red,
                      size: 20,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(report.evaluationSummary),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text(
                      'Süre: ${report.durationSeconds.toStringAsFixed(1)} sn',
                    ),
                    Text(
                      'Mesafe: ${report.measuredDistanceMeters.toStringAsFixed(2)} m',
                    ),
                    Text('Yön: ${report.detectedDirection.label}'),
                    Text(
                      'Dönüş: ${report.rotationDegrees.toStringAsFixed(0)}°',
                    ),
                    Text(
                      'Maks. Eğim: ${report.maxAbsPitchDeg.toStringAsFixed(1)}°',
                    ),
                    Text(
                      'Min. Pil: ${report.minBatteryVoltage.toStringAsFixed(2)} V',
                    ),
                    if (report.chargingDetectedInSeconds != null)
                      Text(
                        'Şarj tespiti: ${report.chargingDetectedInSeconds!.toStringAsFixed(1)} sn',
                      ),
                    Text('Kutu: ${report.boxIntact ? "Güvende" : "Düştü"}'),
                  ],
                ),
                if (report.videoPath != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    videoOk == true
                        ? 'Video: ${report.videoPath!.split(RegExp(r"[\\/]")).last} (SHA-256 doğrulandı)'
                        : (videoOk == false
                            ? 'UYARI: Video dosyası eksik veya değiştirilmiş!'
                            : 'Video: ${report.videoPath}'),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: videoOk == false ? Colors.red : Colors.teal,
                        ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  intact
                      ? 'SHA-256 Doğrulandı · ${report.sha256Hash.substring(0, 24)}...'
                      : 'UYARI: Rapor bütünlük imzası bozulmuş!',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: intact ? Colors.teal : Colors.red,
                        fontFamily: 'monospace',
                      ),
                ),
                if (report.eventLog.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(
                      'Zaman Damgalı Olay Günlüğü (${report.eventLog.length} satır)',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest
                              .withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SelectableText(
                          report.eventLog.join('\n'),
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
