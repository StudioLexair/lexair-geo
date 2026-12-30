import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../net/api_client.dart';
import '../net/api_exception.dart';
import 'connection_event_store.dart';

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

  Map<String, Object?> toJson() => {'at': at.toUtc().toIso8601String(),
    'server': server.name, 'database': database.name, 'tiles': tiles.name,
    'search': search.name, 'reason': reason};

  static ConnectionEvent fromJson(Object? value) {
    if (value is! Map<String, dynamic>) throw const FormatException('Evento no válido');
    ServiceState state(String key) => ServiceState.values.firstWhere(
      (v) => v.name == value[key], orElse: () => throw const FormatException('Estado no válido'));
    final rawTime = value['at'];
    final at = rawTime is String ? DateTime.tryParse(rawTime) : null;
    final reason = value['reason'];
    if (at == null || !(reason == null || reason == 'Error de conexión' ||
        reason == 'Tiempo de espera agotado' || reason == 'Respuesta de estado no válida' ||
        (reason is String && RegExp(r'^HTTP [1-5][0-9]{2}$').hasMatch(reason)))) {
      throw const FormatException('Evento no válido');
    }
    return ConnectionEvent(at: at, server: state('server'), database: state('database'),
      tiles: state('tiles'), search: state('search'), reason: reason as String?);
  }
}

/// Sondea `/health` periódicamente. Alimenta el indicador de conexión y
/// los mensajes de «servidor desconectado».
class ConnectionMonitor extends ChangeNotifier {
  ConnectionMonitor(this._api, {Duration interval = const Duration(seconds: 1),
      ConnectionEventStore? eventStore})
    : _interval = interval, _eventStore = eventStore; // ignore: prefer_initializing_formals

  final ApiClient _api;
  final Duration _interval;
  final ConnectionEventStore? _eventStore;
  static const maxEvents = 1000;
  Timer? _timer;
  bool _starting = false;
  bool _eventStoreWritable = true;
  bool _checkedThisRun = false;
  String? _pendingSnapshot;
  bool _saving = false;
  Timer? _retryTimer;
  String? storageWarning;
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
  /// Máximo 1000 cambios por puesto; no es la auditoría del servidor.
  List<ConnectionEvent> get events => List.unmodifiable(_events);
  bool get hasEventStore => _eventStore != null;

  bool get isOnline => server == ServiceState.ok || server == ServiceState.degraded;

  void start() {
    if (_disposed || _starting || _timer != null) return;
    if (_eventStore == null) {
      _startChecks();
    } else {
      _starting = true;
      unawaited(_loadEventsAndStart());
    }
  }

  Future<void> _loadEventsAndStart() async {
    try {
      final text = await _eventStore!.read().timeout(const Duration(seconds: 3));
      if (text != null) {
        if (text.length > 1024 * 1024) throw const FormatException('Registro demasiado grande');
        final decoded = jsonDecode(text);
        if (decoded is! List || decoded.length > maxEvents) throw const FormatException('Registro no válido');
        final loaded = decoded.map(ConnectionEvent.fromJson).toList();
        if (_disposed) return;
        _events.addAll(loaded);
      }
    } catch (_) {
      // No sobrescribir un registro que no se pudo leer o es inválido.
      _eventStoreWritable = false;
      storageWarning = 'No se pudo leer el registro local; los cambios nuevos solo se conservan en memoria.';
    } finally {
      _starting = false;
      if (!_disposed) {
        notifyListeners();
        _startChecks();
      }
    }
  }

  void _startChecks() {
    unawaited(check());
    _timer = Timer.periodic(_interval, (_) => unawaited(check()));
  }

  void _saveEvents() {
    if (_eventStore == null || !_eventStoreWritable) return;
    // Una única instantánea pendiente evita una cola ilimitada si el
    // almacenamiento se bloquea; siempre contiene los cambios más recientes.
    _pendingSnapshot = jsonEncode(_events.map((e) => e.toJson()).toList());
    if (!_saving) unawaited(_flushEvents());
  }

  Future<void> _flushEvents() async {
    final store = _eventStore!;
    _saving = true;
    try {
      while (_pendingSnapshot != null) {
        final snapshot = _pendingSnapshot!;
        _pendingSnapshot = null;
        final warningTimer = Timer(const Duration(seconds: 3), () {
          if (!_disposed) {
            storageWarning = 'El guardado local está tardando; los últimos cambios podrían perderse.';
            notifyListeners();
          }
        });
        try {
          await store.write(snapshot);
          _retryTimer?.cancel();
          _retryTimer = null;
          if (!_disposed && storageWarning != null) {
            storageWarning = null;
            notifyListeners();
          }
        } catch (_) {
          // No reemplazar una instantánea más reciente por la fallida.
          _pendingSnapshot ??= snapshot;
          if (!_disposed) {
            storageWarning = 'No se pudo guardar el registro local; los últimos cambios pueden perderse.';
            notifyListeners();
            _retryTimer?.cancel();
            _retryTimer = Timer(const Duration(seconds: 5), () {
              if (!_disposed && !_saving && _pendingSnapshot != null) unawaited(_flushEvents());
            });
          }
          break;
        } finally {
          warningTimer.cancel();
        }
      }
    } finally {
      _saving = false;
    }
  }

  ServiceState _parse(Object? v) => switch (v) {
    'ok' => ServiceState.ok,
    'down' => ServiceState.down,
    _ => ServiceState.unknown,
  };

  Future<void> check() async {
    // La consulta puede tardar más que el intervalo: no permitir que una
    // respuesta antigua sobrescriba una más reciente.
    if (_disposed || _checking || _starting) return;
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
        if (!_checkedThisRun || previous == null || previous.server != server || previous.database != database ||
            previous.tiles != tiles || previous.search != search || previous.reason != _eventReason) {
          _events.insert(0, ConnectionEvent(at: now, server: server, database: database,
              tiles: tiles, search: search, reason: _eventReason));
          if (_events.length > maxEvents) _events.removeLast();
          _saveEvents();
        }
        _checkedThisRun = true;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }
}
