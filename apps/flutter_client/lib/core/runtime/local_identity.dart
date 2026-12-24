import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;

/// Comprueba el proceso API lanzado por esta instancia, no la identidad de un
/// servicio remoto ni la seguridad frente a un usuario con acceso al proceso.
Future<bool> verificarApiPropia(String url, String secret) async {
  final random = Random.secure();
  final nonce = List<int>.generate(16, (_) => random.nextInt(256))
      .map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 3)
    ..findProxy = (_) => 'DIRECT';
  try {
    final uri = Uri.parse('$url/api/v1/health/instance').replace(queryParameters: {'nonce': nonce});
    final req = await client.getUrl(uri);
    final res = await req.close().timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) return false;
    final bytes = await res.fold<List<int>>(<int>[], (acc, chunk) {
      if (acc.length + chunk.length > 1024) throw const FormatException('Respuesta demasiado grande');
      return acc..addAll(chunk);
    }).timeout(const Duration(seconds: 5));
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic> || decoded['proof'] is! String) return false;
    final proof = decoded['proof'] as String;
    final expected = crypto.Hmac(crypto.sha256, utf8.encode(secret))
        .convert(utf8.encode('vigia-local:$nonce')).toString();
    if (proof.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < expected.length; i++) {
      diff |= proof.codeUnitAt(i) ^ expected.codeUnitAt(i);
    }
    return diff == 0;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}
