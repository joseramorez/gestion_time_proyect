import 'package:gestion_time_proyect/domain/entities/issue_type_kind.dart';

/// Agrupa un tipo de ticket de Jira en una [IssueTypeKind] por su nivel de jerarquía
/// (−1 subtarea, 1+ épica) y, si eso no basta, por su nombre (sin tildes ni
/// mayúsculas, en español o inglés). Es pura.
class ClassifyIssueType {
  const ClassifyIssueType();

  IssueTypeKind call(String? name, int? level) {
    if (level != null && level < 0) return IssueTypeKind.subtask;
    if (level != null && level >= 1) return IssueTypeKind.epic;
    final n = _normalize((name ?? '').trim());
    if (n.isEmpty) return IssueTypeKind.other;
    if (_hasAny(n, const ['subtarea', 'subtask', 'sub-task'])) {
      return IssueTypeKind.subtask;
    }
    if (_hasAny(n, const ['epic'])) return IssueTypeKind.epic;
    if (_hasAny(n, const ['bug', 'error', 'defect', 'fallo', 'incident'])) {
      return IssueTypeKind.bug;
    }
    if (_hasAny(n, const ['story', 'historia'])) return IssueTypeKind.story;
    if (_hasAny(n, const ['task', 'tarea'])) return IssueTypeKind.task;
    return IssueTypeKind.other;
  }

  static bool _hasAny(String text, List<String> needles) =>
      needles.any(text.contains);

  static String _normalize(String text) {
    const from = 'áàäâãéèëêíìïîóòöôõúùüûñç';
    const to = 'aaaaaeeeeiiiiooooouuuunc';
    final buffer = StringBuffer();
    for (final ch in text.toLowerCase().split('')) {
      final i = from.indexOf(ch);
      buffer.write(i < 0 ? ch : to[i]);
    }
    return buffer.toString();
  }
}
