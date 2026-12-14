import 'package:gestion_time_proyect/domain/entities/day_key.dart';
import 'package:gestion_time_proyect/domain/entities/week_summary.dart';
import 'package:gestion_time_proyect/domain/entities/worklog_entry.dart';

/// Acumula los registros de Jira de una semana (lunes a domingo): suma por día y por
/// ticket y deja fuera lo que cae en otros días. Es pura.
class SummarizeWeek {
  const SummarizeWeek();

  WeekSummary call(
    Iterable<WorklogEntry> entries,
    String weekStart,
    DateTime fetchedAt,
  ) {
    final days = weekDays(weekStart);
    final inWeek = days.toSet();
    final byDay = {for (final d in days) d: 0};
    final byTicket = <String, Map<String, int>>{};
    final summaries = <String, String>{};

    for (final e in entries) {
      if (!inWeek.contains(e.day) || e.seconds <= 0) continue;
      byDay[e.day] = byDay[e.day]! + e.seconds;
      final t = byTicket.putIfAbsent(e.issueKey, () => {});
      t[e.day] = (t[e.day] ?? 0) + e.seconds;
      summaries.putIfAbsent(e.issueKey, () => e.issueSummary);
    }

    final tickets =
        [
          for (final k in byTicket.keys)
            WeekTicket(
              key: k,
              summary: summaries[k] ?? '',
              secondsByDay: byTicket[k]!,
            ),
        ]..sort((a, b) {
          final c = b.total.compareTo(a.total);
          return c != 0 ? c : a.key.compareTo(b.key);
        });

    return WeekSummary(
      weekStart: weekStart,
      days: days,
      secondsByDay: byDay,
      tickets: tickets,
      fetchedAt: fetchedAt,
    );
  }
}
