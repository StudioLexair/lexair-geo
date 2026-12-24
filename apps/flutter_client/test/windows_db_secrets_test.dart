import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lexair_geo/core/runtime/windows_db_secrets.dart';
import 'package:lexair_geo/core/runtime/windows_dpapi.dart';

void main() {
  test('almacena claves cifradas diferentes y no las reemplaza', () async {
    if (!Platform.isWindows) return;
    final dir = await Directory.systemTemp.createTemp('vigia-secretos-ci-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}\\base.dpapi');
    final store = WindowsDbSecretStore(file, WindowsDpapi());
    final created = await store.create();
    expect(created.owner, isNot(created.api));
    final ciphertext = await file.readAsBytes();
    expect(utf8.decode(ciphertext, allowMalformed: true), isNot(contains(created.owner)));
    expect(utf8.decode(ciphertext, allowMalformed: true), isNot(contains(created.api)));
    final opened = await store.read();
    expect(opened.owner, created.owner);
    expect(opened.api, created.api);
    await expectLater(store.create(), throwsA(isA<FileSystemException>()));
    expect(await file.readAsBytes(), ciphertext);
  });

  test('archivo perdido o dañado no provoca regeneración', () async {
    if (!Platform.isWindows) return;
    final dir = await Directory.systemTemp.createTemp('vigia-secretos-dano-ci-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}\\base.dpapi');
    final store = WindowsDbSecretStore(file, WindowsDpapi());
    await expectLater(store.read(), throwsA(isA<FileSystemException>()));
    await file.writeAsBytes([1, 2, 3, 4]);
    await expectLater(store.read(), throwsA(isA<FileSystemException>()));
    expect(await file.readAsBytes(), [1, 2, 3, 4]);
  });
}
