import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:lexair_geo/core/net/api_client.dart';
import 'package:lexair_geo/features/geocoding/address_search_panel.dart';
import 'package:lexair_geo/features/geocoding/geocoding_repository.dart';
import 'package:lexair_geo/features/map/map_repository.dart';
import 'package:lexair_geo/features/map/workspace_controller.dart';
import 'package:lexair_geo/features/passes/passes_repository.dart';
import 'package:lexair_geo/features/personnel/personnel_repository.dart';
import 'package:lexair_geo/features/persons/persons_repository.dart';
import 'package:lexair_geo/features/zones/zones_repository.dart';
import 'package:provider/provider.dart';

WorkspaceController _workspace(ApiClient api) => WorkspaceController(
  maps: MapRepository(api), persons: PersonsRepository(api), geocoding: GeocodingRepository(api),
  zones: ZonesRepository(api), personnel: PersonnelRepository(api), passes: PassesRepository(api),
);

http.Response _address(double lat, String name) => http.Response(jsonEncode({
  'lat': lat, 'lon': -79.95, 'municipality': null, 'locality': null,
  'nearestAddress': {'id': 3, 'label': name, 'granularity': 'dwelling', 'distanceM': 45},
}), 200, headers: {'content-type': 'application/json'});

void main() {
  testWidgets('descarta una respuesta tardía y muestra la sugerencia del punto actual', (tester) async {
    final first = Completer<http.Response>();
    final second = Completer<http.Response>();
    final api = ApiClient(baseUrl: 'https://geo.test/api/v1', client: MockClient((req) {
      final lat = double.parse(req.url.queryParameters['lat']!);
      return lat == 22.4 ? first.future : second.future;
    }));
    final ws = _workspace(api);
    addTearDown(() { ws.dispose(); api.close(); });
    ws.setProvisional(const LatLng(22.4, -79.95));
    await tester.pumpWidget(ChangeNotifierProvider<WorkspaceController>.value(value: ws,
      child: const MaterialApp(home: Scaffold(body: AddressSearchPanel()))));
    await tester.pump();
    ws.setProvisional(const LatLng(22.41, -79.95));
    await tester.pump();
    await tester.pump();
    // La primera respuesta falla cuando la segunda petición aún está pendiente.
    first.complete(http.Response('{"message":"Error viejo"}', 500,
        headers: {'content-type': 'application/json'}));
    await tester.pump();
    expect(find.byKey(const Key('provisional-address-error')), findsNothing);
    second.complete(_address(22.41, 'Calle Nueva'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Calle Nueva'), findsOneWidget);
    expect(find.byKey(const Key('provisional-address-warning')), findsOneWidget);
    expect(find.textContaining('a 45 m'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('el error del catálogo no queda como búsqueda interminable', (tester) async {
    final api = ApiClient(baseUrl: 'https://geo.test/api/v1', client: MockClient((_) async =>
      http.Response('{"message":"Catálogo no disponible"}', 500,
          headers: {'content-type': 'application/json'})));
    final ws = _workspace(api);
    addTearDown(() { ws.dispose(); api.close(); });
    ws.setProvisional(const LatLng(22.4, -79.95));
    await tester.pumpWidget(ChangeNotifierProvider<WorkspaceController>.value(value: ws,
      child: const MaterialApp(home: Scaffold(body: AddressSearchPanel()))));
    await tester.pump();
    await tester.pump();
    expect(find.text('No se pudo consultar el catálogo.'), findsOneWidget);
    expect(find.textContaining('Catálogo no disponible'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
