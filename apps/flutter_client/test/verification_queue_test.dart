import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:lexair_geo/core/theme/app_theme.dart';
import 'package:lexair_geo/core/util/labels.dart';
import 'package:lexair_geo/features/auth/auth_controller.dart';
import 'package:lexair_geo/features/auth/user_profile.dart';
import 'package:lexair_geo/features/geocoding/geocoding_repository.dart';
import 'package:lexair_geo/features/map/map_repository.dart';
import 'package:lexair_geo/features/map/workspace_controller.dart';
import 'package:lexair_geo/features/personnel/personnel_repository.dart';
import 'package:lexair_geo/features/passes/passes_repository.dart';
import 'package:lexair_geo/features/persons/person.dart';
import 'package:lexair_geo/features/persons/person_detail_panel.dart';
import 'package:lexair_geo/features/persons/persons_repository.dart';
import 'package:lexair_geo/features/persons/verification_queue_panel.dart';
import 'package:lexair_geo/features/zones/zones_repository.dart';
import 'package:provider/provider.dart';

import 'fakes.dart';

Map<String, dynamic> _personJson(String id, String code,
    {String validation = 'pending',
    String? verifiedBy,
    String? verifiedAt,
    String? reason,
    double? confidence}) =>
    {
      'id': id,
      'code': code,
      'givenNames': 'Ana',
      'familyNames': 'Pérez',
      'groups': ['B'],
      'isActive': true,
      'isSynthetic': true,
      'visibility': 'normal',
      'consentStatus': 'granted',
      'dataSource': 'pruebas',
      'location': {
        'precisionLevel': 'high',
        'validationStatus': validation,
        'addressGranularity': 'dwelling',
        'coordSource': 'map_pick',
        'exact': true,
        'lat': 22.4000,
        'lon': -79.9300,
        'addressText': 'Calle Vieja 1',
        'municipalityId': 7,
        'municipality': 'Santa Clara',
        'localityId': 21,
        'locality': 'Reparto Viejo',
        'updatedAt': '2026-12-01T10:00:00.000Z',
        'geocodeConfidence': confidence,
        'verifiedAt': verifiedAt,
        'verifiedBy': verifiedBy,
        'verificationReason': reason,
      },
    };

AuthController _auth(FakeApi fake) {
  final api = fake.client();
  return AuthController(api, clientKind: 'windows')
    ..status = AuthStatus.signedIn
    ..user = const UserProfile(
      id: 'u-1',
      username: 'verificador1',
      displayName: 'Verificador Ficticio',
      role: 'admin',
      mustChangePassword: false,
      permissions: {
        'persons.read', 'persons.write', 'locations.write', 'locations.verify',
        'locations.exact.read',
      },
      groups: [GroupInfo(code: 'B', name: 'Grupo B', colorHex: '#C62828')],
    );
}

WorkspaceController _controller(FakeApi fake) {
  final api = fake.client();
  return WorkspaceController(
    maps: MapRepository(api),
    persons: PersonsRepository(api),
    geocoding: GeocodingRepository(api),
    zones: ZonesRepository(api),
    personnel: PersonnelRepository(api),
    passes: PassesRepository(api),
  );
}

Widget _host(FakeApi fake, Widget child, WorkspaceController ws) => MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: _auth(fake)),
        ChangeNotifierProvider<WorkspaceController>.value(value: ws),
      ],
      child: MaterialApp(theme: buildLexairTheme(), home: Scaffold(body: child)),
    );

