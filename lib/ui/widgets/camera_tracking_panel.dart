import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/settings/settings_repository.dart';
import '../../services/vision/aruco_4x4_detector.dart';
import '../../services/vision/aruco_vision_tracker.dart';

/// Test başlat/bitir anlarında video kaydını doğrudan kontrol eden köprü.
class CameraSessionController {
  Future<void> Function()? _startRecording;
  Future<String?> Function()? _stopRecording;

  Future<void> startRecording() async {
    await _startRecording?.call();
  }

  Future<String?> stopRecording() async {
    return _stopRecording?.call();
  }
}

class _GrayFramePayload {
  const _GrayFramePayload(this.gray, this.width, this.height);
  final Uint8List gray;
  final int width;
  final int height;
}

ArucoFrameResult _analyzeGrayIsolate(_GrayFramePayload payload) =>
    Aruco4x4Detector.analyzeGrayscale(
      payload.gray,
      payload.width,
      payload.height,
    );

/// Canlı kamera önizlemesi, eşzamanlı video kaydı (iOS/Android) ve ArUco
/// (`DICT_4X4_50`) görsel takip paneli.
class CameraTrackingPanel extends StatefulWidget {
  const CameraTrackingPanel({
    super.key,
    required this.tracker,
    required this.settings,
    required this.sessionController,
    required this.isTestRunning,
    required this.onDockPointSelected,
  });

  final ArucoVisionTracker tracker;
  final AppSettings settings;
  final CameraSessionController sessionController;
  final bool isTestRunning;
  final void Function(double xNorm, double yNorm) onDockPointSelected;

  @override
  State<CameraTrackingPanel> createState() => _CameraTrackingPanelState();
}

class _CameraTrackingPanelState extends State<CameraTrackingPanel> {
  List<CameraDescription> _cameras = const [];
  int _selectedCameraIndex = 0;
  CameraController? _controller;
  bool _initializing = true;
  String? _errorMessage;

  Timer? _fallbackTimer;
  bool _isAnalyzingFrame = false;
  DateTime _lastProcessedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _isRecordingVideo = false;
  bool _dockPickMode = false;
  List<ArucoDetection> _detections = const [];

  bool get _useStreamPipeline =>
      !kIsWeb && (Platform.isIOS || Platform.isAndroid);

  @override
  void initState() {
    super.initState();
    widget.sessionController._startRecording = _startVideoRecording;
    widget.sessionController._stopRecording = _stopVideoRecording;
    _initCamera();
  }

