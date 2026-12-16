import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/config/theme/theme.dart';
import 'package:gestion_time_proyect/data/datasources/jira_api.dart';
import 'package:gestion_time_proyect/data/datasources/jira_oauth.dart';
import 'package:gestion_time_proyect/data/datasources/secret_store.dart';
import 'package:gestion_time_proyect/domain/entities/jira_group.dart';
import 'package:gestion_time_proyect/domain/entities/project.dart';
import 'package:gestion_time_proyect/presentation/screens/home_page.dart';
import 'package:gestion_time_proyect/presentation/screens/jira_group_tile.dart';
import 'package:gestion_time_proyect/presentation/screens/ticket_title.dart';
import 'package:gestion_time_proyect/presentation/viewModels/daily_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/jira_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/projects_controller.dart';

import '../support/fakes.dart';

void main() {
  late FakeProjectsRepository repo;
  late ProjectsController projects;
  late DailyController daily;
  late JiraController jira;

  // Épica E-1 (grupo) → historia S-9 (grupo) → tarea T-1 → subtarea U-1; T-2 es otra tarea de S-9
  // y «Reunión» es una entrada manual sin jerarquía.
  Future<void> setUpData() async {
    repo = FakeProjectsRepository();
    repo.groupRows.addAll(const [
      JiraGroup(
        key: 'S-9',
        summary: 'Historia grande',
        url: 'https://x.test/browse/S-9',
        issueType: 'Historia',
        issueTypeLevel: 0,
        status: 'En curso',
        statusCategory: 'indeterminate',
        parentKey: 'E-1',
      ),
      JiraGroup(
        key: 'E-1',
        summary: 'Épica enorme',
        url: 'https://x.test/browse/E-1',
        issueType: 'Épica',
        issueTypeLevel: 1,
      ),
    ]);
    await repo.insert(const Project(
      name: 'T-1 Tarea uno',
      jiraKey: 'T-1',
      jiraParentKey: 'S-9',
      jiraStatus: 'Por hacer',
      jiraStatusCategory: 'new',
      accumulatedMs: 30 * 60000,
    ));
    await repo.insert(const Project(
      name: 'U-1 Subtarea',
      jiraKey: 'U-1',
      jiraParentKey: 'T-1',
      jiraStatus: 'Por hacer',
      jiraStatusCategory: 'new',
      accumulatedMs: 10 * 60000,
    ));
    await repo.insert(const Project(
      name: 'T-2 Tarea dos',
      jiraKey: 'T-2',
      jiraParentKey: 'S-9',
      jiraStatus: 'En curso',
      jiraStatusCategory: 'indeterminate',
      accumulatedMs: 20 * 60000,
    ));
    await repo.insert(const Project(name: 'Reunión', accumulatedMs: 5 * 60000));
    projects = ProjectsController(repo);
    await projects.load();
    jira = JiraController(
      store: MemorySecretStore(),
      oauth: JiraOAuth(openBrowser: (_) async => false),
      api: JiraApi(),
    );
    daily = DailyController(projects, FakeWorkLogRepository(), goal: const Duration(hours: 8));
    await daily.load();
  }

  void uiTest(
    String name,
    Future<void> Function(WidgetTester tester) body, {
    Size size = const Size(900, 1000),
  }) {
    testWidgets(name, (tester) async {
      await setUpData();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('window_manager'),
        (call) async => call.method == 'getBounds'
            ? {'x': 0.0, 'y': 0.0, 'width': size.width, 'height': 3000.0}
            : null,
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('window_manager'), null));
      await tester.pumpWidget(MaterialApp(
        home: HomePage(
          controller: projects,
          jira: jira,
          daily: daily,
          window: FakeWindowService(),
        ),
      ));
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

  Finder tileOf(String name) =>
      find.ancestor(of: find.text(name), matching: find.byType(ProjectTile));

  uiTest('la lista sale como árbol: cabeceras de grupo y cada ticket bajo su padre', (tester) async {
    expect(find.byType(JiraGroupTile), findsNWidgets(2));
    expect(find.text('E-1 Épica enorme'), findsOneWidget);
    expect(find.text('S-9 Historia grande'), findsOneWidget);
    for (final n in ['T-1 Tarea uno', 'U-1 Subtarea', 'T-2 Tarea dos', 'Reunión']) {
      expect(find.text(n), findsOneWidget);
    }
    // El orden de las filas es el del árbol y cada nivel entra un poco más.
    final order = ['E-1 Épica enorme', 'S-9 Historia grande', 'T-1 Tarea uno', 'U-1 Subtarea', 'T-2 Tarea dos'];
    final ys = [for (final n in order) tester.getTopLeft(find.text(n)).dy];
    expect(ys, [...ys]..sort());

    double left(Finder f) => tester.getTopLeft(f).dx;
    final epic = left(find.byType(JiraGroupTile).first);
    final story = left(find.byType(JiraGroupTile).last);
    final task = left(tileOf('T-1 Tarea uno'));
    final sub = left(tileOf('U-1 Subtarea'));
    expect(story, greaterThan(epic));
    expect(task, greaterThan(story));
    expect(sub, greaterThan(task));
    expect(left(tileOf('T-2 Tarea dos')), task);
    expect(left(tileOf('Reunión')), epic);
    expect(tester.takeException(), isNull);
  });

  uiTest('plegar una rama la esconde, resume lo que contiene y se recuerda', (tester) async {
    // La historia S-9 tiene 2 hijos directos (T-1 y T-2) que suman 30 + 10 + 20 min.
    await tester.tap(find.descendant(
      of: find.widgetWithText(JiraGroupTile, 'S-9 Historia grande'),
      matching: find.byTooltip('Plegar'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('T-1 Tarea uno'), findsNothing);
    expect(find.text('U-1 Subtarea'), findsNothing);
    expect(find.text('T-2 Tarea dos'), findsNothing);
    // El resumen ya no depende de estar plegada: la cabecera lo lleva siempre.
    expect(find.text('Historia · 2 hijos · 1 h'), findsOneWidget);
    expect(find.text('Reunión'), findsOneWidget);
    expect(projects.collapsed, {'S-9'});
    expect(repo.settings['collapsed_tree'], '["S-9"]');

    // Plegar solo una tarea deja visible a su hermana.
    await tester.tap(find.descendant(
      of: find.widgetWithText(JiraGroupTile, 'S-9 Historia grande'),
      matching: find.byTooltip('Desplegar'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('T-1 Tarea uno'), findsOneWidget);
    await tester.tap(find.descendant(
      of: tileOf('T-1 Tarea uno'),
      matching: find.byTooltip('Plegar'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('U-1 Subtarea'), findsNothing);
    expect(find.text('T-2 Tarea dos'), findsOneWidget);
    expect(find.text('1 · 10 m'), findsOneWidget); // resumen corto junto al nombre
    expect(projects.collapsed, {'T-1'});
  });

  uiTest('una rama con un ticket en marcha se puede plegar y avisa que dentro corre algo',
      (tester) async {
    await projects.start(projects.projects.firstWhere((p) => p.jiraKey == 'T-2'));
    await tester.pump();

    await tester.tap(find.text('Historia · 2 hijos · 1 h'));
    await tester.pumpAndSettle();
    expect(projects.collapsed, {'S-9'});
    expect(find.text('T-2 Tarea dos'), findsNothing);
    expect(find.textContaining('en marcha'), findsOneWidget);

    await tester.tap(find.textContaining('en marcha'));
    await tester.pumpAndSettle();
    expect(find.text('T-2 Tarea dos'), findsOneWidget);
  });

  uiTest('una tarea con una subtarea en marcha se pliega y muestra el punto de en marcha',
      (tester) async {
    await projects.start(projects.projects.firstWhere((p) => p.jiraKey == 'U-1'));
    await tester.pump();
    expect(find.byKey(const ValueKey('branch-running')), findsNothing);

    await tester.tap(find.text('1 · 10 m'));
    await tester.pumpAndSettle();
    expect(projects.collapsed, {'T-1'});
    expect(find.text('U-1 Subtarea'), findsNothing);
    expect(find.byKey(const ValueKey('branch-running')), findsOneWidget);
  });

  uiTest('«Agrupar por jerarquía» del menú vuelve a la lista plana y se guarda', (tester) async {
    await tester.tap(find.byType(PopupMenuButton<Object>));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<Object>, 'Agrupar por jerarquía'));
    await tester.pumpAndSettle();

    expect(projects.filter.groupByHierarchy, isFalse);
    expect(repo.settings['list_filter'], contains('"groupByHierarchy":false'));
    expect(find.byType(JiraGroupTile), findsNothing);
    expect(find.text('S-9 Historia grande'), findsNothing);
    final xs = {
      for (final n in ['T-1 Tarea uno', 'U-1 Subtarea', 'T-2 Tarea dos', 'Reunión'])
        tester.getTopLeft(tileOf(n)).dx,
    };
    expect(xs, hasLength(1), reason: 'sin árbol todas las tarjetas alinean');
    expect(find.byTooltip('Plegar'), findsNothing);

    // Y se vuelve a agrupar con el mismo interruptor.
    await tester.tap(find.byType(PopupMenuButton<Object>));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<Object>, 'Agrupar por jerarquía'));
    await tester.pumpAndSettle();
    expect(find.byType(JiraGroupTile), findsNWidgets(2));
  });

  uiTest('buscar muestra los resultados dentro de su rama, con sus ancestros', (tester) async {
    await projects.toggleCollapsed('S-9');
    await tester.enterText(find.byType(TextField).first, 'subtarea');
    await tester.pumpAndSettle();

    expect(find.text('U-1 Subtarea'), findsOneWidget);
    expect(find.text('T-1 Tarea uno'), findsOneWidget); // ancestro como contexto
    expect(find.text('S-9 Historia grande'), findsOneWidget);
    expect(find.text('T-2 Tarea dos'), findsNothing);
    expect(find.text('Reunión'), findsNothing);
    expect(find.text('Mostrando 1 de 4'), findsOneWidget);
  });

  uiTest('en la ventana mínima la jerarquía no desborda y el estado sigue visible', (tester) async {
    expect(find.text('U-1 Subtarea'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // El estado de cada ticket cabe en su hueco (no queda recortado a nada).
    expect(find.text('Por hacer'), findsNWidgets(2));
    for (final chip in tester.widgetList<Text>(find.text('Por hacer'))) {
      expect(chip.overflow, isNot(TextOverflow.visible));
    }
  }, size: const Size(360, 1000));

  uiTest('pulsar en cualquier parte de la cabecera pliega la rama', (tester) async {
    // En el texto de la cabecera, no en el chevron.
    await tester.tap(find.text('Historia · 2 hijos · 1 h'));
    await tester.pumpAndSettle();
    expect(projects.collapsed, {'S-9'});
    expect(find.text('T-1 Tarea uno'), findsNothing);

    await tester.tap(find.text('Historia · 2 hijos · 1 h'));
    await tester.pumpAndSettle();
    expect(projects.collapsed, isEmpty);
    expect(find.text('T-1 Tarea uno'), findsOneWidget);
  });

  uiTest('pulsar la línea del nombre de una tarea con hijos pliega su rama', (tester) async {
    await tester.tap(find.text('1 · 10 m')); // resumen de T-1, en su línea del nombre
    await tester.pumpAndSettle();
    expect(projects.collapsed, {'T-1'});
    expect(find.text('U-1 Subtarea'), findsNothing);
  });

  uiTest('la animación conserva las filas que salen y luego las quita', (tester) async {
    await projects.toggleCollapsed('S-9');
    await tester.pump(); // arranca la animación
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('T-2 Tarea dos'), findsOneWidget, reason: 'saliendo todavía');
    await tester.pumpAndSettle();
    expect(find.text('T-2 Tarea dos'), findsNothing);

    await projects.toggleCollapsed('S-9');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('T-2 Tarea dos'), findsOneWidget, reason: 'entrando');
    await tester.pumpAndSettle();
    expect(find.text('T-2 Tarea dos'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  uiTest('el menú pliega y despliega todo', (tester) async {
    await tester.tap(find.byType(PopupMenuButton<Object>));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<Object>, 'Plegar todo'));
    await tester.pumpAndSettle();
    expect(projects.collapsed, {'E-1', 'S-9', 'T-1'});
    expect(find.text('S-9 Historia grande'), findsNothing);
    expect(find.text('E-1 Épica enorme'), findsOneWidget);
    expect(find.text('Reunión'), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<Object>));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<Object>, 'Desplegar todo'));
    await tester.pumpAndSettle();
    expect(projects.collapsed, isEmpty);
    expect(find.text('U-1 Subtarea'), findsOneWidget);
  });

  uiTest('plegar/desplegar todo solo se ofrece con árbol', (tester) async {
    await projects.setFilter(projects.filter.copyWith(groupByHierarchy: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<Object>));
    await tester.pumpAndSettle();
    expect(find.text('Plegar todo'), findsNothing);
    expect(find.text('Desplegar todo'), findsNothing);
    expect(find.text('Agrupar por jerarquía'), findsOneWidget);
  });

  uiTest('la clave sale tenue y el título en negrita, sin perder el texto completo', (tester) async {
    final rich = tester.widget<Text>(find.text('T-1 Tarea uno'));
    final spans = (rich.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(spans.map((s) => s.text), ['T-1 ', 'Tarea uno']);
    expect(spans[0].style!.fontWeight, FontWeight.w400);
    expect(spans[1].style!.fontWeight, FontWeight.w600);
    // Una entrada manual no tiene clave: todo es título.
    final manual = tester.widget<Text>(find.text('Reunión'));
    expect((manual.textSpan! as TextSpan).children!.length, 1);
  });

  uiTest('los niveles hondos usan la tarjeta compacta y las raíces la normal', (tester) async {
    bool compact(String n) => tester.widget<ProjectTile>(tileOf(n)).compact;
    // E-1 (0) → S-9 (1) → T-1, T-2 (2) → U-1 (3)
    expect(compact('T-1 Tarea uno'), isTrue);
    expect(compact('T-2 Tarea dos'), isTrue);
    expect(compact('U-1 Subtarea'), isTrue);
    expect(compact('Reunión'), isFalse);
    expect(
      tester.getSize(tileOf('U-1 Subtarea')).height,
      lessThan(tester.getSize(tileOf('Reunión')).height),
    );
  });

  group('ticket_title', () {
    test('separa la clave solo si el nombre empieza por ella', () {
      expect(splitTicketName('ABC-1 Pagos', 'ABC-1'), (key: 'ABC-1', title: 'Pagos'));
      expect(splitTicketName('Pagos', 'ABC-1'), (key: null, title: 'Pagos'));
      expect(splitTicketName('ABC-12 Pagos', 'ABC-1'), (key: null, title: 'ABC-12 Pagos'));
      expect(splitTicketName('Reunión', null), (key: null, title: 'Reunión'));
    });
  });

  group('sangría adaptable', () {
    test('en la ventana mínima casi no hay sangría real, en una ancha sí', () {
      expect(TileLimits.maxIndentFor(WindowLimits.min.width), lessThanOrEqualTo(4));
      expect(TileLimits.indentFor(3, WindowLimits.min.width), lessThanOrEqualTo(4));
      expect(TileLimits.indentFor(1, 900), TileLimits.treeIndent);
      expect(TileLimits.indentFor(3, 900), 3 * TileLimits.treeIndent);
    });

    test('la tarjeta compacta nunca deja menos hueco al estado que la normal', () {
      for (final w in [WindowLimits.min.width, 480.0, 900.0]) {
        expect(
          TileLimits.statusSlotWidth(w, compact: true),
          greaterThan(TileLimits.statusSlotWidth(w)),
        );
      }
    });

    test('nunca se sangra tanto que el hueco del estado baje de su mínimo', () {
      for (final w in [WindowLimits.min.width, 400.0, 480.0, 640.0, 900.0, 1400.0]) {
        for (var depth = 0; depth <= 5; depth++) {
          final slot = TileLimits.statusSlotWidth(w) - TileLimits.indentFor(depth, w);
          expect(slot, greaterThanOrEqualTo(TileLimits.statusSlotMinWidth),
              reason: 'ancho $w, profundidad $depth');
        }
      }
    });
  });
}
