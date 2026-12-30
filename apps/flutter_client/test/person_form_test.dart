import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:lexair_geo/core/app_services.dart';
import 'package:lexair_geo/core/config/app_config.dart';
import 'package:lexair_geo/core/config/config_store.dart';
import 'package:lexair_geo/features/auth/auth_controller.dart';
import 'package:lexair_geo/features/auth/user_profile.dart';
import 'package:lexair_geo/features/geocoding/geocoding_repository.dart';
import 'package:lexair_geo/features/map/map_repository.dart';
import 'package:lexair_geo/features/map/workspace_controller.dart';
import 'package:lexair_geo/features/personnel/personnel_repository.dart';
import 'package:lexair_geo/features/passes/passes_repository.dart';
import 'package:lexair_geo/features/persons/person_search_panel.dart';
import 'package:lexair_geo/features/persons/persons_repository.dart';
import 'package:lexair_geo/features/zones/zones_repository.dart';
import 'package:provider/provider.dart';

import 'fakes.dart';

void main() {
  testWidgets('buscar vuelve a consultar, «Nueva persona» abre el modal y '
      'crear el grupo «Estudiantes» lo asigna al guardar', (tester) async {
    final fake = FakeApi();
    fake.on('GET /persons', {'items': [], 'total': 0, 'page': 1, 'pageSize': 50});
    var hasSuggestion = true;
    fake.routes['POST /persons/duplicate-suggestions'] = (req) {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['givenNames'], 'Ana');
      expect(body['familyNames'], 'Prueba');
      return http.Response(jsonEncode({'items': hasSuggestion ? [
        {'id': 'p-existente', 'code': 'EX-001', 'givenNames': 'Ana',
          'familyNames': 'Prueba', 'isActive': true},
      ] : []}), 200, headers: {'content-type': 'application/json'});
    };
    fake.on('GET /groups', {
      'items': [
        {'code': 'A', 'name': 'Directorio actualizado', 'colorHex': '#1565C0', 'activeMembers': 3},
        {'code': 'B', 'name': 'Grupo B', 'colorHex': '#C62828', 'activeMembers': 2},
        {'code': 'ESTUDIANTES', 'name': 'Estudiantes', 'colorHex': '#6A1B9A', 'activeMembers': 0},
      ],
    });
    fake.routes['POST /groups'] = (req) {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['name'], 'Estudiantes');
      return http.Response(jsonEncode({
        'id': 3, 'code': 'ESTUDIANTES', 'name': 'Estudiantes',
        'colorHex': '#6A1B9A', 'readPermission': 'groups.b.read', 'created': true,
      }), 201, headers: {'content-type': 'application/json'});
    };
    Map<String, dynamic>? createdBody;
    var failFirst = true;
    fake.routes['POST /persons'] = (req) {
      createdBody = jsonDecode(req.body) as Map<String, dynamic>;
      if (failFirst) { failFirst = false; return http.Response(jsonEncode({'error':'CONFLICT','message':'Código ya existe'}), 409, headers: {'content-type': 'application/json; charset=utf-8'}); }
      return http.Response(jsonEncode({
        'id': 'p-nueva', 'code': createdBody!['code'],
        'givenNames': createdBody!['givenNames'], 'familyNames': createdBody!['familyNames'],
        'groups': createdBody!['groups'], 'isActive': true, 'isSynthetic': true,
        'visibility': 'normal', 'consentStatus': 'pending', 'dataSource': 'pruebas',
        'location': null,
      }), 201, headers: {'content-type': 'application/json'});
    };

    final api = fake.client();
    final services = AppServices(
        config: const AppConfig(serverUrl: 'https://geo.test'), api: api, configStore: ConfigStore());
    final auth = AuthController(api, clientKind: 'windows')
      ..status = AuthStatus.signedIn
      ..user = const UserProfile(
        id: 'u-1', username: 'superadmin', displayName: 'Superadministrador',
        role: 'superadmin', mustChangePassword: false,
        groupTerms: GroupTerms(singular: 'Equipo', plural: 'Equipos'),
        permissions: {'persons.read', 'persons.write', 'groups.manage', 'groups.a.read', 'groups.b.read'},
        groups: [
          GroupInfo(code: 'A', name: 'Grupo A', colorHex: '#1565C0'),
          GroupInfo(code: 'B', name: 'Grupo B', colorHex: '#C62828'),
        ],
      );
    final ws = WorkspaceController(
      maps: MapRepository(api), persons: PersonsRepository(api),
      geocoding: GeocodingRepository(api), zones: ZonesRepository(api),
      personnel: PersonnelRepository(api), passes: PassesRepository(api),
    );

    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<AppServices>.value(value: services),
        ChangeNotifierProvider<AuthController>.value(value: auth),
      ],
      // Como en la aplicación real, el proveedor de sesión está debajo del
      // navegador raíz; el diálogo no puede buscarlo desde su propio contexto.
      child: MaterialApp(home: ChangeNotifierProvider<WorkspaceController>.value(
        value: ws, child: const Scaffold(body: PersonSearchPanel()))),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('person-new')), findsOneWidget,
        reason: '«Nueva persona» debe verse sin buscarla entre desplegables');

    // Escribir busca de nuevo (2ª consulta a GET /persons tras el debounce).
    await tester.enterText(find.byKey(const Key('person-search')), 'ana');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 100));
    expect(fake.calls.where((c) => c == 'GET /persons').length, greaterThanOrEqualTo(2));

    // El botón principal abre el modal de alta.
    await tester.tap(find.byKey(const Key('person-new')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('pf-new-group-name')), findsOneWidget);
    expect(find.text('Equipos:'), findsOneWidget);
    expect(fake.calls, contains('GET /groups'));
    expect(find.text('Directorio actualizado'), findsOneWidget,
        reason: 'usa el nombre del servidor, no el nombre anterior de la sesión');
    expect(find.textContaining('No se pudieron cargar'), findsNothing);
    expect(find.byKey(const Key('pf-group-ESTUDIANTES')), findsOneWidget,
        reason: 'los grupos con nombre ya existentes salen como chips');
    expect(find.text('Estudiantes'), findsWidgets);

    await tester.tap(find.byKey(const Key('pf-save')));
    await tester.pump();
    expect(find.byKey(const Key('pf-error')), findsOneWidget, reason: 'los errores deben verse sin desplazar el diálogo');
    expect(fake.calls.where((c) => c == 'POST /persons'), isEmpty);
    await tester.enterText(find.byKey(const Key('pf-code')), 'VC-NUEVA-1');
    await tester.enterText(find.byKey(const Key('pf-given')), 'Ana');
    await tester.enterText(find.byKey(const Key('pf-family')), 'Prueba');
    await tester.enterText(find.byKey(const Key('pf-new-group-name')), 'Estudiantes');
    await tester.pump();

    await tester.tap(find.byKey(const Key('pf-save')));
    await tester.pumpAndSettle();
    expect(find.text('Posibles coincidencias'), findsOneWidget);
    expect(find.text('Ana Prueba'), findsWidgets);
    expect(fake.calls.where((c) => c == 'POST /groups'), isEmpty);
    expect(fake.calls.where((c) => c == 'POST /persons'), isEmpty);
    await tester.tap(find.byKey(const Key('pf-suggest-cancel')));
    await tester.pumpAndSettle();
    expect(fake.calls.where((c) => c == 'POST /persons'), isEmpty);
    await tester.tap(find.byKey(const Key('pf-save')));
    await tester.pumpAndSettle();
    hasSuggestion = false;
    await tester.tap(find.byKey(const Key('pf-suggest-continue')));
    await tester.pumpAndSettle();

    expect(find.text('Código ya existe'), findsOneWidget);
    expect(fake.calls.where((c) => c == 'POST /groups').length, 1);
    await tester.tap(find.byKey(const Key('pf-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(fake.calls.where((c) => c == 'POST /groups').length, 1, reason: 'un reintento no recrea el grupo');
    expect(fake.calls, contains('POST /groups'));
    expect(fake.calls, contains('POST /persons'));
    expect(createdBody, isNotNull);
    expect((createdBody!['groups'] as List).cast<String>(), containsAll(['B', 'ESTUDIANTES']),
        reason: 'grupo con nombre + grupo de origen, como exige el API');
    expect(find.byKey(const Key('pf-save')), findsNothing, reason: 'el modal se cierra al guardar');
    final priorSearches = fake.calls.where((c) => c == 'GET /persons').length;
    String? returnedQuery;
    fake.routes['GET /persons'] = (req) {
      returnedQuery = req.url.queryParameters['q'];
      return http.Response(jsonEncode({'items': [{
        'id': 'p-nueva', 'code': 'VC-NUEVA-1', 'givenNames': 'Ana', 'familyNames': 'Prueba',
        'groups': ['B'], 'isActive': true, 'isSynthetic': true,
      }], 'total': 1, 'page': 1, 'pageSize': 50}), 200, headers: {'content-type': 'application/json'});
    };
    ws.clearSelection();
    await tester.pumpAndSettle();
    expect(fake.calls.where((c) => c == 'GET /persons').length, priorSearches + 1);
    expect(returnedQuery, 'ana', reason: 'conserva la búsqueda al volver');
    expect(find.text('No se pudo buscar. Intente de nuevo.'), findsNothing);
    expect(find.text('1 resultado(s)'), findsOneWidget);
    expect(find.textContaining('Ana Prueba'), findsOneWidget);
  });
}
