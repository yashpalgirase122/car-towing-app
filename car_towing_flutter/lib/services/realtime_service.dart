import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/supabase_config.dart';

class RealtimeSyncEvent {
  const RealtimeSyncEvent({
    required this.table,
    required this.eventType,
    required this.receivedAt,
  });

  final String table;
  final String eventType;
  final DateTime receivedAt;
}

class RealtimeSyncService {
  RealtimeSyncService._();

  static final RealtimeSyncService instance = RealtimeSyncService._();

  final StreamController<RealtimeSyncEvent> _controller =
      StreamController<RealtimeSyncEvent>.broadcast();

  Stream<RealtimeSyncEvent> get events => _controller.stream;

  WebSocket? _socket;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  bool _shouldRun = false;
  String? _accessToken;
  int _refCounter = 1;
  bool _connected = false;

  bool get isConnected => _connected;

  void start({String? accessToken}) {
    _accessToken = accessToken;
    _shouldRun = true;
    _connect();
  }

  void updateToken(String? accessToken) {
    if (_accessToken == accessToken) return;
    _accessToken = accessToken;
    if (_shouldRun) {
      stop();
      start(accessToken: accessToken);
    }
  }

  void stop() {
    _shouldRun = false;
    _connected = false;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    try {
      _socket?.close();
    } catch (_) {
      // Ignore socket close error
    }
    _socket = null;
  }

  Future<void> _connect() async {
    if (!_shouldRun || !SupabaseAppConfig.isValidPublicConfig) return;
    _reconnectTimer?.cancel();

    try {
      final base = SupabaseAppConfig.projectUrl.replaceAll(RegExp(r'/$'), '');
      final wsBase = base
          .replaceFirst('https://', 'wss://')
          .replaceFirst('http://', 'ws://');
      final uri =
          '$wsBase/realtime/v1/websocket?apikey=${Uri.encodeQueryComponent(SupabaseAppConfig.publicAnonKey)}&vsn=1.0.0';

      final socket = await WebSocket.connect(uri).timeout(
        const Duration(seconds: 10),
      );
      if (!_shouldRun) {
        await socket.close();
        return;
      }

      _socket = socket;
      _connected = true;

      socket.listen(
        _handleMessage,
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );

      _joinChangesTopic();
      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        _sendFrame({
          'topic': 'phoenix',
          'event': 'heartbeat',
          'payload': <String, dynamic>{},
          'ref': '${_refCounter++}',
        });
      });
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _joinChangesTopic() {
    final token = _accessToken;
    final configs = [
      for (final table in const [
        'services',
        'service_pricing',
        'platform_settings',
        'bookings',
        'drivers',
      ])
        {
          'event': '*',
          'schema': 'public',
          'table': table,
        },
    ];

    _sendFrame({
      'topic': 'realtime:public',
      'event': 'phx_join',
      'payload': {
        'config': {
          'broadcast': {'self': false},
          'presence': {'key': ''},
          'postgres_changes': configs,
        },
        if (token != null && token.isNotEmpty) 'access_token': token,
      },
      'ref': '${_refCounter++}',
    });
  }

  void _sendFrame(Map<String, dynamic> frame) {
    final sock = _socket;
    if (sock == null) return;
    try {
      sock.add(jsonEncode(frame));
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _handleMessage(dynamic raw) {
    if (raw is! String) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final event = (decoded['event'] ?? '').toString();
      if (event == 'postgres_changes') {
        final payload = decoded['payload'] is Map<String, dynamic>
            ? decoded['payload'] as Map<String, dynamic>
            : const <String, dynamic>{};
        final data = payload['data'] is Map<String, dynamic>
            ? payload['data'] as Map<String, dynamic>
            : payload;
        final table = (data['table'] ?? payload['table'] ?? 'unknown').toString();
        final type = (data['type'] ?? payload['eventType'] ?? '*').toString();
        _controller.add(
          RealtimeSyncEvent(
            table: table,
            eventType: type,
            receivedAt: DateTime.now(),
          ),
        );
      }
    } catch (_) {
      // Ignore non-JSON heartbeat frames
    }
  }

  void _scheduleReconnect() {
    _connected = false;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    try {
      _socket?.close();
    } catch (_) {}
    _socket = null;
    if (!_shouldRun) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 6), _connect);
  }
}
