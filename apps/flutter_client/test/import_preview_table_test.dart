import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lexair_geo/features/admin/sections/import_preview_table.dart';

void main() {
  testWidgets('permite revisar todas las páginas y reinicia al cambiar el documento', (tester) async {
    final rows = <List<String>>[
      ['code', 'given_names'],
      for (var i = 0; i < 45; i++) ['F-$i', 'Ficticia $i'],
    ];
    Widget app(List<List<String>> data) => MaterialApp(home: Scaffold(body: ListView(children: [
      ImportPreviewTable(rows: data, label: 'Hoja ficticia'),
    ])));
    await tester.pumpWidget(app(rows));
    expect(find.textContaining('filas 1–20 de 45'), findsOneWidget);
    expect(find.text('F-0'), findsOneWidget);
    expect(find.text('F-20'), findsNothing);
    final next = find.byKey(const Key('import-preview-next'));
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.textContaining('filas 21–40 de 45'), findsOneWidget);
    expect(find.text('F-20'), findsOneWidget);
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.textContaining('filas 41–45 de 45'), findsOneWidget);
    expect(find.text('F-44'), findsOneWidget);
    expect(tester.widget<TextButton>(next).onPressed, isNull);
    final previous = find.byKey(const Key('import-preview-previous'));
    await tester.ensureVisible(previous);
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(find.textContaining('filas 21–40 de 45'), findsOneWidget);
    await tester.pumpWidget(app([['code', 'given_names'], ['NUEVA', 'Ficticia']]));
    expect(find.textContaining('filas 1–1 de 1'), findsOneWidget);
    expect(find.text('NUEVA'), findsOneWidget);
    expect(tester.widget<TextButton>(find.byKey(const Key('import-preview-previous'))).onPressed, isNull);
  });
}
