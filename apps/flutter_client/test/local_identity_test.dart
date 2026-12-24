import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:lexair_geo/core/runtime/local_identity.dart';

void main() {
  test('acepta solo una respuesta calculada con el secreto y desafío del arranque', () async {
    const secret = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    String? seenPath;
    server.listen((req) async {
      seenPath = req.uri.toString();
      final nonce = req.uri.queryParameters['nonce'] ?? '';
      final proof = crypto.Hmac(crypto.sha256, utf8.encode(secret))
          .convert(utf8.encode('vigia-local:$nonce')).toString();
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({'proof': proof}));
      await req.response.close();
    });
    final url = 'http://127.0.0.1:${server.port}';
    expect(await verificarApiPropia(url, secret), isTrue);
    expect(seenPath, isNot(contains(secret)));
    expect(await verificarApiPropia(url, 'diferente'), isFalse);
  });

  test('un servidor desconocido que responde 200 no se acepta', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      req.response.headers.contentType = ContentType.json;
      req.response.write('{"status":"ok"}');
      await req.response.close();
    });
    expect(await verificarApiPropia('http://127.0.0.1:${server.port}', 'clave-ficticia'), isFalse);
  });
}
