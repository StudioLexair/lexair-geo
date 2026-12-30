import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
  testWidgets('refresca al guardar, difiere si está oculta y conserva búsqueda', (tester) async {
    final fake = FakeApi();
    fake.on('GET /persons', {'items': [], 'total': 0, 'page': 1, 'pageSize': 50});
    fake.on('POST /groups', {'id': 1});
    final api = fake.client();
    final auth = AuthController(api, clientKind: 'windows')
      ..status = AuthStatus.signedIn
      ..user = const UserProfile(id: 'u', username: 'ficticio', displayName: 'Ficticio',
        role: 'superadmin', mustChangePassword: false, permissions: {'persons.read', 'persons.write'}, groups: []);
    final ws = WorkspaceController(maps: MapRepository(api), persons: PersonsRepository(api),
      geocoding: GeocodingRepository(api), zones: ZonesRepository(api),
      personnel: PersonnelRepository(api), passes: PassesRepository(api));
    final enabled = ValueNotifier(true);
    await tester.pumpWidget(MultiProvider(providers: [
      ChangeNotifierProvider<AuthController>.value(value: auth),
      ChangeNotifierProvider<WorkspaceController>.value(value: ws),
    ], child: MaterialApp(home: Scaffold(body: ValueListenableBuilder<bool>(
      valueListenable: enabled,
      builder: (_, active, _) => TickerMode(enabled: active, child: const PersonSearchPanel()),
    )))));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byKey(const Key('person-search')), 'ficticio');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 100));
    var count = fake.calls.where((c) => c == 'GET /persons').length;
    expect(count, greaterThanOrEqualTo(2));
    await api.postJson('/groups');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(fake.calls.where((c) => c == 'GET /persons').length, count + 1);
    expect(find.text('ficticio'), findsOneWidget);
    enabled.value = false;
    await tester.pump();
    count = fake.calls.where((c) => c == 'GET /persons').length;
    await api.postJson('/groups');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(fake.calls.where((c) => c == 'GET /persons').length, count);
    enabled.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(fake.calls.where((c) => c == 'GET /persons').length, count + 1);
    expect(find.text('ficticio'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    enabled.dispose();
    ws.dispose();
    auth.dispose();
    api.close();
  });
}
