import 'package:gestion_time_proyect/domain/entities/jira_group.dart';
import 'package:gestion_time_proyect/domain/entities/project.dart';
import 'package:gestion_time_proyect/domain/entities/project_filter.dart';
import 'package:gestion_time_proyect/domain/entities/tree_row.dart';
import 'package:gestion_time_proyect/domain/usecases/filter_projects.dart';

/// Convierte la lista (ya filtrada) en un árbol plano de filas: cada ticket cuelga de su
/// padre de Jira (épica → historia → tarea → subtarea, o la jerarquía que tenga el proyecto) y
/// un ancestro que no está en la lista se dibuja como cabecera de grupo.
///
/// Reglas:
/// - El padre se busca por `Project.jiraParentKey`, primero entre los tickets y luego entre
///   los grupos. Si no está en ninguno, el ticket va a la raíz. Un ciclo de datos corruptos
///   se corta: el ticket que lo cierra va a la raíz.
/// - Una fila visible arrastra a sus ancestros como contexto, aunque el filtro los quitara.
///   Un grupo solo aparece si tiene algún descendiente visible.
/// - Los hermanos se ordenan con el orden elegido; un grupo (o un padre) cuenta con lo suyo
///   y lo de sus descendientes.
/// - Una rama está plegada si su clave está en `collapsed`, salvo que contenga un ticket en
///   marcha o que haya texto de búsqueda: entonces se ve desplegada.
///
/// Es pura: recibe `now` y no toca nada.
class BuildProjectTree {
  const BuildProjectTree();

  /// Los hijos nunca se anidan más allá de esto (Jira tiene 4 niveles); lo demás es un ciclo.
  static const maxDepth = 6;

  static String keyOf(Project p) => p.jiraKey ?? 'id:${p.id}';

  List<TreeRow> call({
    required Iterable<Project> all,
    required Iterable<Project> visible,
    required Iterable<JiraGroup> groups,
    required Set<String> collapsed,
    required ProjectFilter filter,
    required DateTime now,
  }) {
    final nodes = <String, _Node>{};
    var order = 0;
    for (final p in all) {
      nodes[keyOf(p)] = _Node(keyOf(p), order++, project: p);
    }
    for (final g in groups) {
      nodes.putIfAbsent(g.key, () => _Node(g.key, order++, group: g));
    }

    // Padre de cada nodo, solo si existe y no cierra un ciclo.
    for (final n in nodes.values) {
      final pk = n.parentKey;
      if (pk == null || pk == n.key || !nodes.containsKey(pk)) continue;
      if (_reaches(nodes, pk, n.key)) continue;
      n.parent = nodes[pk];
    }

    // Se incluyen los visibles y todos sus ancestros.
    final included = <_Node>{};
    for (final p in visible) {
      for (
        var n = nodes[keyOf(p)];
        n != null && included.add(n);
        n = n.parent
      ) {}
    }
    for (final n in included) {
      n.parent?.children.add(n);
    }
    final roots = [
      for (final n in included)
        if (n.parent == null) n,
    ];

    for (final r in roots) {
      _aggregate(r, now);
    }

    final searching = filter.query.trim().isNotEmpty;
    final rows = <TreeRow>[];
    void emit(_Node n, int depth, bool isLast, List<bool> guides) {
      final forced = searching;
      final expanded =
          n.children.isNotEmpty && (forced || !collapsed.contains(n.key));
      final locked = n.children.isNotEmpty && forced;
      rows.add(
        n.project != null
            ? ProjectRow(
                project: n.project!,
                key: n.key,
                depth: depth,
                childCount: n.children.length,
                expanded: expanded,
                descendantsElapsed: n.descendantsElapsed,
                anyRunning: n.anyRunning,
                locked: locked,
                isLast: isLast,
                guides: guides,
              )
            : GroupRow(
                group: n.group!,
                key: n.key,
                depth: depth,
                childCount: n.children.length,
                expanded: expanded,
                descendantsElapsed: n.descendantsElapsed,
                anyRunning: n.anyRunning,
                locked: locked,
                isLast: isLast,
                guides: guides,
              ),
      );
      if (!expanded) return;
      final kids = [...n.children]..sort((a, b) => _compare(a, b, filter.sort));
      // Las raíces no dibujan línea: la primera columna es la de sus hijos.
      final childGuides = depth >= 1 ? [...guides, !isLast] : const <bool>[];
      for (var i = 0; i < kids.length; i++) {
        emit(kids[i], depth + 1, i == kids.length - 1, childGuides);
      }
    }

    roots.sort((a, b) => _compare(a, b, filter.sort));
    for (var i = 0; i < roots.length; i++) {
      emit(roots[i], 0, i == roots.length - 1, const []);
    }
    return rows;
  }

