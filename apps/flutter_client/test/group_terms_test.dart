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
  test('personalización no cambia nombres explícitos ni códigos', () {
    const terms = GroupTerms(singular: 'Equipo', plural: 'Equipos');
    expect(terms.name('A', 'Grupo A'), 'Equipo A');
    expect(terms.name('A', 'Personalizado'), 'Personalizado');
    expect(terms.name('EXTRA', 'Grupo artístico'), 'Grupo artístico');
    expect(GroupTerms.fromJson(null).plural, 'Grupos');
  });

  testWidgets('administrador puede cambiar etiquetas y actualizar sesión sin modificar A', (tester) async {
    final fake = FakeApi();
    fake.on('GET /groups', {'items': [{'code': 'A', 'name': 'Grupo A', 'activeMembers': 1}]});
    fake.routes['PUT /admin/settings/ui.group_terms'] = (req) {
      expect(jsonDecode(req.body)['value'], {'singular': 'Equipo', 'plural': 'Equipos'});
      return http.Response('{}', 200);
    };
    fake.on('GET /auth/me', {
      ...meJson(permissions: ['persons.read', 'groups.manage', 'settings.manage'], role: 'superadmin'),
      'groupTerms': {'singular': 'Equipo', 'plural': 'Equipos'},
    });
    final api = fake.client();
    final auth = AuthController(api, clientKind: 'windows')
      ..status = AuthStatus.signedIn
      ..user = const UserProfile(id: 'u', username: 'admin', displayName: 'Admin', role: 'superadmin',
        permissions: {'persons.read', 'groups.manage', 'settings.manage'}, groups: [], mustChangePassword: false);
    await tester.pumpWidget(ChangeNotifierProvider<AuthController>.value(value: auth,
      child: MaterialApp(home: Scaffold(body: GroupsSection(repo: AdminRepository(api))))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('group-terms-configure')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('group-term-single')), 'Equipo');
    await tester.enterText(find.byKey(const Key('group-term-plural')), 'Equipos');
    await tester.tap(find.byKey(const Key('group-terms-save')));
    await tester.pumpAndSettle();
    expect(find.text('Equipo A'), findsOneWidget);
    expect(find.text('Equipos'), findsOneWidget);
    expect(find.textContaining('Código: A'), findsOneWidget);
    expect(fake.calls, contains('PUT /admin/settings/ui.group_terms'));
  });
}
