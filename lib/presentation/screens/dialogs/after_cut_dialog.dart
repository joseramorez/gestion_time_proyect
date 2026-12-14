import 'package:flutter/material.dart';
import 'package:gestion_time_proyect/config/theme/theme.dart';
import 'package:gestion_time_proyect/core/utils/duration_format.dart';
import 'package:gestion_time_proyect/domain/entities/project.dart';
import 'package:gestion_time_proyect/widgets/widgets.dart';

/// Después de enviar a Jira el tiempo de un ticket que **corría**: el cronómetro ya se
/// detuvo (y quedó en cero, salvo que se conservara un sobrante), y esto pregunta si se
/// pone en marcha otra vez. Devuelve `true` para ponerlo en marcha; `false` (también al
/// cerrar el diálogo) para dejarlo detenido.
Future<bool> showAfterCutDialog(BuildContext context, Project project) async {
  final elapsed = project.elapsed();
  final startAgain = await showFittedDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Tiempo enviado'),
      content: AppDialogBody(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              project.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '${elapsed == Duration.zero ? 'El cronómetro se detuvo y quedó en cero.' : 'El cronómetro se detuvo en ${formatDuration(elapsed)}.'} '
              '¿Quieres ponerlo en marcha otra vez?',
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('No'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Poner en marcha'),
        ),
      ],
    ),
  );
  return startAgain ?? false;
}
