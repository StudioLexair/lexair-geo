import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lexair_geo/core/net/api_client.dart';
import 'package:lexair_geo/features/geocoding/geocoding_repository.dart';
import 'package:lexair_geo/features/map/map_repository.dart';
import 'package:lexair_geo/features/map/workspace_controller.dart';
import 'package:lexair_geo/features/passes/passes_repository.dart';
import 'package:lexair_geo/features/personnel/personnel_repository.dart';
import 'package:lexair_geo/features/persons/persons_repository.dart';
import 'package:lexair_geo/features/zones/zone.dart';
import 'package:lexair_geo/features/zones/zones_repository.dart';

import 'fakes.dart';

WorkspaceController _workspace(ApiClient api) => WorkspaceController(
  maps: MapRepository(api), persons: PersonsRepository(api), geocoding: GeocodingRepository(api),
  zones: ZonesRepository(api), personnel: PersonnelRepository(api), passes: PassesRepository(api),
);

Zone _zone(String id) => Zone.fromJson({'id': id, 'name': 'Zona ficticia', 'kind': 'polygon'});

void main() {
  test('un permiso denegado no impide cargar el resto ni se confunde con una lista vacía', () async {
    final fake = FakeApi();
    fake.on('GET /zones/z1/persons', {'message': 'Sin permiso'}, status: 403);
    fake.on('GET /zones/z1/personnel', {'items': [{'id': 'pe1', 'name': 'Personal ficticio'}]});
    fake.on('GET /zones/z1/passes', {'message': 'Error'}, status: 500);
    final api = fake.client();
    final ws = _workspace(api);
    addTearDown(() { ws.dispose(); api.close(); });
    await ws.selectZone(_zone('z1'), center: false);
    expect(ws.zonePersonsState, ZoneDetailState.forbidden);
    expect(ws.zonePersonnelState, ZoneDetailState.available);
    expect(ws.zonePersonnel.single.name, 'Personal ficticio');
    expect(ws.zonePassesState, ZoneDetailState.error);
    expect(ws.loadingZoneDetail, isFalse);
  });

  test('una respuesta anterior no reemplaza los datos de la zona seleccionada', () async {
    final first = Completer<http.Response>();
    final api = ApiClient(baseUrl: 'https://geo.test/api/v1', client: MockClient((req) async {
      if (req.url.path == '/api/v1/zones/old/persons') return first.future;
      return http.Response('{"items":[]}', 200, headers: {'content-type': 'application/json'});
    }));
    final ws = _workspace(api);
    addTearDown(() { ws.dispose(); api.close(); });
    final old = ws.selectZone(_zone('old'), center: false);
    await ws.selectZone(_zone('new'), center: false);
    first.complete(http.Response('{"items":[]}', 200, headers: {'content-type': 'application/json'}));
    await old;
    expect(ws.selectedZone?.id, 'new');
    expect(ws.zonePersonsState, ZoneDetailState.available);
    expect(ws.loadingZoneDetail, isFalse);
  });
}
