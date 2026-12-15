import '../../models/test_task.dart';

/// Kamera + ArUco takibinden her analiz karesinde üretilen görsel durum.
class VisionFrameState {
  const VisionFrameState({
    required this.motionState,
    required this.direction,
    required this.distanceMeters,
    required this.rotationDegrees,
    required this.boxIntact,
    required this.boxMarkerVisible,
    required this.inChargingDock,
    required this.dockCalibrated,
    required this.referenceMarkerVisible,
    required this.robotMarkerVisible,
  });

  final RobotMotionState motionState;
  final RobotDirection direction;

  /// Test başlangıcından itibaren net yer değiştirme (metre).
  final double distanceMeters;

  /// Test başlangıcından itibaren toplam dönüş (derece, + sağ / - sol).
  final double rotationDegrees;
  final bool boxIntact;
  final bool boxMarkerVisible;
  final bool inChargingDock;
  final bool dockCalibrated;
  final bool referenceMarkerVisible;
  final bool robotMarkerVisible;

  static const VisionFrameState initial = VisionFrameState(
    motionState: RobotMotionState.staticBalance,
    direction: RobotDirection.none,
    distanceMeters: 0.0,
    rotationDegrees: 0.0,
    boxIntact: true,
    boxMarkerVisible: false,
    inChargingDock: false,
    dockCalibrated: false,
    referenceMarkerVisible: false,
    robotMarkerVisible: false,
  );
}