  /// Claves de las ramas (tickets o grupos que tienen al menos un hijo), para «Plegar todo».
  /// Mira toda la lista, sin filtros.
  Set<String> branchKeys({
    required Iterable<Project> all,
    required Iterable<JiraGroup> groups,
  }) {
    final nodes = <String, _Node>{};
    var order = 0;
    for (final p in all) {
      nodes[keyOf(p)] = _Node(keyOf(p), order++, project: p);
    }
    for (final g in groups) {
      nodes.putIfAbsent(g.key, () => _Node(g.key, order++, group: g));
    }
    final parents = <String>{};
    for (final n in nodes.values) {
      final pk = n.parentKey;
      if (pk == null || pk == n.key || !nodes.containsKey(pk)) continue;
      if (_reaches(nodes, pk, n.key)) continue;
      // Un grupo solo cuenta si algún ticket de la lista cuelga de él (directa o no).
      if (n.project != null || _hasProjectBelow(nodes, n.key)) parents.add(pk);
    }
    return parents;
  }

  bool _hasProjectBelow(Map<String, _Node> nodes, String key) {
    for (final n in nodes.values) {
      if (n.project == null) continue;
      var current = n;
      for (var i = 0; i < maxDepth * 2; i++) {
        final pk = current.parentKey;
        if (pk == null) break;
        if (pk == key) return true;
        final next = nodes[pk];
        if (next == null) break;
        current = next;
      }
    }
    return false;
  }

  /// ¿Subiendo desde `from` se llega a `target`? (Para no cerrar un ciclo al colgar `target`
  /// de `from`.)
  bool _reaches(Map<String, _Node> nodes, String from, String target) {
    var current = nodes[from];
    for (var i = 0; i < maxDepth * 2 && current != null; i++) {
      if (current.key == target) return true;
      final pk = current.parentKey;
      current = pk == null ? null : nodes[pk];
    }
    return false;
  }

  /// Calcula, de abajo arriba, lo que cada rama acumula de sus descendientes. `own` es el
  /// tiempo del propio ticket (un grupo no tiene), `total` incluye a los descendientes.
  void _aggregate(_Node n, DateTime now) {
    var descendants = Duration.zero;
    var running = false;
    var firstOrder = n.order;
    for (final c in n.children) {
      _aggregate(c, now);
      descendants += c.total;
      running = running || c.anyRunning || (c.project?.isRunning ?? false);
      if (c.firstOrder < firstOrder) firstOrder = c.firstOrder;
    }
    n.descendantsElapsed = descendants;
    n.anyRunning = running;
    n.total = descendants + (n.project?.elapsed(now) ?? Duration.zero);
    // Un grupo no tiene lugar propio: se coloca donde estaría su primer hijo.
    n.firstOrder = n.project == null ? firstOrder : n.order;
  }

  int _compare(_Node a, _Node b, ProjectSort sort) {
    int byOrder() => a.firstOrder.compareTo(b.firstOrder);
    int byName() => FilterProjects.normalize(
      a.name,
    ).compareTo(FilterProjects.normalize(b.name));
    final c = switch (sort) {
      ProjectSort.original => 0,
      ProjectSort.name => byName(),
      ProjectSort.mostTime => b.total.compareTo(a.total),
      ProjectSort.runningFirst => (b.running ? 1 : 0).compareTo(
        a.running ? 1 : 0,
      ),
      ProjectSort.status => () {
        final r = FilterProjects.categoryRank(
          a.category,
        ).compareTo(FilterProjects.categoryRank(b.category));
        return r != 0 ? r : byName();
      }(),
    };
    return c != 0 ? c : byOrder();
  }
}

class _Node {
  _Node(this.key, this.order, {this.project, this.group}) : firstOrder = order;

  final String key;
  final int order;
  final Project? project;
  final JiraGroup? group;

  _Node? parent;
  final List<_Node> children = [];

  Duration descendantsElapsed = Duration.zero;
  Duration total = Duration.zero;
  bool anyRunning = false;
  int firstOrder;

  String? get parentKey => project?.jiraParentKey ?? group?.parentKey;
  String get name => project?.name ?? group!.name;
  String? get category => project?.jiraStatusCategory ?? group?.statusCategory;

  /// El propio ticket o alguno de sus descendientes corre.
  bool get running => (project?.isRunning ?? false) || anyRunning;
}
