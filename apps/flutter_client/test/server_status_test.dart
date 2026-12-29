import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lexair_geo/features/admin/admin_repository.dart';
import 'package:lexair_geo/features/admin/sections/overview_sections.dart';

import 'fakes.dart';

void main() {
  testWidgets('estado muestra métricas y proporciones reales', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeApi();
    fake.on('GET /admin/status', {
      'api': {'uptimeS': 120, 'memory': {'rssMb': 100, 'heapUsedMb': 40},
        'pool': {'total': 5, 'idle': 3, 'waiting': 1}},
      'database': {'ok': true, 'latencyMs': 7, 'size_bytes': '10485760',
        'connections': 4, 'max_connections': '100'},
      'tiles': {'ok': false, 'detail': 'no disponible'},
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ServerStatusSection(repo: AdminRepository(fake.client())))));
    await tester.pumpAndSettle();
    expect(find.text('10.0 MiB'), findsOneWidget);
    expect(find.text('7 ms'), findsOneWidget);
    expect(find.text('No disponible'), findsOneWidget);
    expect(find.text('2 ocupadas de 5 · 3 libres'), findsOneWidget);
    final bars = tester.widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).toList();
    expect(bars.length, 2);
    expect(bars[0].value, closeTo(0.4, 0.001));
    expect(bars[1].value, closeTo(0.04, 0.001));
    expect(find.textContaining('otras bases también usan el límite'), findsOneWidget);
  });

  testWidgets('estado no inventa proporciones si faltan datos', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeApi();
    fake.on('GET /admin/status', {'api': {}, 'database': {'ok': false}, 'tiles': {}});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ServerStatusSection(repo: AdminRepository(fake.client())))));
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Sin datos suficientes para calcular la proporción'), findsNWidgets(2));
    expect(find.text('No disponible'), findsOneWidget);
  });
}
