import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/data/datasources/app_database.dart';
import 'package:gestion_time_proyect/data/models/project_filter_model.dart';
import 'package:gestion_time_proyect/data/models/project_model.dart';
import 'package:gestion_time_proyect/domain/entities/jira_group.dart';
import 'package:gestion_time_proyect/domain/entities/jira_live.dart';
import 'package:gestion_time_proyect/domain/entities/project.dart';
import 'package:gestion_time_proyect/domain/entities/project_filter.dart';
import 'package:gestion_time_proyect/presentation/viewModels/projects_controller.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fakes.dart';

void main() {
  test('el padre sobrevive al viaje a SQLite y de vuelta', () {
    final back = ProjectModel.fromMap(
      ProjectModel.toMap(
        const Project(id: 1, name: 'T-1', jiraKey: 'T-1', jiraParentKey: 'S-1'),
      ),
    );
    expect(back.jiraParentKey, 'S-1');
    expect(
      ProjectModel.fromMap(ProjectModel.toMap(const Project(id: 2, name: 'm')))
          .jiraParentKey,
      isNull,
    );
  });

  group('base de datos v10', () {
    late AppDatabase db;
    setUp(() async => db = await AppDatabase.open(path: inMemoryDatabasePath));
    tearDown(() => db.close());

    test('upsertJira escribe el padre y lo actualiza (también a «sin padre»)', () async {
      const base = Project(name: 'T-1 a', jiraKey: 'T-1', jiraParentKey: 'S-1');
      await db.upsertJira(base);
      expect((await db.projects()).single.jiraParentKey, 'S-1');

      await db.upsertJira(
        const Project(name: 'T-1 a', jiraKey: 'T-1', jiraParentKey: 'S-2'),
      );
      expect((await db.projects()).single.jiraParentKey, 'S-2');

      await db.upsertJira(const Project(name: 'T-1 a', jiraKey: 'T-1'));
      expect((await db.projects()).single.jiraParentKey, isNull);
    });

    test('setJiraLive solo toca el padre si se consultó', () async {
      await db.upsertJira(
        const Project(name: 'T-1 a', jiraKey: 'T-1', jiraParentKey: 'S-1'),
      );
      // changeStatus no trae el padre: no se borra.
      await db.setJiraLive({'T-1': const JiraLive(status: 'Listo')});
      expect((await db.projects()).single.jiraParentKey, 'S-1');
      // Consultado: cambia…
      await db.setJiraLive({
        'T-1': const JiraLive(status: 'Listo', parent: JiraParentField('S-7')),
      });
      expect((await db.projects()).single.jiraParentKey, 'S-7');
      // …y «sin padre» sí lo quita.
      await db.setJiraLive({
        'T-1': const JiraLive(status: 'Listo', parent: JiraParentField(null)),
      });
      expect((await db.projects()).single.jiraParentKey, isNull);
    });

    test('replaceGroups sustituye todo: los ancestros que sobran se van', () async {
      await db.replaceGroups(const [
        JiraGroup(
          key: 'S-1',
          summary: 'Historia',
          url: 'u/S-1',
          issueType: 'Historia',
          issueTypeIconUrl: 'i',
          issueTypeLevel: 1,
          status: 'En curso',
          statusCategory: 'indeterminate',
          parentKey: 'E-1',
        ),
        JiraGroup(key: 'E-1', summary: 'Épica', url: 'u/E-1'),
      ]);
      final first = await db.groups();
      expect(first.map((g) => g.key).toSet(), {'S-1', 'E-1'});
      final story = first.firstWhere((g) => g.key == 'S-1');
      expect(story.summary, 'Historia');
      expect(story.issueTypeLevel, 1);
      expect(story.statusCategory, 'indeterminate');
      expect(story.parentKey, 'E-1');

      await db.replaceGroups(const [JiraGroup(key: 'S-2', summary: 'x', url: 'u')]);
      expect((await db.groups()).map((g) => g.key), ['S-2']);
      await db.replaceGroups(const []);
      expect(await db.groups(), isEmpty);
    });
  });

  test('migrar tolera una base v9 que ya tiene jira_parent_key', () async {
    sqfliteFfiInit();
    final dir = Directory.systemTemp.createTempSync('jira_v9b_');
    final path = p.join(dir.path, 'old.db');
    try {
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 9,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE projects (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                jira_key TEXT,
                jira_parent_key TEXT
              )''');
            await db.execute(
              'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
            );
          },
        ),
      );
      await old.close();
      final db = await AppDatabase.open(path: path);
      expect(await db.groups(), isEmpty);
      await db.close();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('migrar una base v9 conserva los tickets y añade padre y grupos', () async {
    sqfliteFfiInit();
    final dir = Directory.systemTemp.createTempSync('jira_v9_');
    final path = p.join(dir.path, 'old.db');
    try {
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 9,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE projects (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                description TEXT NOT NULL DEFAULT '',
                link TEXT NOT NULL DEFAULT '',
                accumulated_ms INTEGER NOT NULL DEFAULT 0,
                started_at_ms INTEGER,
                time_since_ms INTEGER,
                jira_key TEXT,
                jira_logged_ms INTEGER NOT NULL DEFAULT 0,
                jira_status TEXT,
                jira_status_category TEXT,
                jira_estimate_s INTEGER,
                jira_remaining_s INTEGER,
                jira_spent_s INTEGER,
                jira_type TEXT,
                jira_type_icon TEXT,
                jira_type_level INTEGER
              )''');
            await db.execute(
              'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
            );
          },
        ),
      );
      await old.insert('projects', {
        'name': 'T-1 vieja',
        'jira_key': 'T-1',
        'accumulated_ms': 5000,
      });
      await old.close();

      final db = await AppDatabase.open(path: path);
      final rows = await db.projects();
      expect(rows.single.name, 'T-1 vieja');
      expect(rows.single.accumulatedMs, 5000);
      expect(rows.single.jiraParentKey, isNull);

      await db.upsertJira(
        const Project(name: 'T-1 vieja', jiraKey: 'T-1', jiraParentKey: 'S-1'),
      );
      expect((await db.projects()).single.jiraParentKey, 'S-1');
      expect(await db.groups(), isEmpty);
      await db.replaceGroups(const [JiraGroup(key: 'S-1', summary: 's', url: 'u')]);
      expect((await db.groups()).single.key, 'S-1');
      await db.close();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  group('ProjectFilterModel v4', () {
    test('guarda y recupera «agrupar por jerarquía»', () {
      final off = ProjectFilterModel.tryParse(
        ProjectFilterModel.toJson(const ProjectFilter(groupByHierarchy: false)),
      );
      expect(off.groupByHierarchy, isFalse);
      final on = ProjectFilterModel.tryParse(
        ProjectFilterModel.toJson(const ProjectFilter()),
      );
      expect(on.groupByHierarchy, isTrue);
    });

    test('lo guardado antes (v3, sin el campo) sale agrupado', () {
      final f = ProjectFilterModel.tryParse(
        '{"v":3,"statuses":[],"types":[],"origin":"all","activity":"all",'
        '"onlyUploadable":false,"onlyCarried":false,"hideDone":true,"sort":"name"}',
      );
      expect(f.groupByHierarchy, isTrue);
      expect(f.sort, ProjectSort.name);
    });

    test('agrupar no es un filtro: no cuenta y «limpiar» lo conserva', () {
      const f = ProjectFilter(groupByHierarchy: false);
      expect(f.activeCount, 0);
      expect(f.isActive, isFalse);
      expect(
        const ProjectFilter(query: 'x', groupByHierarchy: false)
            .cleared
            .groupByHierarchy,
        isFalse,
      );
    });
  });

  group('plegado persistente', () {
    test('toggleCollapsed guarda al instante y load lo recupera', () async {
      final repo = FakeProjectsRepository();
      final c = ProjectsController(repo);
      await c.load();
      expect(c.collapsed, isEmpty);

      await c.toggleCollapsed('S-1');
      await c.toggleCollapsed('E-1');
      expect(c.collapsed, {'S-1', 'E-1'});
      expect(repo.settings['collapsed_tree'], '["E-1","S-1"]');

      final again = ProjectsController(repo);
      await again.load();
      expect(again.collapsed, {'S-1', 'E-1'});

      await again.toggleCollapsed('S-1'); // desplegar
      expect(again.collapsed, {'E-1'});
      c.dispose();
      again.dispose();
    });

    test('collapseAll pliega todas las ramas y expandAll las abre; se guarda', () async {
      final repo = FakeProjectsRepository();
      final c = ProjectsController(repo);
      await c.load();
      await c.importJira(const [
        Project(name: 'T-1 a', jiraKey: 'T-1', jiraParentKey: 'S-9'),
        Project(name: 'U-1 b', jiraKey: 'U-1', jiraParentKey: 'T-1'),
        Project(name: 'A-1 c', jiraKey: 'A-1'),
      ]);
      await c.replaceGroups(const [JiraGroup(key: 'S-9', summary: 'h', url: 'u')]);
      expect(c.hasBranches, isTrue);

      await c.collapseAll();
      expect(c.collapsed, {'S-9', 'T-1'});
      expect(repo.settings['collapsed_tree'], '["S-9","T-1"]');
      expect(c.visibleTree.map((r) => r.key), ['S-9', 'A-1']);

      await c.expandAll();
      expect(c.collapsed, isEmpty);
      expect(repo.settings['collapsed_tree'], '[]');
      expect(c.visibleTree.map((r) => r.key), ['S-9', 'T-1', 'U-1', 'A-1']);
      c.dispose();
    });

    test('sin ramas no hay nada que plegar', () async {
      final c = ProjectsController(FakeProjectsRepository());
      await c.load();
      await c.importJira(const [Project(name: 'A-1', jiraKey: 'A-1')]);
      expect(c.hasBranches, isFalse);
      c.dispose();
    });

    test('un valor guardado dañado se ignora', () async {
      final repo = FakeProjectsRepository()..settings['collapsed_tree'] = '{no es una lista';
      final c = ProjectsController(repo);
      await c.load();
      expect(c.collapsed, isEmpty);
      c.dispose();
    });

    test('replaceGroups notifica y los grupos se recuperan al cargar', () async {
      final repo = FakeProjectsRepository();
      final c = ProjectsController(repo);
      await c.load();
      var notified = 0;
      c.addListener(() => notified++);
      await c.replaceGroups(const [JiraGroup(key: 'S-1', summary: 's', url: 'u')]);
      expect(notified, 1);
      expect(c.groups.single.key, 'S-1');

      final again = ProjectsController(repo);
      await again.load();
      expect(again.groups.single.key, 'S-1');
      c.dispose();
      again.dispose();
    });

    test('visibleTree cuelga cada ticket de su padre y respeta lo plegado', () async {
      final repo = FakeProjectsRepository();
      final c = ProjectsController(repo);
      await c.load();
      await c.importJira(const [
        Project(name: 'T-1 a', jiraKey: 'T-1', jiraParentKey: 'S-9'),
        Project(name: 'T-2 b', jiraKey: 'T-2', jiraParentKey: 'S-9'),
      ]);
      await c.replaceGroups(const [JiraGroup(key: 'S-9', summary: 'hist', url: 'u')]);
      expect(c.visibleTree.map((r) => r.key), ['S-9', 'T-1', 'T-2']);

      await c.toggleCollapsed('S-9');
      expect(c.visibleTree.map((r) => r.key), ['S-9']);
      // La lista plana y los totales siguen viendo solo los tickets.
      expect(c.visibleProjects.length, 2);
      expect(c.projects.length, 2);
      c.dispose();
    });
  });
}
