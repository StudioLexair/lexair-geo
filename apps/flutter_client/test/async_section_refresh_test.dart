import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lexair_geo/core/net/api_exception.dart';
import 'package:lexair_geo/features/admin/admin_widgets.dart';

void main() {
  testWidgets('cambio durante consulta descarta la respuesta vieja y no solapa', (tester) async {
    final changes = StreamController<void>.broadcast();
    final requests = <Completer<String>>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AsyncSection<String>(
      title: 'Prueba', changes: changes.stream,
      load: () { final c = Completer<String>(); requests.add(c); return c.future; },
      builder: (_, value, _) => Text(value),
    ))));
    await tester.pump(const Duration(milliseconds: 1));
    expect(requests, hasLength(1));
    changes.add(null);
    await tester.pump();
    expect(requests, hasLength(1));
    requests[0].complete('datos anteriores');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(requests, hasLength(2));
    expect(find.text('datos anteriores'), findsNothing);
    requests[1].complete('datos confirmados');
    await tester.pump();
    await tester.pump();
    expect(find.text('datos confirmados'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await changes.close();
  });

  testWidgets('espera a que cierre el formulario antes de refrescar', (tester) async {
    final changes = StreamController<void>.broadcast();
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AsyncSection<String>(
      title: 'Prueba', changes: changes.stream,
      load: () async => 'lectura ${++calls}',
      builder: (context, value, _) => Column(children: [
        Text(value),
        TextButton(onPressed: () => showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
          content: const TextField(key: Key('formulario')),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cerrar'))],
        )), child: const Text('Abrir')),
      ]),
    ))));
    await tester.pumpAndSettle();
    expect(calls, 1);
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('formulario')), 'trabajo sin guardar');
    changes.add(null);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(calls, 1);
    expect(find.text('trabajo sin guardar'), findsOneWidget);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(calls, 2);
    expect(find.text('lectura 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await changes.close();
  });

  testWidgets('si pierde permiso oculta los datos anteriores', (tester) async {
    final changes = StreamController<void>.broadcast();
    var denied = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AsyncSection<String>(
      changes: changes.stream,
      load: () async {
        if (denied) throw const ApiException(statusCode: 403, code: 'FORBIDDEN', message: 'Sin permiso');
        return 'dato protegido ficticio';
      },
      builder: (_, value, _) => Text(value),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('dato protegido ficticio'), findsOneWidget);
    denied = true;
    changes.add(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(find.text('dato protegido ficticio'), findsNothing);
    expect(find.text('Sin permiso'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await changes.close();
  });
}
