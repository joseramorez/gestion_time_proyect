import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gestion_time_proyect/config/env/app_env.dart';
import 'package:gestion_time_proyect/config/router/app_router.dart';
import 'package:gestion_time_proyect/config/theme/theme.dart';
import 'package:gestion_time_proyect/core/services/error_log.dart';
import 'package:gestion_time_proyect/core/services/startup_service.dart';
import 'package:gestion_time_proyect/core/services/window_service.dart';
import 'package:gestion_time_proyect/data/datasources/app_database.dart';
import 'package:gestion_time_proyect/data/datasources/icon_cache.dart';
import 'package:gestion_time_proyect/data/datasources/jira_api.dart';
import 'package:gestion_time_proyect/data/datasources/jira_oauth.dart';
import 'package:gestion_time_proyect/data/datasources/secret_store.dart';
import 'package:gestion_time_proyect/data/repository/projects_repository_impl.dart';
import 'package:gestion_time_proyect/data/repository/work_log_repository_impl.dart';
import 'package:gestion_time_proyect/presentation/viewModels/daily_controller.dart';
import 'package:gestion_time_proyect/presentation/screens/home_page.dart';
import 'package:gestion_time_proyect/presentation/screens/startup_error_page.dart';
import 'package:gestion_time_proyect/presentation/viewModels/jira_auto_sync.dart';
import 'package:gestion_time_proyect/presentation/viewModels/jira_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/projects_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/weekly_controller.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

/// Punto de entrada. Si el arranque falla (base de datos, almacén seguro, ventana…) no se
/// queda en silencio: el error va al registro y se muestra en una ventana con el detalle.
/// En la app instalada con el MSI no hay consola, así que sin esto no se vería nada.
Future<void> main() async {
  final log = ErrorLog();
  await runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      // Errores de Flutter y asíncronos posteriores al arranque: se anotan en el registro.
      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        unawaited(log.write(details.exception, details.stack, context: 'flutter'));
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        unawaited(log.write(error, stack, context: 'asíncrono'));
        return false;
      };
      try {
        await _start();
      } catch (error, stack) {
        await _showStartupError(log, error, stack);
      }
    },
    (error, stack) => unawaited(log.write(error, stack, context: 'zona')),
  );
}

