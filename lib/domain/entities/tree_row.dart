import 'package:gestion_time_proyect/domain/entities/jira_group.dart';
import 'package:gestion_time_proyect/domain/entities/project.dart';

/// Una fila de la lista cuando se ve como árbol (ver `BuildProjectTree`): un ticket de la
/// lista ([ProjectRow]) o la cabecera de un ancestro que no está en ella ([GroupRow]).
sealed class TreeRow {
  const TreeRow({
    required this.key,
    required this.depth,
    required this.childCount,
    required this.expanded,
    required this.descendantsElapsed,
    required this.anyRunning,
    this.locked = false,
    this.isLast = true,
    this.guides = const [],
  });

  /// Identifica la rama para plegarla: la clave de Jira o, en una entrada manual, `id:<n>`.
  final String key;

  /// 0 = raíz.
  final int depth;

  /// Hijos directos que se están mostrando (0 = no se puede plegar).
  final int childCount;

  /// ¿Se ven sus hijos? Solo tiene sentido si `childCount > 0`.
  final bool expanded;

  /// Suma del tiempo medido de todos sus descendientes visibles.
  final Duration descendantsElapsed;

  /// ¿Algún descendiente tiene el cronómetro en marcha?
  final bool anyRunning;

  /// La rama está desplegada a la fuerza (hay una búsqueda activa: plegarla escondería los
  /// resultados), así que no se deja plegar. Un ticket en marcha dentro NO la bloquea: una
  /// rama plegada lo avisa con [anyRunning].
  final bool locked;

  /// ¿Es el último hijo de su padre? Decide si el conector dibuja └ o ├.
  final bool isLast;

  /// Para cada ancestro de nivel 1 a `depth - 1`: ¿tiene más hermanos por debajo? Si sí, su
  /// línea vertical sigue pasando por esta fila. Vacía en las raíces y en el primer nivel.
  final List<bool> guides;

  bool get hasChildren => childCount > 0;
}

/// Un ticket de la lista, con su cronómetro y sus controles.
class ProjectRow extends TreeRow {
  const ProjectRow({
    required this.project,
    required super.key,
    required super.depth,
    required super.childCount,
    required super.expanded,
    required super.descendantsElapsed,
    required super.anyRunning,
    super.locked,
    super.isLast,
    super.guides,
  });

  final Project project;
}

/// Cabecera de un ancestro que no está en la lista: sin cronómetro ni corte.
class GroupRow extends TreeRow {
  const GroupRow({
    required this.group,
    required super.key,
    required super.depth,
    required super.childCount,
    required super.expanded,
    required super.descendantsElapsed,
    required super.anyRunning,
    super.locked,
    super.isLast,
    super.guides,
  });

  final JiraGroup group;
}
