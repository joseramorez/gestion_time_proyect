import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/config/env/app_version.dart';

void main() {
  test('appVersion coincide con la versión de pubspec.yaml', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    final version = RegExp(r'^version:\s*(\d+\.\d+\.\d+)').firstMatch(line)!.group(1);
    expect(appVersion, version);
  });
}
