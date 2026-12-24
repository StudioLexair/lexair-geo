import 'dart:io';

/// Valida consultas previas al arranque sin confundir un fallo con datos ausentes.
/// No incluye la salida de psql en errores: podría contener datos privados.
String _salidaExitosa(ProcessResult result, String operacion) {
  if (result.exitCode != 0) {
    throw StateError('No se pudo $operacion (psql: código ${result.exitCode}).');
  }
  return result.stdout.toString().trim();
}

bool existeBaseLocal(ProcessResult result) {
  final value = _salidaExitosa(result, 'comprobar la base local');
  if (value == '') return false;
  if (value == '1') return true;
  throw StateError('Respuesta inesperada al comprobar la base local.');
}

int contarFilasLocal(ProcessResult result, String operacion) {
  final value = _salidaExitosa(result, operacion);
  if (!RegExp(r'^\d+$').hasMatch(value)) {
    throw StateError('Respuesta inesperada al $operacion.');
  }
  final count = int.tryParse(value);
  if (count == null) throw StateError('Respuesta inesperada al $operacion.');
  return count;
}
