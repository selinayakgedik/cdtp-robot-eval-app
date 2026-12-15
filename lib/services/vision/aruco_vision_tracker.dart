import 'dart:async';
import 'dart:math';

import '../../models/test_task.dart';
import '../settings/settings_repository.dart';
import 'aruco_4x4_detector.dart';
import 'vision_frame_state.dart';

/// Kamera karelerindeki ArUco (`DICT_4X4_50`) tespitlerinden hareket durumu,
/// yön, kat edilen mesafe (m), dönüş açısı (°), ilaç kutusu durumu ve şarj
/// istasyonuna yerleşme bilgisini hesaplar.
///
/// İşaretçi kimlikleri:
/// - `ID 0`: Zemin referans işaretçisi (varsa piksel -> metre ölçeklemede öncelikli)
/// - `ID 1`: Robot işaretçisi
/// - `ID 2`: İlaç kutusu işaretçisi (isteğe bağlı düşme takibi)
/// - `ID 3`: Şarj istasyonu işaretçisi (kalibre edilmiş dock noktasına ek olarak)
class ArucoVisionTracker {
  static const int referenceMarkerId = 0;
  static const int robotMarkerId = 1;
  static const int boxMarkerId = 2;
  static const int dockMarkerId = 3;

  final _stateController = StreamController<VisionFrameState>.broadcast();
  final _detectionsController =
      StreamController<List<ArucoDetection>>.broadcast();

  VisionFrameState _latest = VisionFrameState.initial;
  List<ArucoDetection> _latestDetections = const [];
  AppSettings _settings = const AppSettings();

  bool _tracking = false;

  // Test başlangıcında kilitlenen robot referans noktası
  double? _originXNorm;
  double? _originYNorm;
  double? _originAngleDeg;

  // Anlık hız / yön hesabı için önceki kare
  double? _prevXNorm;
  double? _prevYNorm;
  double? _prevAngleDeg;
  DateTime? _prevTime;

  // İlaç kutusu (ID 2) takibi: test sırasında bir kez görülüp >2.5 sn kaybolursa düştü sayılır
  bool _boxMarkerEverSeen = false;
  DateTime? _lastBoxSeenAt;

  VisionFrameState get latest => _latest;
  List<ArucoDetection> get latestDetections => _latestDetections;
  Stream<VisionFrameState> get stateStream => _stateController.stream;
  Stream<List<ArucoDetection>> get detectionsStream =>
      _detectionsController.stream;

  void applySettings(AppSettings settings) {
    _settings = settings;
    _emit(
      VisionFrameState(
        motionState: _latest.motionState,
        direction: _latest.direction,
        distanceMeters: _latest.distanceMeters,
        rotationDegrees: _latest.rotationDegrees,
        boxIntact: _latest.boxIntact,
        boxMarkerVisible: _latest.boxMarkerVisible,
        inChargingDock: _latest.inChargingDock,
        dockCalibrated: settings.isDockCalibrated,
        referenceMarkerVisible: _latest.referenceMarkerVisible,
        robotMarkerVisible: _latest.robotMarkerVisible,
      ),
    );
  }

