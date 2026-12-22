import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:lexair_geo/core/config/config_store.dart';
import 'package:lexair_geo/core/net/api_exception.dart';
import 'package:lexair_geo/core/theme/app_preferences.dart';
import 'package:lexair_geo/core/theme/app_theme.dart';
import 'package:lexair_geo/features/auth/auth_controller.dart';
import 'package:lexair_geo/features/auth/user_profile.dart';
import 'package:lexair_geo/features/geocoding/geocoding_repository.dart';
import 'package:lexair_geo/features/map/map_repository.dart';
import 'package:lexair_geo/features/map/workspace_controller.dart';
import 'package:lexair_geo/features/personnel/personnel_repository.dart';
import 'package:lexair_geo/features/passes/passes_repository.dart';
import 'package:lexair_geo/features/persons/person.dart';
import 'package:lexair_geo/features/persons/location_dialog.dart';
import 'package:lexair_geo/features/persons/person_detail_panel.dart';
import 'package:lexair_geo/features/persons/persons_repository.dart';
import 'package:lexair_geo/features/persons/photo_cache.dart';
import 'package:lexair_geo/features/shell/appearance_dialog.dart';
import 'package:lexair_geo/features/zones/zones_repository.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const _livePoint = LatLng(22.4100, -79.9400);
const _dropPoint = LatLng(22.4200, -79.9500);

Map<String, dynamic> _personJson({String addressText = 'Calle Vieja 1'}) => {
      'id': 'p-1',
      'code': 'TST-1',
      'givenNames': 'Ana María',
      'familyNames': 'Pérez Gato',
      'groups': ['B'],
      'isActive': true,
      'isSynthetic': true,
      'visibility': 'normal',
      'consentStatus': 'granted',
      'dataSource': 'pruebas',
      'phone': '555-1234',
      'cdr': 'CDR 3',
      'defenseZone': 'Zona 2',
      'notes': 'Nota ficticia',
      'location': {
        'precisionLevel': 'general_area',
        'validationStatus': 'pending',
        'addressGranularity': 'dwelling',
        'coordSource': 'map_pick',
        'exact': true,
        'lat': 22.4000,
        'lon': -79.9300,
        'addressText': addressText,
        'municipalityId': 7,
        'municipality': 'Santa Clara',
        'localityId': 21,
        'locality': 'Reparto Viejo',
      },
    };

