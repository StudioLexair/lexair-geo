import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

// DPAPI liga el secreto al perfil del usuario de Windows. No protege frente a
// código que se ejecute como ese mismo usuario ni reemplaza permisos de archivo.
final class _DataBlob extends Struct {
  @Uint32()
  external int size;
  external Pointer<Uint8> data;
}

typedef _CryptNative = Int32 Function(
  Pointer<_DataBlob>, Pointer<Void>, Pointer<_DataBlob>, Pointer<Void>,
  Pointer<Void>, Uint32, Pointer<_DataBlob>,
);
typedef _CryptDart = int Function(
  Pointer<_DataBlob>, Pointer<Void>, Pointer<_DataBlob>, Pointer<Void>,
  Pointer<Void>, int, Pointer<_DataBlob>,
);
typedef _FreeNative = Pointer<Void> Function(Pointer<Void>);
typedef _FreeDart = Pointer<Void> Function(Pointer<Void>);

/// Cifra y descifra bytes sin ventanas de autorización, bajo el usuario actual.
/// Los errores nunca incluyen los datos de entrada o salida.
class WindowsDpapi {
  WindowsDpapi() {
    if (!Platform.isWindows) throw UnsupportedError('DPAPI solo está disponible en Windows');
    final crypt = DynamicLibrary.open('crypt32.dll');
    final kernel = DynamicLibrary.open('kernel32.dll');
    _protect = crypt.lookupFunction<_CryptNative, _CryptDart>('CryptProtectData');
    _unprotect = crypt.lookupFunction<_CryptNative, _CryptDart>('CryptUnprotectData');
    _free = kernel.lookupFunction<_FreeNative, _FreeDart>('LocalFree');
  }

  late final _CryptDart _protect;
  late final _CryptDart _unprotect;
  late final _FreeDart _free;

  Uint8List protect(Uint8List plaintext) => _transform(plaintext, _protect, 16384);
  Uint8List unprotect(Uint8List ciphertext) => _transform(ciphertext, _unprotect, 65536);

  Uint8List _transform(Uint8List input, _CryptDart operation, int maxLength) {
    if (input.isEmpty || input.length > maxLength) throw ArgumentError('Tamaño de secreto no válido');
    final source = calloc<_DataBlob>();
    final result = calloc<_DataBlob>();
    final sourceBytes = calloc<Uint8>(input.length);
    try {
      source.ref.size = input.length;
      source.ref.data = sourceBytes;
      sourceBytes.asTypedList(input.length).setAll(0, input);
      // CRYPTPROTECT_UI_FORBIDDEN: nunca mostrar diálogos inesperados.
      final ok = operation(source, nullptr, nullptr, nullptr, nullptr, 1, result);
      if (ok == 0 || result.ref.data == nullptr || result.ref.size == 0) {
        throw const FileSystemException('No se pudo proteger o abrir el secreto de Windows');
      }
      return Uint8List.fromList(result.ref.data.asTypedList(result.ref.size));
    } finally {
      sourceBytes.asTypedList(input.length).fillRange(0, input.length, 0);
      calloc.free(sourceBytes);
      if (result.ref.data != nullptr) {
        result.ref.data.asTypedList(result.ref.size).fillRange(0, result.ref.size, 0);
        _free(result.ref.data.cast<Void>());
      }
      calloc.free(source);
      calloc.free(result);
    }
  }
}
