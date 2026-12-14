import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/data/datasources/jira_api.dart';
import 'package:gestion_time_proyect/data/datasources/jira_oauth.dart';
import 'package:gestion_time_proyect/data/datasources/secret_store.dart';
import 'package:gestion_time_proyect/data/models/jira_session_model.dart';
import 'package:gestion_time_proyect/domain/entities/jira_entities.dart';
import 'package:gestion_time_proyect/domain/errors/jira_exceptions.dart';
import 'package:gestion_time_proyect/presentation/viewModels/jira_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/projects_controller.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fakes.dart';

// Este archivo NO usa testWidgets ni el servidor OAuth local: la sesión se precarga.

const site = JiraSite(
  id: 'cloud-1',
  name: 'Acme',
  url: 'https://acme.atlassian.net',
);
const me = 'acc-me';

http.Response json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, Object?> worklog(String author, String started, int seconds) => {
  'author': {'accountId': author},
  'started': started,
  'timeSpentSeconds': seconds,
};

final from = DateTime(2026, 12, 14);
final to = DateTime(2026, 12, 21);

void main() {
  group('JiraApi.worklogsOf', () {
    late List<Uri> calls;

    JiraApi api(
      Future<http.Response> Function(http.Request req) onWorklog, {
      List<Map<String, Object?>>? issues,
    }) {
      calls = [];
      return JiraApi(
        client: MockClient((req) async {
          calls.add(req.url);
          if (req.url.path.endsWith('/search/jql')) {
            return json({
              'issues':
                  issues ??
                  [
                    {
                      'key': 'A-1',
                      'fields': {'summary': 'Pagos'},
                    },
                    {
                      'key': 'B-2',
                      'fields': {'summary': 'Login'},
                    },
                  ],
              'isLast': true,
            });
          }
          return onWorklog(req);
        }),
      );
    }

    Future<List<dynamic>> run(JiraApi a) => a.worklogsOf(
      accessToken: 't',
      site: site,
      accountId: me,
      from: from,
      to: to,
    );

    test(
      'busca los tickets con registros propios y pide los worklogs de cada uno',
      () async {
        final a = api(
          (req) async => json({'worklogs': <Object>[], 'total': 0}),
        );
        await run(a);

        final search = calls.firstWhere((u) => u.path.endsWith('/search/jql'));
        expect(search.host, 'api.atlassian.com');
        expect(
          search.queryParameters['jql'],
          'worklogAuthor = currentUser() AND worklogDate >= "2026-12-13" AND worklogDate <= "2026-12-21"',
        );
        final wl = calls.where((u) => u.path.endsWith('/worklog')).toList();
        expect(wl.map((u) => u.path), [
          '/ex/jira/cloud-1/rest/api/3/issue/A-1/worklog',
          '/ex/jira/cloud-1/rest/api/3/issue/B-2/worklog',
        ]);
        expect(
          wl.first.queryParameters['startedAfter'],
          '${DateTime(2026, 12, 13).millisecondsSinceEpoch}',
        );
        expect(
          wl.first.queryParameters['startedBefore'],
          '${to.add(const Duration(days: 1)).millisecondsSinceEpoch}',
        );
      },
    );

    test(
      'solo cuenta los registros propios y toma el día de `started` tal cual',
      () async {
        final a = api((req) async {
          if (req.url.path.contains('/A-1/')) {
            return json({
              'worklogs': [
                worklog(me, '2026-12-14T09:00:00.000-0600', 3600),
                worklog(
                  'otro',
                  '2026-12-14T09:00:00.000-0600',
                  9999,
                ), // de otra persona
                worklog(me, '2026-12-16T23:30:00.000+0000', 1800),
              ],
              'total': 3,
            });
          }
          return json({
            'worklogs': [worklog(me, '2026-12-15T08:00:00.000-0600', 600)],
            'total': 1,
          });
        });
        final r = await run(a);

        expect(r.map((e) => (e.issueKey, e.day, e.seconds)), [
          ('A-1', '2026-12-14', 3600),
          ('A-1', '2026-12-16', 1800),
          ('B-2', '2026-12-15', 600),
        ]);
        expect(r.first.issueSummary, 'Pagos');
      },
    );

    test('pide más páginas mientras falten worklogs', () async {
      final a = api(
        (req) async {
          final start = int.parse(req.url.queryParameters['startAt']!);
          return json({
            'worklogs': start == 0
                ? [
                    worklog(me, '2026-12-14T09:00:00.000-0600', 60),
                    worklog(me, '2026-12-14T10:00:00.000-0600', 60),
                  ]
                : [worklog(me, '2026-12-15T09:00:00.000-0600', 60)],
            'total': 3,
          });
        },
        issues: [
          {
            'key': 'A-1',
            'fields': {'summary': 'x'},
          },
        ],
      );
      final r = await run(a);

      expect(r, hasLength(3));
      final starts = calls
          .where((u) => u.path.endsWith('/worklog'))
          .map((u) => u.queryParameters['startAt'])
          .toList();
      expect(starts, ['0', '2']);
    });

    test(
      'un ticket sin acceso (403/404) se omite sin tirar el resto',
      () async {
        final a = api((req) async {
          if (req.url.path.contains('/A-1/')) return http.Response('', 403);
          return json({
            'worklogs': [worklog(me, '2026-12-15T08:00:00.000-0600', 600)],
            'total': 1,
          });
        });
        final r = await run(a);
        expect(r.map((e) => e.issueKey), ['B-2']);
      },
    );

    test('procesa más de 4 tickets (en grupos)', () async {
      final a = api(
        (req) async => json({
          'worklogs': [worklog(me, '2026-12-15T08:00:00.000-0600', 60)],
          'total': 1,
        }),
        issues: [
          for (var i = 1; i <= 9; i++)
            {
              'key': 'K-$i',
              'fields': {'summary': 's'},
            },
        ],
      );
      expect(await run(a), hasLength(9));
    });

    test('401 → JiraUnauthorized; otro error incluye el código', () async {
      await expectLater(
        run(api((req) async => http.Response('', 401))),
        throwsA(isA<JiraUnauthorized>()),
      );
      await expectLater(
        run(
          api(
            (req) async => json({
              'errorMessages': ['boom'],
            }, 500),
          ),
        ),
        throwsA(
          isA<JiraApiException>().having(
            (e) => e.message,
            'message',
            allOf(contains('500'), contains('boom')),
          ),
        ),
      );
    });
  });

  group('JiraApi.myAccountId', () {
    JiraApi api(http.Response Function(http.Request) h) =>
        JiraApi(client: MockClient((req) async => h(req)));

    test('es el assignee de lo asignado al usuario', () async {
      late Uri sent;
      final a = api((req) {
        sent = req.url;
        return json({
          'issues': [
            {
              'key': 'A-1',
              'fields': {
                'assignee': {'accountId': me},
              },
            },
          ],
        });
      });
      expect(await a.myAccountId(accessToken: 't', site: site), me);
      expect(sent.queryParameters['jql'], contains('assignee = currentUser()'));
      expect(
        sent.queryParameters['jql'],
        isNot(contains('statusCategory')),
      ); // también terminados
      expect(sent.queryParameters['maxResults'], '1');
    });

    test('sin tickets asignados → null; 401 → JiraUnauthorized', () async {
      expect(
        await api(
          (_) => json({'issues': <Object>[]}),
        ).myAccountId(accessToken: 't', site: site),
        isNull,
      );
      await expectLater(
        api(
          (_) => http.Response('', 401),
        ).myAccountId(accessToken: 't', site: site),
        throwsA(isA<JiraUnauthorized>()),
      );
    });

    test('assignedToMe lee el accountId del assignee', () async {
      final a = api(
        (_) => json({
          'issues': [
            {
              'key': 'A-1',
              'fields': {
                'summary': 's',
                'assignee': {'accountId': me},
              },
            },
            {
              'key': 'A-2',
              'fields': {'summary': 's'},
            },
          ],
          'isLast': true,
        }),
      );
      final issues = await a.assignedToMe(accessToken: 't', site: site);
      expect(issues[0].assigneeId, me);
      expect(issues[1].assigneeId, isNull);
    });
  });

  group('JiraController.myWorklogs', () {
    late MemorySecretStore store;
    late List<String> paths;
    late int assignedQueries;
    late Map<String, Object?> assignedReply;

    JiraController build({bool signedIn = true}) {
      store = MemorySecretStore();
      paths = [];
      assignedQueries = 0;
      if (signedIn) {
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
      }
      final mock = MockClient((req) async {
        paths.add(req.url.path);
        if (req.url.path.endsWith('/search/jql')) {
          final jql = req.url.queryParameters['jql']!;
          if (jql.startsWith('worklogAuthor')) {
            return json({
              'issues': [
                {
                  'key': 'A-1',
                  'fields': {'summary': 'Pagos'},
                },
              ],
              'isLast': true,
            });
          }
          assignedQueries++;
          return json(assignedReply);
        }
        return json({
          'worklogs': [worklog(me, '2026-12-15T09:00:00.000-0600', 3600)],
          'total': 1,
        });
      });
      return JiraController(
        store: store,
        oauth: JiraOAuth(openBrowser: (_) async => false, client: mock),
        api: JiraApi(client: mock),
      );
    }

    setUp(() {
      assignedReply = {
        'issues': [
          {
            'key': 'A-1',
            'fields': {
              'assignee': {'accountId': me},
            },
          },
        ],
      };
    });

    test('con el accountId guardado no consulta quién eres', () async {
      final jira = build();
      await jira.load();
      store.data['jira_account_id'] = me;

      final r = await jira.myWorklogs(from, to);

      expect(r.error, isNull);
      expect(r.entries.map((e) => (e.issueKey, e.day, e.seconds)), [
        ('A-1', '2026-12-15', 3600),
      ]);
      expect(assignedQueries, 0);
    });

    test('sin accountId lo descubre por lo asignado y lo guarda', () async {
      final jira = build();
      await jira.load();

      final r = await jira.myWorklogs(from, to);

      expect(r.error, isNull);
      expect(r.entries, hasLength(1));
      expect(assignedQueries, 1);
      expect(store.data['jira_account_id'], me);

      await jira.myWorklogs(from, to); // la segunda vez ya no pregunta
      expect(assignedQueries, 1);
    });

    test('sin tickets asignados ni accountId explica qué falta', () async {
      final jira = build();
      await jira.load();
      assignedReply = {'issues': <Object>[]};

      final r = await jira.myWorklogs(from, to);

      expect(r.entries, isEmpty);
      expect(r.error, contains('identificar tu cuenta'));
      expect(store.data.containsKey('jira_account_id'), isFalse);
    });

    test('sin sesión no pide nada', () async {
      final jira = build(signedIn: false);
      await jira.load();

      final r = await jira.myWorklogs(from, to);

      expect(r.error, contains('Inicia sesión'));
      expect(paths, isEmpty);
    });

    test('sincronizar guarda el accountId y cerrar sesión lo borra', () async {
      final jira = build();
      await jira.load();
      final projects = ProjectsController(FakeProjectsRepository());
      await projects.load();

      await jira.sync(projects);
      expect(store.data['jira_account_id'], me);

      await jira.signOut();
      expect(store.data.containsKey('jira_account_id'), isFalse);
      projects.dispose();
    });
  });
}
