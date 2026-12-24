import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lexair_geo/core/runtime/local_db_checks.dart';

ProcessResult resultado(int code, String output, [String error = '']) =>
    ProcessResult(1, code, output, error);

void main() {
  test('solo considera ausente una base si la consulta terminó bien y vacía', () {
    expect(existeBaseLocal(resultado(0, ' \n')), isFalse);
    expect(existeBaseLocal(resultado(0, '1\n')), isTrue);
    expect(() => existeBaseLocal(resultado(1, '', 'falló conexión')), throwsStateError);
    expect(() => existeBaseLocal(resultado(0, '2')), throwsStateError);
  });

  test('rechaza errores y recuentos inválidos sin imprimir la salida privada', () {
    expect(contarFilasLocal(resultado(0, '42\n'), 'consultar filas'), 42);
    for (final value in ['', '-1', 'dos', '1\n2']) {
      expect(() => contarFilasLocal(resultado(0, value), 'consultar filas'), throwsStateError);
    }
    expect(
      () => contarFilasLocal(resultado(1, '', 'dato ficticio privado'), 'consultar filas'),
      throwsA(isA<StateError>().having((e) => e.message, 'mensaje', isNot(contains('dato ficticio privado')))),
    );
  });
}
