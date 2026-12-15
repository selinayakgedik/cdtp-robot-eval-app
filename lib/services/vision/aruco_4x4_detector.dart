import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

class Point2D {
  const Point2D(this.x, this.y);
  final double x;
  final double y;
}

/// Tespit edilen tek bir ArUco işaretçisi.
///
/// [normalizedCorners] `0.0..1.0` aralığında saat yönünde sıralı 4 köşedir
/// ve 0. köşe her zaman işaretçinin kanonik sol-üst köşesidir.
class ArucoDetection {
  const ArucoDetection({
    required this.id,
    required this.normalizedCorners,
    required this.centerXNorm,
    required this.centerYNorm,
    required this.avgSidePx,
    required this.imageWidth,
    required this.imageHeight,
    required this.angleDeg,
    required this.hammingDistance,
    this.mirrored = false,
  });

  final int id;
  final List<Point2D> normalizedCorners;
  final double centerXNorm;
  final double centerYNorm;
  final double avgSidePx;
  final int imageWidth;
  final int imageHeight;
  final double angleDeg;
  final int hammingDistance;
  final bool mirrored;
}

/// Tespit sonuçları ile birlikte kamerada ne görüldüğünü anlatan tanılama bilgisi.
class ArucoFrameResult {
  const ArucoFrameResult({
    required this.detections,
    required this.candidateQuadsNorm,
    required this.imageWidth,
    required this.imageHeight,
    required this.avgBrightness,
    this.error,
  });

  final List<ArucoDetection> detections;
  final List<List<Point2D>> candidateQuadsNorm;
  final int imageWidth;
  final int imageHeight;
  final int avgBrightness;
  final String? error;
}

/// Saf Dart ile yazılmış, resmi OpenCV `DICT_4X4_50` uyumlu ArUco dedektörü.
///
/// Çok ölçekli uyarlanabilir + Otsu eşikleme ve aynalanmış ön kamera desteğiyle
/// telefon ekranından (karanlık oda / parlak ekran dahil) ve kağıt çıktısından
/// kararlı okuma yapar.
class Aruco4x4Detector {
  const Aruco4x4Detector._();

  static const int maxProcessWidth = 320;
  static const int maxHammingDistance = 1;

