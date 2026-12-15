import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../models/telemetry_packet.dart';
import 'telemetry_config.dart';
import 'telemetry_source.dart';

/// ESP32 ana kontrolcüsüne BLE (GATT Notify) üzerinden bağlanan gerçek
/// telemetri kaynağı.
///
/// - `CDTP-DengeRobot` cihaz adını veya [TelemetryConfig.bleServiceUuid]
///   servisini tarar.
/// - `1 Hz` (veya daha hızlı) UTF-8 JSON bildirimlerini [TelemetryPacket]
///   olarak yayınlar.
/// - Bağlantı koptuğunda arka planda otomatik yeniden bağlanır (`< 2 sn` hedefi).
class BleTelemetrySource implements TelemetrySource {
  final _statusController =
      StreamController<TelemetryConnectionStatus>.broadcast();
  final _packetController = StreamController<TelemetryPacket>.broadcast();

  TelemetryConnectionStatus _status = TelemetryConnectionStatus.disconnected;
  BluetoothDevice? _device;
  BluetoothCharacteristic? _telemetryChar;

  StreamSubscription<BluetoothConnectionState>? _connStateSub;
  StreamSubscription<List<int>>? _notifySub;
  Timer? _reconnectTimer;
  bool _shouldStayConnected = false;
  bool _reconnectingNow = false;
  bool _disposed = false;

  @override
  String get sourceName => 'BLE (${TelemetryConfig.bleDeviceNamePrefix})';

  @override
  TelemetryConnectionStatus get currentStatus => _status;

  @override
  Stream<TelemetryConnectionStatus> get statusStream => _statusController.stream;

  @override
  Stream<TelemetryPacket> get packetStream => _packetController.stream;

  void _setStatus(TelemetryConnectionStatus next) {
    if (_status == next) return;
    _status = next;
    if (!_statusController.isClosed) {
      _statusController.add(next);
    }
  }

  @override
  Future<void> connect() async {
    if (_disposed) return;
    if (_status == TelemetryConnectionStatus.connected) return;

    if (!await FlutterBluePlus.isSupported) {
      throw StateError('Bu cihazda Bluetooth Low Energy (BLE) desteklenmiyor.');
    }

    if (!kIsWeb) {
      final adapterState = await FlutterBluePlus.adapterState
          .where((s) => s != BluetoothAdapterState.unknown)
          .first
          .timeout(
            const Duration(seconds: 4),
            onTimeout: () => FlutterBluePlus.adapterStateNow,
          );
      if (adapterState != BluetoothAdapterState.on) {
        throw StateError(
          'Bluetooth kapalı. Lütfen cihazınızın Bluetooth ayarını açıp tekrar deneyin.',
        );
      }
    }

    _shouldStayConnected = true;
    _setStatus(TelemetryConnectionStatus.connecting);

    try {
      final device = await _findRobotDevice();
      if (device == null) {
        _shouldStayConnected = false;
        _setStatus(TelemetryConnectionStatus.disconnected);
        throw StateError(
          '"${TelemetryConfig.bleDeviceNamePrefix}" bulunamadı. '
          'ESP32 gücünün açık ve yakında olduğundan emin olun.',
        );
      }

      _device = device;
      await _connectAndSubscribe(device);
    } catch (e) {
      if (!_shouldStayConnected) {
        _setStatus(TelemetryConnectionStatus.disconnected);
      }
      rethrow;
    }
  }

  Future<BluetoothDevice?> _findRobotDevice() async {
    final targetService = Guid(TelemetryConfig.bleServiceUuid);

    // Sistemde halihazırda bağlı aynı servisli cihaz varsa hızlıca kullan
    if (!kIsWeb) {
      final connected = await FlutterBluePlus.systemDevices([targetService]);
      if (connected.isNotEmpty) {
        return connected.first;
      }
    }

    final completer = Completer<BluetoothDevice?>();
    late final StreamSubscription<List<ScanResult>> scanSub;

    scanSub = FlutterBluePlus.scanResults.listen((results) {
      for (final r in results) {
        final advName = r.advertisementData.advName;
        final platformName = r.device.platformName;
        final hasPrefix = advName
                .toLowerCase()
                .startsWith(TelemetryConfig.bleDeviceNamePrefix.toLowerCase()) ||
            platformName
                .toLowerCase()
                .startsWith(TelemetryConfig.bleDeviceNamePrefix.toLowerCase());
        final hasService =
            r.advertisementData.serviceUuids.contains(targetService);

        if (hasPrefix || hasService) {
          if (!completer.isCompleted) {
            completer.complete(r.device);
          }
          break;
        }
      }
    });

    try {
      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 7),
        withServices: kIsWeb ? [targetService] : const [],
      );

