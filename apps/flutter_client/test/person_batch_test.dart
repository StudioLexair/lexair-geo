import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:lexair_geo/features/auth/auth_controller.dart';
import 'package:lexair_geo/features/auth/user_profile.dart';
import 'package:lexair_geo/features/geocoding/geocoding_repository.dart';
import 'package:lexair_geo/features/map/map_repository.dart';
import 'package:lexair_geo/features/map/workspace_controller.dart';
import 'package:lexair_geo/features/passes/passes_repository.dart';
import 'package:lexair_geo/features/personnel/personnel_repository.dart';
import 'package:lexair_geo/features/persons/person_search_panel.dart';
import 'package:lexair_geo/features/persons/persons_repository.dart';
import 'package:lexair_geo/features/zones/zones_repository.dart';
import 'package:provider/provider.dart';

import 'fakes.dart';

Map<String, dynamic> person(String id, {bool active = true}) => {
  'id': id, 'code': 'FIC-$id', 'givenNames': 'Persona $id', 'familyNames': 'Ficticia',
  'groups': ['A'], 'isActive': active, 'isSynthetic': true,
  'visibility': 'normal', 'consentStatus': 'not_required', 'dataSource': 'prueba',
};

Future<void> mount(WidgetTester tester, FakeApi fake, Set<String> permissions,
    {Size size = const Size(900, 1000)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = fake.client();
  final auth = AuthController(api, clientKind: 'windows')
    ..status = AuthStatus.signedIn
    ..user = UserProfile(id: 'u', username: 'prueba', displayName: 'Prueba', role: 'operator',
      permissions: permissions, groups: const [GroupInfo(code: 'A', name: 'Grupo A', colorHex: '#123456')],
      mustChangePassword: false);
  final ws = WorkspaceController(maps: MapRepository(api), persons: PersonsRepository(api),
    geocoding: GeocodingRepository(api), zones: ZonesRepository(api),
    personnel: PersonnelRepository(api), passes: PassesRepository(api));
  addTearDown(ws.dispose);
  await tester.pumpWidget(MultiProvider(providers: [
    ChangeNotifierProvider<AuthController>.value(value: auth),
    ChangeNotifierProvider<WorkspaceController>.value(value: ws),
  ], child: const MaterialApp(home: Scaffold(body: PersonSearchPanel()))));
  await tester.pumpAndSettle();
}

void fixtures(FakeApi fake, {bool secondActive = true, int applyStatus = 200}) {
  fake.on('GET /persons', {'items': [person('p1'), person('p2', active: secondActive)],
    'total': 2, 'page': 1, 'pageSize': 50});
  fake.routes['POST /persons/batch-preview'] = (req) {
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    final ids = (body['ids'] as List<dynamic>).cast<String>();
    return http.Response(jsonEncode({'active': body['active'], 'items': [
      for (final id in ids) {'id': id, 'code': 'FIC-$id', 'name': 'Persona $id Ficticia',
        'active': true, 'revision': '123.456'},
    ]}), 200, headers: {'content-type': 'application/json'});
  };
  fake.on('POST /persons/batch-active', applyStatus == 200 ? {'updated': 2} : {'message': 'Error'}, status: applyStatus);
}

Future<void> selectBoth(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('batch-select-mode')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('batch-person-p1')));
  await tester.tap(find.byKey(const Key('batch-person-p2')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('sin permiso de escritura no ofrece acciones masivas', (tester) async {
    final fake = FakeApi();
    fixtures(fake);
    await mount(tester, fake, {'persons.read'});
    expect(find.byKey(const Key('batch-select-mode')), findsNothing);
  });

  testWidgets('revisa dos fichas, cancelar no escribe y confirmar muestra cada resultado', (tester) async {
    final fake = FakeApi();
    fixtures(fake);
    await mount(tester, fake, {'persons.read', 'persons.write'});
    await selectBoth(tester);
    expect(find.text('2/20 seleccionadas · solo esta página'), findsOneWidget);
    await tester.tap(find.byKey(const Key('batch-review')));
    await tester.pumpAndSettle();
    expect(find.text('Se desactivarán 2 fichas. No se eliminan.'), findsOneWidget);
    expect(find.text('FIC-p1'), findsOneWidget);
    expect(find.text('FIC-p2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('batch-close')));
    await tester.pumpAndSettle();
    expect(fake.calls, isNot(contains('POST /persons/batch-active')));
    await tester.tap(find.byKey(const Key('batch-review')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('batch-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('2 de 2 fichas actualizadas.'), findsOneWidget);
    expect(find.text('Inactiva'), findsNWidgets(2));
    expect(fake.calls.where((c) => c == 'POST /persons/batch-active').length, 1);
    await tester.tap(find.byKey(const Key('batch-close')));
    await tester.pumpAndSettle();
    expect(find.text('0/20 seleccionadas · solo esta página'), findsOneWidget);
  });

  testWidgets('estados mezclados no se pueden confirmar', (tester) async {
    final fake = FakeApi();
    fixtures(fake, secondActive: false);
    await mount(tester, fake, {'persons.read', 'persons.write'});
    await selectBoth(tester);
    expect(find.text('Seleccione fichas con el mismo estado.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('batch-review'))).onPressed, isNull);
    expect(fake.calls, isNot(contains('POST /persons/batch-preview')));
  });

  testWidgets('ante error no reenvía y pide comprobar el resultado', (tester) async {
    final fake = FakeApi();
    fixtures(fake, applyStatus: 503);
    await mount(tester, fake, {'persons.read', 'persons.write'});
    await selectBoth(tester);
    await tester.tap(find.byKey(const Key('batch-review')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('batch-confirm')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Revise las fichas antes de volver a intentarlo'), findsOneWidget);
    expect(find.byKey(const Key('batch-confirm')), findsNothing);
    expect(fake.calls.where((c) => c == 'POST /persons/batch-active').length, 1);
  });

  testWidgets('revisión disponible en ancho estrecho', (tester) async {
    final fake = FakeApi();
    fixtures(fake);
    await mount(tester, fake, {'persons.read', 'persons.write'}, size: const Size(360, 700));
    await selectBoth(tester);
    await tester.tap(find.byKey(const Key('batch-review')));
    await tester.pumpAndSettle();
    expect(find.text('Se desactivarán 2 fichas. No se eliminan.'), findsOneWidget);
    expect(find.byKey(const Key('batch-confirm')), findsOneWidget);
  });

}
