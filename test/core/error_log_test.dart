import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/core/services/error_log.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('error_log_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('write crea el archivo con el error y la traza, y añade al final', () async {
    final log = ErrorLog(directory: () async => dir);
    final path = await log.write('falló A', StackTrace.current, context: 'arranque');
    await log.write('falló B', null);

    expect(path, p.join(dir.path, ErrorLog.fileName));
    final text = File(path!).readAsStringSync();
    expect(text, contains('arranque'));
    expect(text, contains('falló A'));
    expect(text, contains('falló B'));
  });

  test('crea la carpeta si no existe', () async {
    final sub = Directory(p.join(dir.path, 'a', 'b'));
    final log = ErrorLog(directory: () async => sub);
    expect(await log.write('x', null), isNotNull);
    expect(sub.existsSync(), isTrue);
  });

  test('si la carpeta de datos falla usa la temporal y nunca lanza', () async {
    final log = ErrorLog(directory: () async => throw StateError('sin carpeta'));
    final path = await log.write('x', null);
    expect(path, p.join(Directory.systemTemp.path, ErrorLog.fileName));
    File(path!).deleteSync();
  });

  test('un archivo demasiado grande se empieza de nuevo', () async {
    final file = File(p.join(dir.path, ErrorLog.fileName))
      ..writeAsStringSync('v' * (ErrorLog.maxBytes + 1));
    final log = ErrorLog(directory: () async => dir);
    await log.write('nuevo', null);
    expect(file.lengthSync(), lessThan(ErrorLog.maxBytes));
    expect(file.readAsStringSync(), contains('nuevo'));
  });
}
