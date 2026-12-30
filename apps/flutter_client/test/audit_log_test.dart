import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:lexair_geo/core/state/connection_monitor.dart';
import 'package:lexair_geo/features/admin/admin_repository.dart';
import 'package:lexair_geo/features/admin/sections/audit_section.dart';
import 'package:provider/provider.dart';

import 'fakes.dart';

void main() {
  testWidgets('auditoría se actualiza, muestra detalle y pausa cuando está oculta', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeApi();
    var stage = 0;
    fake.on('GET /health', {'status': 'ok', 'services': {'database': 'ok', 'tiles': 'ok', 'search': 'ok'}});
    fake.routes['GET /audit'] = (_) => stage == 2
      ? http.Response(jsonEncode({'message': 'Sin permiso'}), 403)
      : http.Response(jsonEncode({
      'total': 1,
      'items': [{'id': stage + 1, 'action': stage == 0 ? 'person.create' : 'person.update',
        'actor': 'ficticio', 'occurredAt': '2026-01-01T12:34:56Z', 'entityType': 'person',
        'entityId': 'id-ficticio', 'success': true, 'details': {'campos': ['nombre']}}],
    }), 200, headers: {'content-type': 'application/json'});
    final monitor = ConnectionMonitor(fake.client());
    await monitor.check();
    final repo = AdminRepository(fake.client());
    Widget view(bool visible) => ChangeNotifierProvider<ConnectionMonitor>.value(value: monitor,
      child: MaterialApp(home: Scaffold(body: TickerMode(enabled: visible, child: AuditSection(repo: repo)))));
    await tester.pumpWidget(view(true));
    await tester.pumpAndSettle();
    expect(find.textContaining('person.create'), findsOneWidget);
    await tester.tap(find.textContaining('person.create'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Detalles:'), findsOneWidget);
    await tester.tap(find.byKey(const Key('connection-events')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Servidor: disponible'), findsOneWidget);
    final before = fake.calls.where((x) => x == 'GET /audit').length;
    stage = 1;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('person.update'), findsOneWidget);
    expect(fake.calls.where((x) => x == 'GET /audit').length, before + 1);
    stage = 2;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('person.update'), findsNothing);
    expect(find.text('Sin permiso'), findsOneWidget);
    await tester.pumpWidget(view(false));
    final paused = fake.calls.where((x) => x == 'GET /audit').length;
    await tester.pump(const Duration(seconds: 5));
    expect(fake.calls.where((x) => x == 'GET /audit').length, paused);
    await tester.pumpWidget(const SizedBox());
    monitor.dispose();
  });

  testWidgets('un filtro nuevo descarta la lectura anterior en vuelo', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeApi();
    final monitor = ConnectionMonitor(fake.client());
    final repo = _HeldAuditRepo(fake.client());
    await tester.pumpWidget(ChangeNotifierProvider<ConnectionMonitor>.value(value: monitor,
      child: MaterialApp(home: Scaffold(body: AuditSection(repo: repo)))));
    await tester.pump();
    expect(repo.requests, hasLength(1));
    await tester.enterText(find.widgetWithText(TextField, 'Acción (prefijo)'), 'person.update');
    await tester.tap(find.byTooltip('Filtrar'));
    await tester.pump();
    expect(repo.requests, hasLength(1));
    repo.responses[0].complete({'items': [{'id': 1, 'action': 'person.create'}], 'total': 1});
    await tester.pump();
    await tester.pump();
    expect(repo.requests, hasLength(2));
    expect(repo.requests[1]['action'], 'person.update');
    expect(find.textContaining('person.create'), findsNothing);
    repo.responses[1].complete({'items': [{'id': 2, 'action': 'person.update'}], 'total': 1});
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('person.update  ·'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    monitor.dispose();
  });

}


class _HeldAuditRepo extends AdminRepository {
  _HeldAuditRepo(super.api);
  final List<Map<String, Object?>> requests = [];
  final List<Completer<Json>> responses = [];

  @override
  Future<Json> audit(Map<String, Object?> q) {
    requests.add(Map.of(q));
    final c = Completer<Json>();
    responses.add(c);
    return c.future;
  }
}