/// Muestra el fallo de arranque en una ventana. Cada paso nativo es "lo que se pueda": la
/// ventana puede no haberse inicializado todavía y no debe impedir ver el mensaje.
Future<void> _showStartupError(
  ErrorLog log,
  Object error,
  StackTrace stack,
) async {
  final logPath = await log.write(error, stack, context: 'arranque');
  Future<void> bestEffort(Future<void> Function() step) async {
    try {
      await step().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  await bestEffort(windowManager.ensureInitialized);
  await bestEffort(() => windowManager.setMinimumSize(WindowLimits.min));
  await bestEffort(() => windowManager.setSize(const Size(520, 360)));
  await bestEffort(windowManager.center);
  await bestEffort(windowManager.show);
  await bestEffort(windowManager.focus);

  runApp(
    StartupErrorApp(
      error: error,
      stack: stack,
      logPath: logPath,
      onOpenLogFolder: () async {
        final dir = (await log.folder()).path;
        final opener = Platform.isWindows
            ? 'explorer'
            : Platform.isMacOS
            ? 'open'
            : 'xdg-open';
        try {
          await Process.start(opener, [dir]);
        } catch (_) {}
      },
      onClose: () => exit(1),
    ),
  );
}

/// Arma el árbol de dependencias de las capas:
/// datos (SQLite, Jira, almacén seguro) → repositorio → view models → pantalla.
Future<void> _start() async {
  final db = await AppDatabase.open();
  final workLog = WorkLogRepositoryImpl(db);

  // Un corte por ticket cuenta como "subido hoy" y un ticket con tiempo de un día anterior
  // no se puede iniciar: los dos view models se referencian, así que se enlazan por closure.
  late final DailyController daily;
  final controller = ProjectsController(
    ProjectsRepositoryImpl(db),
    work: workLog,
    canStart: (project) => !daily.isStartBlocked(project),
    onJiraSent: (project, sentMs) => daily.recordSent(project, sentMs),
  );
  await controller.load();

  final jira = JiraController(
    store: const SecureSecretStore(),
    oauth: JiraOAuth(
      openBrowser: (url) =>
          launchUrl(url, mode: LaunchMode.externalApplication),
    ),
    api: JiraApi(utcOffset: AppEnv.workUtcOffset),
    iconCache: FileIconCache(),
    defaultClientId: const String.fromEnvironment('JIRA_CLIENT_ID'),
    defaultClientSecret: const String.fromEnvironment('JIRA_CLIENT_SECRET'),
  );
  await jira.load();
  // Iconos de tipo ya descargados antes: salen del disco, sin red.
  await jira.loadTypeIcons(
    controller.projects,
    groups: controller.groups,
    network: false,
  );

  // Acumulado de la semana: lo registrado en Jira (lunes a domingo).
  final weekly = WeeklyController(
    fetch: jira.myWorklogs,
    canFetch: () => jira.signedIn,
  );
  var wasSignedIn = jira.signedIn;
  jira.addListener(() {
    if (jira.signedIn == wasSignedIn) return;
    wasSignedIn = jira.signedIn;
    weekly.sessionChanged();
  });

  daily = DailyController(
    controller,
    workLog,
    goal: AppEnv.dailyGoal,
    minimum: AppEnv.dailyMinimum,
    utcOffset: AppEnv.workUtcOffset,
    canPost: () => jira.signedIn && jira.canWrite,
    post: jira.postWorklog,
    onUploaded: weekly.refreshSoon,
  );
  await daily.load();

  // Sincronización automática de Jira (ajuste "Ventana"): solo con sesión iniciada.
  JiraAutoSync(
    interval: AppEnv.jiraAutoSyncInterval,
    canSync: () => controller.autoSyncJira && jira.signedIn && !jira.busy,
    sync: () async {
      await jira.sync(controller);
      await weekly.refresh();
    },
  ).start();
  unawaited(weekly.refresh()); // al arrancar (sin sesión no hace nada)

  await windowManager.ensureInitialized();
  // La ventana arranca ocupando un cuarto de la pantalla (ver `WindowLimits.startFor`),
  // centrada; el mínimo sigue siendo `WindowLimits.min` y el usuario puede cambiarla.
  final displays = WidgetsBinding.instance.platformDispatcher.displays;
  final screen = displays.isEmpty
      ? WindowLimits.min
      : displays.first.size / displays.first.devicePixelRatio;
  await windowManager.waitUntilReadyToShow(
    WindowOptions(
      size: WindowLimits.startFor(screen),
      minimumSize: WindowLimits.min,
      center: true,
      title: 'my-jira-work-time',
    ),
    () async {
      await windowManager.setAlwaysOnTop(controller.alwaysOnTop);
      await windowManager.setOpacity(controller.opacity);
      await windowManager.show();
      await windowManager.focus();
    },
  );

  runApp(
    GestionTimeApp(
      controller: controller,
      jira: jira,
      daily: daily,
      weekly: weekly,
      window: ManagedWindowService(),
      startup: OsStartupService(),
    ),
  );
}

class GestionTimeApp extends StatelessWidget {
  const GestionTimeApp({
    super.key,
    required this.controller,
    required this.jira,
    required this.daily,
    required this.window,
    this.weekly,
    this.startup,
  });

  final ProjectsController controller;
  final JiraController jira;
  final DailyController daily;
  final WindowService window;
  final WeeklyController? weekly;
  final StartupService? startup;

  @override
  Widget build(BuildContext context) {
    final router = AppRouter(
      homeBuilder: (_) => HomePage(
        controller: controller,
        jira: jira,
        daily: daily,
        window: window,
        weekly: weekly,
        startup: startup,
        autoSyncInterval: AppEnv.jiraAutoSyncInterval,
      ),
    );
    return MaterialApp(
      title: 'my-jira-work-time',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      initialRoute: AppRoutes.home,
      onGenerateRoute: router.onGenerateRoute,
    );
  }
}