  @override
  void didUpdateWidget(covariant CameraTrackingPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionController != widget.sessionController) {
      widget.sessionController._startRecording = _startVideoRecording;
      widget.sessionController._stopRecording = _stopVideoRecording;
    }
    if (widget.isTestRunning && _dockPickMode) {
      _dockPickMode = false;
    }
  }

  Future<void> _initCamera() async {
    setState(() {
      _initializing = true;
      _errorMessage = null;
    });

    try {
      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        setState(() {
          _initializing = false;
          _errorMessage = 'Cihazda kullanılabilir kamera bulunamadı.';
        });
        return;
      }

      _cameras = cameras;
      final backIdx = cameras
          .indexWhere((c) => c.lensDirection == CameraLensDirection.back);
      _selectedCameraIndex = backIdx >= 0 ? backIdx : 0;

      await _startController(_cameras[_selectedCameraIndex]);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _errorMessage = 'Kamera başlatılamadı (kamera iznini kontrol edin): $e';
      });
    }
  }

  Future<void> _startController(CameraDescription camera) async {
    await _stopPipelines();
    final old = _controller;
    _controller = null;
    await old?.dispose();

    final controller = CameraController(
      camera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: !kIsWeb && Platform.isIOS
          ? ImageFormatGroup.bgra8888
          : ImageFormatGroup.yuv420,
    );

    try {
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _initializing = false;
      });
      await _startIdleAnalysis();
    } catch (e) {
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _errorMessage = 'Kamera açılamadı: $e';
      });
    }
  }

  Future<void> _startIdleAnalysis() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    if (_useStreamPipeline && controller.supportsImageStreaming()) {
      if (!controller.value.isStreamingImages &&
          !controller.value.isRecordingVideo) {
        try {
          await controller.startImageStream(_onStreamImage);
          return;
        } catch (_) {
          // Stream başlatılamazsa güvenli yedek döngüye geç.
        }
      }
    }

    _fallbackTimer?.cancel();
    _fallbackTimer = Timer.periodic(
      const Duration(milliseconds: 350),
      (_) => _analyzeFallbackSnapshot(),
    );
  }

  Future<void> _stopPipelines() async {
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
    final controller = _controller;
    if (controller != null &&
        controller.value.isInitialized &&
        controller.value.isStreamingImages &&
        !controller.value.isRecordingVideo) {
      try {
        await controller.stopImageStream();
      } catch (_) {}
    }
  }

  Future<void> _startVideoRecording() async {
    final controller = _controller;
    if (!_useStreamPipeline ||
        controller == null ||
        !controller.value.isInitialized ||
        _isRecordingVideo) {
      return;
    }

    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      // iOS/Android: video kaydı ve canlı ArUco akışı aynı anda çalışır
      await controller.startVideoRecording(onAvailable: _onStreamImage);
      if (mounted) {
        setState(() => _isRecordingVideo = true);
      }
    } catch (_) {
      // Video kaydı desteklenmezse canlı akış kesintisiz devam eder
      await _startIdleAnalysis();
    }
  }

  Future<String?> _stopVideoRecording() async {
    final controller = _controller;
    if (!_isRecordingVideo || controller == null) return null;

    String? recordedPath;
    try {
      final file = await controller.stopVideoRecording();
      recordedPath = file.path;
    } catch (_) {
      recordedPath = null;
    } finally {
      if (mounted) {
        setState(() => _isRecordingVideo = false);
      }
      await _startIdleAnalysis();
    }
    return recordedPath;
  }

  /// iOS (BGRA8888) ve Android (YUV420) canlı akış karesini ~250 ms aralıkla
  /// küçültülmüş gri tonlamalı görüntüye çevirip arka planda ArUco çözer.
  void _onStreamImage(CameraImage image) {
    final now = DateTime.now();
    if (_isAnalyzingFrame ||
        now.difference(_lastProcessedAt).inMilliseconds < 250) {
      return;
    }
    _lastProcessedAt = now;
    _isAnalyzingFrame = true;

    final payload = _extractDownscaledGray(image);
    if (payload == null) {
      _isAnalyzingFrame = false;
      return;
    }

    compute(_analyzeGrayIsolate, payload).then((result) {
      if (!mounted) return;
      widget.tracker.processDetections(result.detections);
      setState(() => _detections = result.detections);
    }).catchError((_) {
      // Hatalı kareyi atla
    }).whenComplete(() {
      _isAnalyzingFrame = false;
    });
  }

  _GrayFramePayload? _extractDownscaledGray(CameraImage image) {
    if (image.planes.isEmpty) return null;
    final srcW = image.width;
    final srcH = image.height;
    if (srcW < 24 || srcH < 24) return null;

    final scale = srcW > Aruco4x4Detector.maxProcessWidth
        ? Aruco4x4Detector.maxProcessWidth / srcW
        : 1.0;
    final dstW = (srcW * scale).round();
    final dstH = (srcH * scale).round();
    final gray = Uint8List(dstW * dstH);

    final plane = image.planes.first;
    final bytes = plane.bytes;
    final stride = plane.bytesPerRow;

    if (image.format.group == ImageFormatGroup.bgra8888) {
      var outIdx = 0;
      for (var y = 0; y < dstH; y++) {
        final sy = (y / scale).floor().clamp(0, srcH - 1);
        final rowOff = sy * stride;
        for (var x = 0; x < dstW; x++) {
          final sx = (x / scale).floor().clamp(0, srcW - 1);
          final pOff = rowOff + sx * 4;
          if (pOff + 2 >= bytes.length) {
            gray[outIdx++] = 0;
          } else {
            final b = bytes[pOff];
            final g = bytes[pOff + 1];
            final r = bytes[pOff + 2];
            gray[outIdx++] = ((r * 77 + g * 150 + b * 29) >> 8).clamp(0, 255);
          }
        }
      }
      return _GrayFramePayload(gray, dstW, dstH);
    }

    // YUV420 / NV21: 0. düzlem doğrudan parlaklık (Y) kanalıdır
    var outIdx = 0;
    for (var y = 0; y < dstH; y++) {
      final sy = (y / scale).floor().clamp(0, srcH - 1);
      final rowOff = sy * stride;
      for (var x = 0; x < dstW; x++) {
        final sx = (x / scale).floor().clamp(0, srcW - 1);
        final pOff = rowOff + sx;
        gray[outIdx++] = pOff < bytes.length ? bytes[pOff] : 0;
      }
    }
    return _GrayFramePayload(gray, dstW, dstH);
  }

  Future<void> _analyzeFallbackSnapshot() async {
    final controller = _controller;
    if (!mounted ||
        controller == null ||
        !controller.value.isInitialized ||
        _isAnalyzingFrame ||
        _isRecordingVideo) {
      return;
    }

    _isAnalyzingFrame = true;
    try {
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      final result = await compute(
        Aruco4x4Detector.analyzeEncodedBytes,
        bytes,
      );
      if (!mounted) return;
      widget.tracker.processDetections(result.detections);
      setState(() => _detections = result.detections);
    } catch (_) {
      // Kamera meşgulse bu kareyi atla
    } finally {
      _isAnalyzingFrame = false;
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _isRecordingVideo || widget.isTestRunning) {
      return;
    }
    _selectedCameraIndex = (_selectedCameraIndex + 1) % _cameras.length;
    setState(() => _initializing = true);
    await _startController(_cameras[_selectedCameraIndex]);
  }

  @override
  void dispose() {
    widget.sessionController._startRecording = null;
    widget.sessionController._stopRecording = null;
    _fallbackTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;

    if (_initializing) {
      return const SizedBox(
        height: 220,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Colors.tealAccent),
              SizedBox(height: 10),
              Text(
                'Kamera başlatılıyor...',
                style: TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
      );
    }

    if (_errorMessage != null ||
        controller == null ||
        !controller.value.isInitialized) {
      return SizedBox(
        height: 180,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.videocam_off,
                color: Colors.orangeAccent,
                size: 36,
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  _errorMessage ?? 'Kamera hazır değil.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _initCamera,
                icon: const Icon(Icons.refresh, color: Colors.white),
                label: const Text(
                  'Tekrar Dene',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final aspect = controller.value.aspectRatio > 0
        ? controller.value.aspectRatio
        : (16 / 9);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: AspectRatio(
              aspectRatio: aspect,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return GestureDetector(
                    onTapUp: _dockPickMode
                        ? (details) {
                            final xNorm = (details.localPosition.dx /
                                    constraints.maxWidth)
                                .clamp(0.0, 1.0);
                            final yNorm = (details.localPosition.dy /
                                    constraints.maxHeight)
                                .clamp(0.0, 1.0);
                            widget.onDockPointSelected(xNorm, yNorm);
                            setState(() => _dockPickMode = false);
                          }
                        : null,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CameraPreview(controller),
                        CustomPaint(
                          painter: _ArucoOverlayPainter(
                            detections: _detections,
                            flip180: widget.settings.flipOverlay180,
                            dockXNorm: widget.settings.dockXNorm,
                            dockYNorm: widget.settings.dockYNorm,
                          ),
                        ),
                        Positioned(
                          top: 8,
                          left: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.68),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_isRecordingVideo) ...[
                                  const Icon(
                                    Icons.fiber_manual_record,
                                    color: Colors.redAccent,
                                    size: 13,
                                  ),
                                  const SizedBox(width: 5),
                                ],
                                Text(
                                  _dockPickMode
                                      ? 'Şarj istasyonuna dokunun'
                                      : (_detections.isEmpty
                                          ? 'ArUco bekleniyor (ID 1)...'
                                          : 'Algılanan: ${_detections.map((d) => "ID ${d.id}").join(", ")}'),
                                  style: TextStyle(
                                    color: _dockPickMode
                                        ? Colors.amberAccent
                                        : (_detections.isNotEmpty
                                            ? Colors.greenAccent
                                            : Colors.white70),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!widget.isTestRunning)
                                IconButton.filledTonal(
                                  tooltip: 'Şarj İstasyonu Konumu İşaretle',
                                  style: _dockPickMode
                                      ? IconButton.styleFrom(
                                          backgroundColor: Colors.amber,
                                          foregroundColor: Colors.black,
                                        )
                                      : null,
                                  onPressed: () => setState(
                                    () => _dockPickMode = !_dockPickMode,
                                  ),
                                  icon: const Icon(
                                    Icons.ev_station,
                                    size: 18,
                                  ),
                                ),
                              if (_cameras.length > 1 &&
                                  !widget.isTestRunning) ...[
                                const SizedBox(width: 6),
                                IconButton.filledTonal(
                                  tooltip: 'Kamerayı Değiştir',
                                  onPressed: _switchCamera,
                                  icon: const Icon(
                                    Icons.cameraswitch,
                                    size: 18,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ArucoOverlayPainter extends CustomPainter {
  const _ArucoOverlayPainter({
    required this.detections,
    required this.flip180,
    required this.dockXNorm,
    required this.dockYNorm,
  });

  final List<ArucoDetection> detections;
  final bool flip180;
  final double? dockXNorm;
  final double? dockYNorm;

  static String _labelForId(int id) {
    switch (id) {
      case ArucoVisionTracker.referenceMarkerId:
        return 'ID 0 · REF';
      case ArucoVisionTracker.robotMarkerId:
        return 'ID 1 · ROBOT';
      case ArucoVisionTracker.boxMarkerId:
        return 'ID 2 · KUTU';
      case ArucoVisionTracker.dockMarkerId:
        return 'ID 3 · DOCK';
      default:
        return 'ID $id';
    }
  }

  Offset _map(double xNorm, double yNorm, Size size) {
    final x = flip180 ? (1.0 - xNorm) : xNorm;
    final y = flip180 ? (1.0 - yNorm) : yNorm;
    return Offset(x * size.width, y * size.height);
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Kalibre edilmiş şarj istasyonu hedef noktası
    if (dockXNorm != null && dockYNorm != null) {
      final center = _map(dockXNorm!, dockYNorm!, size);
      final dockRing = Paint()
        ..color = Colors.cyanAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawCircle(center, 18, dockRing);
      canvas.drawLine(
        Offset(center.dx - 8, center.dy),
        Offset(center.dx + 8, center.dy),
        dockRing,
      );
      canvas.drawLine(
        Offset(center.dx, center.dy - 8),
        Offset(center.dx, center.dy + 8),
        dockRing,
      );

      final tp = TextPainter(
        text: const TextSpan(
          text: ' DOCK ',
          style: TextStyle(
            color: Colors.black,
            backgroundColor: Colors.cyanAccent,
            fontSize: 10.5,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(
          (center.dx - tp.width / 2).clamp(0, size.width - tp.width),
          (center.dy + 20).clamp(4, size.height - 16),
        ),
      );
    }

    final boxPaint = Paint()
      ..color = Colors.greenAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;

    final cornerPaint = Paint()
      ..color = Colors.redAccent
      ..style = PaintingStyle.fill;

    for (final d in detections) {
      if (d.normalizedCorners.length != 4) continue;
      final pts = d.normalizedCorners
          .map((p) => _map(p.x, p.y, size))
          .toList(growable: false);

      final path = Path()
        ..moveTo(pts[0].dx, pts[0].dy)
        ..lineTo(pts[1].dx, pts[1].dy)
        ..lineTo(pts[2].dx, pts[2].dy)
        ..lineTo(pts[3].dx, pts[3].dy)
        ..close();

      canvas.drawPath(path, boxPaint);
      canvas.drawCircle(pts[0], 5, cornerPaint);

      final center = _map(d.centerXNorm, d.centerYNorm, size);
      final tp = TextPainter(
        text: TextSpan(
          text: ' ${_labelForId(d.id)} ',
          style: const TextStyle(
            color: Colors.black,
            backgroundColor: Colors.greenAccent,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final labelOffset = Offset(
        (center.dx - tp.width / 2).clamp(0, size.width - tp.width),
        (pts[0].dy - 22).clamp(4, size.height - 20),
      );
      tp.paint(canvas, labelOffset);
    }
  }

  @override
  bool shouldRepaint(covariant _ArucoOverlayPainter oldDelegate) =>
      oldDelegate.detections != detections ||
      oldDelegate.flip180 != flip180 ||
      oldDelegate.dockXNorm != dockXNorm ||
      oldDelegate.dockYNorm != dockYNorm;
}
