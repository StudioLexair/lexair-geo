import 'package:flutter/material.dart';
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
    expect(find.textContaining('no guarda valores anteriores'), findsOneWidget);
    await tester.tap(find.byKey(const Key('person-history-load')));
    await tester.pumpAndSettle();
    expect(fake.calls, ['GET /persons/p1/history']);
    expect(find.text('Edición de datos'), findsOneWidget);
    expect(find.textContaining('admin-ficticio'), findsOneWidget);
    expect(find.textContaining('nombres, notas'), findsOneWidget);
  });
}
