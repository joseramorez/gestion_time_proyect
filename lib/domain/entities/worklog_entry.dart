/// Un registro de trabajo (worklog) de Jira: el tiempo que alguien anotó en un ticket un
/// día. `day` es el día (`YYYY-MM-DD`) en que Jira dice que empezó, en la zona del perfil
/// del usuario de Jira (el mismo que se ve en Jira).
class WorklogEntry {
  const WorklogEntry({
    required this.issueKey,
    required this.issueSummary,
    required this.day,
    required this.seconds,
  });

  final String issueKey;
  final String issueSummary;
  final String day;
  final int seconds;
}