void main() {
  test('Labels.ageOf describe la antigüedad', () {
    final now = DateTime(2026, 12, 15, 12);
    expect(Labels.ageOf(now.subtract(const Duration(minutes: 0)), now: now), 'ahora');
    expect(Labels.ageOf(now.subtract(const Duration(minutes: 42)), now: now), 'hace 42 min');
    expect(Labels.ageOf(now.subtract(const Duration(hours: 5)), now: now), 'hace 5 h');
    expect(Labels.ageOf(now.subtract(const Duration(days: 3)), now: now), 'hace 3 d');
    expect(Labels.ageOf(null, now: now), 'sin fecha');
  });

  testWidgets('la cola verifica en bloque las seleccionadas y se recarga',
      (tester) async {
    tester.view.physicalSize = const Size(600, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fake = FakeApi();
    var drained = false;
    Map<String, dynamic>? batchBody;
    fake.routes['GET /geocoding/municipalities'] = (_) => http.Response(
        jsonEncode({'items': [{'id': 7, 'name': 'Santa Clara'}]}), 200,
        headers: {'content-type': 'application/json'});
    fake.routes['GET /locations/verification-queue'] = (req) {
      final status = req.url.queryParameters['status'] ?? 'pending';
      final items = drained || status != 'pending'
          ? <Object?>[]
          : [_personJson('p-1', 'TST-1'), _personJson('p-2', 'TST-2')];
      return http.Response(
          jsonEncode({
            'items': items,
            'page': 1,
            'pageSize': 50,
            'total': items.length,
            'totalIsCapped': false,
            'pending': drained ? 0 : 2,
            'rejected': 1,
          }),
          200,
          headers: {'content-type': 'application/json'});
    };
    fake.routes['POST /locations/verify-batch'] = (req) {
      batchBody = jsonDecode(req.body) as Map<String, dynamic>;
      drained = true;
      return http.Response(
          jsonEncode({'updated': 2, 'skipped': 0, 'ids': ['p-1', 'p-2']}), 200,
          headers: {'content-type': 'application/json'});
    };

    final ws = _controller(fake);
    addTearDown(ws.dispose);
    await tester.pumpWidget(_host(fake, const VerificationQueuePanel(), ws));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('verification-counts')), findsOneWidget);
    expect(find.textContaining('Pendientes: 2'), findsOneWidget);
    expect(find.byKey(const Key('verification-row-p-1')), findsOneWidget);
    expect(find.byKey(const Key('verification-row-p-2')), findsOneWidget);

    await tester.tap(find.byKey(const Key('verification-select-p-1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('verification-select-p-2')));
    await tester.pump();
    expect(find.byKey(const Key('verification-batch-bar')), findsOneWidget);
    expect(find.text('2 seleccionada(s)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('verification-batch-verify')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Verificar 2 ubicaciones'), findsOneWidget);
    await tester.tap(find.byKey(const Key('verification-batch-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(batchBody, isNotNull);
    expect((batchBody!['ids'] as List).cast<String>(), containsAll(['p-1', 'p-2']));
    expect(batchBody!['status'], 'validated');
    expect(find.byKey(const Key('verification-empty')), findsOneWidget,
        reason: 'tras el lote la cola se recarga y ya no quedan pendientes');
  });

  testWidgets('rechazar una ubicación exige motivo y lo envía al servidor',
      (tester) async {
    tester.view.physicalSize = const Size(600, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fake = FakeApi();
    Map<String, dynamic>? verifyBody;
    fake.routes['GET /geocoding/municipalities'] = (_) => http.Response(
        jsonEncode({'items': <Object?>[]}), 200,
        headers: {'content-type': 'application/json'});
    fake.routes['GET /locations/verification-queue'] = (_) => http.Response(
        jsonEncode({
          'items': [_personJson('p-1', 'TST-1')],
          'page': 1,
          'pageSize': 50,
          'total': 1,
          'totalIsCapped': false,
          'pending': 1,
          'rejected': 0,
        }),
        200,
        headers: {'content-type': 'application/json'});
    fake.routes['POST /persons/p-1/location/verify'] = (req) {
      verifyBody = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
          jsonEncode(_personJson('p-1', 'TST-1', validation: 'rejected')), 200,
          headers: {'content-type': 'application/json'});
    };

    final ws = _controller(fake);
    addTearDown(ws.dispose);
    await tester.pumpWidget(_host(fake, const VerificationQueuePanel(), ws));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(const Key('verification-reject-p-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('verification-reject-reason-field')), findsOneWidget);

    // Sin motivo el botón no actúa.
    await tester.tap(find.byKey(const Key('verification-reject-confirm')));
    await tester.pump();
    expect(verifyBody, isNull);

    await tester.enterText(find.byKey(const Key('verification-reject-reason-field')),
        'El pin quedó en la manzana vecina');
    await tester.pump();
    await tester.tap(find.byKey(const Key('verification-reject-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(verifyBody?['status'], 'rejected');
    expect(verifyBody?['reason'], 'El pin quedó en la manzana vecina');
  });

  testWidgets('la ficha muestra quién rechazó, cuándo, el motivo y la confianza',
      (tester) async {
    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fake = FakeApi();
    final ws = _controller(fake);
    addTearDown(ws.dispose);
    ws.selected = Person.fromJson(_personJson('p-1', 'TST-1',
        validation: 'rejected',
        verifiedBy: 'Verificador Ficticio',
        verifiedAt: '2026-12-10T09:30:00.000Z',
        reason: 'La vivienda es la de al lado',
        confidence: 0.87));

    await tester.pumpWidget(_host(fake, const PersonDetailPanel(), ws));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('detail-verification-info')), findsOneWidget);
    expect(find.textContaining('Rechazada por Verificador Ficticio'), findsOneWidget);
    expect(find.byKey(const Key('detail-verification-reason')), findsOneWidget);
    expect(find.textContaining('87 %'), findsOneWidget);
  });
}
