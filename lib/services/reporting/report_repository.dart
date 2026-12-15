import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../models/test_report.dart';

/// Test sonuçlarını yalnızca ekleme (append-only) mantığıyla saklar.
///
/// - Uygulamada rapor düzenleme veya silme işlevi yoktur.
/// - Her rapor SHA-256 ile imzalanır ve bir önceki raporun özetini içerir.
/// - Test videoları `Belgeler/cdtp_videos` altına taşınır; iPhone'da
///   Dosyalar uygulamasından erişilebilir.
class ReportRepository {
  static const String _fileName = 'cdtp_test_reports.json';
  static const String _videoDirName = 'cdtp_videos';
  final List<TestReport> _memoryReports = [];

  Future<Directory?> _docsDir() async {
    if (kIsWeb) return null;
    return getApplicationDocumentsDirectory();
  }

  Future<File?> _storageFile() async {
    final dir = await _docsDir();
    if (dir == null) return null;
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  /// Raporları en yeniden en eskiye sıralı döner.
  Future<List<TestReport>> loadAll() async {
    final file = await _storageFile();
    if (file == null) return List.unmodifiable(_memoryReports);
    if (!await file.exists()) return const [];
    try {
      final decoded = jsonDecode(await file.readAsString()) as List<dynamic>;
      return List.unmodifiable(
        decoded.map((e) => TestReport.fromJson(e as Map<String, dynamic>)),
      );
    } catch (_) {
      return const [];
    }
  }

  /// Zincirdeki son raporun özeti (yeni rapor bunu `previousHash` olarak taşır).
  Future<String> latestHash() async {
    final reports = await loadAll();
    return reports.isEmpty ? TestReport.genesisHash : reports.first.sha256Hash;
  }

  /// Hash zincirinin bozulmadığını doğrular (silme / araya ekleme tespiti).
  static bool verifyChain(List<TestReport> newestFirst) {
    for (var i = 0; i < newestFirst.length; i++) {
      final expectedPrev = i + 1 < newestFirst.length
          ? newestFirst[i + 1].sha256Hash
          : TestReport.genesisHash;
      if (newestFirst[i].previousHash != expectedPrev) return false;
    }
    return true;
  }

  Future<void> append(TestReport report) async {
    final file = await _storageFile();
    if (file == null) {
      _memoryReports.insert(0, report);
      return;
    }
    final existing = (await loadAll()).toList()..insert(0, report);
    final encoded = const JsonEncoder.withIndent('  ')
        .convert(existing.map((r) => r.toJson()).toList());
    await file.writeAsString(encoded, flush: true);
  }

  /// Kamera kaydını kalıcı klasöre taşır ve SHA-256 özetini hesaplar.
  Future<({String path, String sha256})?> archiveVideo(
    String tempPath,
    String reportId,
  ) async {
    final docs = await _docsDir();
    if (docs == null) return null;
    final source = File(tempPath);
    if (!await source.exists()) return null;

    final videoDir =
        Directory('${docs.path}${Platform.pathSeparator}$_videoDirName');
    await videoDir.create(recursive: true);
    final ext = tempPath.contains('.') ? tempPath.split('.').last : 'mp4';
    final target = '${videoDir.path}${Platform.pathSeparator}$reportId.$ext';

    File moved;
    try {
      moved = await source.rename(target);
    } catch (_) {
      moved = await source.copy(target);
      await source.delete().catchError((_) => source);
    }

    final digest = await sha256.bind(moved.openRead()).first;
    return (path: moved.path, sha256: digest.toString());
  }

  /// Video dosyasının hâlâ rapordaki özetle aynı olup olmadığını kontrol eder.
  Future<bool?> verifyVideo(TestReport report) async {
    final path = report.videoPath;
    final expected = report.videoSha256;
    if (kIsWeb || path == null || expected == null) return null;
    final file = File(path);
    if (!await file.exists()) return false;
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString() == expected;
  }

  Future<String> storageLocationLabel() async {
    final file = await _storageFile();
    return file?.path ?? 'Tarayıcı oturum belleği (Web)';
  }
}
