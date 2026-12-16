/// Un ticket de Jira que es ancestro de alguno de la lista pero NO está en ella (solo se
/// importan los asignados al usuario: la historia o la épica de una tarea suele ser de otra
/// persona). Se muestra como cabecera de grupo: sin cronómetro, sin corte y sin contar en los
/// totales del día.
class JiraGroup {
  const JiraGroup({
    required this.key,
    required this.summary,
    required this.url,
    this.issueType,
    this.issueTypeIconUrl,
    this.issueTypeLevel,
    this.status,
    this.statusCategory,
    this.parentKey,
  });

  final String key;
  final String summary;
  final String url;

  /// Tipo del ticket ("Historia", "Épica"…), URL de su icono y nivel de jerarquía.
  final String? issueType;
  final String? issueTypeIconUrl;
  final int? issueTypeLevel;

  /// Estado en Jira y su categoría (`new`, `indeterminate`, `done`).
  final String? status;
  final String? statusCategory;

  /// Su propio padre (la épica de una historia), si tiene.
  final String? parentKey;

  /// Título tal como se ve en la lista, igual que el de un ticket importado.
  String get name => '$key $summary';
}
