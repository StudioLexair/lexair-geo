import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lexair_geo/core/net/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lexair_geo/core/theme/app_theme.dart';
import 'package:lexair_geo/core/util/labels.dart';
import 'package:lexair_geo/features/admin/admin_repository.dart';
import 'package:lexair_geo/features/admin/sections/data_exchange_sections.dart';
import 'package:lexair_geo/features/auth/auth_controller.dart';
import 'package:lexair_geo/features/auth/user_profile.dart';
import 'package:provider/provider.dart';

import 'fakes.dart';

void main() {
  test('sin grupos el color es gris neutro', () {
    expect(Labels.groupColor([]), LexairColors.muted);
    expect(Labels.groupColor(['A']), LexairColors.groupA);
    expect(Labels.groupColor(['B']), LexairColors.groupB);
  });

  testWidgets('importación comienza sin selección y permite elegir y limpiar el origen', (tester) async {
    tester.view.physicalSize = const Size(1600, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeApi();
    final api = fake.client();
    final auth = AuthController(api, clientKind: 'windows')
      ..user = const UserProfile(id: 'u', username: 'test', displayName: 'Prueba', role: 'admin',
        permissions: {'imports.run', 'persons.write', 'groups.a.read', 'groups.b.read'},
        groups: [GroupInfo(code: 'A', name: 'Directorio', colorHex: '#1565C0'),
          GroupInfo(code: 'B', name: 'Personas', colorHex: '#C62828'),
          GroupInfo(code: 'EXTRA', name: 'Extra', colorHex: '#123456')], mustChangePassword: false);
    await tester.pumpWidget(ChangeNotifierProvider<AuthController>.value(value: auth,
      child: MaterialApp(home: Scaffold(body: ImportSection(repo: AdminRepository(api))))));
    await tester.pumpAndSettle();
    expect(find.text('Importar datos'), findsOneWidget);
    expect(find.text('Sin selección'), findsOneWidget);
    expect(tester.widget<Icon>(find.byKey(const Key('import-group-color'))).color, LexairColors.muted);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('validate-reclusos-xml'))).onPressed, isNull);
    expect(tester.widget<FilledButton>(find.byKey(const Key('import-reclusos-xml'))).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('validate-import-csv'))).onPressed, isNull);
    expect(tester.widget<FilledButton>(find.byKey(const Key('commit-import-csv'))).onPressed, isNull);
    await tester.tap(find.byKey(const Key('import-group')));
    await tester.pumpAndSettle();
    expect(find.text('Extra'), findsNothing, reason: 'un grupo adicional no sustituye al origen de acceso');
    await tester.tap(find.text('Personas').last);
    await tester.pumpAndSettle();
    expect(tester.widget<Icon>(find.byKey(const Key('import-group-color'))).color, LexairColors.groupB);
    await tester.tap(find.byKey(const Key('import-group')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sin selección').last);
    await tester.pumpAndSettle();
    expect(tester.widget<Icon>(find.byKey(const Key('import-group-color'))).color, LexairColors.muted);
    expect(fake.calls, isEmpty);
  });

  testWidgets('muestra grupos actuales del servidor y selección adicional separada del origen', (tester) async {
    tester.view.physicalSize = const Size(1600, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeApi();
    var name = 'Estudiantes';
    fake.routes['GET /groups'] = (_) => http.Response(jsonEncode({'items': [
      {'code': 'A', 'name': 'Origen actualizado', 'colorHex': '#1565C0'},
      {'code': 'ESTUDIANTES', 'name': name, 'colorHex': '#123456'},
    ]}), 200, headers: {'content-type': 'application/json'});
    final api = fake.client();
    final auth = AuthController(api, clientKind: 'windows')
      ..user = const UserProfile(id: 'u', username: 'test', displayName: 'Prueba', role: 'admin',
        permissions: {'persons.read', 'imports.run', 'persons.write', 'groups.manage', 'groups.a.read', 'groups.b.read'},
        groups: [GroupInfo(code: 'A', name: 'Nombre anterior', colorHex: '#1565C0')], mustChangePassword: false);
    await tester.pumpWidget(ChangeNotifierProvider<AuthController>.value(value: auth,
      child: MaterialApp(home: Scaffold(body: ImportSection(repo: AdminRepository(api))))));
    await tester.pumpAndSettle();
    expect(fake.calls, contains('GET /groups'));
    expect(tester.widget<Icon>(find.byKey(const Key('import-classification-color'))).color, LexairColors.muted);
    await tester.tap(find.byKey(const Key('import-classification')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Estudiantes').last);
    await tester.pumpAndSettle();
    expect(tester.widget<Icon>(find.byKey(const Key('import-classification-color'))).color, const Color(0xFF123456));
    expect(tester.widget<Icon>(find.byKey(const Key('import-group-color'))).color, LexairColors.muted,
      reason: 'un grupo adicional no selecciona un origen oculto');
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('validate-reclusos-xml'))).onPressed, isNull);
    await tester.tap(find.byKey(const Key('import-group')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Origen actualizado').last);
    await tester.pumpAndSettle();
    name = 'Estudiantes renombrados';
    await tester.tap(find.byKey(const Key('import-refresh-groups')));
    await tester.pumpAndSettle();
    expect(find.text('Estudiantes renombrados'), findsOneWidget);
    expect(tester.widget<DropdownButton<String>>(find.byKey(const Key('import-classification'))).value, 'ESTUDIANTES');
  });

  testWidgets('CSV exige origen, invalida revisión al cambiar grupo y envía la selección confirmada', (tester) async {
    tester.view.physicalSize = const Size(1600, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeApi();
    final requests = <Map<String, String>>[];
    var serverSupportsClassification = false;
    fake.routes['POST /imports/persons'] = (request) {
      requests.add(request.url.queryParameters);
      expect(request.body, contains('Ficticia'));
      return http.Response(jsonEncode({'dryRun': request.url.queryParameters['dryRun'] == 'true',
        'status': 'completed', 'totalRows': 1, 'okRows': 1, 'errorRows': 0, 'errors': [],
        'classification': serverSupportsClassification ? request.url.queryParameters['classification'] : null}), 200,
        headers: {'content-type': 'application/json'});
    };
    final api = fake.client();
    final auth = AuthController(api, clientKind: 'windows')
      ..user = const UserProfile(id: 'u', username: 'test', displayName: 'Prueba', role: 'admin',
        permissions: {'imports.run', 'persons.write', 'groups.manage', 'groups.a.read', 'groups.b.read'},
        groups: [GroupInfo(code: 'A', name: 'Origen A', colorHex: '#1565C0'),
          GroupInfo(code: 'EXTRA', name: 'Estudiantes', colorHex: '#123456')], mustChangePassword: false);
    await tester.pumpWidget(ChangeNotifierProvider<AuthController>.value(value: auth,
      child: MaterialApp(home: Scaffold(body: ImportSection(repo: AdminRepository(api),
        pickFile: (extensions) async => (name: 'ficticio.csv', readAsBytes: () async =>
          Uint8List.fromList(utf8.encode('code,given_names,family_names,data_source\nFIC-001,Ana,Ficticia,prueba'))))))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-import-csv')));
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('validate-import-csv'))).onPressed, isNull);
    await tester.tap(find.byKey(const Key('import-group')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Origen A').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('import-classification')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Estudiantes').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('validate-import-csv')));
    await tester.pumpAndSettle();
    expect(requests.single['group'], 'A');
    expect(requests.single['classification'], 'EXTRA');
    expect(requests.single['dryRun'], 'true');
    expect(find.textContaining('servidor no confirmó el grupo adicional'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('commit-import-csv'))).onPressed, isNull);
    serverSupportsClassification = true;
    await tester.tap(find.byKey(const Key('validate-import-csv')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const Key('commit-import-csv'))).onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('import-classification')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sin grupo adicional').last);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const Key('commit-import-csv'))).onPressed, isNull);
    await tester.tap(find.byKey(const Key('import-classification')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Estudiantes').last);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const Key('commit-import-csv'))).onPressed, isNull);
    await tester.tap(find.byKey(const Key('validate-import-csv')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('commit-import-csv')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Grupo adicional: Estudiantes (EXTRA)'), findsOneWidget);
    await tester.tap(find.text('Importar').last);
    await tester.pumpAndSettle();
    expect(requests.last['dryRun'], 'false');
    expect(requests.last['group'], 'A');
    expect(requests.last['classification'], 'EXTRA');
    expect(requests, hasLength(4));
  });

  testWidgets('ignora una validación tardía si cambia la clasificación durante la recarga', (tester) async {
    tester.view.physicalSize = const Size(1600, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final groups = Completer<http.Response>();
    final validation = Completer<http.Response>();
    final api = ApiClient(baseUrl: 'https://geo.test/api/v1', client: MockClient((request) {
      if (request.url.path.endsWith('/groups')) return groups.future;
      if (request.url.path.endsWith('/imports/persons')) return validation.future;
      return Future.value(http.Response('{}', 404));
    }));
    final auth = AuthController(api, clientKind: 'windows')
      ..user = const UserProfile(id: 'u', username: 'test', displayName: 'Prueba', role: 'admin',
        permissions: {'persons.read', 'imports.run', 'persons.write', 'groups.manage', 'groups.a.read', 'groups.b.read'},
        groups: [GroupInfo(code: 'A', name: 'Origen A', colorHex: '#1565C0'),
          GroupInfo(code: 'EXTRA', name: 'Estudiantes', colorHex: '#123456')], mustChangePassword: false);
    await tester.pumpWidget(ChangeNotifierProvider<AuthController>.value(value: auth,
      child: MaterialApp(home: Scaffold(body: ImportSection(repo: AdminRepository(api),
        pickFile: (extensions) async => (name: 'ficticio.csv', readAsBytes: () async =>
          Uint8List.fromList(utf8.encode('code,given_names,family_names,data_source\nFIC-001,Ana,Ficticia,prueba'))))))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-import-csv')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('import-group')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Origen A').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('import-classification')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Estudiantes').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('validate-import-csv')));
    await tester.pump();
    groups.complete(http.Response(jsonEncode({'items': [
      {'code': 'A', 'name': 'Origen A', 'colorHex': '#1565C0'},
    ]}), 200, headers: {'content-type': 'application/json'}));
    await tester.pump();
    validation.complete(http.Response(jsonEncode({'dryRun': true, 'classification': 'EXTRA',
      'status': 'completed', 'totalRows': 1, 'okRows': 1, 'errorRows': 0, 'errors': []}), 200,
      headers: {'content-type': 'application/json'}));
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButton<String>>(find.byKey(const Key('import-classification'))).value, '');
    expect(tester.widget<FilledButton>(find.byKey(const Key('commit-import-csv'))).onPressed, isNull,
      reason: 'una validación del grupo anterior no autoriza importar sin él');
  });
}