  /// Yeni karede tespit edilen ArUco işaretçilerini işler.
  void processDetections(List<ArucoDetection> detections) {
    _latestDetections = detections;
    if (!_detectionsController.isClosed) {
      _detectionsController.add(detections);
    }

    ArucoDetection? ref;
    ArucoDetection? robot;
    ArucoDetection? box;
    ArucoDetection? dock;

    for (final d in detections) {
      if (d.id == referenceMarkerId) ref = d;
      if (d.id == robotMarkerId) robot = d;
      if (d.id == boxMarkerId) box = d;
      if (d.id == dockMarkerId) dock = d;
    }

    final now = DateTime.now();

    if (_settings.boxTrackingEnabled && box != null) {
      _boxMarkerEverSeen = true;
      _lastBoxSeenAt = now;
    }

    final boxIntact = !_settings.boxTrackingEnabled ||
        !_boxMarkerEverSeen ||
        (_lastBoxSeenAt != null &&
            now.difference(_lastBoxSeenAt!).inMilliseconds < 2500);

    if (robot == null) {
      _emit(
        VisionFrameState(
          motionState: _latest.motionState,
          direction: RobotDirection.none,
          distanceMeters: _latest.distanceMeters,
          rotationDegrees: _latest.rotationDegrees,
          boxIntact: boxIntact,
          boxMarkerVisible: box != null,
          inChargingDock: _latest.inChargingDock,
          dockCalibrated: _settings.isDockCalibrated || dock != null,
          referenceMarkerVisible: ref != null,
          robotMarkerVisible: false,
        ),
      );
      return;
    }

    // Piksel -> metre kalibrasyonu
    final double metersPerPixel;
    if (ref != null && ref.avgSidePx > 8) {
      metersPerPixel = (_settings.referenceMarkerSizeCm / 100.0) / ref.avgSidePx;
    } else if (robot.avgSidePx > 8) {
      metersPerPixel = (_settings.robotMarkerSizeCm / 100.0) / robot.avgSidePx;
    } else {
      metersPerPixel = 0.002;
    }

    if (_tracking && _originXNorm == null) {
      _originXNorm = robot.centerXNorm;
      _originYNorm = robot.centerYNorm;
      _originAngleDeg = robot.angleDeg;
    }

    var totalDistanceM = _latest.distanceMeters;
    var totalRotDeg = _latest.rotationDegrees;
    if (_originXNorm != null && _originYNorm != null) {
      final dxPx = (robot.centerXNorm - _originXNorm!) * robot.imageWidth;
      final dyPx = (robot.centerYNorm - _originYNorm!) * robot.imageHeight;
      totalDistanceM = sqrt(dxPx * dxPx + dyPx * dyPx) * metersPerPixel;
      totalRotDeg = _normalizeAngleDelta(robot.angleDeg - _originAngleDeg!);
    }

    // Anlık hareket durumu ve yön
    var motionState = RobotMotionState.staticBalance;
    var direction = RobotDirection.none;

    if (_prevXNorm != null && _prevYNorm != null && _prevTime != null) {
      final dtSec =
          max(0.05, now.difference(_prevTime!).inMilliseconds / 1000.0);
      final stepDxPx = (robot.centerXNorm - _prevXNorm!) * robot.imageWidth;
      final stepDyPx = (robot.centerYNorm - _prevYNorm!) * robot.imageHeight;
      final stepDistM =
          sqrt(stepDxPx * stepDxPx + stepDyPx * stepDyPx) * metersPerPixel;
      final speedMps = stepDistM / dtSec;
      final rotDelta = _normalizeAngleDelta(robot.angleDeg - _prevAngleDeg!);
      final rotSpeedDps = rotDelta.abs() / dtSec;

      if (rotSpeedDps > 22.0 && speedMps < 0.12) {
        motionState = RobotMotionState.turning;
        direction = rotDelta > 0 ? RobotDirection.right : RobotDirection.left;
      } else if (speedMps > 0.04) {
        motionState = RobotMotionState.moving;
        if (stepDxPx.abs() >= stepDyPx.abs()) {
          direction =
              stepDxPx > 0 ? RobotDirection.right : RobotDirection.left;
        } else {
          direction =
              stepDyPx < 0 ? RobotDirection.forward : RobotDirection.backward;
        }
      } else if (speedMps > 0.015) {
        motionState = RobotMotionState.recovering;
      }
    }

    // Şarj istasyonu doğrulaması: ID 3 marker'ı veya ekranda kalibre edilmiş dock noktası
    final dockRadiusM = _settings.dockToleranceCm / 100.0;
    var inDock = false;
    if (dock != null) {
      final dx = (robot.centerXNorm - dock.centerXNorm) * robot.imageWidth;
      final dy = (robot.centerYNorm - dock.centerYNorm) * robot.imageHeight;
      inDock = (sqrt(dx * dx + dy * dy) * metersPerPixel) <= dockRadiusM;
    } else if (_settings.isDockCalibrated) {
      final dx = (robot.centerXNorm - _settings.dockXNorm!) * robot.imageWidth;
      final dy = (robot.centerYNorm - _settings.dockYNorm!) * robot.imageHeight;
      inDock = (sqrt(dx * dx + dy * dy) * metersPerPixel) <= dockRadiusM;
    }

    _prevXNorm = robot.centerXNorm;
    _prevYNorm = robot.centerYNorm;
    _prevAngleDeg = robot.angleDeg;
    _prevTime = now;

    _emit(
      VisionFrameState(
        motionState: motionState,
        direction: direction,
        distanceMeters: double.parse(totalDistanceM.toStringAsFixed(2)),
        rotationDegrees: double.parse(totalRotDeg.toStringAsFixed(1)),
        boxIntact: boxIntact,
        boxMarkerVisible: box != null,
        inChargingDock: inDock,
        dockCalibrated: _settings.isDockCalibrated || dock != null,
        referenceMarkerVisible: ref != null,
        robotMarkerVisible: true,
      ),
    );
  }

  static double _normalizeAngleDelta(double deg) {
    var d = deg % 360.0;
    if (d > 180.0) d -= 360.0;
    if (d < -180.0) d += 360.0;
    return d;
  }

  void _emit(VisionFrameState state) {
    _latest = state;
    if (!_stateController.isClosed) {
      _stateController.add(state);
    }
  }

  void startTracking(TestTask task) {
    _tracking = true;
    _originXNorm = null;
    _originYNorm = null;
    _originAngleDeg = null;
    _boxMarkerEverSeen = false;
    _lastBoxSeenAt = null;
    _emit(
      VisionFrameState(
        motionState: RobotMotionState.staticBalance,
        direction: RobotDirection.none,
        distanceMeters: 0.0,
        rotationDegrees: 0.0,
        boxIntact: true,
        boxMarkerVisible: _latest.boxMarkerVisible,
        inChargingDock: _latest.inChargingDock,
        dockCalibrated: _latest.dockCalibrated,
        referenceMarkerVisible: _latest.referenceMarkerVisible,
        robotMarkerVisible: _latest.robotMarkerVisible,
      ),
    );
  }

  void stopTracking() {
    _tracking = false;
  }

  void reset() {
    _tracking = false;
    _originXNorm = null;
    _originYNorm = null;
    _originAngleDeg = null;
    _prevXNorm = null;
    _prevYNorm = null;
    _prevAngleDeg = null;
    _prevTime = null;
    _boxMarkerEverSeen = false;
    _lastBoxSeenAt = null;
    _emit(
      VisionFrameState(
        motionState: RobotMotionState.staticBalance,
        direction: RobotDirection.none,
        distanceMeters: 0.0,
        rotationDegrees: 0.0,
        boxIntact: true,
        boxMarkerVisible: false,
        inChargingDock: false,
        dockCalibrated: _settings.isDockCalibrated,
        referenceMarkerVisible: false,
        robotMarkerVisible: false,
      ),
    );
  }

  void dispose() {
    _stateController.close();
    _detectionsController.close();
  }
}
