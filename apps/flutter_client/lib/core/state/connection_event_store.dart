import 'package:shared_preferences/shared_preferences.dart';

/// Almacenamiento local de categorías de conexión, sin credenciales ni datos
/// de fichas. No sustituye la auditoría del servidor.
abstract interface class ConnectionEventStore {
  Future<String?> read();
  Future<void> write(String value);
}

class PreferencesConnectionEventStore implements ConnectionEventStore {
  static const _key = 'lexair.connectionEventsV1';

  @override
  Future<String?> read() async => (await SharedPreferences.getInstance()).getString(_key);
  @override
  Future<void> write(String value) async {
    final ok = await (await SharedPreferences.getInstance()).setString(_key, value);
    if (!ok) throw StateError('No se pudo guardar');
  }
}
