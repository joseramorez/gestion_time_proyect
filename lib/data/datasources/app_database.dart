import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:gestion_time_proyect/domain/entities/jira_group.dart';
import 'package:gestion_time_proyect/domain/entities/jira_live.dart';
import 'package:gestion_time_proyect/domain/entities/project.dart';
import 'package:gestion_time_proyect/data/models/project_model.dart';

/// Acceso a SQLite. Los cambios se escriben en cuanto ocurren.
class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;

  static Future<AppDatabase> open({String? path}) async {
    sqfliteFfiInit();
    final factory = databaseFactoryFfi;
    final dbPath =
        path ??
        p.join(
          (await getApplicationSupportDirectory()).path,
          'gestion_time.db',
        );
    if (path == null) {
      await Directory(p.dirname(dbPath)).create(recursive: true);
    }
    final db = await factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 10,
        // Sin esto SQLite ignora las claves foráneas y `ON DELETE CASCADE` no actúa.
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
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
              jira_type_level INTEGER,
              jira_parent_key TEXT
            )
          ''');
          await db.execute(
            'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
          await _createJiraIndex(db);
          await _createDaySent(db);
          await _createJiraGroups(db);
        },
        onUpgrade: (db, oldVersion, _) async {
          if (oldVersion < 2) {
            await db.execute('ALTER TABLE projects ADD COLUMN jira_key TEXT');
            await _createJiraIndex(db);
          }
          if (oldVersion < 3) {
            await db.execute(
              'ALTER TABLE projects ADD COLUMN jira_logged_ms INTEGER NOT NULL DEFAULT 0',
            );
          }
          if (oldVersion < 4) {
            await db.execute(
              'ALTER TABLE projects ADD COLUMN jira_status TEXT',
            );
            await db.execute(
              'ALTER TABLE projects ADD COLUMN jira_status_category TEXT',
            );
          }
          if (oldVersion < 5) {
            await db.execute(
              'ALTER TABLE projects ADD COLUMN jira_estimate_s INTEGER',
            );
            await db.execute(
              'ALTER TABLE projects ADD COLUMN jira_remaining_s INTEGER',
            );
            await db.execute(
              'ALTER TABLE projects ADD COLUMN jira_spent_s INTEGER',
            );
          }
          if (oldVersion < 6) {
            await _createDaySent(db);
          }
          if (oldVersion < 7) {
            // El historial de tramos y los cortes diarios obligatorios se retiraron: el
            // progreso del día sale ahora de los cronómetros actuales.
            await db.execute('DROP TABLE IF EXISTS work_intervals');
            await db.execute('DROP TABLE IF EXISTS day_cuts');
          }
          if (oldVersion < 8) {
            // Desde cuándo viene el tiempo de cada ticket; lo anterior no se puede saber.
            await db.execute(
              'ALTER TABLE projects ADD COLUMN time_since_ms INTEGER',
            );
          }
          if (oldVersion < 9) {
            // Tipo del ticket de Jira (nombre, URL de su icono y nivel de jerarquía).
            await db.execute('ALTER TABLE projects ADD COLUMN jira_type TEXT');
            await db.execute(
              'ALTER TABLE projects ADD COLUMN jira_type_icon TEXT',
            );
            await db.execute(
              'ALTER TABLE projects ADD COLUMN jira_type_level INTEGER',
            );
          }
          if (oldVersion < 10) {
            // Jerarquía: padre de cada ticket y los ancestros que no están en la lista.
            await db.execute(
              'ALTER TABLE projects ADD COLUMN jira_parent_key TEXT',
            );
            await _createJiraGroups(db);
          }
        },
      ),
    );
    return AppDatabase._(db);
  }

  /// Lo subido a Jira cada día por ticket (para "subido hoy"). Cae con el ticket.
  static Future<void> _createDaySent(Database db) => db.execute('''
    CREATE TABLE IF NOT EXISTS day_sent (
      day TEXT NOT NULL,
      project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
      seconds INTEGER NOT NULL,
      PRIMARY KEY (day, project_id)
    )
  ''');

  /// Ancestros de los tickets de la lista que no están en ella (cabeceras de grupo). Se
  /// reemplaza entera en cada sincronización.
  static Future<void> _createJiraGroups(Database db) => db.execute('''
    CREATE TABLE IF NOT EXISTS jira_groups (
      key TEXT PRIMARY KEY,
      summary TEXT NOT NULL DEFAULT '',
      url TEXT NOT NULL DEFAULT '',
      type TEXT,
      type_icon TEXT,
      type_level INTEGER,
      status TEXT,
      status_category TEXT,
      parent_key TEXT
    )
  ''');

  static Future<void> _createJiraIndex(Database db) => db.execute(
    'CREATE UNIQUE INDEX idx_projects_jira_key ON projects(jira_key) '
    'WHERE jira_key IS NOT NULL',
  );

  /// Inserta o actualiza una entrada importada de Jira, identificada por su
  /// clave. Al actualizar solo cambia nombre, descripción, enlace y los datos de
  /// Jira (estado y seguimiento de tiempo): el tiempo medido aquí y el estado del
  /// cronómetro no se tocan. Devuelve `true` si es nueva.
  Future<bool> upsertJira(Project issue) async {
    final key = issue.jiraKey!;
    final updated = await _db.update(
      'projects',
      {
        'name': issue.name,
        'description': issue.description,
        'link': issue.link,
        'jira_status': issue.jiraStatus,
        'jira_status_category': issue.jiraStatusCategory,
        'jira_estimate_s': issue.jiraEstimateSeconds,
        'jira_remaining_s': issue.jiraRemainingSeconds,
        'jira_spent_s': issue.jiraSpentSeconds,
        // El padre viene siempre de la búsqueda: `null` = ahora no tiene.
        'jira_parent_key': issue.jiraParentKey,
        // Solo si Jira lo informó: no se borra un tipo ya conocido.
        if (issue.jiraIssueType != null) ...{
          'jira_type': issue.jiraIssueType,
          'jira_type_icon': issue.jiraIssueTypeIconUrl,
          'jira_type_level': issue.jiraIssueTypeLevel,
        },
      },
      where: 'jira_key = ?',
      whereArgs: [key],
    );
    if (updated > 0) return false;
    await _db.insert('projects', ProjectModel.toMap(issue));
    return true;
  }

  /// Actualiza solo los datos de Jira (estado y seguimiento de tiempo) de varias
  /// entradas, por clave. Un valor `null` sí se escribe: significa que Jira ya no
  /// lo informa (p. ej. le quitaron la estimación).
  Future<void> setJiraLive(Map<String, JiraLive> byKey) async {
    final batch = _db.batch();
    byKey.forEach(
      (key, v) => batch.update(
        'projects',
        {
          'jira_status': v.status,
          'jira_status_category': v.category,
          'jira_estimate_s': v.estimateSeconds,
          'jira_remaining_s': v.remainingSeconds,
          'jira_spent_s': v.spentSeconds,
          // El padre solo se escribe si se consultó (`changeStatus` no lo trae).
          if (v.parent != null) 'jira_parent_key': v.parent!.key,
          // El tipo solo se escribe si se consultó (p. ej. `changeStatus` no lo trae).
          if (v.issueType != null) ...{
            'jira_type': v.issueType,
            'jira_type_icon': v.issueTypeIconUrl,
            'jira_type_level': v.issueTypeLevel,
          },
        },
        where: 'jira_key = ?',
        whereArgs: [key],
      ),
    );
    await batch.commit(noResult: true);
  }

  Future<List<JiraGroup>> groups() async {
    final rows = await _db.query('jira_groups');
    return [
      for (final r in rows)
        JiraGroup(
          key: r['key'] as String,
          summary: (r['summary'] as String?) ?? '',
          url: (r['url'] as String?) ?? '',
          issueType: r['type'] as String?,
          issueTypeIconUrl: r['type_icon'] as String?,
          issueTypeLevel: r['type_level'] as int?,
          status: r['status'] as String?,
          statusCategory: r['status_category'] as String?,
          parentKey: r['parent_key'] as String?,
        ),
    ];
  }

  /// Sustituye todas las cabeceras de grupo (los ancestros que ya no hacen falta se van).
  Future<void> replaceGroups(List<JiraGroup> groups) async {
    final batch = _db.batch()..delete('jira_groups');
    for (final g in groups) {
      batch.insert('jira_groups', {
        'key': g.key,
        'summary': g.summary,
        'url': g.url,
        'type': g.issueType,
        'type_icon': g.issueTypeIconUrl,
        'type_level': g.issueTypeLevel,
        'status': g.status,
        'status_category': g.statusCategory,
        'parent_key': g.parentKey,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<List<Project>> projects() async {
    final rows = await _db.query('projects', orderBy: 'id');
    return rows.map(ProjectModel.fromMap).toList();
  }

  Future<int> insert(Project project) =>
      _db.insert('projects', ProjectModel.toMap(project));

  Future<void> update(Project project) => _db.update(
    'projects',
    ProjectModel.toMap(project),
    where: 'id = ?',
    whereArgs: [project.id],
  );

  Future<void> delete(int id) =>
      _db.delete('projects', where: 'id = ?', whereArgs: [id]);

  // --- lo subido a Jira por día ----------------------------------------------------

  Future<Map<int, int>> daySentOn(String day) async {
    final rows = await _db.query(
      'day_sent',
      where: 'day = ?',
      whereArgs: [day],
    );
    return {for (final r in rows) r['project_id'] as int: r['seconds'] as int};
  }

  Future<void> deleteDaySentOf(int projectId) =>
      _db.delete('day_sent', where: 'project_id = ?', whereArgs: [projectId]);

  Future<void> addDaySent(
    String day,
    int projectId,
    int seconds,
  ) => _db.rawInsert(
    'INSERT INTO day_sent (day, project_id, seconds) VALUES (?, ?, ?) '
    'ON CONFLICT(day, project_id) DO UPDATE SET seconds = seconds + excluded.seconds',
    [day, projectId, seconds],
  );

  Future<String?> setting(String key) async {
    final rows = await _db.query(
      'settings',
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setSetting(String key, String value) => _db.insert('settings', {
    'key': key,
    'value': value,
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> close() => _db.close();
}
