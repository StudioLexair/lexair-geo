import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:lexair_geo/features/admin/admin_repository.dart';
import 'package:lexair_geo/features/admin/sections/overview_sections.dart';
import 'package:lexair_geo/features/auth/auth_controller.dart';
import 'package:lexair_geo/features/auth/user_profile.dart';
import 'package:provider/provider.dart';

import 'fakes.dart';

void main() {
  testWidgets('administrador crea y cambia nombre de A sin alterar su código', (tester) async {
    final fake = FakeApi();
    var name = 'Grupo A';
    var extra = false;
    fake.routes['GET /groups'] = (_) => http.Response(jsonEncode({'items': [
      {'code': 'A', 'name': name, 'activeMembers': 1},
      if (extra) {'code': 'PROFESORES', 'name': 'Profesores', 'activeMembers': 0},
    ]}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    fake.routes['POST /groups'] = (req) {
      expect(jsonDecode(req.body)['name'], 'Profesores');
      extra = true;
      return http.Response('{}', 201);
    };
    fake.routes['PATCH /groups/A'] = (req) {
      name = jsonDecode(req.body)['name'] as String;
      return http.Response('{}', 200);
    };
    final api = fake.client();
    final auth = AuthController(api, clientKind: 'windows')
      ..user = const UserProfile(id: 'u', username: 'admin', displayName: 'Admin', role: 'superadmin',
        permissions: {'persons.read', 'groups.manage'}, groups: [], mustChangePassword: false);
    await tester.pumpWidget(MultiProvider(providers: [
      ChangeNotifierProvider<AuthController>.value(value: auth),
    ], child: MaterialApp(home: Scaffold(body: GroupsSection(repo: AdminRepository(api))))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('group-create')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('group-name')), 'Profesores');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Profesores'), findsOneWidget);
    await tester.tap(find.byKey(const Key('group-edit-A')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('group-name')), 'Directorio');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Directorio'), findsOneWidget);
    expect(find.textContaining('Código: A'), findsOneWidget);
  });
}
