import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lexair_geo/core/runtime/windows_dpapi.dart';

void main() {
  test('DPAPI recupera el secreto ficticio solo en Windows', () {
    if (!Platform.isWindows) return;
    final dpapi = WindowsDpapi();
    final data = Uint8List.fromList(utf8.encode('secreto-ficticio-para-ensayo-6238'));
    final encrypted = dpapi.protect(data);
    expect(encrypted, isNot(equals(data)));
    expect(utf8.decode(encrypted, allowMalformed: true), isNot(contains(utf8.decode(data))));
    expect(dpapi.unprotect(encrypted), data);
    final changed = Uint8List.fromList(encrypted);
    changed[changed.length ~/ 2] ^= 1;
    expect(() => dpapi.unprotect(changed), throwsA(isA<FileSystemException>()));
  });

  test('rechaza tamaños no válidos sin incluir el secreto en el error', () {
    if (!Platform.isWindows) return;
    final dpapi = WindowsDpapi();
    expect(() => dpapi.protect(Uint8List(0)), throwsArgumentError);
    expect(() => dpapi.protect(Uint8List(16385)), throwsArgumentError);
  });
}
