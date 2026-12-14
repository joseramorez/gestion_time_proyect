import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Caché de iconos descargados (los de los tipos de ticket de Jira), para no volver a
/// pedirlos en cada arranque. Es un adorno: ningún fallo de E/S debe propagarse.
abstract interface class IconCache {
  /// Los bytes guardados bajo `key`, o `null` si no hay (o no se pueden leer).
  Future<Uint8List?> read(String key);

  Future<void> write(String key, Uint8List bytes);
}

/// Guarda cada icono como un PNG en `<datos de la app>/jira_icons/`.
class FileIconCache implements IconCache {
  FileIconCache({Future<Directory> Function()? baseDir})
    : _baseDir = baseDir ?? _defaultDir;

  final Future<Directory> Function() _baseDir;

  static Future<Directory> _defaultDir() async => Directory(
    p.join((await getApplicationSupportDirectory()).path, 'jira_icons'),
  );

  /// La clave se usa en el nombre del archivo: solo letras, cifras, `_` y `-`.
  static String _safe(String key) =>
      key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  Future<File> _file(String key) async =>
      File(p.join((await _baseDir()).path, '${_safe(key)}.png'));

  @override
  Future<Uint8List?> read(String key) async {
    try {
      final f = await _file(key);
      return await f.exists() ? await f.readAsBytes() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, Uint8List bytes) async {
    try {
      final f = await _file(key);
      await f.parent.create(recursive: true);
      await f.writeAsBytes(bytes, flush: true);
    } catch (_) {}
  }
}

/// Caché en memoria, para pruebas.
class MemoryIconCache implements IconCache {
  final Map<String, Uint8List> store = {};

  @override
  Future<Uint8List?> read(String key) async => store[key];

  @override
  Future<void> write(String key, Uint8List bytes) async => store[key] = bytes;
}
