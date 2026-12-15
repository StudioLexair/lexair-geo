import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:lexair_geo/core/app_services.dart';
import 'package:lexair_geo/core/config/app_config.dart';
import 'package:lexair_geo/core/config/config_store.dart';
import 'package:lexair_geo/core/theme/app_theme.dart';
import 'package:lexair_geo/features/auth/auth_controller.dart';
import 'package:lexair_geo/features/auth/user_profile.dart';
import 'package:lexair_geo/features/geocoding/geocoding_repository.dart';
import 'package:lexair_geo/features/map/map_repository.dart';
import 'package:lexair_geo/features/map/workspace_controller.dart';
import 'package:lexair_geo/features/personnel/personnel_repository.dart';
import 'package:lexair_geo/features/passes/passes_repository.dart';
import 'package:lexair_geo/features/persons/persons_repository.dart';
import 'package:lexair_geo/features/views/saved_view.dart';
import 'package:lexair_geo/features/views/saved_views_dialog.dart';
import 'package:lexair_geo/features/zones/zones_repository.dart';
import 'package:provider/provider.dart';

import 'fakes.dart';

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

AuthController _auth(FakeApi fake) {
  final api = fake.client();
  return AuthController(api, clientKind: 'windows')
    ..status = AuthStatus.signedIn
    ..user = const UserProfile(
      id: 'u-1',
      username: 'operador1',
      displayName: 'Operador Ficticio',
      role: 'operator',
      mustChangePassword: false,
      permissions: {'persons.read'},
      groups: [GroupInfo(code: 'B', name: 'Grupo B', colorHex: '#C62828')],
    );
}

void main() {
  test('capturar y aplicar una vista reproduce centro, zoom, grupo y pestaña', () async {
    final fake = FakeApi();
    final ws = _controller(fake);
    addTearDown(ws.dispose);

    ws.onViewChanged(-80, 22, -79, 23, 13);
    ws.setGroupFilter('B');
    ws.setTab(ToolTab.zones);
    final captured = ws.captureView('Guardia norte');
    expect(captured.centerLat, 22.5);
    expect(captured.centerLon, -79.5);
    expect(captured.zoom, 13);
    expect(captured.groupFilter, 'B');
    expect(captured.tab, 'zones');

    // Cambiar el espacio de trabajo y volver a la vista guardada.
    ws.setGroupFilter('all');
    ws.setTab(ToolTab.persons);
    final centered = ws.centerRequests.first;
    ws.applySavedView(captured);
    expect(ws.groupFilter, 'B');
    expect(ws.tab, ToolTab.zones);
    final (point, zoom) = await centered;
    expect(point, const LatLng(22.5, -79.5));
    expect(zoom, 13);

    // Dejar que el antirrebote y los refrescos disparados terminen aquí,
    // no en la zona async de la prueba siguiente.
    await Future<void>.delayed(const Duration(milliseconds: 450));
    await Future<void>.delayed(Duration.zero);
  });

  test('SavedView serializa solo los campos presentes', () {
    const view = SavedView(name: 'X', groupFilter: 'all', zoom: 11);
    expect(view.toPayloadJson(), {'groupFilter': 'all', 'zoom': 11.0});

    final parsed = SavedView.fromJson({
      'id': 'v-1',
      'name': 'Guardia norte',
      'payload': {
        'groupFilter': 'B',
        'tab': 'verification',
        'center': {'lat': 22.4, 'lon': -79.9},
        'zoom': 15,
        'panelCollapsed': true,
      },
    });
    expect(parsed.id, 'v-1');
    expect(parsed.tab, 'verification');
    expect(parsed.centerLat, 22.4);
    expect(parsed.panelCollapsed, isTrue);
  });

  testWidgets('el diálogo guarda la vista actual y abre una del servidor',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fake = FakeApi();
    Map<String, dynamic>? postBody;
    final serverView = {
      'id': 'v-1',
      'name': 'Verificar Santa Clara',
      'payload': {
        'groupFilter': 'B',
        'tab': 'verification',
        'center': {'lat': 22.42, 'lon': -79.95},
        'zoom': 14,
      },
      'createdAt': '2026-12-15T10:00:00.000Z',
      'updatedAt': '2026-12-15T10:00:00.000Z',
    };
    fake.routes['GET /views'] = (_) => http.Response(
        jsonEncode({'items': [serverView]}), 200,
        headers: {'content-type': 'application/json'});
    fake.routes['POST /views'] = (req) {
      postBody = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
          jsonEncode({
            'id': 'v-2',
            'name': postBody!['name'],
            'payload': postBody!['payload'],
            'createdAt': '2026-12-15T11:00:00.000Z',
            'updatedAt': '2026-12-15T11:00:00.000Z',
          }),
          201,
          headers: {'content-type': 'application/json'});
    };

    final api = fake.client();
    final services = AppServices(
        config: const AppConfig(serverUrl: 'https://geo.test'),
        api: api,
        configStore: ConfigStore());
    final ws = _controller(fake);
    addTearDown(ws.dispose);
    ws.onViewChanged(-80, 22, -79, 23, 12);
    ws.setTab(ToolTab.zones);

    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<AppServices>.value(value: services),
        ChangeNotifierProvider<AuthController>.value(value: _auth(fake)),
        ChangeNotifierProvider<WorkspaceController>.value(value: ws),
      ],
      child: MaterialApp(
        theme: buildLexairTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                key: const Key('open-saved-views'),
                onPressed: () => showSavedViewsDialog(context),
                child: const Text('Vistas guardadas'),
              ),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.byKey(const Key('open-saved-views')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('saved-view-row-v-1')), findsOneWidget);
    expect(find.text('Verificar Santa Clara'), findsOneWidget);

    // Guardar la vista actual (pestaña Zonas, zoom 12) con un nombre.
    await tester.enterText(
        find.byKey(const Key('saved-view-name-field')), 'Guardia norte');
    await tester.pump();
    await tester.tap(find.byKey(const Key('saved-view-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(postBody?['name'], 'Guardia norte');
    expect((postBody?['payload'] as Map<String, dynamic>)['tab'], 'zones');
    expect((postBody?['payload'] as Map<String, dynamic>)['zoom'], 12);

    // Abrir la vista del servidor lleva la pestaña a Verificar y el grupo a B.
    await tester.tap(find.byKey(const Key('saved-view-apply-v-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(ws.tab, ToolTab.verification);
    expect(ws.groupFilter, 'B');
    expect(find.byKey(const Key('saved-view-row-v-1')), findsNothing,
        reason: 'al aplicar se cierra el diálogo');
  });
}
