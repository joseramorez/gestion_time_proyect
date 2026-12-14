import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/config/theme/theme.dart';
import 'package:gestion_time_proyect/data/datasources/icon_cache.dart';
import 'package:gestion_time_proyect/data/datasources/jira_api.dart';
import 'package:gestion_time_proyect/data/datasources/jira_oauth.dart';
import 'package:gestion_time_proyect/data/datasources/secret_store.dart';
import 'package:gestion_time_proyect/data/models/jira_session_model.dart';
import 'package:gestion_time_proyect/domain/entities/jira_entities.dart';
import 'package:gestion_time_proyect/domain/entities/project.dart';
import 'package:gestion_time_proyect/domain/entities/project_filter.dart';
import 'package:gestion_time_proyect/presentation/screens/dialogs/project_info_dialog.dart';
import 'package:gestion_time_proyect/presentation/screens/home_page.dart';
import 'package:gestion_time_proyect/presentation/viewModels/daily_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/jira_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/projects_controller.dart';
import 'package:gestion_time_proyect/widgets/widgets.dart';

import '../support/fakes.dart';

/// PNG de 1×1 píxel (válido, para que `Image.memory` lo decodifique).
final pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);
const site = JiraSite(
  id: 'cloud-1',
  name: 'Acme',
  url: 'https://acme.atlassian.net',
);
const bugIcon =
    'https://acme.atlassian.net/rest/api/2/universal_avatar/view/type/issuetype/avatar/10318';

void main() {
  late FakeProjectsRepository repo;
  late ProjectsController projects;
  late DailyController daily;
  late JiraController jira;
  late FakeWindowService window;

  Future<void> setUpData({bool withIcons = false}) async {
    repo = FakeProjectsRepository();
    await repo.insert(
      const Project(
        name: 'ABC-1 Caída del login',
        jiraKey: 'ABC-1',
        jiraStatus: 'En curso',
        jiraStatusCategory: 'indeterminate',
        jiraIssueType: 'Error',
        jiraIssueTypeIconUrl: bugIcon,
        jiraIssueTypeLevel: 0,
      ),
    );
    await repo.insert(
      const Project(
        name: 'ABC-2 Pantalla de pagos',
        jiraKey: 'ABC-2',
        jiraStatus: 'Por hacer',
        jiraStatusCategory: 'new',
        jiraIssueType: 'Historia',
        jiraIssueTypeLevel: 0,
      ),
    );
    await repo.insert(const Project(name: 'Reunión'));
    projects = ProjectsController(repo);
    await projects.load();
    window = FakeWindowService();

    final store = MemorySecretStore();
    final cache = MemoryIconCache();
    if (withIcons) {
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
      cache.store['cloud-1_10318'] = pixel;
    }
    jira = JiraController(
      store: store,
      oauth: JiraOAuth(openBrowser: (_) async => false),
      api: JiraApi(),
      iconCache: cache,
    );
    await jira.load();
    await jira.loadTypeIcons(projects.projects, network: false);
    daily = DailyController(
      projects,
      FakeWorkLogRepository(),
      goal: const Duration(hours: 8),
    );
    await daily.load();
  }

  void uiTest(
    String name,
    Future<void> Function(WidgetTester tester) body, {
    Size size = const Size(700, 1000),
    bool withIcons = false,
  }) {
    testWidgets(name, (tester) async {
      await tester.runAsync(() => setUpData(withIcons: withIcons));
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('window_manager'),
        (call) async => call.method == 'getBounds'
            ? {'x': 0.0, 'y': 0.0, 'width': 700.0, 'height': 3000.0}
            : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          null,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            controller: projects,
            jira: jira,
            daily: daily,
            window: window,
          ),
        ),
      );
      await tester.pumpAndSettle();
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox());
        daily.dispose();
        projects.dispose();
      }
    });
  }

  Finder iconsIn(String name) => find.descendant(
    of: find.ancestor(of: find.text(name), matching: find.byType(Row)).first,
    matching: find.byType(IssueTypeIcon),
  );

  uiTest(
    'cada ticket de Jira muestra el icono de su tipo; una entrada manual, ninguno',
    (tester) async {
      expect(find.byType(IssueTypeIcon), findsNWidgets(2));
      expect(iconsIn('ABC-1 Caída del login'), findsOneWidget);
      expect(iconsIn('ABC-2 Pantalla de pagos'), findsOneWidget);

      // Sin icono oficial todavía: el de respaldo según el tipo.
      final bug = tester.widget<IssueTypeIcon>(
        iconsIn('ABC-1 Caída del login'),
      );
      expect(bug.bytes, isNull);
      expect(bug.fallback, AppIcons.issueTypeBug);
      expect(bug.tooltip, 'Error');
      final story = tester.widget<IssueTypeIcon>(
        iconsIn('ABC-2 Pantalla de pagos'),
      );
      expect(story.fallback, AppIcons.issueTypeStory);
      expect(find.byIcon(AppIcons.issueTypeBug), findsOneWidget);
    },
  );

  uiTest('con el icono oficial ya descargado se pinta esa imagen', (
    tester,
  ) async {
    final bug = tester.widget<IssueTypeIcon>(iconsIn('ABC-1 Caída del login'));
    expect(bug.bytes, pixel);
    expect(
      find.descendant(
        of: find.byType(IssueTypeIcon),
        matching: find.byType(Image),
      ),
      findsOneWidget, // el de «Historia» no tiene icono oficial → respaldo
    );
    expect(find.byIcon(AppIcons.issueTypeStory), findsOneWidget);
  }, withIcons: true);

  uiTest(
    'en la ventana mínima (360 px) la fila no se desborda',
    (tester) async {
      expect(tester.takeException(), isNull);
      expect(find.byType(IssueTypeIcon), findsNWidgets(2));
    },
    size: const Size(360, 700),
    withIcons: true,
  );

  uiTest('el filtro «Tipo» ofrece los tipos presentes y filtra la lista', (
    tester,
  ) async {
    await tester.tap(find.byTooltip('Filtros'));
    await tester.pumpAndSettle();

    expect(find.text('Tipo'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Error'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Historia'), findsOneWidget);
    expect(
      find.widgetWithText(FilterChip, ProjectFilter.noType),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(FilterChip, 'Error'));
    await tester.pumpAndSettle();
    expect(projects.filter.types, {'Error'});
    expect(projects.visibleProjects.map((p) => p.jiraKey), ['ABC-1']);
    expect(projects.filter.activeCount, 1);
  });

  testWidgets('la ficha de info muestra el tipo como una etiqueta', (
    tester,
  ) async {
    await setUpData();
    tester.view.physicalSize = const Size(700, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showProjectInfo(
                context,
                projects,
                projects.projects.first,
                jira: jira,
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppChip, 'Error'), findsOneWidget);
    expect(find.byType(IssueTypeIcon), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    daily.dispose();
    projects.dispose();
  });
}
