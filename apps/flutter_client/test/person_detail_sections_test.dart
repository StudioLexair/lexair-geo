import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lexair_geo/core/net/api_client.dart';
import 'package:lexair_geo/features/auth/auth_controller.dart';
import 'package:lexair_geo/features/auth/user_profile.dart';
import 'package:lexair_geo/features/geocoding/geocoding_repository.dart';
import 'package:lexair_geo/features/map/map_repository.dart';
import 'package:lexair_geo/features/map/workspace_controller.dart';
import 'package:lexair_geo/features/passes/passes_repository.dart';
import 'package:lexair_geo/features/personnel/personnel_repository.dart';
import 'package:lexair_geo/features/persons/person.dart';
import 'package:lexair_geo/features/persons/person_detail_panel.dart';
import 'package:lexair_geo/features/persons/persons_repository.dart';
import 'package:lexair_geo/features/zones/zones_repository.dart';
import 'package:provider/provider.dart';

import 'fakes.dart';

class DelayedApi extends FakeApi {
  final pending = Completer<http.Response>();

  @override
  ApiClient client() => ApiClient(
    baseUrl: 'https://geo.test/api/v1',
    client: MockClient((req) async {
      final key = '${req.method} ${req.url.path.replaceFirst('/api/v1', '')}';
      calls.add(key);
      if (key == 'POST /persons/p1/deactivate') return pending.future;
      final handler = routes[key];
      return handler != null ? handler(req) : http.Response('{"error":"NOT_FOUND"}', 404);
    }),
  );
}

Map<String, dynamic> person(String id, {bool active = true}) => {
  'id': id, 'code': 'DEMO-$id', 'givenNames': 'Persona', 'familyNames': 'Ficticia',
  'groups': ['A'], 'isActive': active, 'isSynthetic': true,
  'visibility': 'normal', 'consentStatus': 'not_required', 'dataSource': 'prueba',
  'phone': '55555555',
  'location': {
    'precisionLevel': 'approximate', 'validationStatus': 'pending',
    'addressGranularity': 'street', 'coordSource': 'geocoded_address',
    'exact': false, 'lat': null, 'lon': null, 'addressText': 'calle privada ficticia',
    'municipality': 'Santa Clara',
  },
};

WorkspaceController workspace(FakeApi fake) {
  final api = fake.client();
  return WorkspaceController(maps: MapRepository(api), persons: PersonsRepository(api),
    geocoding: GeocodingRepository(api), zones: ZonesRepository(api),
    personnel: PersonnelRepository(api), passes: PassesRepository(api));
}

Future<void> mount(WidgetTester tester, FakeApi fake, WorkspaceController ws, Set<String> permissions) async {
  final auth = AuthController(fake.client(), clientKind: 'windows')
    ..status = AuthStatus.signedIn
    ..user = UserProfile(id: 'u', username: 'prueba', displayName: 'Prueba', role: 'operator',
      permissions: permissions, groups: const [GroupInfo(code: 'A', name: 'Grupo A', colorHex: '#123456')],
      mustChangePassword: false);
  await tester.pumpWidget(MultiProvider(providers: [
    ChangeNotifierProvider<AuthController>.value(value: auth),
    ChangeNotifierProvider<WorkspaceController>.value(value: ws),
  ], child: const MaterialApp(home: Scaffold(body: PersonDetailPanel()))));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('secciones en pantalla estrecha, sin revelar dirección ni controles no autorizados', (tester) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = FakeApi();
    final ws = workspace(fake)..selected = Person.fromJson(person('p1'));
    addTearDown(ws.dispose);
    await mount(tester, fake, ws, {'persons.read'});
    expect(find.byKey(const Key('detail-tab-actions')), findsNothing);
    expect(find.text('55555555'), findsNothing);
    await tester.tap(find.byKey(const Key('detail-tab-location')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('detail-personal-section')), findsNothing);
    expect(find.byKey(const Key('detail-location-section')), findsOneWidget);
    expect(find.text('Dirección detallada no disponible para su cuenta'), findsOneWidget);
    expect(find.text('calle privada ficticia'), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const Key('street-location-warning')), 250,
      scrollable: find.descendant(of: find.byKey(const Key('person-detail-scroll')), matching: find.byType(Scrollable)).first);
    expect(find.byKey(const Key('street-location-warning')), findsOneWidget);
    expect(find.textContaining('No confirma una vivienda'), findsOneWidget);
    ws.replaceSelected(Person.fromJson(person('p2')));
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(const Key('person-detail-scroll')), const Offset(0, 1500));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('detail-tab-all'))).selected, isTrue);
  });

  testWidgets('desactivar exige confirmación y cancelar no escribe', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = FakeApi();
    fake.routes['POST /persons/p1/deactivate'] = (_) => http.Response(jsonEncode(person('p1', active: false)), 200,
      headers: {'content-type': 'application/json'});
    final ws = workspace(fake)..selected = Person.fromJson(person('p1'));
    addTearDown(ws.dispose);
    await mount(tester, fake, ws, {'persons.read', 'persons.write'});
    await tester.tap(find.byKey(const Key('detail-tab-actions')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('detail-toggle-active')));
    await tester.tap(find.byKey(const Key('detail-toggle-active')));
    await tester.pumpAndSettle();
    expect(find.textContaining('La ficha no se elimina'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(fake.calls.where((c) => c == 'POST /persons/p1/deactivate'), isEmpty);
    await tester.tap(find.byKey(const Key('detail-toggle-active')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail-confirm-active')));
    await tester.pumpAndSettle();
    expect(fake.calls.where((c) => c == 'POST /persons/p1/deactivate').length, 1);
    expect(ws.selected?.isActive, isFalse);
  });

  testWidgets('una respuesta tardía no sustituye otra ficha seleccionada', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = DelayedApi();
    final ws = workspace(fake)..selected = Person.fromJson(person('p1'));
    addTearDown(ws.dispose);
    await mount(tester, fake, ws, {'persons.read', 'persons.write'});
    await tester.tap(find.byKey(const Key('detail-tab-actions')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('detail-toggle-active')));
    await tester.tap(find.byKey(const Key('detail-toggle-active')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail-confirm-active')));
    await tester.pump();
    expect(fake.calls, contains('POST /persons/p1/deactivate'));
    expect(tester.widget<TextButton>(find.byKey(const Key('detail-toggle-active'))).onPressed, isNull);
    ws.replaceSelected(Person.fromJson(person('p2')));
    await tester.pump();
    fake.pending.complete(http.Response(jsonEncode(person('p1', active: false)), 200,
      headers: {'content-type': 'application/json'}));
    await tester.pumpAndSettle();
    expect(ws.selected?.id, 'p2');
    expect(ws.selected?.isActive, isTrue);
  });

}
