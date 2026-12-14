import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/domain/entities/day_key.dart';
import 'package:gestion_time_proyect/domain/entities/worklog_entry.dart';
import 'package:gestion_time_proyect/domain/usecases/summarize_week.dart';

void main() {
  group('mondayOf / weekDays', () {
    // 2026-12-14 es lunes.
    test('el lunes de cualquier día de la semana', () {
      expect(mondayOf('2026-12-14'), '2026-12-14'); // lunes
      expect(mondayOf('2026-12-17'), '2026-12-14'); // jueves
      expect(mondayOf('2026-12-20'), '2026-12-14'); // domingo
      expect(mondayOf('2026-12-21'), '2026-12-21'); // el lunes siguiente
    });

    test('cruza el cambio de mes y de año', () {
      expect(mondayOf('2026-12-02'), '2026-11-30');
      expect(mondayOf('2027-01-01'), '2026-12-28');
    });

    test('weekDays son 7 días de lunes a domingo, también entre años', () {
      expect(weekDays('2026-12-14'), [
        '2026-12-14',
        '2026-12-15',
        '2026-12-16',
        '2026-12-17',
        '2026-12-18',
        '2026-12-19',
        '2026-12-20',
      ]);
      expect(weekDays('2026-12-28'), [
        '2026-12-28',
        '2026-12-29',
        '2026-12-30',
        '2026-12-31',
        '2027-01-01',
        '2027-01-02',
        '2027-01-03',
      ]);
    });

    test('un cambio de hora no desplaza los días', () {
      // semanas que contienen el cambio de hora en EE. UU. y Europa
      for (final monday in ['2026-03-02', '2026-03-23', '2026-10-26']) {
        final days = weekDays(monday);
        expect(days, hasLength(7));
        expect(days.toSet(), hasLength(7));
        expect(mondayOf(days.last), monday);
        expect(dayStartOf(days.first).weekday, DateTime.monday);
        expect(dayStartOf(days.last).weekday, DateTime.sunday);
      }
    });
  });

  group('SummarizeWeek', () {
    const monday = '2026-12-14';
    final at = DateTime(2026, 12, 16, 10);
    WorklogEntry e(
      String key,
      String day,
      int seconds, [
      String summary = 's',
    ]) => WorklogEntry(
      issueKey: key,
      issueSummary: summary,
      day: day,
      seconds: seconds,
    );

    test('suma por día y por ticket', () {
      final s = const SummarizeWeek()(
        [
          e('A-1', '2026-12-14', 3600, 'Pagos'),
          e('A-1', '2026-12-14', 1800),
          e('A-1', '2026-12-16', 600),
          e('B-2', '2026-12-16', 7200, 'Login'),
        ],
        monday,
        at,
      );

      expect(s.weekStart, monday);
      expect(s.days, hasLength(7));
      expect(s.secondsByDay['2026-12-14'], 5400);
      expect(s.secondsByDay['2026-12-15'], 0); // los 7 días siempre están
      expect(s.secondsByDay['2026-12-16'], 7800);
      expect(s.totalSeconds, 13200);
      expect(s.total, const Duration(hours: 3, minutes: 40));
      expect(s.fetchedAt, at);

      // el ticket con más tiempo va primero
      expect(s.tickets.map((t) => t.key), ['B-2', 'A-1']);
      expect(s.tickets.first.total, 7200);
      expect(s.tickets.first.summary, 'Login');
      expect(s.tickets.last.secondsByDay, {
        '2026-12-14': 5400,
        '2026-12-16': 600,
      });
      expect(s.tickets.last.summary, 'Pagos'); // el primero que se vio
    });

    test('lo de otras semanas y lo inválido no cuenta', () {
      final s = const SummarizeWeek()(
        [
          e('A-1', '2026-12-13', 3600), // domingo anterior
          e('A-1', '2026-12-21', 3600), // lunes siguiente
          e('A-1', '2026-12-20', 3600), // domingo de esta semana: sí
          e('A-1', '2026-12-15', 0),
          e('A-1', '2026-12-15', -5),
        ],
        monday,
        at,
      );
      expect(s.totalSeconds, 3600);
      expect(s.secondsByDay['2026-12-20'], 3600);
      expect(s.tickets, hasLength(1));
    });

    test('empate de tiempo: por clave', () {
      final s = const SummarizeWeek()(
        [e('B-2', '2026-12-14', 600), e('A-1', '2026-12-14', 600)],
        monday,
        at,
      );
      expect(s.tickets.map((t) => t.key), ['A-1', 'B-2']);
    });

    test('sin registros: semana en cero', () {
      final s = const SummarizeWeek()(const [], monday, at);
      expect(s.totalSeconds, 0);
      expect(s.tickets, isEmpty);
      expect(s.secondsByDay.values.every((v) => v == 0), isTrue);
    });
  });
}
