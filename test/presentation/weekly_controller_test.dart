import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/domain/entities/worklog_entry.dart';
import 'package:gestion_time_proyect/presentation/viewModels/weekly_controller.dart';

void main() {
  // Miércoles 16/12/2026: su semana va del lunes 14 al domingo 20.
  var now = DateTime(2026, 12, 16, 10);
  late List<(DateTime, DateTime)> calls;
  late Future<({List<WorklogEntry> entries, String? error})> Function() reply;
  var signedIn = true;

  WorklogEntry e(String key, String day, int seconds) => WorklogEntry(
    issueKey: key,
    issueSummary: 's',
    day: day,
    seconds: seconds,
  );

  WeeklyController build({
    Duration debounce = const Duration(milliseconds: 20),
  }) => WeeklyController(
    fetch: (from, to) {
      calls.add((from, to));
      return reply();
    },
    canFetch: () => signedIn,
    clock: () => now,
    debounce: debounce,
  );

  setUp(() {
    now = DateTime(2026, 12, 16, 10);
    calls = [];
    signedIn = true;
    reply = () async => (
      entries: [e('A-1', '2026-12-14', 3600), e('A-1', '2026-12-16', 1800)],
      error: null,
    );
  });

  test('antes de leer no hay resumen', () {
    final w = build();
    expect(w.summary, isNull);
    expect(w.loading, isFalse);
    expect(w.error, isNull);
    expect(w.enabled, isTrue);
    expect(w.currentWeek, '2026-12-14');
    w.dispose();
  });

  test('refresh pide de lunes a lunes y calcula el acumulado', () async {
    final w = build();
    await w.refresh();

    expect(calls, hasLength(1));
    expect(calls.single.$1, DateTime(2026, 12, 14));
    expect(calls.single.$2, DateTime(2026, 12, 21));
    final s = w.summary!;
    expect(s.weekStart, '2026-12-14');
    expect(s.total, const Duration(hours: 1, minutes: 30));
    expect(s.fetchedAt, now);
    expect(w.error, isNull);
    expect(w.loading, isFalse);
    w.dispose();
  });

  test('avisa a los oyentes al empezar y al terminar', () async {
    final w = build();
    final states = <bool>[];
    w.addListener(() => states.add(w.loading));
    await w.refresh();
    expect(states, [true, false]);
    w.dispose();
  });

  test(
    'un error se guarda, no lanza y conserva lo último bien leído',
    () async {
      final w = build();
      await w.refresh();
      final good = w.summary;

      reply = () async => (entries: <WorklogEntry>[], error: 'sin red');
      await w.refresh();
      expect(w.error, 'sin red');
      expect(w.summary, same(good));

      reply = () async => throw StateError('boom');
      await w.refresh();
      expect(w.error, contains('boom'));

      reply = () async => (entries: [e('B-1', '2026-12-15', 600)], error: null);
      await w.refresh(); // al reintentar bien, el error desaparece
      expect(w.error, isNull);
      expect(w.summary!.totalSeconds, 600);
      w.dispose();
    },
  );

  test('sin sesión no lee nada', () async {
    signedIn = false;
    final w = build();
    expect(w.enabled, isFalse);
    await w.refresh();
    expect(calls, isEmpty);
    w.dispose();
  });

  test(
    'si se pide leer mientras ya se lee, se vuelve a leer al terminar (sin solaparse)',
    () async {
      final gate = Completer<void>();
      var active = 0, maxActive = 0;
      reply = () async {
        active++;
        if (active > maxActive) maxActive = active;
        await gate.future;
        active--;
        return (entries: <WorklogEntry>[], error: null);
      };
      final w = build();
      final first = w.refresh();
      await w.refresh(); // reentrada: no abre otra lectura
      expect(calls, hasLength(1));
      gate.complete();
      await first;

      expect(calls, hasLength(2)); // la pedida durante la primera
      expect(maxActive, 1);
      w.dispose();
    },
  );

  test('al cambiar de semana lo leído de la anterior deja de verse', () async {
    final w = build();
    await w.refresh();
    expect(w.summary, isNotNull);

    now = DateTime(2026, 12, 21, 9); // lunes siguiente
    expect(w.currentWeek, '2026-12-21');
    expect(w.summary, isNull);

    await w.refresh();
    expect(w.summary!.weekStart, '2026-12-21');
    expect(calls.last.$1, DateTime(2026, 12, 21));
    w.dispose();
  });

  test('refreshSoon junta varias peticiones en una lectura', () async {
    final w = build();
    w.refreshSoon();
    w.refreshSoon();
    w.refreshSoon();
    expect(calls, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(calls, hasLength(1));
    w.dispose();
  });

  test('dispose cancela una lectura pendiente', () async {
    final w = build();
    w.refreshSoon();
    w.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(calls, isEmpty);
  });

  test(
    'sessionChanged: al cerrar sesión se olvida todo; al iniciarla se lee',
    () async {
      final w = build();
      await w.refresh();
      expect(w.summary, isNotNull);

      signedIn = false;
      w.sessionChanged();
      expect(w.summary, isNull);
      expect(w.error, isNull);

      signedIn = true;
      w.sessionChanged();
      await Future<void>.delayed(Duration.zero);
      expect(calls, hasLength(2));
      w.dispose();
    },
  );
}
