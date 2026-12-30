import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'api_exception.dart';

typedef Json = Map<String, dynamic>;

/// Cliente REST de `/api/v1`. Todas las peticiones pasan por aquí: el
/// cliente nunca accede a PostgreSQL directamente.
class ApiClient {
  ApiClient({required this.baseUrl, required http.Client client}) : _client = client; // ignore: prefer_initializing_formals

  final String baseUrl;
  final http.Client _client;
  final StreamController<void> _dataChanges = StreamController<void>.broadcast();

  /// Señal local sin datos personales después de una escritura HTTP confirmada.
  /// No informa sobre cambios hechos desde otros clientes.
  Stream<void> get dataChanges => _dataChanges.stream;

  /// Token de sesión, solo en memoria (nunca se persiste en disco).
  String? token;
  void Function()? onUnauthorized;

  static const _timeout = Duration(seconds: 20);


  Map<String, String> get authHeaders => {
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Uri uri(String path, [Map<String, Object?>? query]) {
    final q = <String, Object?>{};
    query?.forEach((k, v) {
      if (v is List) {
        if (v.isNotEmpty) q[k] = v.map((e) => '$e').toList(); // parámetro repetido
      } else if (v != null && '$v'.isNotEmpty) {
        q[k] = '$v';
      }
    });
    return Uri.parse('$baseUrl$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  Future<Json> getJson(String path, [Map<String, Object?>? query]) =>
      _send('GET', uri(path, query));
  /// Consulta con límite explícito para pantallas de estado.
  Future<Json> getJsonWithTimeout(String path, Duration timeout) =>
      _send('GET', uri(path), timeout: timeout);
  Future<Json> postJson(String path, [Object? body, Map<String, Object?>? query]) =>
      _send('POST', uri(path, query), body: body);
  Future<Json> putJson(String path, Object? body) => _send('PUT', uri(path), body: body);
  Future<Json> patchJson(String path, Object? body) => _send('PATCH', uri(path), body: body);
  Future<Json> deleteJson(String path) => _send('DELETE', uri(path));

  /// Envío de texto (CSV) con su propio Content-Type.
  Future<Json> postText(String path, String text, String contentType, Map<String, Object?> query,
          {Duration? timeout}) =>
      _send('POST', uri(path, query), rawBody: text, contentType: contentType, timeout: timeout);

  /// Descarga binaria (p. ej. la foto de una persona). null si no existe (404).
  Future<Uint8List?> getBytes(String path, [Map<String, Object?>? query]) async {
    final res = await _raw('GET', uri(path, query));
    if (res.statusCode == 404) return null;
    _throwIfError(res);
    return res.bodyBytes;
  }

  /// Subida binaria (p. ej. la foto) con su propio Content-Type.
  Future<Json> putBytes(String path, List<int> bytes, String contentType) async {
    final res = await _raw('PUT', uri(path), binaryBody: bytes, contentType: contentType);
    _throwIfError(res);
    if (res.bodyBytes.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    return decoded is Json ? decoded : <String, dynamic>{'items': decoded};
  }

  /// Envío binario para previsualizar un archivo sin escribir registros.
  Future<Json> postBytes(String path, List<int> bytes, String contentType) async {
    final res = await _raw('POST', uri(path), binaryBody: bytes, contentType: contentType,
        timeout: const Duration(seconds: 60));
    _throwIfError(res);
    if (res.bodyBytes.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    return decoded is Json ? decoded : <String, dynamic>{'items': decoded};
  }

  /// Descarga binaria/texto (exportaciones CSV).
  Future<String> getText(String path, [Map<String, Object?>? query]) async {
    final res = await _raw('GET', uri(path, query));
    _throwIfError(res);
    return utf8.decode(res.bodyBytes);
  }

  Future<Json> _send(
    String method,
    Uri url, {
    Object? body,
    String? rawBody,
    String contentType = 'application/json',
    Duration? timeout,
  }) async {
    final res = await _raw(
      method,
      url,
      body: rawBody ?? (body == null ? null : jsonEncode(body)),
      contentType: contentType,
      timeout: timeout,
    );
    _throwIfError(res);
    if (res.bodyBytes.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    return decoded is Json ? decoded : <String, dynamic>{'items': decoded};
  }

  Future<http.Response> _raw(
    String method,
    Uri url, {
    String? body,
    List<int>? binaryBody,
    String contentType = 'application/json',
    Duration? timeout,
  }) async {
    final req = http.Request(method, url)
      ..headers.addAll(authHeaders)
      ..headers['Accept'] = 'application/json';
    if (binaryBody != null) {
      req.headers['Content-Type'] = contentType;
      req.bodyBytes = binaryBody;
    } else if (body != null) {
      req.headers['Content-Type'] = '$contentType; charset=utf-8';
      req.body = body;
    }
    try {
      final streamed = await _client.send(req).timeout(timeout ?? _timeout);
      final response = await http.Response.fromStream(streamed).timeout(timeout ?? _timeout);
      if (response.statusCode >= 200 && response.statusCode < 300 &&
          _isDataMutation(method, url) && !_dataChanges.isClosed) {
        _dataChanges.add(null);
      }
      return response;
    } on TimeoutException {
      throw const ApiException.offline('Tiempo de espera agotado');
    } on http.ClientException catch (e) {
      throw ApiException.offline(e.message);
    } on ApiException {
      rethrow;
    } catch (e) {
      // SocketException / HandshakeException en Windows, errores XHR en web.
      throw ApiException.offline(e.toString());
    }
  }

  void _throwIfError(http.Response res) {
    if (res.statusCode < 400) return;
    var code = 'HTTP_${res.statusCode}';
    var message = 'Error del servidor (${res.statusCode})';
    Object? details;
    try {
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (body is Json) {
        code = (body['error'] as String?) ?? code;
        message = (body['message'] as String?) ?? message;
        details = body['details'];
      }
    } catch (_) {
      // Cuerpo no JSON (p. ej. página de error de Nginx).
    }
    if (res.statusCode == 401) onUnauthorized?.call();
    throw ApiException(
      statusCode: res.statusCode,
      code: code,
      message: message,
      details: details,
    );
  }

  bool _isDataMutation(String method, Uri url) {
    if (!const {'POST', 'PUT', 'PATCH', 'DELETE'}.contains(method)) return false;
    final basePath = Uri.parse(baseUrl).path.replaceAll(RegExp(r'/+$'), '');
    if (!url.path.startsWith('$basePath/')) return false;
    final route = url.path.substring(basePath.length);
    // Estas peticiones no modifican datos de negocio. Una importación validada
    // sí se incluye: genera una entrada en el historial de importaciones.
    if (route.startsWith('/auth/') || route.endsWith('-preview') ||
        route.endsWith('/duplicate-suggestions') || route.endsWith('/test') ||
        route == '/oracle/test-connection') {
      return false;
    }
    return true;
  }

  void close() {
    _client.close();
    unawaited(_dataChanges.close());
  }
}
