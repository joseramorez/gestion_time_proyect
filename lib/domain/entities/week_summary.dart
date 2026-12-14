/// Lo registrado en Jira por el usuario en un ticket durante la semana.
class WeekTicket {
  const WeekTicket({
    required this.key,
    required this.summary,
    required this.secondsByDay,
  });

  final String key;
  final String summary;

  /// día (`YYYY-MM-DD`) → segundos; solo los días de la semana con tiempo.
  final Map<String, int> secondsByDay;

  int get total => secondsByDay.values.fold(0, (a, b) => a + b);
}

/// Acumulado de una semana (lunes a domingo) de lo registrado en Jira.
class WeekSummary {
  const WeekSummary({
    required this.weekStart,
    required this.days,
    required this.secondsByDay,
    required this.tickets,
    required this.fetchedAt,
  });

  /// Lunes de la semana (`YYYY-MM-DD`).
  final String weekStart;

  /// Los 7 días, de lunes a domingo.
  final List<String> days;

  /// día → segundos (los 7 días siempre están, con 0 si no hay nada).
  final Map<String, int> secondsByDay;

  /// Tickets con tiempo esa semana, del que más tiene al que menos.
  final List<WeekTicket> tickets;

  /// Cuándo se leyó de Jira.
  final DateTime fetchedAt;

  int get totalSeconds => secondsByDay.values.fold(0, (a, b) => a + b);
  Duration get total => Duration(seconds: totalSeconds);
}
