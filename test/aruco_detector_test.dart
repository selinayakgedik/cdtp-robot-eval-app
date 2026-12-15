import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:robot_eval_app/models/test_task.dart';
import 'package:robot_eval_app/services/settings/settings_repository.dart';
import 'package:robot_eval_app/services/vision/aruco_4x4_detector.dart';
import 'package:robot_eval_app/services/vision/aruco_vision_tracker.dart';

Uint8List _renderSyntheticMarker({
  required int width,
  required int height,
  required int bits16,
  required double cx,
  required double cy,
  required double sizePx,
  double angleDeg = 0.0,
}) {
  final gray = Uint8List(width * height)..fillRange(0, width * height, 240);
  final rad = angleDeg * pi / 180.0;
  final cosA = cos(rad);
  final sinA = sin(rad);
  final half = sizePx / 2.0;

  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final dx = x - cx;
      final dy = y - cy;
      final lx = dx * cosA + dy * sinA;
      final ly = -dx * sinA + dy * cosA;
      if (lx.abs() <= half && ly.abs() <= half) {
        final cellX = ((lx + half) / sizePx * 6.0).floor().clamp(0, 5);
        final cellY = ((ly + half) / sizePx * 6.0).floor().clamp(0, 5);
        final bool isBlack;
        if (cellX == 0 || cellX == 5 || cellY == 0 || cellY == 5) {
          isBlack = true;
        } else {
          final bitIdx = (cellY - 1) * 4 + (cellX - 1);
          final isWhite = ((bits16 >> (15 - bitIdx)) & 1) == 1;
          isBlack = !isWhite;
        }
        gray[y * width + x] = isBlack ? 18 : 242;
      }
    }
  }
  return gray;
}

void main() {
  test('Aruco4x4Detector üretilen resmi PNG dosyalarını (ID 0, 1, 2, 3) okur',
      () {
    final cases = {
      0: 'aruco_markers/aruco_4x4_id0_referans.png',
      1: 'aruco_markers/aruco_4x4_id1_robot.png',
      2: 'aruco_markers/aruco_4x4_id2_ilac_kutusu.png',
      3: 'aruco_markers/aruco_4x4_id3_sarj_istasyonu.png',
    };

    for (final entry in cases.entries) {
      final file = File(entry.value);
      expect(file.existsSync(), isTrue, reason: '${entry.value} bulunamadı');
      final detections =
          Aruco4x4Detector.detectFromEncodedBytes(file.readAsBytesSync());
      expect(detections.length, 1, reason: 'ID ${entry.key} algılanamadı');
      expect(detections.first.id, entry.key);
      expect(detections.first.hammingDistance, 0);
    }
  });

  test('Aruco4x4Detector eğik ve 90°/25° dönük ID 1 işaretçisini doğru çözer',
      () {
    for (final angle in const [0.0, 25.0, 90.0, 180.0, -40.0]) {
      final gray = _renderSyntheticMarker(
        width: 240,
        height: 200,
        bits16: 0x0F9A,
        cx: 120,
        cy: 100,
        sizePx: 72,
        angleDeg: angle,
      );
      final detections = Aruco4x4Detector.detectFromGrayscale(gray, 240, 200);
      expect(detections.length, 1, reason: 'Açı $angle° algılanamadı');
      expect(detections.first.id, 1);
    }
  });

  test('ArucoVisionTracker mesafe ve kalibre şarj istasyonu konumunu ölçer', () {
    final tracker = ArucoVisionTracker()
      ..applySettings(
        const AppSettings(
          robotMarkerSizeCm: 5.0,
          dockToleranceCm: 10.0,
          dockXNorm: 200 / 300,
          dockYNorm: 100 / 200,
        ),
      );
    tracker.startTracking(TestTask.robotGuidance);

    // 5 cm'lik marker 50 px -> 1 px = 1 mm
    // Başlangıç: x=50 px (dock x=200 px -> 15 cm uzak -> dock dışında)
    final d1 = ArucoDetection(
      id: 1,
      normalizedCorners: const [
        Point2D(0.083, 0.4),
        Point2D(0.25, 0.4),
        Point2D(0.25, 0.65),
        Point2D(0.083, 0.65),
      ],
      centerXNorm: 50 / 300,
      centerYNorm: 100 / 200,
      avgSidePx: 50.0,
      imageWidth: 300,
      imageHeight: 200,
      angleDeg: 0,
      hammingDistance: 0,
    );
    tracker.processDetections([d1]);
    expect(tracker.latest.distanceMeters, 0.0);
    expect(tracker.latest.inChargingDock, isFalse);

    // 150 px sağa kaydı -> 0.15 m ve kalibre edilmiş dock noktasına yerleşti
    final d2 = ArucoDetection(
      id: 1,
      normalizedCorners: const [
        Point2D(0.583, 0.4),
        Point2D(0.75, 0.4),
        Point2D(0.75, 0.65),
        Point2D(0.583, 0.65),
      ],
      centerXNorm: 200 / 300,
      centerYNorm: 100 / 200,
      avgSidePx: 50.0,
      imageWidth: 300,
      imageHeight: 200,
      angleDeg: 0,
      hammingDistance: 0,
    );
    tracker.processDetections([d2]);
    expect(tracker.latest.distanceMeters, closeTo(0.15, 0.01));
    expect(tracker.latest.inChargingDock, isTrue);

    tracker.dispose();
  });
}
