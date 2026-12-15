import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:lexair_geo/core/app_services.dart';
import 'package:lexair_geo/core/config/app_config.dart';
import 'package:lexair_geo/core/config/config_store.dart';
import 'package:lexair_geo/core/theme/app_theme.dart';
import 'package:lexair_geo/features/geocoding/geocoding_repository.dart';
import 'package:lexair_geo/features/map/map_repository.dart';
import 'package:lexair_geo/features/map/workspace_controller.dart';
import 'package:lexair_geo/features/personnel/personnel_repository.dart';
import 'package:lexair_geo/features/passes/passes_repository.dart';
import 'package:lexair_geo/features/persons/persons_repository.dart';
import 'package:lexair_geo/features/persons/person.dart';
import 'package:lexair_geo/features/quality/duplicate_comparison_dialog.dart';
import 'package:lexair_geo/features/quality/quality_panel.dart';
import 'package:lexair_geo/features/quality/quality_repository.dart';
import 'package:lexair_geo/features/zones/zones_repository.dart';
import 'package:provider/provider.dart';

import 'fakes.dart';

Map<String, dynamic> _personJson(String id, String code, String fullName) {
  final parts = fullName.split(' ');
  return {
    'id': id,
    'code': code,
    'givenNames': parts.first,
    'familyNames': parts.skip(1).join(' '),
    'groups': ['B'],
    'isActive': true,
    'isSynthetic': true,
    'visibility': 'normal',
    'consentStatus': 'granted',
    'dataSource': 'pruebas',
    'location': {
      'precisionLevel': 'high',
      'validationStatus': 'pending',
      'addressGranularity': 'dwelling',
      'coordSource': 'map_pick',
      'exact': true,
      'lat': 22.4000,
      'lon': -79.9300,
      'addressText': 'Calle Una 1',
      'municipality': 'Santa Clara',
    },
  };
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
  test('QualitySummary parsea conteos y desgloses', () {
    final s = QualitySummary.fromJson({
      'total': 10,
      'withLocation': 8,
      'validated': 6,
      'pending': 2,
      'rejected': 0,
      'missingPhone': 3,
      'missingAddress': 1,
      'missingPhoto': 4,
      'noLocation': 2,
      'duplicatePairs': 1,
      'pendingByMunicipality': [
        {'municipalityId': 7, 'name': 'Santa Clara', 'n': 2},
      ],
      'pendingBySource': [
        {'coordSource': 'map_pick', 'n': 2},
      ],
      'pendingByAge': {'lt8': 1, '8to30': 1, 'gt30': 0},
      'failedImportJobs30d': 0,
      'importErrorRows30d': 0,
    });
    expect(s.validated, 6);
    expect(s.missingPhone, 3);
    expect(s.pendingByMunicipality.single.name, 'Santa Clara');
    expect(s.pendingByAge8to30, 1);
    expect(s.failedImportJobs30d, 0);
    final restricted = QualitySummary.fromJson({
      'failedImportJobs30d': null,
      'importErrorRows30d': null,
    });
    expect(restricted.failedImportJobs30d, isNull);
    expect(restricted.importErrorRows30d, isNull);
  });

  testWidgets('la comparación permite seleccionar en una ventana pequeña sin desbordar', (tester) async {
    tester.view.physicalSize = const Size(480, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = FakeApi();
    fake.routes['GET /quality/duplicates/review'] = (_) => http.Response(jsonEncode({
      'canMerge': false, 'complete': false, 'reviewFlags': [], 'plan': null,
      'fields': [
        {'field': 'phone', 'a': '555', 'b': null, 'different': true, 'comparison': 'only-a'},
      ],
      'a': {'hasPhoto': false, 'hasLocation': false, 'hasInmate': false,
        'zoneCount': 0, 'relatedPassCount': 0},
      'b': {'hasPhoto': false, 'hasLocation': false, 'hasInmate': false,
        'zoneCount': 0, 'relatedPassCount': 0},
    }), 200, headers: {'content-type': 'application/json'});
    final pair = DuplicatePair(score: 90, reasons: const [],
      a: Person.fromJson(_personJson('p-1', 'TST-D1', 'María Pérez')),
      b: Person.fromJson(_personJson('p-2', 'TST-D2', 'Maria Perez')));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: DuplicateComparisonDialog(pair: pair, repo: QualityRepository(fake.client()))),
    ));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('quality-simulate-b')));
    await tester.tap(find.byKey(const Key('quality-simulate-b')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('quality-server-review')));
    await tester.tap(find.byKey(const Key('quality-server-review')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('quality-review-only-differences')));
    await tester.tap(find.byKey(const Key('quality-review-only-differences')));
    await tester.pump();
    expect(find.text('Solo A tiene dato'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('quality-compare-close')), findsOneWidget);
  });

  testWidgets('el tablero enlaza a la lista de faltas y al informe de duplicados',
      (tester) async {
    tester.view.physicalSize = const Size(600, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fake = FakeApi();
    String? lastKind;
    fake.routes['GET /quality/summary'] = (_) => http.Response(
        jsonEncode({
          'total': 10,
          'withLocation': 8,
          'validated': 6,
          'pending': 2,
          'rejected': 1,
          'missingPhone': 3,
          'missingAddress': 1,
          'missingPhoto': 4,
          'noLocation': 2,
          'duplicatePairs': 1,
          'pendingByMunicipality': [
            {'municipalityId': 7, 'name': 'Santa Clara', 'n': 2},
          ],
          'pendingBySource': [
            {'coordSource': 'map_pick', 'n': 2},
          ],
          'pendingByAge': {'lt8': 1, '8to30': 1, 'gt30': 0},
          'failedImportJobs30d': 0,
          'importErrorRows30d': 0,
        }),
        200,
        headers: {'content-type': 'application/json'});
    fake.routes['GET /quality/persons'] = (req) {
      lastKind = req.url.queryParameters['kind'];
      return http.Response(
          jsonEncode({
            'items': [_personJson('p-3', 'TST-3', 'Carlos Ruiz')],
            'page': 1,
            'pageSize': 50,
            'total': 1,
            'totalIsCapped': false,
          }),
          200,
          headers: {'content-type': 'application/json'});
    };
    fake.routes['GET /quality/duplicates'] = (_) => http.Response(
        jsonEncode({
          'items': [
            {
              'score': 92,
              'reasons': ['same-phone', 'similar-name'],
              'a': _personJson('p-1', 'TST-D1', 'María Pérez'),
              'b': _personJson('p-2', 'TST-D2', 'Maria Perez'),
            },
          ],
          'page': 1,
          'pageSize': 50,
          'total': 1,
          'totalIsCapped': false,
        }),
        200,
        headers: {'content-type': 'application/json'});

    String? reviewQuery;
    fake.routes['GET /quality/duplicates/review'] = (req) {
      final survivor = req.url.queryParameters['survivor'];
      reviewQuery = '${req.url.queryParameters['a']},${req.url.queryParameters['b']},$survivor';
      return http.Response(jsonEncode({
        'canMerge': false,
        'complete': false,
        if (survivor != null) 'plan': {
          'survivorId': survivor, 'hypothetical': true, 'canExecute': false,
          'groupsToReview': ['A', 'B'], 'photo': survivor == 'p-1' ? 'survivor-only' : 'other-only',
          'location': 'both', 'inmate': survivor == 'p-2' ? 'survivor-only' : 'other-only',
        },
        'reviewFlags': ['both-locations', 'related-passes'],
        'fields': [
          {'field': 'phone', 'a': '5550000', 'b': '5559999', 'different': true,
            'comparison': 'different'},
          {'field': 'data_source', 'a': 'MISMO-ORIGEN-SERVIDOR', 'b': 'MISMO-ORIGEN-SERVIDOR',
            'different': false, 'comparison': 'same'},
          {'field': 'notes', 'a': 'Nota solo A', 'b': null, 'different': true, 'comparison': 'only-a'},
          {'field': 'cdr', 'a': null, 'b': 'CDR solo B', 'different': true, 'comparison': 'only-b'},
          {'field': 'retention_until', 'a': null, 'b': null, 'different': false,
            'comparison': 'both-missing'},
          // Un servidor anterior no envía la clasificación: no ocultar por error.
          {'field': 'defense_zone', 'a': 'Legado', 'b': 'Legado', 'different': false},
        ],
        'a': {'hasPhoto': true, 'hasLocation': true, 'hasInmate': false,
          'zoneCount': 0, 'relatedPassCount': 1},
        'b': {'hasPhoto': false, 'hasLocation': true, 'hasInmate': true,
          'zoneCount': 2, 'relatedPassCount': 1},
      }), 200, headers: {'content-type': 'application/json'});
    };

    final services = AppServices(
        config: const AppConfig(serverUrl: 'https://geo.test'),
        api: fake.client(),
        configStore: ConfigStore());
    final ws = _controller(fake);
    addTearDown(ws.dispose);

    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<AppServices>.value(value: services),
        ChangeNotifierProvider<WorkspaceController>.value(value: ws),
      ],
      child: MaterialApp(
        theme: buildLexairTheme(),
        home: const Scaffold(body: QualityPanel()),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('quality-card-verified')), findsOneWidget);
    expect(find.text('75 %'), findsOneWidget);
    expect(find.byKey(const Key('quality-card-duplicates')), findsOneWidget);
    expect(find.text('Pendientes por municipio'), findsOneWidget);

    // La cifra «Sin teléfono» abre su lista accionable.
    await tester.tap(find.byKey(const Key('quality-card-missing-phone')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(lastKind, 'missing-phone');
    expect(find.byKey(const Key('quality-person-p-3')), findsOneWidget);
    expect(find.text('Carlos Ruiz'), findsOneWidget);

    await tester.tap(find.byKey(const Key('quality-back')));
    await tester.pump();

    // El informe de duplicados muestra puntuación, motivos y ambas fichas.
    await tester.tap(find.byKey(const Key('quality-card-duplicates')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('quality-pair-TST-D1-TST-D2')), findsOneWidget);
    expect(find.textContaining('92 % coincidencia'), findsOneWidget);
    expect(find.text('Mismo teléfono'), findsOneWidget);
    expect(find.byKey(const Key('quality-duplicates-note')), findsOneWidget);

    // Comparación preliminar sin escritura ni promesa de fusión.
    await tester.tap(find.byKey(const Key('quality-pair-compare-TST-D1-TST-D2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quality-compare-dialog')), findsOneWidget);
    expect(find.byKey(const Key('quality-compare-limitations')), findsOneWidget);
    expect(find.text('Valores distintos'), findsWidgets);
    expect(find.textContaining('A: TST-D1'), findsWidgets);
    expect(find.textContaining('B: TST-D2'), findsWidgets);
    await tester.tap(find.byKey(const Key('quality-simulate-b')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('quality-server-review')));
    await tester.pumpAndSettle();
    expect(reviewQuery, 'p-1,p-2,p-2');
    expect(find.byKey(const Key('quality-hypothetical-plan')), findsOneWidget);
    expect(find.textContaining('ficha B propuesta como principal'), findsOneWidget);
    expect(find.text('Foto: Solo la otra ficha'), findsOneWidget);
    expect(find.byKey(const Key('quality-server-review-result')), findsOneWidget);
    expect(find.textContaining('Pases relacionados: 1'), findsWidgets);
    expect(find.textContaining('Ambas fichas tienen ubicación'), findsOneWidget);
    expect(find.textContaining('Hay pases relacionados'), findsOneWidget);
    expect(find.text('A: 5550000'), findsOneWidget);
    expect(find.text('B: 5559999'), findsOneWidget);
    expect(find.text('4 de 6 campos visibles requieren revisión'), findsOneWidget);
    expect(find.text('Solo A tiene dato'), findsOneWidget);
    expect(find.text('Solo B tiene dato'), findsOneWidget);
    expect(find.text('Sin datos en ambas'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('quality-review-only-differences')));
    await tester.tap(find.byKey(const Key('quality-review-only-differences')));
    await tester.pump();
    expect(find.text('A: MISMO-ORIGEN-SERVIDOR'), findsNothing);
    expect(find.text('Sin datos en ambas'), findsNothing);
    expect(find.text('A: Legado'), findsOneWidget);
    expect(find.text('A: Nota solo A'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('quality-simulate-a')));
    await tester.tap(find.byKey(const Key('quality-simulate-a')));
    await tester.pump();
    expect(find.byKey(const Key('quality-hypothetical-plan')), findsNothing);
    await tester.tap(find.byKey(const Key('quality-server-review')));
    await tester.pumpAndSettle();
    expect(reviewQuery, 'p-1,p-2,p-1');
    expect(find.textContaining('ficha A propuesta como principal'), findsOneWidget);
    expect(find.text('Foto: Solo la ficha propuesta'), findsOneWidget);
    await tester.tap(find.byKey(const Key('quality-compare-close')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('quality-pair-open-b-p-2')));
    await tester.pump();
    expect(ws.selected?.id, 'p-2');
    expect(ws.tab, ToolTab.persons);
  });
}