  /// Resmi OpenCV 4.x `predefined_dictionaries.hpp` -> `DICT_4X4_1000_BYTES`
  /// ilk 50 işaretçi (`DICT_4X4_50`), her biri 4 dönüş (0°, 90° CCW, 180°, 270°).
  static const List<List<int>> _dict4x4_50 = [
    [0xB532, 0xEB48, 0x4CAD, 0x12D7], // ID 0 (Referans)
    [0x0F9A, 0x6547, 0x59F0, 0xE2A6], // ID 1 (Robot)
    [0x332D, 0xDE11, 0xB4CC, 0x887B], // ID 2 (İlaç Kutusu)
    [0x9946, 0xC13C, 0x6299, 0x3C83], // ID 3 (Şarj İstasyonu)
    [0x549E, 0xA1D3, 0x792A, 0xCB85], // ID 4
    [0x79CD, 0xD8B7, 0xB39E, 0xED1B], // ID 5
    [0x9E2E, 0x875D, 0x7479, 0xBAE1], // ID 6
    [0xC4F2, 0x23EA, 0x4F23, 0x57C4], // ID 7
    [0xFEDA, 0xADEF, 0x5B7F, 0xF7B5], // ID 8
    [0xCF56, 0x65FC, 0x6AF3, 0x3FA6], // ID 9
    [0xF991, 0xF88E, 0x899F, 0x711F], // ID 10
    [0x11A7, 0xD312, 0xE588, 0x48CB], // ID 11
    [0x0EB7, 0x3756, 0xED70, 0x6AEC], // ID 12
    [0x2A0F, 0x1D15, 0xF054, 0xA8B8], // ID 13
    [0x24B1, 0x3A42, 0x8D24, 0x425C], // ID 14
    [0x263E, 0x2F51, 0x7C64, 0x8AF4], // ID 15
    [0x4665, 0x16F0, 0xA662, 0x0F68], // ID 16
    [0x6600, 0x0CC0, 0x0066, 0x0330], // ID 17
    [0x6C5E, 0x29F5, 0x7A36, 0xAF94], // ID 18
    [0x76AF, 0x9FD3, 0xF56E, 0xCBF9], // ID 19
    [0x868B, 0x154B, 0xD161, 0xD2A8], // ID 20
    [0xB02B, 0x9B09, 0xD40D, 0x90D9], // ID 21
    [0xCCD5, 0x30FE, 0xAB33, 0x7F0C], // ID 22
    [0xDD82, 0xC1CE, 0x41BB, 0x7383], // ID 23
    [0xFE47, 0x9DFC, 0xE27F, 0x3FB9], // ID 24
    [0x9471, 0xB268, 0x8E29, 0x164D], // ID 25
    [0xACE4, 0x0A7E, 0x2735, 0x7E50], // ID 26
    [0xA554, 0x6878, 0x2AA5, 0x1E16], // ID 27
    [0x2123, 0x5B00, 0xC484, 0x00DA], // ID 28
    [0x346F, 0x9B71, 0xF62C, 0x8ED9], // ID 29
    [0x4415, 0x30D0, 0xA822, 0x0B0C], // ID 30
    [0x57B2, 0xE7C2, 0x4DEA, 0x43E7], // ID 31
    [0x9ECF, 0x957F, 0xF379, 0xFEA9], // ID 32
    [0xF0CB, 0x99AB, 0xD30F, 0xD599], // ID 33
    [0x08AE, 0x0317, 0x7510, 0xE8C0], // ID 34
    [0x0929, 0x5205, 0x9490, 0xA04A], // ID 35
    [0x1875, 0xB234, 0xAE18, 0x2C4D], // ID 36
    [0x04FF, 0x3373, 0xFF20, 0xCECC], // ID 37
    [0x0DF6, 0x6376, 0x6FB0, 0x6EC6], // ID 38
    [0x1C5A, 0xA165, 0x5A38, 0xA685], // ID 39
    [0x1718, 0xE441, 0x18E8, 0x8227], // ID 40
    [0x2A28, 0x0E05, 0x1454, 0xA070], // ID 41
    [0x328C, 0x8C13, 0x314C, 0xC831], // ID 42
    [0x38B2, 0xAB06, 0x4D1C, 0x60D5], // ID 43
    [0x24E8, 0x0A63, 0x1724, 0xC650], // ID 44
    [0x2EEB, 0x1F67, 0xD774, 0xE6F8], // ID 45
    [0x2D3F, 0x7B55, 0xFCB4, 0xAADE], // ID 46
    [0x4B64, 0x46B4, 0x26D2, 0x2D62], // ID 47
    [0x502E, 0x8391, 0x740A, 0x89C1], // ID 48
    [0x5013, 0xB180, 0xC80A, 0x018D], // ID 49
  ];

  /// JPEG/PNG/WebP baytlarından yalnızca tespit listesini döner.
  static List<ArucoDetection> detectFromEncodedBytes(Uint8List encodedBytes) =>
      analyzeEncodedBytes(encodedBytes).detections;

