import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lexair_geo/core/net/api_client.dart';

void main() {
  test('notifica solo escrituras aceptadas y no incluye datos de la petición', () async {
    final api = ApiClient(baseUrl: 'https://geo.test/api/v1', client: MockClient((req) async {
      if (req.url.path.endsWith('/rechazada')) {
        return http.Response(jsonEncode({'message': 'Error ficticio'}), 403);
      }
      return http.Response('{}', 200, headers: {'content-type': 'application/json'});
    }));
    var changes = 0;
    final sub = api.dataChanges.listen((_) => changes++);
    await api.getJson('/persons');
    await api.postJson('/persons/duplicate-suggestions', {'givenNames': 'Nombre ficticio'});
    await api.postJson('/persons/batch-preview', {'ids': <String>[]});
    await api.postBytes('/imports/spreadsheet-preview', [1, 2, 3], 'application/octet-stream');
    await api.postJson('/auth/login', {'password': 'contraseña ficticia'});
    await expectLater(api.postJson('/rechazada'), throwsA(isA<Exception>()));
    await Future<void>.delayed(Duration.zero);
    expect(changes, 0);
    await api.postJson('/persons', {'name': 'Nombre ficticio'});
    await api.putBytes('/persons/id-ficticio/photo', [1, 2, 3], 'image/png');
    await api.postText('/imports/persons', 'ejemplo', 'text/csv', {'dryRun': 'true'});
    await Future<void>.delayed(Duration.zero);
    expect(changes, 3);
    await sub.cancel();
    api.close();
  });
}
