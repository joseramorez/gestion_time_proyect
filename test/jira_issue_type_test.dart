import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/data/datasources/app_database.dart';
import 'package:gestion_time_proyect/data/datasources/icon_cache.dart';
import 'package:gestion_time_proyect/data/datasources/jira_api.dart';
import 'package:gestion_time_proyect/data/datasources/jira_oauth.dart';
import 'package:gestion_time_proyect/data/datasources/secret_store.dart';
import 'package:gestion_time_proyect/data/models/jira_session_model.dart';
import 'package:gestion_time_proyect/data/repository/projects_repository_impl.dart';
import 'package:gestion_time_proyect/domain/entities/jira_entities.dart';
import 'package:gestion_time_proyect/domain/entities/jira_live.dart';
import 'package:gestion_time_proyect/domain/entities/project.dart';
import 'package:gestion_time_proyect/presentation/viewModels/jira_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/projects_controller.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Este archivo NO usa testWidgets ni el servidor OAuth local: la sesión se precarga.

const site = JiraSite(
  id: 'cloud-1',
  name: 'Acme',
  url: 'https://acme.atlassian.net',
);
final png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);

http.Response json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, Object?> issue(String key, Map<String, Object?>? type) => {
  'key': key,
  'fields': {
    'summary': 's',
    'issuetype': ?type,
    'status': {
      'name': 'En curso',
      'statusCategory': {'key': 'indeterminate'},
    },
  },
};

String iconUrl(int id) =>
    'https://acme.atlassian.net/rest/api/2/universal_avatar/view/type/issuetype/avatar/$id?size=medium';

