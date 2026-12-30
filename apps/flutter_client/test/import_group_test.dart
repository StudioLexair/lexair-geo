import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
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
}
