import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/data/datasources/jira_api.dart';
import 'package:gestion_time_proyect/data/datasources/jira_oauth.dart';
import 'package:gestion_time_proyect/data/datasources/secret_store.dart';
import 'package:gestion_time_proyect/data/models/jira_session_model.dart';
import 'package:gestion_time_proyect/domain/entities/jira_entities.dart';
import 'package:gestion_time_proyect/domain/entities/project.dart';
import 'package:gestion_time_proyect/presentation/screens/dialogs/jira_cut_dialog.dart';
import 'package:gestion_time_proyect/presentation/viewModels/jira_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/projects_controller.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/fakes.dart';

// Sin servidor OAuth local: la sesión se precarga en un almacén en memoria.

/// Al enviar a Jira desde la tarjeta: el cronómetro se detiene y queda en cero; si corría,
/// se pregunta si se pone en marcha otra vez.
void main() {
  const site = JiraSite(
    id: 'cloud-1',
    name: 'Acme',
    url: 'https://acme.atlassian.net',
  );
  late FakeProjectsRepository repo;
  late ProjectsController projects;
  late JiraController jira;
  late int worklogPosts;

  Future<void> setUpTicket({required bool running}) async {
    worklogPosts = 0;
    repo = FakeProjectsRepository();
    await repo.insert(
      Project(
        name: 'ABC-1 Revisar pagos',
        jiraKey: 'ABC-1',
        accumulatedMs: running ? 0 : 125000,
        startedAtMs: running
            ? DateTime.now().millisecondsSinceEpoch - 125000
            : null,
      ),
    );
    projects = ProjectsController(repo);
    await projects.load();

    final store = MemorySecretStore();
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
    final mock = MockClient((req) async {
      if (req.method == 'POST' && req.url.path.endsWith('/worklog')) {
        worklogPosts++;
        return http.Response(jsonEncode({'id': '1'}), 201);
      }
      return http.Response(
        jsonEncode({'issues': []}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    jira = JiraController(
      store: store,
      oauth: JiraOAuth(openBrowser: (_) async => false, client: mock),
      api: JiraApi(client: mock),
    );
    await jira.load();
  }

  void uiTest(
    String name,
    Future<void> Function(WidgetTester tester) body, {
    bool running = true,
  }) {
    testWidgets(name, (tester) async {
      await setUpTicket(running: running);
      tester.view.physicalSize = const Size(700, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showJiraCutDialog(
                  context,
                  jira,
                  projects,
                  projects.projects.single,
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      try {
        await body(tester);
      } finally {
        // el cronómetro deja un temporizador periódico: se libera dentro del test
        await tester.pumpWidget(const SizedBox());
        projects.dispose();
      }
    });
  }

  Future<void> send(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Enviar a Jira'));
    await tester.pumpAndSettle();
  }

  const asked = 'Tiempo enviado';

  uiTest(
    'al enviar, el cronómetro que corría se detiene en cero y pregunta si se pone en marcha otra vez',
    (tester) async {
      await send(tester);

      expect(worklogPosts, 1);
      final p = projects.projects.single;
      expect(p.isRunning, isFalse);
      expect(p.accumulatedMs, 0);
      expect(p.jiraLoggedMs, inInclusiveRange(120000, 130000));
      expect(find.text(asked), findsOneWidget);
      expect(
        find.text(
          'El cronómetro se detuvo y quedó en cero. ¿Quieres ponerlo en marcha otra vez?',
        ),
        findsOneWidget,
      );
      // ya no se pregunta si detenerlo o reiniciarlo
      expect(find.text('Detener'), findsNothing);
      expect(find.text('Reiniciar'), findsNothing);
    },
  );

  uiTest('«No» lo deja detenido y en cero', (tester) async {
    await send(tester);
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();

    expect(find.text(asked), findsNothing);
    expect(projects.projects.single.isRunning, isFalse);
    expect(projects.projects.single.elapsed(), Duration.zero);
  });

  uiTest('«Poner en marcha» lo arranca desde cero', (tester) async {
    await send(tester);
    await tester.tap(find.text('Poner en marcha'));
    await tester.pumpAndSettle();

    final p = projects.projects.single;
    expect(p.isRunning, isTrue);
    expect(p.accumulatedMs, 0);
    expect(p.elapsed(), lessThan(const Duration(seconds: 5)));
  });

  uiTest('cerrar la pregunta con Esc equivale a «No»', (tester) async {
    await send(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.text(asked), findsNothing);
    expect(projects.projects.single.isRunning, isFalse);
  });

  uiTest('sin reiniciar se detiene igual y conserva lo que sobra', (
    tester,
  ) async {
    await tester.tap(find.text('Reiniciar el cronómetro al subir'));
    await tester.enterText(find.widgetWithText(TextField, 'min'), '1');
    await tester.pump();
    await send(tester);

    final p = projects.projects.single;
    expect(p.isRunning, isFalse);
    // 2 m 05 s medidos − 1 m enviado ≈ 1 m 05 s (el reloj real corrió unos segundos más)
    expect(p.elapsed(), greaterThanOrEqualTo(const Duration(seconds: 64)));
    expect(p.elapsed(), lessThan(const Duration(seconds: 80)));
    expect(
      find.textContaining('El cronómetro se detuvo en 00:01:'),
      findsOneWidget,
    );
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
  });

  uiTest('un ticket pausado se envía sin preguntar y queda en cero', (
    tester,
  ) async {
    await send(tester);

    expect(worklogPosts, 1);
    expect(find.text(asked), findsNothing);
    final p = projects.projects.single;
    expect(p.isRunning, isFalse);
    expect(p.accumulatedMs, 0);
  }, running: false);
}
