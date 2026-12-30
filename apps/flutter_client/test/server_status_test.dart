import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_test/flutter_test.dart';
import 'package:lexair_geo/features/admin/admin_repository.dart';
import 'package:lexair_geo/features/admin/sections/overview_sections.dart';

import 'fakes.dart';

void main() {
  testWidgets('estado muestra métricas y proporciones reales', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeApi();
    fake.on('GET /admin/status', {
      'api': {'uptimeS': 120, 'memory': {'rssMb': 100, 'heapUsedMb': 40},
        'pool': {'total': 5, 'idle': 3, 'waiting': 1}},
      'database': {'ok': true, 'latencyMs': 7, 'size_bytes': '10485760',
        'connections': 4, 'max_connections': '100'},
      'tiles': {'ok': false, 'detail': 'no disponible'},
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ServerStatusSection(repo: AdminRepository(fake.client())))));
    await tester.pumpAndSettle();
    expect(find.text('10.0 MiB'), findsOneWidget);
    expect(find.text('7 ms'), findsOneWidget);
    expect(find.text('No disponible'), findsOneWidget);
    expect(find.text('2 ocupadas de 5 · 3 libres'), findsOneWidget);
    final bars = tester.widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).toList();
    expect(bars.length, 2);
    expect(bars[0].value, closeTo(0.4, 0.001));
    expect(bars[1].value, closeTo(0.04, 0.001));
    expect(find.textContaining('otras bases también usan el límite'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('estado no inventa proporciones si faltan datos', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeApi();
    fake.on('GET /admin/status', {'api': {}, 'database': {'ok': false}, 'tiles': {}});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ServerStatusSection(repo: AdminRepository(fake.client())))));
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Sin datos suficientes para calcular la proporción'), findsNWidgets(2));
    expect(find.text('No disponible'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('actualiza, señala desconexión con datos antiguos y se recupera', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeApi();
    var stage = 0;
    fake.routes['GET /admin/status'] = (_) {
      if (stage == 1) throw http.ClientException('sin conexión ficticia');
      return http.Response(jsonEncode({
        'api': {'uptimeS': stage == 0 ? 120 : 140},
        'database': {'ok': true, 'latencyMs': stage == 0 ? 7 : 9},
        'tiles': {'ok': stage != 2},
      }), 200, headers: {'content-type': 'application/json'});
    };
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ServerStatusSection(repo: AdminRepository(fake.client())))));
    await tester.pumpAndSettle();
    expect(find.textContaining('servicios consultados están disponibles'), findsOneWidget);
    expect(find.text('7 ms'), findsOneWidget);
    expect(fake.calls.length, 1);
    stage = 1;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.textContaining('No se pudo contactar con la API'), findsOneWidget);
    expect(find.textContaining('Datos anteriores, no actuales'), findsOneWidget);
    expect(find.text('7 ms'), findsOneWidget, reason: 'los datos anteriores se identifican explícitamente');
    stage = 2;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.textContaining('hay servicios no disponibles'), findsOneWidget);
    expect(find.textContaining('Datos anteriores, no actuales'), findsNothing);
    expect(find.text('9 ms'), findsOneWidget);
    expect(fake.calls.length, 3);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
    expect(fake.calls.length, 3, reason: 'al salir se cancela el temporizador');
  });

  testWidgets('pausa al ocultar y actualiza inmediatamente al volver', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeApi();
    var connections = 2;
    fake.routes['GET /admin/status'] = (_) => http.Response(jsonEncode({
      'api': {}, 'database': {'ok': true, 'connections': connections, 'max_connections': '10'},
      'tiles': {'ok': true},
    }), 200, headers: {'content-type': 'application/json'});
    final repo = AdminRepository(fake.client());
    Widget view(bool visible) => MaterialApp(home: Scaffold(body: TickerMode(
      enabled: visible, child: ServerStatusSection(repo: repo))));
    await tester.pumpWidget(view(false));
    await tester.pump(const Duration(seconds: 3));
    expect(fake.calls, isEmpty);
    await tester.pumpWidget(view(true));
    await tester.pump();
    await tester.pump();
    expect(fake.calls, hasLength(1));
    expect(find.textContaining('2 conexiones de esta base'), findsOneWidget);
    await tester.pumpWidget(view(false));
    connections = 3;
    await tester.pump(const Duration(seconds: 5));
    expect(fake.calls, hasLength(1));
    await tester.pumpWidget(view(true));
    await tester.pump();
    await tester.pump();
    expect(fake.calls, hasLength(2));
    expect(find.textContaining('3 conexiones de esta base'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('al volver espera la consulta en vuelo y pide otra sin solaparse', (tester) async {
    final fake = FakeApi();
    final repo = _HeldStatusRepo(fake.client());
    Widget view(bool visible) => MaterialApp(home: Scaffold(body: TickerMode(
      enabled: visible, child: ServerStatusSection(repo: repo))));
    await tester.pumpWidget(view(true));
    await tester.pump();
    expect(repo.calls, 1);
    await tester.pumpWidget(view(false));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpWidget(view(true));
    await tester.pump(const Duration(milliseconds: 500));
    expect(repo.calls, 1);
    repo.pending.complete({'api': {}, 'database': {'ok': true}, 'tiles': {'ok': true}});
    await tester.pump();
    await tester.pump();
    expect(repo.calls, 2);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('error HTTP no se presenta como falta de conexión', (tester) async {
    final fake = FakeApi()..on('GET /admin/status', {'message': 'Sin permiso'}, status: 403);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ServerStatusSection(repo: AdminRepository(fake.client())))));
    await tester.pumpAndSettle();
    expect(find.textContaining('respondió con un error (HTTP 403)'), findsOneWidget);
    expect(find.text('Sin datos disponibles.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no superpone consultas y descarta respuesta tras salir', (tester) async {
    final fake = FakeApi();
    final repo = _HeldStatusRepo(fake.client());
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ServerStatusSection(repo: repo))));
    await tester.pump();
    expect(repo.calls, 1);
    await tester.pump(const Duration(seconds: 30));
    expect(repo.calls, 1);
    await tester.pumpWidget(const SizedBox());
    repo.pending.complete({'api': {}, 'database': {'ok': true}, 'tiles': {'ok': true}});
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 20));
    expect(repo.calls, 1);
  });
}

class _HeldStatusRepo extends AdminRepository {
  _HeldStatusRepo(super.api);
  final pending = Completer<Json>();
  int calls = 0;

  @override
  Future<Json> status() { calls++; return pending.future; }
}
