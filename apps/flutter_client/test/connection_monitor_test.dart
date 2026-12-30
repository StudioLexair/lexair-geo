import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lexair_geo/core/net/api_client.dart';
import 'package:lexair_geo/core/state/connection_monitor.dart';
import 'package:lexair_geo/core/state/connection_event_store.dart';
import 'package:lexair_geo/features/shell/connection_badge.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  test('distingue respuesta sana, error 503, transporte y respuesta inválida', () async {
    final fake = FakeApi();
    fake.on('GET /health', {'status': 'ok', 'services': {'database': 'ok', 'tiles': 'ok', 'search': 'ok'}});
    final monitor = ConnectionMonitor(fake.client());
    await monitor.check();
    expect(monitor.server, ServiceState.ok);
    expect(monitor.database, ServiceState.ok);
    fake.on('GET /health', {'message': 'Servicio no disponible'}, status: 503);
    await monitor.check();
    expect(monitor.server, ServiceState.degraded);
    expect(monitor.database, ServiceState.unknown);
    expect(monitor.tiles, ServiceState.unknown);
    fake.routes['GET /health'] = (_) => throw http.ClientException('sin conexión ficticia');
    await monitor.check();
    expect(monitor.server, ServiceState.down);
    expect(monitor.database, ServiceState.unknown);
    fake.on('GET /health', {'message': 'Ruta ausente'}, status: 404);
    await monitor.check();
    expect(monitor.server, ServiceState.unknown);
    fake.on('GET /health', {'status': 'desconocido'});
    await monitor.check();
    expect(monitor.server, ServiceState.unknown);
    expect(monitor.lastError, 'Respuesta de estado no válida');
    monitor.dispose();
  });

  test('registra cambios de conexión sin duplicar ni almacenar mensajes sensibles', () async {
    final fake = FakeApi();
    fake.on('GET /health', {'status': 'ok', 'services': {'database': 'ok', 'tiles': 'ok', 'search': 'ok'}});
    final monitor = ConnectionMonitor(fake.client());
    await monitor.check();
    await monitor.check();
    expect(monitor.events, hasLength(1));
    fake.routes['GET /health'] = (_) => throw http.ClientException('dato-sensible-ficticio');
    await monitor.check();
    expect(monitor.events, hasLength(2));
    expect(monitor.events.first.server, ServiceState.down);
    expect(monitor.events.first.reason, 'Error de conexión');
    expect(monitor.events.first.reason, isNot(contains('dato-sensible-ficticio')));
    fake.on('GET /health', {'status': 'degraded', 'services': {'database': 'ok', 'tiles': 'down'}});
    await monitor.check();
    expect(monitor.events, hasLength(3));
    expect(monitor.events.first.tiles, ServiceState.down);
    expect(() => monitor.events.clear(), throwsUnsupportedError);
    for (var i = 0; i < 1005; i++) {
      fake.on('GET /health', {'status': i.isEven ? 'ok' : 'degraded', 'services': {}});
      await monitor.check();
    }
    expect(monitor.events, hasLength(1000));
    monitor.dispose();
  });

  test('no superpone comprobaciones y no notifica después de cerrar', () async {
    final pending = Completer<http.Response>();
    var calls = 0;
    final api = ApiClient(baseUrl: 'https://geo.test/api/v1', client: MockClient((_) {
      calls++;
      return pending.future;
    }));
    final monitor = ConnectionMonitor(api);
    var notifications = 0;
    monitor.addListener(() => notifications++);
    final first = monitor.check();
    await Future<void>.delayed(Duration.zero);
    await monitor.check();
    expect(calls, 1);
    monitor.dispose();
    pending.complete(http.Response(jsonEncode({'status': 'ok'}), 200));
    await first;
    expect(notifications, 0);
  });

  testWidgets('una comprobación que no responde deja de mostrar conexión', (tester) async {
    var calls = 0;
    final held = Completer<http.Response>();
    final api = ApiClient(baseUrl: 'https://geo.test/api/v1', client: MockClient((_) {
      calls++;
      return held.future;
    }));
    final monitor = ConnectionMonitor(api);
    monitor.start();
    await tester.pump();
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 3));
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(monitor.server, ServiceState.down);
    expect(monitor.lastError, contains('espera'));
    monitor.dispose();
    held.complete(http.Response('{}', 200));
    await tester.pump();
  });

  testWidgets('el indicador se actualiza periódicamente y muestra degradación', (tester) async {
    var status = 'ok';
    final fake = FakeApi();
    fake.routes['GET /health'] = (_) => status == 'error'
      ? http.Response('{}', 404)
      : http.Response(jsonEncode({
          'status': status, 'services': {'database': 'ok', 'tiles': status == 'ok' ? 'ok' : 'down', 'search': 'ok'},
        }), 200, headers: {'content-type': 'application/json'});
    final monitor = ConnectionMonitor(fake.client());
    await tester.pumpWidget(ChangeNotifierProvider<ConnectionMonitor>.value(value: monitor,
      child: const MaterialApp(home: Scaffold(body: ConnectionBadge()))));
    expect(find.text('Comprobando'), findsOneWidget);
    monitor.start();
    await tester.pump();
    await tester.pump();
    expect(find.text('En línea'), findsOneWidget);
    status = 'degraded';
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Degradado'), findsOneWidget);
    status = 'error';
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Sin verificar'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    monitor.dispose();
  });

  testWidgets('conserva cambios locales entre reinicios y no guarda mensajes de red', (tester) async {
    final store = _MemoryEventStore();
    final fake = FakeApi();
    fake.on('GET /health', {'status': 'ok', 'services': {'database': 'ok', 'tiles': 'ok', 'search': 'ok'}});
    final first = ConnectionMonitor(fake.client(), eventStore: store);
    first.start();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(first.events, hasLength(1));
    fake.routes['GET /health'] = (_) => throw http.ClientException('privado-ficticio');
    await first.check();
    await tester.pump();
    await tester.pump();
    expect(store.value, isNot(contains('privado-ficticio')));
    expect(first.events, hasLength(2));
    first.dispose();
    fake.on('GET /health', {'status': 'ok', 'services': {'database': 'ok', 'tiles': 'ok', 'search': 'ok'}});
    final next = ConnectionMonitor(fake.client(), eventStore: store);
    next.start();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(next.events, hasLength(3));
    expect(next.events[1].server, ServiceState.down);
    expect(next.storageWarning, isNull);
    next.dispose();
  });

  testWidgets('un registro local inválido no se sobrescribe y sigue comprobando conexión', (tester) async {
    final store = _MemoryEventStore()..value = 'registro inválido';
    final fake = FakeApi()..on('GET /health', {'status': 'ok'});
    final monitor = ConnectionMonitor(fake.client(), eventStore: store)..start();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(monitor.server, ServiceState.ok);
    expect(monitor.storageWarning, contains('No se pudo leer'));
    expect(store.value, 'registro inválido');
    expect(store.writes, 0);
    monitor.dispose();
  });

  testWidgets('avisa del error de guardado y reintenta sin perder el cambio', (tester) async {
    final store = _MemoryEventStore()..failWrites = true;
    final fake = FakeApi()..on('GET /health', {'status': 'ok'});
    final monitor = ConnectionMonitor(fake.client(), eventStore: store)..start();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(monitor.storageWarning, contains('No se pudo guardar'));
    store.failWrites = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump();
    expect(monitor.storageWarning, isNull);
    expect(store.value, contains('server'));
    monitor.dispose();
  });


  test('el adaptador de preferencias conserva solo el texto proporcionado', () async {
    SharedPreferences.setMockInitialValues({});
    final first = PreferencesConnectionEventStore();
    await first.write('[{"server":"ok"}]');
    expect(await PreferencesConnectionEventStore().read(), '[{"server":"ok"}]');
  });

  testWidgets('una escritura lenta no sobrescribe un cambio posterior', (tester) async {
    final store = _SlowFirstEventStore();
    final fake = FakeApi()..on('GET /health', {'status': 'ok'});
    final monitor = ConnectionMonitor(fake.client(), eventStore: store)..start();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(store.attempts, 1);
    fake.routes['GET /health'] = (_) => throw http.ClientException('error ficticio');
    await monitor.check();
    await tester.pump();
    expect(store.attempts, 1, reason: 'no se solapan escrituras locales');
    store.first.complete();
    await tester.pump();
    await tester.pump();
    expect(store.attempts, 2);
    final saved = (jsonDecode(store.value!) as List<dynamic>).cast<Map<String, dynamic>>();
    expect(saved, hasLength(2));
    expect(saved[0]['server'], 'down');
    expect(saved[1]['server'], 'ok');
    monitor.dispose();
  });

}


class _MemoryEventStore implements ConnectionEventStore {
  String? value;
  bool failWrites = false;
  int writes = 0;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String data) async {
    writes++;
    if (failWrites) throw StateError('fallo ficticio');
    value = data;
  }
}


class _SlowFirstEventStore implements ConnectionEventStore {
  final first = Completer<void>();
  int attempts = 0;
  String? value;
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String data) async {
    attempts++;
    if (attempts == 1) await first.future;
    value = data;
  }
}
