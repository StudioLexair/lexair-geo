import 'dart:async';

import 'package:flutter/foundation.dart';

import '../net/api_client.dart';
import '../net/api_exception.dart';

enum ServiceState { unknown, ok, degraded, down }

/// Cambio observado en este puesto; no sustituye la auditoría del servidor.
class ConnectionEvent {
  const ConnectionEvent({required this.at, required this.server, required this.database,
    required this.tiles, required this.search, required this.reason});
  final DateTime at;
  final ServiceState server;
  final ServiceState database;
  final ServiceState tiles;
  final ServiceState search;
  /// Solo categorías fijas o códigos HTTP, nunca mensajes o contenido recibidos.
  final String? reason;
}

/// Sondea `/health` periódicamente. Alimenta el indicador de conexión y
/// los mensajes de «servidor desconectado».
class ConnectionMonitor extends ChangeNotifier {
  ConnectionMonitor(this._api, {Duration interval = const Duration(seconds: 1)})
    : _interval = interval; // ignore: prefer_initializing_formals

  final ApiClient _api;
  final Duration _interval;
  Timer? _timer;
  bool _disposed = false;
  bool _checking = false;

  ServiceState server = ServiceState.unknown;
  ServiceState database = ServiceState.unknown;
  ServiceState tiles = ServiceState.unknown;
  ServiceState search = ServiceState.unknown;
  String? serverVersion;
  String? mapDataVersion;
  String? mapSourceTimestamp;
  bool mapIsSynthetic = false;
  DateTime? lastCheck;
  String? lastError;
  String? _eventReason;
  final List<ConnectionEvent> _events = [];
  /// Solo memoria, máximo 100 cambios; se pierde al cerrar la aplicación.
  List<ConnectionEvent> get events => List.unmodifiable(_events);

  bool get isOnline => server == ServiceState.ok || server == ServiceState.degraded;

  void start() {
    if (_disposed) return;
    _timer?.cancel();
    unawaited(check());
    _timer = Timer.periodic(_interval, (_) => unawaited(check()));
  }

  ServiceState _parse(Object? v) => switch (v) {
    'ok' => ServiceState.ok,
    'down' => ServiceState.down,
    _ => ServiceState.unknown,
  };

  Future<void> check() async {
    // La consulta puede tardar más que el intervalo: no permitir que una
    // respuesta antigua sobrescriba una más reciente.
    if (_disposed || _checking) return;
    _checking = true;
    try {
      // No mantener indefinidamente el último estado si la API deja de responder.
      final h = await _api.getJsonWithTimeout('/health', const Duration(seconds: 4));
      if (_disposed) return;
      if (!const ['ok', 'degraded', 'down'].contains(h['status'])) {
        throw const FormatException('Estado de salud no válido');
      }
      server = h['status'] == 'ok' ? ServiceState.ok : ServiceState.degraded;
      final s = (h['services'] as Map<String, dynamic>?) ?? const {};
      database = _parse(s['database']);
      tiles = _parse(s['tiles']);
      search = _parse(s['search']);
      serverVersion = h['version'] as String?;
      final m = h['mapData'] as Map<String, dynamic>?;
      mapDataVersion = m?['version'] as String?;
      mapSourceTimestamp = m?['sourceTimestamp'] as String?;
      mapIsSynthetic = m?['isSynthetic'] == true;
      lastError = null;
      _eventReason = null;
    } on ApiException catch (e) {
      if (_disposed) return;
      // Un fallo de transporte no prueba qué servicio falló; 503 demuestra
      // una respuesta de error, no que cada componente esté desconectado.
      server = e.isOffline ? ServiceState.down
          : e.statusCode == 503 ? ServiceState.degraded : ServiceState.unknown;
      database = ServiceState.unknown;
      search = ServiceState.unknown;
      tiles = ServiceState.unknown;
      serverVersion = null;
      mapDataVersion = null;
      mapSourceTimestamp = null;
      mapIsSynthetic = false;
      lastError = e.isOffline && e.details == 'Tiempo de espera agotado'
          ? 'Tiempo de espera agotado al comprobar el servidor'
          : e.message;
      _eventReason = e.isOffline
          ? (e.details == 'Tiempo de espera agotado' ? 'Tiempo de espera agotado' : 'Error de conexión')
          : 'HTTP ${e.statusCode}';
    } catch (_) {
      if (_disposed) return;
      server = ServiceState.unknown;
      database = ServiceState.unknown;
      search = ServiceState.unknown;
      tiles = ServiceState.unknown;
      serverVersion = null;
      mapDataVersion = null;
      mapSourceTimestamp = null;
      mapIsSynthetic = false;
      lastError = 'Respuesta de estado no válida';
      _eventReason = 'Respuesta de estado no válida';
    } finally {
      _checking = false;
      if (!_disposed) {
        final now = DateTime.now();
        lastCheck = now;
        final previous = _events.isEmpty ? null : _events.first;
        if (previous == null || previous.server != server || previous.database != database ||
            previous.tiles != tiles || previous.search != search || previous.reason != _eventReason) {
          _events.insert(0, ConnectionEvent(at: now, server: server, database: database,
              tiles: tiles, search: search, reason: _eventReason));
          if (_events.length > 100) _events.removeLast();
        }
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
