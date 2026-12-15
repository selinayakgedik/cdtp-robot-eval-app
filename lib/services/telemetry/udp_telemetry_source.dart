import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../models/telemetry_packet.dart';
import 'telemetry_config.dart';
import 'telemetry_source.dart';

/// Yedek protokol: ESP32'den Wi-Fi UDP üzerinden gelen 1 Hz JSON telemetrisini
/// dinler (BLE + ESP-NOW çakışması durumunda kullanılır).
class UdpTelemetrySource implements TelemetrySource {
  UdpTelemetrySource({this.port = TelemetryConfig.fallbackUdpPort});

  final int port;

  final _statusController =
      StreamController<TelemetryConnectionStatus>.broadcast();
  final _packetController = StreamController<TelemetryPacket>.broadcast();

  TelemetryConnectionStatus _status = TelemetryConnectionStatus.disconnected;
  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _sub;
  Timer? _watchdogTimer;
  DateTime? _lastPacketAt;
  bool _disposed = false;

  @override
  String get sourceName => 'Wi-Fi UDP (:$port)';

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
    if (kIsWeb) {
      throw StateError(
        'Wi-Fi UDP tarayıcıda desteklenmez. Lütfen iPhone, Android veya Windows uygulamasında kullanın.',
      );
    }
    if (_socket != null) return;

    _setStatus(TelemetryConnectionStatus.connecting);
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
      );
      _socket = socket;
      _lastPacketAt = null;

      _sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket.receive();
        if (datagram == null) return;
        try {
          final raw = utf8.decode(datagram.data, allowMalformed: true).trim();
          if (raw.isEmpty) return;
          final packet = TelemetryPacket.fromJsonString(raw);
          _lastPacketAt = DateTime.now();
          _setStatus(TelemetryConnectionStatus.connected);
          if (!_packetController.isClosed) {
            _packetController.add(packet);
          }
        } catch (_) {
          // Geçersiz JSON paketini atla.
        }
      });

      // 2 saniye boyunca paket gelmezse kopma / yeniden bağlanıyor durumuna geç
      _watchdogTimer?.cancel();
      _watchdogTimer = Timer.periodic(
        const Duration(milliseconds: 500),
        (_) {
          final last = _lastPacketAt;
          if (last == null) return;
          if (DateTime.now().difference(last) >
              TelemetryConfig.maxAllowedDisconnect) {
            _setStatus(TelemetryConnectionStatus.reconnecting);
          }
        },
      );
    } catch (e) {
      _setStatus(TelemetryConnectionStatus.disconnected);
      throw StateError('UDP port $port dinlenemedi: $e');
    }
  }

  @override
  Future<void> disconnect() async {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    await _sub?.cancel();
    _sub = null;
    _socket?.close();
    _socket = null;
    _lastPacketAt = null;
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
