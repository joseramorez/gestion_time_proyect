import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gestion_time_proyect/config/theme/theme.dart';

/// App mínima que se muestra cuando la principal no pudo arrancar.
///
/// Sin esto, un fallo antes de `runApp` (base de datos, almacén seguro, ventana…) deja un
/// proceso sin ventana y el usuario no ve nada. No depende de ningún view model ni de la base
/// de datos: solo del tema, para que pueda mostrarse aunque todo lo demás haya fallado.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({
    super.key,
    required this.error,
    this.stack,
    this.logPath,
    this.onOpenLogFolder,
    this.onClose,
  });

  final Object error;
  final StackTrace? stack;

  /// Archivo donde quedó el detalle; `null` si no se pudo escribir.
  final String? logPath;
  final VoidCallback? onOpenLogFolder;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'my-jira-work-time',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: StartupErrorPage(
        error: error,
        stack: stack,
        logPath: logPath,
        onOpenLogFolder: onOpenLogFolder,
        onClose: onClose,
      ),
    );
  }
}

class StartupErrorPage extends StatelessWidget {
  const StartupErrorPage({
    super.key,
    required this.error,
    this.stack,
    this.logPath,
    this.onOpenLogFolder,
    this.onClose,
  });

  final Object error;
  final StackTrace? stack;
  final String? logPath;
  final VoidCallback? onOpenLogFolder;
  final VoidCallback? onClose;

  /// Texto completo para copiar y pegar en un reporte.
  String get report =>
      'my-jira-work-time no pudo iniciar\n\n$error\n\n${stack ?? ''}'
      '${logPath == null ? '' : '\nRegistro: $logPath'}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'No se pudo iniciar la aplicación',
                key: const Key('startupErrorTitle'),
                style: text.titleMedium?.copyWith(
                  color: scheme.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(
                        key: const Key('startupErrorDetail'),
                        '$error',
                        style: text.bodySmall,
                      ),
                      if (logPath != null) ...[
                        const SizedBox(height: 8),
                        SelectableText(
                          key: const Key('startupErrorLog'),
                          'Detalle guardado en:\n$logPath',
                          style: text.labelSmall?.copyWith(color: scheme.outline),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    key: const Key('startupErrorCopy'),
                    onPressed: () => Clipboard.setData(ClipboardData(text: report)),
                    child: const Text('Copiar'),
                  ),
                  if (onOpenLogFolder != null)
                    OutlinedButton(
                      key: const Key('startupErrorFolder'),
                      onPressed: onOpenLogFolder,
                      child: const Text('Abrir carpeta'),
                    ),
                  if (onClose != null)
                    FilledButton(
                      key: const Key('startupErrorClose'),
                      onPressed: onClose,
                      child: const Text('Cerrar'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
