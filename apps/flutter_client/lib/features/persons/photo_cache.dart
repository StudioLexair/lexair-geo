import 'dart:typed_data';

import '../../core/net/api_client.dart';

/// Caché en memoria de las fotografías de las personas. Una sola petición
/// por persona y sesión; se invalida al cambiar la foto.
class PhotoCache {
  PhotoCache._();
  static final PhotoCache I = PhotoCache._();

  ApiClient? _api;
  final Map<String, Uint8List?> _map = {};
  final Map<String, Future<Uint8List?>> _inflight = {};

  void bind(ApiClient api) {
    if (_api != api) {
      _api = api;
      _map.clear();
      _inflight.clear();
    }
  }

  bool hasPhoto(String id) => (_map[id] ?? const []).isNotEmpty;

  Future<Uint8List?> get(String id) {
    if (_map.containsKey(id)) return Future.value(_map[id]);
    final fut = _inflight.putIfAbsent(id, () async {
      Uint8List? bytes;
      try {
        bytes = await _api!.getBytes('/persons/$id/photo');
      } catch (_) {
        bytes = null; // sin foto o sin permiso: iniciales.
      }
      _map[id] = bytes;
      return bytes;
    });
    // La limpieza va DESPUÉS de guardar el futuro: si la petición falla al
    // instante (p. ej. _api aún sin enlazar), el cierre síncrono anterior
    // quitaba la entrada antes de que putIfAbsent la guardara y dejaba un
    // futuro completado para siempre en el mapa.
    fut.whenComplete(() {
      if (identical(_inflight[id], fut)) _inflight.remove(id);
    });
    return fut;
  }

  void invalidate(String id, Uint8List? bytes) {
    _map[id] = bytes;
  }
}