  /// JPEG/PNG/WebP baytlarından tespit + canlı tanılama bilgisi döner.
  static ArucoFrameResult analyzeEncodedBytes(Uint8List encodedBytes) {
    if (encodedBytes.isEmpty) {
      return const ArucoFrameResult(
        detections: [],
        candidateQuadsNorm: [],
        imageWidth: 0,
        imageHeight: 0,
        avgBrightness: 0,
        error: 'Boş kare alındı',
      );
    }

    final img.Image? decoded;
    try {
      decoded = img.decodeImage(encodedBytes);
    } catch (e) {
      return ArucoFrameResult(
        detections: const [],
        candidateQuadsNorm: const [],
        imageWidth: 0,
        imageHeight: 0,
        avgBrightness: 0,
        error: 'Görüntü çözülemedi: $e',
      );
    }

    if (decoded == null) {
      return const ArucoFrameResult(
        detections: [],
        candidateQuadsNorm: [],
        imageWidth: 0,
        imageHeight: 0,
        avgBrightness: 0,
        error: 'Desteklenmeyen kare formatı',
      );
    }

    final img.Image resized;
    if (decoded.width > maxProcessWidth) {
      final targetHeight =
          (decoded.height * maxProcessWidth / decoded.width).round();
      resized = img.copyResize(
        decoded,
        width: maxProcessWidth,
        height: targetHeight,
        interpolation: img.Interpolation.linear,
      );
    } else {
      resized = decoded;
    }

    final w = resized.width;
    final h = resized.height;
    final gray = Uint8List(w * h);
    var idx = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = resized.getPixel(x, y);
        gray[idx++] =
            ((p.r.toInt() * 77 + p.g.toInt() * 150 + p.b.toInt() * 29) >> 8)
                .clamp(0, 255);
      }
    }

    return analyzeGrayscale(gray, w, h);
  }

  /// Doğrudan gri tonlamalı piksel dizisinden tespit listesini döner.
  static List<ArucoDetection> detectFromGrayscale(
    Uint8List gray,
    int width,
    int height,
  ) =>
      analyzeGrayscale(gray, width, height).detections;

  /// Çok ölçekli eşikleme ile gri tonlamalı görüntüyü analiz eder.
  static ArucoFrameResult analyzeGrayscale(
    Uint8List gray,
    int width,
    int height,
  ) {
    if (width < 24 || height < 24 || gray.length < width * height) {
      return ArucoFrameResult(
        detections: const [],
        candidateQuadsNorm: const [],
        imageWidth: width,
        imageHeight: height,
        avgBrightness: 0,
      );
    }

    // İntegral görüntüyü bir kez hesapla
    final w1 = width + 1;
    final integral = Int32List(w1 * (height + 1));
    var sumAll = 0;
    for (var y = 0; y < height; y++) {
      var rowSum = 0;
      final grayRow = y * width;
      final curRow = (y + 1) * w1;
      final prevRow = y * w1;
      for (var x = 0; x < width; x++) {
        final g = gray[grayRow + x];
        sumAll += g;
        rowSum += g;
        integral[curRow + x + 1] = integral[prevRow + x + 1] + rowSum;
      }
    }
    final avgBrightness = sumAll ~/ (width * height);

    final bestById = <int, ArucoDetection>{};
    final candidateQuadsNorm = <List<Point2D>>[];

    // 3 tamamlayıcı geçiş:
    // 1) Geniş pencere -> kameraya yakın tutulan büyük telefon ekranı işaretçileri
    // 2) Orta pencere -> normal/uzak mesafedeki işaretçiler
    // 3) Global Otsu -> karanlık odada yüksek kontrastlı telefon ekranı
    final binaries = <Uint8List>[
      _adaptiveFromIntegral(
        gray,
        integral,
        width,
        height,
        radius: max(28, width ~/ 5),
        cOffset: 9,
      ),
      _adaptiveFromIntegral(
        gray,
        integral,
        width,
        height,
        radius: max(10, width ~/ 18),
        cOffset: 6,
      ),
      _otsuThreshold(gray, width, height),
    ];

    final visited = Uint8List(width * height);
    final queue = Int32List(width * height);

    for (var passIdx = 0; passIdx < binaries.length; passIdx++) {
      _scanBinaryMask(
        binary: binaries[passIdx],
        gray: gray,
        width: width,
        height: height,
        visited: visited,
        queue: queue,
        bestById: bestById,
        candidateQuadsNorm: passIdx == 0 ? candidateQuadsNorm : null,
      );
    }

    final detections = bestById.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));

    return ArucoFrameResult(
      detections: detections,
      candidateQuadsNorm: candidateQuadsNorm,
      imageWidth: width,
      imageHeight: height,
      avgBrightness: avgBrightness,
    );
  }

  static void _scanBinaryMask({
    required Uint8List binary,
    required Uint8List gray,
    required int width,
    required int height,
    required Uint8List visited,
    required Int32List queue,
    required Map<int, ArucoDetection> bestById,
    required List<List<Point2D>>? candidateQuadsNorm,
  }) {
    visited.fillRange(0, visited.length, 0);
    final minArea = max(90, (width * height * 0.001).round());
    final maxArea = (width * height * 0.85).round();

    for (var y = 1; y < height - 1; y++) {
      final rowOffset = y * width;
      for (var x = 1; x < width - 1; x++) {
        final startIdx = rowOffset + x;
        if (binary[startIdx] == 0 || visited[startIdx] != 0) continue;

        var head = 0;
        var tail = 0;
        queue[tail++] = startIdx;
        visited[startIdx] = 1;

        var minX = x, maxX = x, minY = y, maxY = y;
        final boundary = <Point2D>[];

        while (head < tail) {
          final cur = queue[head++];
          final cx = cur % width;
          final cy = cur ~/ width;

          if (cx < minX) minX = cx;
          if (cx > maxX) maxX = cx;
          if (cy < minY) minY = cy;
          if (cy > maxY) maxY = cy;

          var isBoundary = false;
          if (cx > 0) {
            final n = cur - 1;
            if (binary[n] == 1) {
              if (visited[n] == 0) {
                visited[n] = 1;
                queue[tail++] = n;
              }
            } else {
              isBoundary = true;
            }
          } else {
            isBoundary = true;
          }
          if (cx + 1 < width) {
            final n = cur + 1;
            if (binary[n] == 1) {
              if (visited[n] == 0) {
                visited[n] = 1;
                queue[tail++] = n;
              }
            } else {
              isBoundary = true;
            }
          } else {
            isBoundary = true;
          }
          if (cy > 0) {
            final n = cur - width;
            if (binary[n] == 1) {
              if (visited[n] == 0) {
                visited[n] = 1;
                queue[tail++] = n;
              }
            } else {
              isBoundary = true;
            }
          } else {
            isBoundary = true;
          }
          if (cy + 1 < height) {
            final n = cur + width;
            if (binary[n] == 1) {
              if (visited[n] == 0) {
                visited[n] = 1;
                queue[tail++] = n;
              }
            } else {
              isBoundary = true;
            }
          } else {
            isBoundary = true;
          }

          if (isBoundary) {
            boundary.add(Point2D(cx.toDouble(), cy.toDouble()));
          }
        }

        final area = tail;
        if (area < minArea || area > maxArea) continue;
        final boxW = maxX - minX + 1;
        final boxH = maxY - minY + 1;
        if (boxW < 14 || boxH < 14) continue;

        final quad = _extractQuad(boundary);
        if (quad == null) continue;

        if (candidateQuadsNorm != null && candidateQuadsNorm.length < 8) {
          candidateQuadsNorm.add(
            quad.map((p) => Point2D(p.x / width, p.y / height)).toList(),
          );
        }

        final detection = _decodeQuad(quad, gray, width, height);
        if (detection == null) continue;

        final existing = bestById[detection.id];
        if (existing == null ||
            detection.hammingDistance < existing.hammingDistance ||
            (detection.hammingDistance == existing.hammingDistance &&
                !detection.mirrored &&
                existing.mirrored) ||
            (detection.hammingDistance == existing.hammingDistance &&
                detection.avgSidePx > existing.avgSidePx)) {
          bestById[detection.id] = detection;
        }
      }
    }
  }

  static Uint8List _adaptiveFromIntegral(
    Uint8List gray,
    Int32List integral,
    int width,
    int height, {
    required int radius,
    required int cOffset,
  }) {
    final w1 = width + 1;
    final binary = Uint8List(width * height);

    for (var y = 0; y < height; y++) {
      final y0 = max(0, y - radius);
      final y1 = min(height, y + radius + 1);
      final r0 = y0 * w1;
      final r1 = y1 * w1;
      final rowOff = y * width;

      for (var x = 0; x < width; x++) {
        final x0 = max(0, x - radius);
        final x1 = min(width, x + radius + 1);
        final sum = integral[r1 + x1] -
            integral[r0 + x1] -
            integral[r1 + x0] +
            integral[r0 + x0];
        final count = (x1 - x0) * (y1 - y0);
        final mean = sum ~/ count;
        if (gray[rowOff + x] < mean - cOffset) {
          binary[rowOff + x] = 1;
        }
      }
    }
    return binary;
  }

  static Uint8List _otsuThreshold(Uint8List gray, int width, int height) {
    final hist = Int32List(256);
    for (var i = 0; i < gray.length; i++) {
      hist[gray[i]]++;
    }
    final total = gray.length;
    var sum = 0.0;
    for (var i = 0; i < 256; i++) {
      sum += i * hist[i];
    }

    var sumB = 0.0;
    var wB = 0;
    var maxBetween = -1.0;
    var threshold = 128;

    for (var t = 0; t < 256; t++) {
      wB += hist[t];
      if (wB == 0) continue;
      final wF = total - wB;
      if (wF == 0) break;
      sumB += t * hist[t];
      final mB = sumB / wB;
      final mF = (sum - sumB) / wF;
      final diff = mB - mF;
      final between = wB * wF * diff * diff;
      if (between > maxBetween) {
        maxBetween = between;
        threshold = t;
      }
    }

    final binary = Uint8List(width * height);
    for (var i = 0; i < gray.length; i++) {
      if (gray[i] < threshold) binary[i] = 1;
    }
    return binary;
  }

  /// Sınır noktalarından dışbükey kabuk çıkarır ve en küçük üçgen elemesiyle
  /// kesin 4 köşeye indirger.
  static List<Point2D>? _extractQuad(List<Point2D> points) {
    if (points.length < 16) return null;

    final hull = _convexHull(points);
    if (hull.length < 4) return null;

    final hullArea = _polygonArea(hull);
    if (hullArea < 160) return null;

    final poly = List<Point2D>.from(hull);
    while (poly.length > 4) {
      var minIdx = 0;
      var minTriArea = double.infinity;
      final n = poly.length;
      for (var i = 0; i < n; i++) {
        final prev = poly[(i - 1 + n) % n];
        final cur = poly[i];
        final next = poly[(i + 1) % n];
        final tri = _triangleArea(prev, cur, next);
        if (tri < minTriArea) {
          minTriArea = tri;
          minIdx = i;
        }
      }
      poly.removeAt(minIdx);
    }

    final quadArea = _polygonArea(poly);
    if (quadArea / hullArea < 0.72) return null;

    var minSide = double.infinity;
    var maxSide = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = poly[i];
      final b = poly[(i + 1) % 4];
      final len = hypot(b.x - a.x, b.y - a.y);
      if (len < minSide) minSide = len;
      if (len > maxSide) maxSide = len;
    }
    if (minSide < 12.0 || maxSide / minSide > 3.2) return null;

    if (_signedArea(poly) < 0) {
      return poly.reversed.toList();
    }
    return poly;
  }

  static ArucoDetection? _decodeQuad(
    List<Point2D> quad,
    Uint8List gray,
    int width,
    int height,
  ) {
    final h = _computeHomographyFromCanonicalSquare(quad);
    if (h == null) return null;

    final cellMeans = Float64List(36);
    var minVal = 255.0;
    var maxVal = 0.0;

    for (var r = 0; r < 6; r++) {
      for (var c = 0; c < 6; c++) {
        var sum = 0.0;
        var cnt = 0;
        for (final dy in const [0.3, 0.5, 0.7]) {
          for (final dx in const [0.3, 0.5, 0.7]) {
            final u = c + dx;
            final v = r + dy;
            final denom = h[6] * u + h[7] * v + 1.0;
            if (denom.abs() < 1e-6) continue;
            final ix = ((h[0] * u + h[1] * v + h[2]) / denom).round();
            final iy = ((h[3] * u + h[4] * v + h[5]) / denom).round();
            if (ix < 0 || ix >= width || iy < 0 || iy >= height) continue;
            sum += gray[iy * width + ix];
            cnt++;
          }
        }
        if (cnt == 0) return null;
        final mean = sum / cnt;
        cellMeans[r * 6 + c] = mean;
        if (mean < minVal) minVal = mean;
        if (mean > maxVal) maxVal = mean;
      }
    }

    // Parlak ekranlarda siyahlar grileşebildiği için 18 kontrast eşiği kullanılır
    if (maxVal - minVal < 18.0) return null;
    final threshold = (minVal + maxVal) * 0.5;

    var darkBorderCells = 0;
    for (var r = 0; r < 6; r++) {
      for (var c = 0; c < 6; c++) {
        if (r == 0 || r == 5 || c == 0 || c == 5) {
          if (cellMeans[r * 6 + c] < threshold) {
            darkBorderCells++;
          }
        }
      }
    }
    // Cam parlamasına karşı 20 sınır hücresinden en az 16'sı karanlık olmalı
    if (darkBorderCells < 16) return null;

    var code = 0;
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 4; c++) {
        code <<= 1;
        if (cellMeans[(r + 1) * 6 + (c + 1)] >= threshold) {
          code |= 1;
        }
      }
    }

    // 1. Normal eşleştirme
    var bestId = -1;
    var bestRot = 0;
    var bestDist = 99;
    var isMirrored = false;

    for (var id = 0; id < _dict4x4_50.length; id++) {
      final rots = _dict4x4_50[id];
      for (var rot = 0; rot < 4; rot++) {
        final dist = _popcount16(code ^ rots[rot]);
        if (dist < bestDist) {
          bestDist = dist;
          bestId = id;
          bestRot = rot;
          if (dist == 0) break;
        }
      }
      if (bestDist == 0) break;
    }

    // 2. Aynalanmış ön kamera (webcam) desteği — yanlış pozitif olmaması için tam eşleşme (dist == 0)
    if (bestDist > maxHammingDistance) {
      final flippedCode = _flipHorizontal16(code);
      for (var id = 0; id < _dict4x4_50.length; id++) {
        final rots = _dict4x4_50[id];
        for (var rot = 0; rot < 4; rot++) {
          final dist = _popcount16(flippedCode ^ rots[rot]);
          if (dist == 0) {
            bestDist = 0;
            bestId = id;
            bestRot = rot;
            isMirrored = true;
            break;
          }
        }
        if (isMirrored) break;
      }
    }

    if (bestId < 0 || bestDist > maxHammingDistance) return null;

    final shift = (4 - bestRot) % 4;
    final aligned = [
      quad[shift % 4],
      quad[(shift + 1) % 4],
      quad[(shift + 2) % 4],
      quad[(shift + 3) % 4],
    ];

    final cx = (aligned[0].x + aligned[1].x + aligned[2].x + aligned[3].x) / 4;
    final cy = (aligned[0].y + aligned[1].y + aligned[2].y + aligned[3].y) / 4;

    var sideSum = 0.0;
    for (var i = 0; i < 4; i++) {
      final a = aligned[i];
      final b = aligned[(i + 1) % 4];
      sideSum += hypot(b.x - a.x, b.y - a.y);
    }
    final avgSidePx = sideSum / 4.0;

    final angleRad = atan2(
      aligned[1].y - aligned[0].y,
      aligned[1].x - aligned[0].x,
    );
    final angleDeg = angleRad * 180.0 / pi;

    return ArucoDetection(
      id: bestId,
      normalizedCorners: aligned
          .map((p) => Point2D(p.x / width, p.y / height))
          .toList(growable: false),
      centerXNorm: cx / width,
      centerYNorm: cy / height,
      avgSidePx: avgSidePx,
      imageWidth: width,
      imageHeight: height,
      angleDeg: angleDeg,
      hammingDistance: bestDist,
      mirrored: isMirrored,
    );
  }

  /// 4x4 bit matrisini yatay olarak aynalar (her 4-bitlik satırı ters çevirir).
  static int _flipHorizontal16(int code) {
    var out = 0;
    for (var r = 0; r < 4; r++) {
      final nibble = (code >> ((3 - r) * 4)) & 0xF;
      final rev = ((nibble & 1) << 3) |
          ((nibble & 2) << 1) |
          ((nibble & 4) >> 1) |
          ((nibble & 8) >> 3);
      out = (out << 4) | rev;
    }
    return out;
  }

  static List<double>? _computeHomographyFromCanonicalSquare(
    List<Point2D> dst,
  ) {
    const src = [
      Point2D(0, 0),
      Point2D(6, 0),
      Point2D(6, 6),
      Point2D(0, 6),
    ];

    final a = List.generate(8, (_) => Float64List(9));
    for (var i = 0; i < 4; i++) {
      final u = src[i].x;
      final v = src[i].y;
      final x = dst[i].x;
      final y = dst[i].y;

      final r1 = i * 2;
      a[r1][0] = u;
      a[r1][1] = v;
      a[r1][2] = 1;
      a[r1][6] = -u * x;
      a[r1][7] = -v * x;
      a[r1][8] = x;

      final r2 = i * 2 + 1;
      a[r2][3] = u;
      a[r2][4] = v;
      a[r2][5] = 1;
      a[r2][6] = -u * y;
      a[r2][7] = -v * y;
      a[r2][8] = y;
    }

    for (var col = 0; col < 8; col++) {
      var pivot = col;
      var maxAbs = a[col][col].abs();
      for (var row = col + 1; row < 8; row++) {
        final v = a[row][col].abs();
        if (v > maxAbs) {
          maxAbs = v;
          pivot = row;
        }
      }
      if (maxAbs < 1e-8) return null;

      if (pivot != col) {
        final tmp = a[col];
        a[col] = a[pivot];
        a[pivot] = tmp;
      }

      final diag = a[col][col];
      for (var j = col; j < 9; j++) {
        a[col][j] /= diag;
      }

      for (var row = 0; row < 8; row++) {
        if (row == col) continue;
        final factor = a[row][col];
        if (factor == 0) continue;
        for (var j = col; j < 9; j++) {
          a[row][j] -= factor * a[col][j];
        }
      }
    }

    return List<double>.generate(8, (i) => a[i][8]);
  }

  static List<Point2D> _convexHull(List<Point2D> pts) {
    final sorted = List<Point2D>.from(pts)
      ..sort((a, b) => a.x != b.x ? a.x.compareTo(b.x) : a.y.compareTo(b.y));

    double cross(Point2D o, Point2D a, Point2D b) =>
        (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);

    final lower = <Point2D>[];
    for (final p in sorted) {
      while (lower.length >= 2 &&
          cross(lower[lower.length - 2], lower.last, p) <= 0) {
        lower.removeLast();
      }
      lower.add(p);
    }

    final upper = <Point2D>[];
    for (var i = sorted.length - 1; i >= 0; i--) {
      final p = sorted[i];
      while (upper.length >= 2 &&
          cross(upper[upper.length - 2], upper.last, p) <= 0) {
        upper.removeLast();
      }
      upper.add(p);
    }

    lower.removeLast();
    upper.removeLast();
    return [...lower, ...upper];
  }

  static double _signedArea(List<Point2D> pts) {
    var sum = 0.0;
    for (var i = 0; i < pts.length; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      sum += (a.x * b.y - b.x * a.y);
    }
    return sum * 0.5;
  }

  static double _polygonArea(List<Point2D> pts) => _signedArea(pts).abs();

  static double _triangleArea(Point2D a, Point2D b, Point2D c) =>
      ((a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y)).abs()) * 0.5;

  static double hypot(double dx, double dy) => sqrt(dx * dx + dy * dy);

  static int _popcount16(int v) {
    var x = v & 0xFFFF;
    var count = 0;
    while (x != 0) {
      x &= x - 1;
      count++;
    }
    return count;
  }
}
