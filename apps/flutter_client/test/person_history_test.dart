import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_test/flutter_test.dart';
import 'package:lexair_geo/features/persons/person_history_panel.dart';
import 'package:lexair_geo/features/persons/persons_repository.dart';

import 'fakes.dart';

void main() {
  testWidgets('el historial se consulta solo al pedirlo y muestra metadatos sin valores previos', (tester) async {
    final fake = FakeApi();
    fake.on('GET /persons/p1/history', {'truncated': false, 'items': [
      {'action': 'person.update', 'actor': 'admin-ficticio', 'occurredAt': '2026-01-01T12:00:00Z',
        'fields': ['givenNames', 'notes']},
    ]});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: PersonHistoryPanel(personId: 'p1', repo: PersonsRepository(fake.client())),
    ))));
    expect(fake.calls, isEmpty);
    expect(find.textContaining('No guarda valores anteriores'), findsOneWidget);
    await tester.tap(find.byKey(const Key('person-history-load')));
    await tester.pumpAndSettle();
    expect(fake.calls, ['GET /persons/p1/history']);
    expect(find.text('Edición de datos'), findsOneWidget);
    expect(find.textContaining('admin-ficticio'), findsOneWidget);
    expect(find.textContaining('nombres, notas'), findsOneWidget);
  });

  testWidgets('permite consultar páginas anteriores y volver a las recientes', (tester) async {
    final fake = FakeApi();
    fake.routes['GET /persons/p1/history'] = (req) {
      final old = req.url.queryParameters.containsKey('beforeId');
      return http.Response(jsonEncode({'truncated': !old, 'nextBeforeId': old ? null : '42', 'items': [
        {'action': old ? 'person.create' : 'location.set', 'actor': 'prueba',
          'occurredAt': '2026-01-01T12:00:00Z', 'fields': []},
      ]}), 200, headers: {'content-type': 'application/json'});
    };
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: PersonHistoryPanel(personId: 'p1', repo: PersonsRepository(fake.client())),
    ))));
    await tester.tap(find.byKey(const Key('person-history-load')));
    await tester.pumpAndSettle();
    expect(find.text('Ubicación actualizada'), findsOneWidget);
    await tester.tap(find.byKey(const Key('person-history-older')));
    await tester.pumpAndSettle();
    expect(find.text('Ficha creada'), findsOneWidget);
    expect(find.byKey(const Key('person-history-older')), findsNothing);
    await tester.tap(find.byKey(const Key('person-history-recent')));
    await tester.pumpAndSettle();
    expect(find.text('Ubicación actualizada'), findsOneWidget);
  });

}
