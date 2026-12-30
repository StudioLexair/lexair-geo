import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:lexair_geo/features/admin/admin_repository.dart';

import 'fakes.dart';

void main() {
  test('XML envía parámetros codificados sin mezclarlos con la ruta', () async {
    final fake = FakeApi();
    fake.routes['POST /imports/reclusos-xml'] = (request) {
      expect(request.url.queryParameters['group'], 'B');
      expect(request.url.queryParameters['dryRun'], 'true');
      expect(request.url.queryParameters['filename'], 'fichero & pruebas.xml');
      expect(request.url.queryParameters['geocodeStreets'], 'true');
      expect(request.body, '<xml/>');
      return http.Response(jsonEncode({'dryRun': true}), 200,
          headers: {'content-type': 'application/json'});
    };
    final repo = AdminRepository(fake.client());
    final result = await repo.importReclusosXml('<xml/>',
      group: 'B', dryRun: true, filename: 'fichero & pruebas.xml', geocodeStreets: true);
    expect(result['dryRun'], true);
  });

  test('CSV y XML envían origen y clasificación adicionales sin modificar el contenido', () async {
    final fake = FakeApi();
    for (final path in ['POST /imports/persons', 'POST /imports/reclusos-xml']) {
      fake.routes[path] = (request) {
        expect(request.url.queryParameters['group'], 'A');
        expect(request.url.queryParameters['classification'], 'ESTUDIANTES');
        expect(request.url.queryParameters['dryRun'], 'true');
        return http.Response('{}', 200, headers: {'content-type': 'application/json'});
      };
    }
    final repo = AdminRepository(fake.client());
    await repo.importCsv('csv', group: 'A', classification: 'ESTUDIANTES', dryRun: true, filename: 'f.csv');
    await repo.importReclusosXml('xml', group: 'A', classification: 'ESTUDIANTES', dryRun: true, filename: 'f.xml');
  });

  test('XLSX se envía en binario para revisión sin importarlo', () async {
    final fake = FakeApi();
    fake.routes['POST /imports/spreadsheet-preview'] = (request) {
      expect(request.headers['content-type'], 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      expect(request.bodyBytes, [80, 75, 3, 4]);
      return http.Response(jsonEncode({'sheet': 'Personas', 'csv': 'code', 'sample': [['code']]}), 200,
          headers: {'content-type': 'application/json'});
    };
    final result = await AdminRepository(fake.client()).previewXlsx([80, 75, 3, 4]);
    expect(result['sheet'], 'Personas');
  });


  test('DOCX se envía en binario solo para revisión', () async {
    final fake = FakeApi();
    fake.routes['POST /imports/word-preview'] = (request) {
      expect(request.headers['content-type'], 'application/vnd.openxmlformats-officedocument.wordprocessingml.document');
      expect(request.bodyBytes, [80, 75, 3, 4]);
      return http.Response(jsonEncode({'sheet': 'Tabla de Word', 'csv': 'code', 'sample': [['code']]}), 200,
          headers: {'content-type': 'application/json'});
    };
    final result = await AdminRepository(fake.client()).previewWord([80, 75, 3, 4]);
    expect(result['sheet'], 'Tabla de Word');
  });


  test('XLS binario se envía a revisión con su tipo de contenido', () async {
    final fake = FakeApi();
    fake.routes['POST /imports/xls-preview'] = (request) {
      expect(request.headers['content-type'], 'application/vnd.ms-excel');
      expect(request.bodyBytes, [208, 207, 17, 224]);
      return http.Response(jsonEncode({'sheet': 'Hoja XLS', 'csv': 'code', 'sample': [['code']]}), 200,
          headers: {'content-type': 'application/json'});
    };
    final result = await AdminRepository(fake.client()).previewXls([208, 207, 17, 224]);
    expect(result['sheet'], 'Hoja XLS');
  });

  test('PDF se envía en binario solo para revisión', () async {
    final fake = FakeApi();
    fake.routes['POST /imports/pdf-preview'] = (request) {
      expect(request.headers['content-type'], 'application/pdf');
      expect(request.bodyBytes, [37, 80, 68, 70, 45]);
      return http.Response(jsonEncode({'sheet': 'Tabla de PDF', 'csv': 'code', 'sample': [['code']]}), 200,
          headers: {'content-type': 'application/json'});
    };
    final result = await AdminRepository(fake.client()).previewPdf([37, 80, 68, 70, 45]);
    expect(result['sheet'], 'Tabla de PDF');
  });

}