http.Response _reverseResponse(http.Request req) {
  final lat = double.tryParse(req.url.queryParameters['lat'] ?? '') ?? 0;
  final lon = double.tryParse(req.url.queryParameters['lon'] ?? '') ?? 0;
  final isDrop = (lat - _dropPoint.latitude).abs() < 0.0001;
  final body = {
    'lat': lat,
    'lon': lon,
    'municipality': {'id': 7, 'name': 'Santa Clara'},
    'locality': {
      'id': isDrop ? 22 : 21,
      'name': isDrop ? 'Reparto Nuevo' : 'Reparto Vivo',
      'kind': 'quarter',
      'distanceM': isDrop ? 300 : 500,
    },
    'nearestAddress': {
      'id': isDrop ? 92 : 91,
      'label': isDrop ? 'Calle Nueva 9' : 'Calle Viva 2',
      'granularity': 'dwelling',
      'distanceM': isDrop ? 12 : 40,
    },
  };
  return http.Response(jsonEncode(body), 200,
      headers: {'content-type': 'application/json'});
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

void main() {
  test('la geocodificación inversa llega tipada y compone la dirección', () {
    final r = ReverseGeocodeResult.fromJson({
      'lat': 22.42,
      'lon': -79.95,
      'municipality': {'id': 7, 'name': 'Santa Clara'},
      'locality': {'id': 22, 'name': 'Reparto Nuevo', 'kind': 'quarter', 'distanceM': 300},
      'nearestAddress': {
        'id': 92,
        'label': 'Calle Nueva 9',
        'granularity': 'dwelling',
        'distanceM': 12,
      },
    });
    expect(r.point, const LatLng(22.42, -79.95));
    expect(r.displayAddress, 'Calle Nueva 9, Reparto Nuevo, Santa Clara');
    expect(r.confidence, greaterThan(0.9));
    expect(r.nearestAddress?.distanceM, 12);

    final empty = ReverseGeocodeResult.fromJson({
      'lat': 22.0,
      'lon': -80.0,
      'municipality': null,
      'locality': null,
      'nearestAddress': null,
    });
    expect(empty.displayAddress, isNull,
        reason: 'sin piezas del catálogo no se inventa ninguna dirección');
  });

  test('al mover el pin la dirección se actualiza y al soltar se guarda', () async {
    final fake = FakeApi();
    fake.routes['GET /geocoding/reverse'] = _reverseResponse;
    Map<String, dynamic>? savedBody;
    fake.routes['PUT /persons/p-1/location'] = (req) {
      savedBody = jsonDecode(req.body) as Map<String, dynamic>;
      final person = _personJson(addressText: savedBody!['addressText'] as String);
      (person['location'] as Map<String, dynamic>)['lat'] = savedBody!['lat'];
      (person['location'] as Map<String, dynamic>)['lon'] = savedBody!['lon'];
      (person['location'] as Map<String, dynamic>)['locality'] = 'Reparto Nuevo';
      return http.Response(jsonEncode(person), 200,
          headers: {'content-type': 'application/json'});
    };

    final ws = _controller(fake);
    ws.pinReverseDelay = const Duration(milliseconds: 10);
    ws.selected = Person.fromJson(_personJson());

    // Movimiento en vivo: la ficha ya muestra la dirección del nuevo punto
    // antes de soltar.
    ws.setPinDragPreview(_livePoint);
    expect(ws.pinReverseIsFresh, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(ws.pinReverse?.displayAddress, 'Calle Viva 2, Reparto Vivo, Santa Clara');
    expect(ws.pinReverseIsFresh, isTrue);

    // Al soltar se guarda el punto con su dirección recalculada ahí mismo.
    final updated = await ws.moveSelectedPinTo(_dropPoint);
    expect(fake.calls, contains('GET /geocoding/reverse'));
    expect(savedBody, isNotNull);
    expect(savedBody!['addressText'], 'Calle Nueva 9, Reparto Nuevo, Santa Clara');
    expect(savedBody!['municipalityId'], 7);
    expect(savedBody!['localityId'], 22);
    expect(savedBody!['addressGranularity'], 'dwelling');
    expect((savedBody!['geocodeConfidence'] as num).toDouble(), greaterThan(0.9));
    expect(updated.location?.addressText, 'Calle Nueva 9, Reparto Nuevo, Santa Clara');

    // Deshacer restaura la ubicación anterior tal cual (texto, ids y origen).
    expect(ws.lastPinUndoLocation?.addressText, 'Calle Vieja 1');
    final restored = await ws.undoLastPinMove();
    expect(savedBody?['lat'], 22.4000);
    expect(savedBody?['addressText'], 'Calle Vieja 1');
    expect(savedBody?['localityId'], 21);
    expect(savedBody?['municipalityId'], 7);
    expect(restored.location?.point, const LatLng(22.4000, -79.9300));
    expect(ws.lastPinUndoLocation, isNull);
    ws.dispose();
  });

  test('si falla la inversa, un traslado lejano no conserva una dirección antigua equivocada', () async {
    final fake = FakeApi(); // Sin ruta de inversa: simula fallo del catálogo.
    final ws = _controller(fake);
    ws.selected = Person.fromJson(_personJson());
    await expectLater(ws.moveSelectedPinTo(_dropPoint), throwsA(
      isA<ApiException>().having((e) => e.code, 'code', 'PIN_ADDRESS_REVIEW_REQUIRED')));
    expect(fake.calls, isNot(contains('PUT /persons/p-1/location')));
    expect(ws.selected!.location!.addressText, 'Calle Vieja 1');
    expect(ws.selected!.location!.point, const LatLng(22.4000, -79.9300));
    ws.dispose();
  });

  test('un ajuste menor conserva la dirección anterior si falla la inversa', () async {
    final fake = FakeApi();
    Map<String, dynamic>? savedBody;
    fake.routes['PUT /persons/p-1/location'] = (req) {
      savedBody = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(jsonEncode(_personJson()), 200, headers: {'content-type': 'application/json'});
    };
    final ws = _controller(fake);
    ws.selected = Person.fromJson(_personJson());
    await ws.moveSelectedPinTo(const LatLng(22.40001, -79.9300));
    expect(savedBody?['addressText'], 'Calle Vieja 1');
    expect(savedBody?['lat'], 22.40001);
    ws.dispose();
  });

  test('el pin se puede desplazar por teclado en metros y cancelar', () async {
    final fake = FakeApi();
    fake.routes['GET /geocoding/reverse'] = _reverseResponse;
    final ws = _controller(fake);
    ws.pinReverseDelay = const Duration(milliseconds: 10);
    ws.selected = Person.fromJson(_personJson());

    ws.nudgeSelectedPin(northM: 100, eastM: 0);
    final preview = ws.pinDragPreview;
    expect(preview, isNotNull);
    expect(WorkspaceController.pinDistanceM(const LatLng(22.4000, -79.9300), preview!),
        closeTo(100, 5));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(ws.pinReverseIsFresh, isTrue,
        reason: 'al mover con teclado la dirección también se actualiza sola');
    ws.focusSelectedPin();
    expect(ws.pinFocusRequest, greaterThan(0));

    ws.cancelPinDrag();
    expect(ws.pinDragPreview, isNull);
    ws.dispose();
  });

  test('el refresco del mapa conserva la frescura de los clústeres', () async {
    final fake = FakeApi();
    fake.on('GET /maps/points', {
      'mode': 'clusters',
      'aggregatedAt': '2026-12-14T12:00:00.000Z',
      'pendingChanges': true,
      'truncated': true,
      'items': [
        {'lat': 22.41, 'lon': -79.94, 'count': 3, 'hasA': true, 'hasB': false, 'hasCustom': false},
      ],
    });
    final ws = _controller(fake);
    ws.onViewChanged(-80, 22, -79, 23, 11);
    await ws.refreshFeatures();
    expect(ws.features, hasLength(1));
    expect(ws.mapPointsMode, 'clusters');
    expect(ws.clustersPending, isTrue);
    expect(ws.mapTruncated, isTrue);
    expect(ws.clustersAggregatedAt, DateTime.parse('2026-12-14T12:00:00.000Z'));
    ws.dispose();
  });

  testWidgets('la ficha muestra los datos en campos y la dirección en vivo al arrastrar',
      (tester) async {
    tester.view.physicalSize = const Size(500, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fake = FakeApi();
    fake.routes['GET /geocoding/reverse'] = _reverseResponse;
    final api = fake.client();
    final auth = AuthController(api, clientKind: 'windows')
      ..status = AuthStatus.signedIn
      ..user = const UserProfile(
        id: 'u-1',
        username: 'operador1',
        displayName: 'Operador Ficticio',
        role: 'operator',
        mustChangePassword: false,
        permissions: {'persons.read', 'persons.write', 'locations.write', 'locations.exact.read'},
        groups: [GroupInfo(code: 'B', name: 'Grupo B', colorHex: '#C62828')],
      );
    final ws = _controller(fake);
    ws.selected = Person.fromJson(_personJson());

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<WorkspaceController>.value(value: ws),
      ],
      child: MaterialApp(
        theme: buildLexairTheme(),
        home: const Scaffold(body: PersonDetailPanel()),
      ),
    ));
    await tester.pump();

    // Campos separados y legibles (no una línea de texto corrido).
    expect(find.byKey(const Key('detail-given-names')), findsOneWidget);
    expect(find.byKey(const Key('detail-family-names')), findsOneWidget);
    expect(find.text('Ana María'), findsOneWidget);
    expect(find.text('Pérez Gato'), findsOneWidget);
    expect(find.byKey(const Key('detail-phone')), findsOneWidget);
    expect(find.text('555-1234'), findsOneWidget);
    expect(find.byKey(const Key('detail-address')), findsOneWidget);
    expect(find.text('Calle Vieja 1'), findsOneWidget);

    // Al arrastrar el pin aparece la dirección del punto en vivo.
    ws.setPinDragPreview(_dropPoint);
    await tester.pump();
    expect(find.byKey(const Key('pin-live-address')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final liveText = tester.widget<Text>(find.byKey(const Key('pin-live-address-text')));
    expect(liveText.data, contains('Calle Nueva 9'),
        reason: 'la dirección debe actualizarse mientras se mueve el pin, sin soltar');
    expect(find.byKey(const Key('pin-live-address-warning')), findsOneWidget);
    expect(find.textContaining('puede ser de otra vivienda'), findsOneWidget);

    fake.routes['GET /geocoding/reverse'] = (_) => http.Response(
      '{"message":"Catálogo no disponible"}', 500, headers: {'content-type': 'application/json'});
    ws.setPinDragPreview(_livePoint);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byKey(const Key('pin-live-address-error')), findsOneWidget);
    expect(find.text('No se pudo consultar el catálogo.'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('pin-live-address')),
        matching: find.byType(CircularProgressIndicator)), findsNothing);

    ws.setPinDragPreview(null);
    ws.dispose();
  });

  testWidgets('la ficha muestra la foto de la persona cuando el servidor la entrega',
      (tester) async {
    tester.view.physicalSize = const Size(500, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fake = FakeApi();
    final png1x1 = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=');
    fake.routes['GET /persons/p-1/photo'] = (_) => http.Response.bytes(
          png1x1,
          200,
          headers: {'content-type': 'image/png'},
        );
    PhotoCache.I.bind(fake.client());
    addTearDown(() => PhotoCache.I.invalidate('p-1', null));

    final api = fake.client();
    final auth = AuthController(api, clientKind: 'windows')
      ..status = AuthStatus.signedIn
      ..user = const UserProfile(
        id: 'u-1',
        username: 'operador1',
        displayName: 'Operador Ficticio',
        role: 'operator',
        mustChangePassword: false,
        permissions: {'persons.read', 'persons.write', 'locations.write', 'locations.exact.read'},
        groups: [GroupInfo(code: 'B', name: 'Grupo B', colorHex: '#C62828')],
      );
    final ws = _controller(fake);
    ws.selected = Person.fromJson(_personJson());

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<WorkspaceController>.value(value: ws),
      ],
      child: MaterialApp(
        theme: buildLexairTheme(),
        home: const Scaffold(body: PersonDetailPanel()),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(Image), findsOneWidget,
        reason: 'con foto entregada por el servidor se muestra la imagen, no solo iniciales');
    expect(find.byKey(const Key('detail-change-photo')), findsOneWidget);
    ws.dispose();
  });

  testWidgets('el diálogo de ubicación rellena la dirección desde el catálogo',
      (tester) async {
    final fake = FakeApi();
    fake.routes['GET /geocoding/reverse'] = _reverseResponse;
    Map<String, dynamic>? savedBody;
    fake.routes['PUT /persons/p-1/location'] = (req) {
      savedBody = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
          jsonEncode(_personJson(addressText: savedBody!['addressText'] as String)),
          200,
          headers: {'content-type': 'application/json'});
    };
    final ws = _controller(fake);
    final person = Person.fromJson(_personJson());
    ws.setProvisional(_dropPoint);

    await tester.pumpWidget(MaterialApp(
      theme: buildLexairTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              key: const Key('open-location'),
              onPressed: () => showLocationDialog(context, person, ws),
              child: const Text('Ubicación'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('open-location')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    final addressField =
        tester.widget<TextField>(find.byKey(const Key('loc-address')));
    expect(addressField.controller?.text, 'Calle Nueva 9, Reparto Nuevo, Santa Clara',
        reason: 'al abrir con un punto del mapa, la dirección se propone sola');
    expect(find.textContaining('Sugerencia aproximada del catálogo'), findsOneWidget);
    expect(find.textContaining('Puede ser de otra vivienda'), findsOneWidget);

    // Lo que el usuario escribe a mano no se pisa al recalcular.
    await tester.enterText(
        find.byKey(const Key('loc-address')), 'Dirección escrita a mano');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const Key('loc-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(savedBody?['addressText'], 'Dirección escrita a mano');
    expect(savedBody?['municipalityId'], 7);
    expect(savedBody?['localityId'], 22);
    ws.dispose();
  });

  testWidgets('no mezcla coordenadas editadas con metadatos de otra dirección seleccionada', (tester) async {
    tester.view.physicalSize = const Size(480, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = FakeApi();
    Map<String, dynamic>? savedBody;
    fake.routes['PUT /persons/p-1/location'] = (req) {
      savedBody = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(jsonEncode(_personJson()), 200, headers: {'content-type': 'application/json'});
    };
    final ws = _controller(fake);
    final person = Person.fromJson(_personJson());
    const selected = GeocodeResult(kind: 'address', label: 'Calle Seleccionada 9', point: _dropPoint,
      granularity: 'dwelling', suggestedPrecision: 'high', confidence: 0.9,
      source: 'prueba', isSynthetic: true, municipalityId: 7, localityId: 22);
    ws.setProvisional(_dropPoint, source: selected);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      ElevatedButton(key: const Key('open-selected-location'),
        onPressed: () => showLocationDialog(context, person, ws), child: const Text('Abrir'))))));
    await tester.tap(find.byKey(const Key('open-selected-location')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'el diálogo debe caber al abrirse');
    await tester.enterText(find.byKey(const Key('loc-lat')), 'NaN');
    await tester.tap(find.byKey(const Key('loc-save')));
    await tester.pumpAndSettle();
    expect(find.text('Coordenadas fuera de Cuba o no válidas'), findsOneWidget);
    expect(fake.calls, isNot(contains('PUT /persons/p-1/location')));
    await tester.ensureVisible(find.byKey(const Key('loc-lat')));
    await tester.enterText(find.byKey(const Key('loc-lat')), '22.430000');
    await tester.tap(find.byKey(const Key('loc-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('no coinciden con la dirección seleccionada'), findsOneWidget);
    expect(fake.calls, isNot(contains('PUT /persons/p-1/location')));
    expect(fake.calls, isNot(contains('GET /geocoding/reverse')));
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.byKey(const Key('loc-lat')));
    await tester.enterText(find.byKey(const Key('loc-lat')), '22.420000');
    await tester.tap(find.byKey(const Key('loc-save')));
    await tester.pumpAndSettle();
    expect(savedBody?['addressText'], 'Calle Seleccionada 9');
    expect(savedBody?['municipalityId'], 7);
    expect(savedBody?['localityId'], 22);
    expect(savedBody?['coordSource'], 'geocoded_address');
    expect(tester.takeException(), isNull);
    ws.dispose();
  });

  test('las preferencias de apariencia persisten en el dispositivo', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ConfigStore();
    final prefs = AppPreferences(store);
    await prefs.load();
    expect(prefs.accent, LexairAccent.petrol);
    expect(prefs.panelWidth, PanelWidthMode.normal);

    await prefs.setAccent(LexairAccent.verde);
    await prefs.setDensity(UiDensity.comfortable);
    await prefs.setPanelWidth(PanelWidthMode.wide);

    final otra = AppPreferences(store);
    await otra.load();
    expect(otra.accent, LexairAccent.verde);
    expect(otra.density, UiDensity.comfortable);
    expect(otra.panelWidth, PanelWidthMode.wide);
    otra.dispose();
    prefs.dispose();
  });

  testWidgets('el diálogo de personalizar vista cambia el acento y el panel',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});

    final prefs = AppPreferences(ConfigStore());
    await prefs.load();
    await tester.pumpWidget(ChangeNotifierProvider<AppPreferences>.value(
      value: prefs,
      child: MaterialApp(
        theme: buildLexairTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                key: const Key('open-appearance'),
                onPressed: () => showAppearanceDialog(context),
                child: const Text('Personalizar'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('open-appearance')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('appearance-accent-verde')), findsOneWidget);
    expect(find.byKey(const Key('appearance-panel-width')), findsOneWidget);

    await tester.tap(find.byKey(const Key('appearance-accent-verde')));
    await tester.pump();
    expect(prefs.accent, LexairAccent.verde);

    await tester.tap(find.text('Amplio'));
    await tester.pump();
    expect(prefs.panelWidth, PanelWidthMode.wide);

    await tester.tap(find.text('Listo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    prefs.dispose();
  });
}