void main() {
  group('JiraApi.avatarIdOf', () {
    test('saca el id de las formas de URL conocidas', () {
      expect(JiraApi.avatarIdOf(iconUrl(10318)), '10318');
      expect(
        JiraApi.avatarIdOf(
          'https://x.atlassian.net/secure/viewavatar?size=medium&avatarId=10303&avatarType=issuetype',
        ),
        '10303',
      );
    });

    test('sin id (icono estático antiguo) o sin URL → null', () {
      expect(
        JiraApi.avatarIdOf(
          'https://x.atlassian.net/images/icons/issuetypes/bug.png',
        ),
        isNull,
      );
      expect(JiraApi.avatarIdOf(null), isNull);
    });
  });

  group('JiraApi: tipo de ticket', () {
    test(
      'assignedToMe lee nombre, icono y nivel; una subtarea sin nivel es −1',
      () async {
        final api = JiraApi(
          client: MockClient(
            (req) async => json({
              'issues': [
                issue('A-1', {
                  'name': 'Error',
                  'iconUrl': iconUrl(1),
                  'hierarchyLevel': 0,
                  'subtask': false,
                }),
                issue('A-2', {
                  'name': 'Epic',
                  'iconUrl': iconUrl(2),
                  'hierarchyLevel': 1,
                }),
                issue('A-3', {'name': 'Subtarea', 'subtask': true}),
                issue('A-4', null),
              ],
              'isLast': true,
            }),
          ),
        );
        final issues = await api.assignedToMe(accessToken: 't', site: site);

        expect(issues[0].issueType, 'Error');
        expect(issues[0].issueTypeIconUrl, iconUrl(1));
        expect(issues[0].issueTypeLevel, 0);
        expect(issues[1].issueTypeLevel, 1);
        expect(issues[2].issueTypeLevel, -1);
        expect(issues[2].issueTypeIconUrl, isNull);
        expect(issues[3].issueType, isNull);

        final p = issues[0].toProject();
        expect(p.jiraIssueType, 'Error');
        expect(p.jiraIssueTypeIconUrl, iconUrl(1));
        expect(p.jiraIssueTypeLevel, 0);
      },
    );

    test('liveInfoFor también devuelve el tipo', () async {
      final api = JiraApi(
        client: MockClient(
          (req) async => json({
            'issues': [
              issue('A-1', {
                'name': 'Historia',
                'iconUrl': iconUrl(5),
                'hierarchyLevel': 0,
              }),
            ],
          }),
        ),
      );
      final r = await api.liveInfoFor(
        accessToken: 't',
        site: site,
        keys: ['A-1'],
      );
      expect(r['A-1']!.issueType, 'Historia');
      expect(r['A-1']!.issueTypeIconUrl, iconUrl(5));
      expect(r['A-1']!.issueTypeLevel, 0);
    });
  });

  group('JiraApi.issueTypeIcon', () {
    http.Response image(List<int> bytes, [String type = 'image/png']) =>
        http.Response.bytes(bytes, 200, headers: {'content-type': type});

    test('pide el avatar por api.atlassian.com, en PNG y con el token', () async {
      late http.Request sent;
      final api = JiraApi(
        client: MockClient((req) async {
          sent = req;
          return image(png);
        }),
      );
      final r = await api.issueTypeIcon(
        accessToken: 'tok',
        site: site,
        iconUrl: iconUrl(10318),
      );

      expect(r, png);
      expect(sent.url.host, 'api.atlassian.com');
      expect(
        sent.url.path,
        '/ex/jira/cloud-1/rest/api/3/universal_avatar/view/type/issuetype/avatar/10318',
      );
      expect(sent.url.queryParameters['format'], 'png');
      expect(sent.headers['Authorization'], 'Bearer tok');
    });

    test('cualquier fallo devuelve null y no lanza', () async {
      Future<Uint8List?> run(
        Future<http.Response> Function(http.Request) h, [
        String? url,
      ]) => JiraApi(
        client: MockClient(h),
      ).issueTypeIcon(accessToken: 't', site: site, iconUrl: url ?? iconUrl(1));

      expect(await run((_) async => http.Response('', 403)), isNull);
      expect(
        await run((_) async => http.Response('', 401)),
        isNull,
      ); // sin JiraUnauthorized
      expect(await run((_) async => image(png, 'image/svg+xml')), isNull);
      expect(await run((_) async => image(png, 'text/html')), isNull);
      expect(await run((_) async => image(const [])), isNull);
      expect(
        await run((_) async => throw const SocketException('sin red')),
        isNull,
      );
      var called = false;
      expect(
        await run((_) async {
          called = true;
          return image(png);
        }, 'https://x.atlassian.net/images/bug.png'),
        isNull,
      );
      expect(called, isFalse); // sin id no se hace ninguna petición
    });
  });

  group('base de datos v9', () {
    test('migración v8 → v9 conserva los datos y deja el tipo vacío', () async {
      final dir = Directory.systemTemp.createTempSync('v8');
      try {
        final file = '${dir.path}${Platform.pathSeparator}v8.db';
        sqfliteFfiInit();
        final old = await databaseFactoryFfi.openDatabase(
          file,
          options: OpenDatabaseOptions(
            version: 8,
            onCreate: (db, _) async {
              await db.execute('''
                CREATE TABLE projects (
                  id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
                  description TEXT NOT NULL DEFAULT '', link TEXT NOT NULL DEFAULT '',
                  accumulated_ms INTEGER NOT NULL DEFAULT 0, started_at_ms INTEGER,
                  time_since_ms INTEGER, jira_key TEXT,
                  jira_logged_ms INTEGER NOT NULL DEFAULT 0, jira_status TEXT,
                  jira_status_category TEXT, jira_estimate_s INTEGER,
                  jira_remaining_s INTEGER, jira_spent_s INTEGER)''');
              await db.execute(
                'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
              );
              await db.insert('projects', {
                'name': 'viejo',
                'accumulated_ms': 7000,
                'jira_key': 'K-1',
              });
            },
          ),
        );
        await old.close();

        final db = await AppDatabase.open(path: file);
        final row = (await db.projects()).single;
        expect(row.name, 'viejo');
        expect(row.accumulatedMs, 7000);
        expect(row.jiraIssueType, isNull);
        expect(row.jiraIssueTypeIconUrl, isNull);
        expect(row.jiraIssueTypeLevel, isNull);
        await db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('el tipo se guarda, y un refresco sin tipo no lo borra', () async {
      final db = await AppDatabase.open(path: inMemoryDatabasePath);
      await db.upsertJira(
        const JiraIssue(
          key: 'K-1',
          summary: 'a',
          description: '',
          url: 'u',
          issueType: 'Error',
          issueTypeIconUrl: 'i',
          issueTypeLevel: 0,
        ).toProject(),
      );
      expect((await db.projects()).single.jiraIssueType, 'Error');

      // `changeStatus` / un upsert sin tipo no deben borrarlo.
      await db.setJiraLive({
        'K-1': const JiraLive(status: 'Listo', category: 'done'),
      });
      var p = (await db.projects()).single;
      expect(p.jiraStatus, 'Listo');
      expect(p.jiraIssueType, 'Error');
      expect(p.jiraIssueTypeIconUrl, 'i');
      expect(p.jiraIssueTypeLevel, 0);

      await db.upsertJira(
        const JiraIssue(
          key: 'K-1',
          summary: 'a',
          description: '',
          url: 'u',
        ).toProject(),
      );
      p = (await db.projects()).single;
      expect(p.jiraIssueType, 'Error');
      expect(p.jiraIssueTypeIconUrl, 'i');

      // Si Jira informa otro tipo, sí se cambia.
      await db.setJiraLive({
        'K-1': const JiraLive(issueType: 'Historia', issueTypeLevel: 0),
      });
      p = (await db.projects()).single;
      expect(p.jiraIssueType, 'Historia');
      expect(p.jiraIssueTypeIconUrl, isNull);
      await db.close();
    });
  });

  group('JiraController.loadTypeIcons', () {
    late AppDatabase db;
    late ProjectsController projects;
    late MemorySecretStore store;
    late MemoryIconCache cache;
    late List<String> requested; // ids de avatar pedidos a la red
    late int replyCode;

    setUp(() async {
      db = await AppDatabase.open(path: inMemoryDatabasePath);
      projects = ProjectsController(ProjectsRepositoryImpl(db));
      await projects.load();
      store = MemorySecretStore();
      cache = MemoryIconCache();
      requested = [];
      replyCode = 200;
      store.data['jira_session'] = JiraSessionModel.toJson(
        JiraSession(
          tokens: TokenSet(
            accessToken: 'a',
            refreshToken: 'r',
            expiresAt: DateTime.now().add(const Duration(hours: 1)),
            scope: 'read:jira-work write:jira-work',
          ),
          sites: const [site],
          siteId: site.id,
        ),
      );
    });

    tearDown(() async {
      projects.dispose();
      await db.close();
    });

    Future<JiraController> build({IconCache? iconCache}) async {
      final mock = MockClient((req) async {
        requested.add(req.url.pathSegments.last);
        return replyCode == 200
            ? http.Response.bytes(
                png,
                200,
                headers: {'content-type': 'image/png'},
              )
            : http.Response('', replyCode);
      });
      final jira = JiraController(
        store: store,
        oauth: JiraOAuth(client: mock, openBrowser: (_) async => false),
        api: JiraApi(client: mock),
        iconCache: iconCache ?? cache,
      );
      await jira.load();
      return jira;
    }

    Project p(int n, int avatar) => Project(
      id: n,
      name: 'T-$n',
      jiraKey: 'T-$n',
      jiraIssueType: 'Tipo$avatar',
      jiraIssueTypeIconUrl: iconUrl(avatar),
    );

    test(
      'descarga una vez por tipo aunque varios tickets lo compartan, y lo guarda',
      () async {
        final jira = await build();
        final list = [p(1, 7), p(2, 7), p(3, 8)];
        await jira.loadTypeIcons(list);

        expect(requested.toSet(), {'7', '8'});
        expect(requested, hasLength(2));
        expect(jira.typeIconFor(list[0]), png);
        expect(jira.typeIconFor(list[1]), png);
        expect(cache.store.keys.toSet(), {'cloud-1_7', 'cloud-1_8'});

        await jira.loadTypeIcons(list); // ya los tiene: ninguna petición más
        expect(requested, hasLength(2));
      },
    );

    test('el disco va primero y sin red no se pide nada', () async {
      cache.store['cloud-1_7'] = png;
      final jira = await build();
      await jira.loadTypeIcons([p(1, 7)], network: false);
      expect(jira.typeIconFor(p(1, 7)), png);

      await jira.loadTypeIcons([p(2, 9)], network: false);
      expect(requested, isEmpty);
      expect(jira.typeIconFor(p(2, 9)), isNull);

      await jira.loadTypeIcons([p(1, 7)]); // lo del disco no se vuelve a pedir
      expect(requested, isEmpty);
    });

    test(
      'un fallo no se reintenta en la misma ejecución y no deja error',
      () async {
        replyCode = 403;
        final jira = await build();
        await jira.loadTypeIcons([p(1, 7)]);
        await jira.loadTypeIcons([p(1, 7)]);

        expect(requested, ['7']);
        expect(jira.typeIconFor(p(1, 7)), isNull);
        expect(jira.error, isNull);
        expect(jira.signedIn, isTrue);
        expect(cache.store, isEmpty);
      },
    );

    test('sin sesión no hace nada, y sin icono descargable tampoco', () async {
      store.data.clear();
      final jira = await build();
      await jira.loadTypeIcons([p(1, 7)]);
      expect(requested, isEmpty);

      final signed = await (() async {
        store.data['jira_session'] = JiraSessionModel.toJson(
          JiraSession(
            tokens: TokenSet(
              accessToken: 'a',
              refreshToken: 'r',
              expiresAt: DateTime.now().add(const Duration(hours: 1)),
            ),
            sites: const [site],
            siteId: site.id,
          ),
        );
        return build();
      })();
      await signed.loadTypeIcons([
        const Project(id: 1, name: 'x', jiraIssueType: 'Error'),
      ]);
      expect(requested, isEmpty);
    });
  });
}
