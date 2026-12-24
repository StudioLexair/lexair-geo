import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'runtime_secrets.dart';
import 'windows_dpapi.dart';

class LocalDbSecrets {
  const LocalDbSecrets({required this.owner, required this.api});
  final String owner;
  final String api;
}

/// Almacén DPAPI para dos credenciales locales distintas.
/// Una clave perdida o un archivo incompleto se notifican, nunca se regeneran
/// automáticamente: hacerlo podría dejar una base existente inaccesible.
class WindowsDbSecretStore {
  WindowsDbSecretStore(this.file, this.dpapi);
  final File file;
  final WindowsDpapi dpapi;

  Future<LocalDbSecrets> read() async {
    if (!await file.exists()) throw const FileSystemException('Falta el secreto local de la base');
    try {
      final size = await file.length();
      if (size <= 0 || size > 65536) throw const FormatException();
      final encrypted = await file.readAsBytes();
      if (encrypted.isEmpty || encrypted.length > 65536) throw const FormatException();
      final plain = dpapi.unprotect(encrypted);
      try {
        final decoded = jsonDecode(utf8.decode(plain, allowMalformed: false));
        if (decoded is! Map<String, dynamic> || decoded['version'] != 1 ||
            decoded['owner'] is! String || decoded['api'] is! String) {
          throw const FormatException();
        }
        final owner = decoded['owner'] as String;
        final api = decoded['api'] as String;
        final valid = RegExp(r'^[A-Za-z0-9_-]{64}$');
        if (!valid.hasMatch(owner) || !valid.hasMatch(api) || owner == api) throw const FormatException();
        return LocalDbSecrets(owner: owner, api: api);
      } finally {
        plain.fillRange(0, plain.length, 0);
      }
    } catch (_) {
      throw const FileSystemException('No se pudo abrir el secreto de la base con el usuario actual de Windows');
    }
  }

  /// Crea una sola vez. Si ya existe (incluso incompleto), falla sin sustituirlo.
  Future<LocalDbSecrets> create() async {
    final result = LocalDbSecrets(owner: generarSecretoSesion(), api: generarSecretoSesion());
    final plain = Uint8List.fromList(utf8.encode(jsonEncode({
      'version': 1, 'owner': result.owner, 'api': result.api,
    })));
    late final Uint8List encrypted;
    try {
      encrypted = dpapi.protect(plain);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
    await file.parent.create(recursive: true);
    await file.create(exclusive: true);
    try {
      await file.writeAsBytes(encrypted, flush: true);
    } catch (_) {
      // No borrar ni reemplazar un archivo incompleto: requiere revisión.
      throw const FileSystemException('No se pudo guardar el secreto local de la base');
    }
    return result;
  }
}