      final found = await completer.future.timeout(
        const Duration(seconds: 7),
        onTimeout: () => null,
      );
      return found;
    } finally {
      await scanSub.cancel();
      if (FlutterBluePlus.isScanningNow) {
        await FlutterBluePlus.stopScan();
      }
    }
  }

  Future<void> _connectAndSubscribe(BluetoothDevice device) async {
    await _connStateSub?.cancel();
    await _notifySub?.cancel();

    await device.connect(
      license: License.nonprofit,
      timeout: const Duration(seconds: 8),
      mtu: kIsWeb ? null : 247,
    );

    final services = await device.discoverServices();
    final targetService = Guid(TelemetryConfig.bleServiceUuid);
    final targetChar = Guid(TelemetryConfig.bleTelemetryCharUuid);

    BluetoothCharacteristic? foundChar;
    for (final s in services) {
      if (s.uuid == targetService) {
        for (final c in s.characteristics) {
          if (c.uuid == targetChar) {
            foundChar = c;
            break;
          }
        }
      }
      if (foundChar != null) break;
    }

    if (foundChar == null) {
      await device.disconnect();
      _shouldStayConnected = false;
      _setStatus(TelemetryConnectionStatus.disconnected);
      throw StateError(
        'ESP32 cihazında beklenen telemetri karakteristiği bulunamadı '
        '(${TelemetryConfig.bleTelemetryCharUuid}).',
      );
    }

    _telemetryChar = foundChar;
    _notifySub = foundChar.onValueReceived.listen(_onRawBytes);
    await foundChar.setNotifyValue(true);

    _connStateSub = device.connectionState.listen((state) {
      if (_disposed) return;
      if (state == BluetoothConnectionState.disconnected &&
          _shouldStayConnected) {
        _setStatus(TelemetryConnectionStatus.reconnecting);
        _scheduleReconnect();
      }
    });

    _setStatus(TelemetryConnectionStatus.connected);
  }

  void _scheduleReconnect() {
    if (_disposed || !_shouldStayConnected) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _attemptReconnectOnce(),
    );
    _attemptReconnectOnce();
  }

  Future<void> _attemptReconnectOnce() async {
    if (_reconnectingNow || !_shouldStayConnected || _disposed) return;
    final device = _device;
    if (device == null) return;

    _reconnectingNow = true;
    try {
      await _connectAndSubscribe(device);
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
    } catch (_) {
      // Bir sonraki 500 ms diliminde tekrar denenir.
    } finally {
      _reconnectingNow = false;
    }
  }

  void _onRawBytes(List<int> bytes) {
    if (bytes.isEmpty || _packetController.isClosed) return;
    try {
      final raw = utf8.decode(bytes, allowMalformed: true).trim();
      if (raw.isEmpty) return;
      final packet = TelemetryPacket.fromJsonString(raw);
      _packetController.add(packet);
    } catch (_) {
      // Bozuk / kısmi paketi sessizce atla; akışı kesme.
    }
  }

  @override
  Future<void> disconnect() async {
    _shouldStayConnected = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _connStateSub?.cancel();
    _connStateSub = null;
    await _notifySub?.cancel();
    _notifySub = null;

    final ch = _telemetryChar;
    _telemetryChar = null;
    if (ch != null) {
      try {
        await ch.setNotifyValue(false);
      } catch (_) {}
    }

    final dev = _device;
    _device = null;
    if (dev != null) {
      try {
        await dev.disconnect();
      } catch (_) {}
    }
    _setStatus(TelemetryConnectionStatus.disconnected);
  }

  @override
  void dispose() {
    _disposed = true;
    disconnect();
    _statusController.close();
    _packetController.close();
  }
}
