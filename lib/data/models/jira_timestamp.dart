/// Formato de fecha que exige la API de worklogs de Jira:
/// `yyyy-MM-ddTHH:mm:ss.SSS±HHMM` (no sirve el `Z` de `toIso8601String`).
///
/// `offset` es el desfase respecto a UTC con el que se escribe la hora (p. ej. −6 h para
/// México → `…-0600`). Es el MISMO instante en otra notación; sin `offset` se escribe en
/// UTC (`+0000`).
String jiraTimestamp(DateTime when, {Duration offset = Duration.zero}) {
  final local = when.toUtc().add(offset);
  String p(int n, [int w = 2]) => n.toString().padLeft(w, '0');
  final sign = offset.isNegative ? '-' : '+';
  final abs = offset.abs();
  final zone = '$sign${p(abs.inHours)}${p(abs.inMinutes.remainder(60))}';
  return '${p(local.year, 4)}-${p(local.month)}-${p(local.day)}T'
      '${p(local.hour)}:${p(local.minute)}:${p(local.second)}.'
      '${p(local.millisecond, 3)}$zone';
}
