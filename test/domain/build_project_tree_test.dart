import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/domain/entities/jira_group.dart';
import 'package:gestion_time_proyect/domain/entities/project.dart';
import 'package:gestion_time_proyect/domain/entities/project_filter.dart';
import 'package:gestion_time_proyect/domain/entities/tree_row.dart';
import 'package:gestion_time_proyect/domain/usecases/build_project_tree.dart';

void main() {
  const build = BuildProjectTree();
  final now = DateTime(2026, 11, 12, 10);

  Project p(
    int id,
    String key, {
    String? parent,
    int minutes = 0,
    bool running = false,
    String name = '',
    String? category,
  }) => Project(
    id: id,
    name: name.isEmpty ? '$key ticket' : name,
    jiraKey: key,
    jiraParentKey: parent,
    jiraStatusCategory: category,
    accumulatedMs: minutes * 60000,
    startedAtMs: running ? now.millisecondsSinceEpoch : null,
  );

  JiraGroup g(String key, {String? parent}) =>
      JiraGroup(key: key, summary: 'grupo', url: 'u/$key', parentKey: parent);

  List<TreeRow> run(
    List<Project> all, {
    List<Project>? visible,
    List<JiraGroup> groups = const [],
    Set<String> collapsed = const {},
    ProjectFilter filter = ProjectFilter.initial,
  }) => build(
    all: all,
    visible: visible ?? all,
    groups: groups,
    collapsed: collapsed,
    filter: filter,
    now: now,
  );

  List<String> keys(List<TreeRow> rows) => [for (final r in rows) r.key];

  test('anida historia → tarea → subtarea con su profundidad', () {
    final rows = run([
      p(1, 'S-1'),
      p(2, 'T-1', parent: 'S-1'),
      p(3, 'U-1', parent: 'T-1'),
    ]);
    expect(keys(rows), ['S-1', 'T-1', 'U-1']);
    expect([for (final r in rows) r.depth], [0, 1, 2]);
    expect(rows[0].childCount, 1);
    expect(rows[2].childCount, 0);
  });

  test('un padre que no está en la lista sale como cabecera de grupo', () {
    final rows = run(
      [p(1, 'T-1', parent: 'S-9'), p(2, 'T-2', parent: 'S-9')],
      groups: [g('S-9', parent: 'E-1'), g('E-1')],
    );
    expect(keys(rows), ['E-1', 'S-9', 'T-1', 'T-2']);
    expect(rows[0], isA<GroupRow>());
    expect(rows[1], isA<GroupRow>());
    expect(rows[2], isA<ProjectRow>());
    expect([for (final r in rows) r.depth], [0, 1, 2, 2]);
  });

  test('un padre desconocido deja al hijo en la raíz', () {
    final rows = run([p(1, 'T-1', parent: 'NOPE-1')]);
    expect(rows.single.depth, 0);
  });

  test('un ciclo en los datos no cuelga ni repite filas', () {
    final rows = run([p(1, 'A-1', parent: 'A-2'), p(2, 'A-2', parent: 'A-1')]);
    expect(rows.length, 2);
    expect(rows.map((r) => r.key).toSet(), {'A-1', 'A-2'});
  });

  test('un ticket que es su propio padre va a la raíz', () {
    final rows = run([p(1, 'A-1', parent: 'A-1')]);
    expect(rows.single.depth, 0);
  });

  test('una entrada manual (sin clave) es una raíz más', () {
    final rows = run([const Project(id: 7, name: 'Manual'), p(1, 'T-1')]);
    expect(keys(rows), ['id:7', 'T-1']);
  });

  test('el filtro conserva los ancestros como contexto', () {
    final story = p(1, 'S-1', category: 'done');
    final task = p(2, 'T-1', parent: 'S-1');
    final rows = run([story, task], visible: [task]);
    expect(keys(rows), ['S-1', 'T-1']);
  });

  test('un grupo sin descendientes visibles no aparece', () {
    final rows = run(
      [p(1, 'T-1', parent: 'S-9'), p(2, 'T-2')],
      visible: [p(2, 'T-2')],
      groups: [g('S-9')],
    );
    expect(keys(rows), ['T-2']);
  });

  test('plegar oculta la rama y resume lo que hay dentro', () {
    final rows = run([
      p(1, 'S-1'),
      p(2, 'T-1', parent: 'S-1', minutes: 30),
      p(3, 'T-2', parent: 'S-1', minutes: 40),
    ], collapsed: {'S-1'});
    expect(keys(rows), ['S-1']);
    final row = rows.single;
    expect(row.expanded, isFalse);
    expect(row.childCount, 2);
    expect(row.descendantsElapsed, const Duration(minutes: 70));
  });

  test('un ticket en marcha NO impide plegar su rama, pero la marca como en marcha', () {
    final rows = run([
      p(1, 'E-1'),
      p(2, 'S-1', parent: 'E-1'),
      p(3, 'T-1', parent: 'S-1', running: true),
    ], collapsed: {'E-1'});
    expect(keys(rows), ['E-1']);
    expect(rows[0].expanded, isFalse);
    expect(rows[0].locked, isFalse);
    expect(rows[0].anyRunning, isTrue);
  });

  test('con el ticket en marcha a la vista, ninguna rama queda bloqueada', () {
    final rows = run([
      p(1, 'E-1'),
      p(2, 'S-1', parent: 'E-1'),
      p(3, 'T-1', parent: 'S-1', running: true),
    ]);
    expect(keys(rows), ['E-1', 'S-1', 'T-1']);
    expect(rows.every((r) => !r.locked), isTrue);
  });

  test('con búsqueda todo se ve desplegado', () {
    final rows = run(
      [p(1, 'S-1'), p(2, 'T-1', parent: 'S-1')],
      collapsed: {'S-1'},
      filter: const ProjectFilter(query: 'ticket'),
    );
    expect(keys(rows), ['S-1', 'T-1']);
    expect(rows[0].locked, isTrue);
  });

  test('sin lo anterior, una rama no plegada sigue desplegada y se puede plegar', () {
    final rows = run([p(1, 'S-1'), p(2, 'T-1', parent: 'S-1')]);
    expect(rows[0].expanded, isTrue);
    expect(rows[0].locked, isFalse);
  });

  group('orden entre hermanos', () {
    final all = [
      p(1, 'S-1', name: 'Zeta'),
      p(2, 'S-2', name: 'Alfa'),
      p(3, 'T-1', parent: 'S-1', minutes: 90, name: 'Beta'),
      p(4, 'T-2', parent: 'S-2', minutes: 10, name: 'Gamma'),
    ];

    test('original conserva el orden de la lista', () {
      expect(keys(run(all)), ['S-1', 'T-1', 'S-2', 'T-2']);
    });

    test('por nombre ordena a los hermanos', () {
      final rows = run(all, filter: const ProjectFilter(sort: ProjectSort.name));
      expect(keys(rows), ['S-2', 'T-2', 'S-1', 'T-1']);
    });

    test('más tiempo cuenta lo de los descendientes', () {
      final rows = run(all, filter: const ProjectFilter(sort: ProjectSort.mostTime));
      expect(keys(rows).first, 'S-1'); // su hijo suma 90 min frente a 10
    });

    test('un grupo se coloca donde estaría su primer hijo', () {
      final rows = run(
        [p(1, 'A-1'), p(2, 'T-1', parent: 'S-9'), p(3, 'A-2')],
        groups: [g('S-9')],
      );
      expect(keys(rows), ['A-1', 'S-9', 'T-1', 'A-2']);
    });

    test('en curso primero sube la rama que contiene al que corre', () {
      final rows = run([
        p(1, 'S-1'),
        p(2, 'T-1', parent: 'S-1'),
        p(3, 'S-2'),
        p(4, 'T-2', parent: 'S-2', running: true),
      ], filter: const ProjectFilter(sort: ProjectSort.runningFirst));
      expect(keys(rows).first, 'S-2');
    });
  });

  group('conectores (isLast y guides)', () {
    // E-1 ─┬ S-1 ─┬ T-1
    //      │      └ T-2
    //      └ S-2 ── T-3
    final all = [
      p(1, 'E-1'),
      p(2, 'S-1', parent: 'E-1'),
      p(3, 'T-1', parent: 'S-1'),
      p(4, 'T-2', parent: 'S-1'),
      p(5, 'S-2', parent: 'E-1'),
      p(6, 'T-3', parent: 'S-2'),
    ];

    test('isLast marca al último hermano de cada nivel', () {
      final rows = run(all);
      final last = {for (final r in rows) r.key: r.isLast};
      expect(last['E-1'], isTrue); // única raíz
      expect(last['S-1'], isFalse);
      expect(last['S-2'], isTrue);
      expect(last['T-1'], isFalse);
      expect(last['T-2'], isTrue);
      expect(last['T-3'], isTrue);
    });

    test('guides dice qué ancestros siguen teniendo hermanos por debajo', () {
      final rows = {for (final r in run(all)) r.key: r};
      expect(rows['E-1']!.guides, isEmpty);
      expect(rows['S-1']!.guides, isEmpty); // el primer nivel solo tiene codo propio
      // T-1 y T-2 cuelgan de S-1, que NO es el último: su línea sigue pasando.
      expect(rows['T-1']!.guides, [true]);
      expect(rows['T-2']!.guides, [true]);
      // T-3 cuelga de S-2, que es el último: no hay línea que continuar.
      expect(rows['T-3']!.guides, [false]);
    });

    test('lo plegado y lo filtrado cuentan como no existentes para isLast', () {
      final rows = run(all, visible: [all[2], all[5]]); // solo T-1 y T-3 (+ancestros)
      final last = {for (final r in rows) r.key: r.isLast};
      expect(last['T-1'], isTrue); // T-2 no se ve
      expect(last['S-1'], isFalse);
    });
  });

  group('branchKeys', () {
    test('devuelve las ramas: tickets y grupos con algún hijo', () {
      final all = [
        p(1, 'T-1', parent: 'S-9'),
        p(2, 'U-1', parent: 'T-1'),
        p(3, 'A-1'),
      ];
      expect(build.branchKeys(all: all, groups: [g('S-9')]), {'S-9', 'T-1'});
    });

    test('un grupo sin tickets debajo no es una rama', () {
      expect(
        build.branchKeys(all: [p(1, 'A-1')], groups: [g('S-9')]),
        isEmpty,
      );
    });

    test('un ciclo no crea ramas: sus miembros quedan en la raíz', () {
      final all = [p(1, 'A-1', parent: 'A-2'), p(2, 'A-2', parent: 'A-1')];
      expect(build.branchKeys(all: all, groups: const []), isEmpty);
    });
  });
}
