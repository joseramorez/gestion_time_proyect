import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_time_proyect/config/theme/theme.dart';
import 'package:gestion_time_proyect/data/datasources/jira_api.dart';
import 'package:gestion_time_proyect/data/datasources/jira_oauth.dart';
import 'package:gestion_time_proyect/data/datasources/secret_store.dart';
import 'package:gestion_time_proyect/domain/entities/worklog_entry.dart';
import 'package:gestion_time_proyect/presentation/screens/day_progress_bar.dart';
import 'package:gestion_time_proyect/presentation/screens/dialogs/week_dialog.dart';
import 'package:gestion_time_proyect/presentation/screens/home_page.dart';
import 'package:gestion_time_proyect/presentation/viewModels/daily_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/jira_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/projects_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/weekly_controller.dart';

import '../support/fakes.dart';

void main() {
  // Miércoles 16/12/2026.
  final now = DateTime(2026, 12, 16, 10);
  late ProjectsController projects;
  late DailyController daily;
  late WeeklyController weekly;
  late JiraController jira;
  late FakeWindowService window;
  var signedIn = true;
  late int fetches;
  late Future<({List<WorklogEntry> entries, String? error})> Function() reply;

  WorklogEntry e(String key, String summary, String day, int seconds) =>
      WorklogEntry(
        issueKey: key,
        issueSummary: summary,
        day: day,
        seconds: seconds,
      );

  Future<void> setUpControllers() async {
    signedIn = true;
    fetches = 0;
    reply = () async => (
      entries: [
        e('ABC-1', 'Pagos', '2026-12-14', 3 * 3600),
        e('ABC-1', 'Pagos', '2026-12-16', 1800),
        e('ABC-2', 'Login', '2026-12-16', 5400 + 3600 * 14),
      ],
      error: null,
    );
    final repo = FakeProjectsRepository();
    projects = ProjectsController(repo, clock: () => now);
    await projects.load();
    daily = DailyController(
      projects,
      FakeWorkLogRepository(),
      goal: const Duration(hours: 8),
      clock: () => now,
    );
    await daily.load();
    weekly = WeeklyController(
      fetch: (from, to) {
        fetches++;
        return reply();
      },
      canFetch: () => signedIn,
      clock: () => now,
    );
    window = FakeWindowService();
    jira = JiraController(
      store: MemorySecretStore(),
      oauth: JiraOAuth(openBrowser: (_) async => false),
      api: JiraApi(),
    );
  }

  /// Monta `body` con los controladores listos y los libera dentro del test.
  void uiTest(
    String name,
    Future<void> Function(WidgetTester tester) body, {
    Size size = const Size(500, 800),
  }) {
    testWidgets(name, (tester) async {
      await setUpControllers();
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
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox());
        weekly.dispose();
        daily.dispose();
        projects.dispose();
      }
    });
  }

  Future<void> pumpBar(WidgetTester tester, {VoidCallback? onWeek}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: Listenable.merge([daily, weekly]),
            builder: (_, _) => DayProgressBar(
              daily: daily,
              onCut: () {},
              week: weekly,
              onWeek: onWeek,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  uiTest('la línea de la semana: sin sesión no aparece', (tester) async {
    signedIn = false;
    await pumpBar(tester);
    expect(find.textContaining('Semana'), findsNothing);
  });

  uiTest('con sesión y sin leer todavía muestra «Semana —»', (tester) async {
    await pumpBar(tester);
    expect(find.text('Semana —'), findsOneWidget);
  });

  uiTest('muestra el acumulado leído de Jira y abre el detalle al tocarla', (
    tester,
  ) async {
    var opened = 0;
    await pumpBar(tester, onWeek: () => opened++);
    await tester.runAsync(weekly.refresh);
    await tester.pump();

    // 3 h + 30 m + 1 h 30 m + 14 h = 19 h
    expect(find.text('Semana 19 h'), findsOneWidget);
    await tester.tap(find.text('Semana 19 h'));
    expect(opened, 1);
  });

  uiTest('si no se pudo leer lo dice y marca el error', (tester) async {
    reply = () async => (entries: <WorklogEntry>[], error: 'Sin red');
    await pumpBar(tester);
    await tester.runAsync(weekly.refresh);
    await tester.pump();

    expect(
      find.text('Semana: no se pudo leer Jira · ver detalle'),
      findsOneWidget,
    );
  });

  uiTest('la etiqueta mientras lee y tras leer', (tester) async {
    final gate = Completer<void>();
    reply = () async {
      await gate.future;
      return (entries: [e('A-1', 's', '2026-12-14', 3600)], error: null);
    };
    expect(DayProgressBar.weekText(weekly), 'Semana —');

    final reading = weekly.refresh();
    expect(DayProgressBar.weekText(weekly), 'Semana · leyendo Jira…');

    gate.complete();
    await reading;
    expect(DayProgressBar.weekText(weekly), 'Semana 1 h');
  });

  uiTest('el detalle: días, tickets, total y Actualizar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showWeekDialog(context, weekly, daily),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    // al abrir sin nada leído, lee Jira solo
    expect(fetches, 1);
    expect(find.text('Semana del 14 al 20 de dic'), findsOneWidget);
    expect(find.text('19 h'), findsOneWidget); // total
    // por día: lunes 3 h, miércoles 15 h 30 m, el resto sin nada
    expect(find.text('Lun 14'), findsOneWidget);
    expect(find.text('Mié 16'), findsOneWidget);
    expect(find.text('Dom 20'), findsOneWidget);
    expect(find.text('3 h'), findsWidgets);
    expect(find.text('15 h 30 m'), findsOneWidget);
    // por ticket, del que más tiene al que menos
    expect(find.text('ABC-2'), findsOneWidget);
    expect(find.text('ABC-1'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('ABC-2')).dy,
      lessThan(tester.getTopLeft(find.text('ABC-1')).dy),
    );
    expect(find.textContaining('Actualizado a las 10:00'), findsOneWidget);

    await tester.tap(find.text('Actualizar'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(fetches, 2);

    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('Semana del 14 al 20 de dic'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  uiTest('el detalle muestra el error de Jira', (tester) async {
    reply = () async =>
        (entries: <WorklogEntry>[], error: 'No se pudo identificar tu cuenta');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showWeekDialog(context, weekly, daily),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(find.text('No se pudo identificar tu cuenta'), findsOneWidget);
  });

  uiTest(
    'en la ventana mínima (360×242) la pantalla principal no se desborda con la línea',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: HomePage(
            controller: projects,
            jira: jira,
            daily: daily,
            weekly: weekly,
            window: window,
          ),
        ),
      );
      await tester.runAsync(weekly.refresh);
      await tester.pumpAndSettle();

      expect(find.text('Semana 19 h'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    size: const Size(360, 242),
  );
}
