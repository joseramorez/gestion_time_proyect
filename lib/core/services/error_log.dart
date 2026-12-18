import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Registro de errores en un archivo de texto (`my-jira-work-time.log`).
///
/// Existe para que un fallo al arrancar —sobre todo en la app instalada con el MSI, donde no
/// hay consola— deje rastro y se pueda enviar. Nunca lanza: registrar un error no puede
/// causar otro. Si la carpeta de datos de la app no está disponible, usa la temporal.
class ErrorLog {
  ErrorLog({Future<Directory> Function()? directory})
    : _directory = directory ?? _defaultDirectory;

  static const fileName = 'my-jira-work-time.log';

  /// Por encima de este tamaño el archivo se empieza de nuevo (no crece sin límite).
  static const maxBytes = 512 * 1024;

  final Future<Directory> Function() _directory;

  static Future<Directory> _defaultDirectory() => getApplicationSupportDirectory();

  /// Carpeta donde se escribe el registro (la temporal si la de datos falla).
  Future<Directory> folder() async {
    try {
      final dir = await _directory();
      await dir.create(recursive: true);
      return dir;
    } catch (_) {
      return Directory.systemTemp;
    }
  }

  /// Añade una entrada y devuelve la ruta del archivo, o `null` si no se pudo escribir.
  Future<String?> write(
    Object error,
    StackTrace? stack, {
    String context = 'error',
  }) async {
    try {
      final file = File(p.join((await folder()).path, fileName));
      if (await file.exists() && await file.length() > maxBytes) {
        await file.delete();
      }
      final entry =
          '[${DateTime.now().toIso8601String()}] $context\n'
          '$error\n${stack ?? ''}\n\n';
      await file.writeAsString(entry, mode: FileMode.append, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }
}
