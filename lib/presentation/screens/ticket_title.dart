import 'package:flutter/material.dart';
import 'package:gestion_time_proyect/config/theme/theme.dart';
import 'package:gestion_time_proyect/core/utils/duration_format.dart';

/// Separa `«ABC-12 Título»` en clave y título. Si el nombre no empieza por la clave (una
/// entrada manual, o un nombre editado), no hay clave y todo es título.
({String? key, String title}) splitTicketName(String name, String? jiraKey) {
  if (jiraKey != null && name.startsWith('$jiraKey ')) {
    return (key: jiraKey, title: name.substring(jiraKey.length + 1));
  }
  return (key: null, title: name);
}

/// Nombre de un ticket en una línea: la clave tenue y de peso normal, y el título en
/// negrita (se lee primero el título; la clave sigue a mano). Lo que sobra se recorta con
/// «…». El texto completo sigue siendo `«ABC-12 Título»` (búsquedas, pruebas, lectores).
class TicketTitle extends StatelessWidget {
  const TicketTitle({
    super.key,
    required this.name,
    this.jiraKey,
    this.fontSize = AppFontSize.body,
    this.maxLines = TileLimits.nameMaxLines,
  });

  final String name;
  final String? jiraKey;
  final double fontSize;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final parts = splitTicketName(name, jiraKey);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Text.rich(
      TextSpan(
        children: [
          if (parts.key != null)
            TextSpan(
              text: '${parts.key} ',
              style: TextStyle(fontWeight: FontWeight.w400, color: muted),
            ),
          TextSpan(
            text: parts.title,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: fontSize),
    );
  }
}

/// «2 hijos · 1 h 10 m»: lo que cuelga de una rama (cabecera de grupo).
String collapsedSummary(int children, Duration elapsed) =>
    '$children ${children == 1 ? 'hijo' : 'hijos'} · ${formatHoursMinutes(elapsed)}';

/// Resumen corto para la línea del nombre de un ticket con hijos: «2 · 1 h 10 m».
String shortSummary(int children, Duration elapsed) =>
    '$children · ${formatHoursMinutes(elapsed)}';

/// Resumen de una rama junto al nombre del ticket. Va siempre (plegada o no) y su tooltip
/// lo dice con palabras.
class TreeSummary extends StatelessWidget {
  const TreeSummary({
    super.key,
    required this.children,
    required this.elapsed,
    this.running = false,
  });

  final int children;
  final Duration elapsed;

  /// Hay un cronómetro en marcha dentro de la rama (se ve aunque esté plegada).
  final bool running;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message:
          '${collapsedSummary(children, elapsed)}${running ? ' · hay uno en marcha' : ''}',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (running) ...[
            Container(
              key: const ValueKey('branch-running'),
              width: TileLimits.runningDot,
              height: TileLimits.runningDot,
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
          ],
          Text(
            shortSummary(children, elapsed),
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: AppFontSize.caption,
              fontWeight: FontWeight.w600,
              color: running ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
