import 'package:flutter/material.dart';
import 'package:gestion_time_proyect/config/theme/theme.dart';
import 'package:gestion_time_proyect/domain/entities/tree_row.dart';
import 'package:gestion_time_proyect/presentation/screens/issue_type_visual.dart';
import 'package:gestion_time_proyect/presentation/screens/ticket_title.dart';
import 'package:gestion_time_proyect/presentation/viewModels/jira_controller.dart';
import 'package:gestion_time_proyect/widgets/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

/// Cabecera de un ancestro que no está en la lista (la historia o la épica de unas tareas
/// tuyas). Tiene franja y tinte del color de su tipo, el nombre en una línea y debajo
/// «Historia · 2 hijos · 1 h 10 m». No tiene cronómetro ni corte y no cuenta en los totales
/// del día; sirve para ordenar y plegar lo que cuelga de ella. **Toda la cabecera** pliega y
/// despliega, no solo el chevron.
class JiraGroupTile extends StatelessWidget {
  const JiraGroupTile({
    super.key,
    required this.row,
    required this.jira,
    required this.onToggle,
  });

  final GroupRow row;
  final JiraController jira;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final group = row.group;
    final accent = issueAccentFor(
      group.issueType,
      group.issueTypeLevel,
      Theme.of(context).brightness,
      fallback: scheme.outline,
    );
    final tint = Color.alphaBlend(
      accent.withValues(alpha: 0.10),
      scheme.surfaceContainerLow,
    );
    final toggleTip = row.locked
        ? 'Desplegado mientras hay una búsqueda activa'
        : row.expanded
        ? 'Plegar'
        : 'Desplegar';
    final summary = [
      ?group.issueType,
      collapsedSummary(row.childCount, row.descendantsElapsed),
      if (row.anyRunning && !row.expanded) 'en marcha',
    ].join(' · ');

    return Material(
      color: tint,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.lgAll,
        side: BorderSide(
          color: row.anyRunning
              ? scheme.primary.withValues(alpha: 0.55)
              : Colors.transparent,
          width: TileLimits.border,
        ),
      ),
      child: InkWell(
        onTap: row.locked ? null : onToggle,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: TileLimits.groupStripe,
              child: ColoredBox(color: accent),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TileLimits.groupStripe + 4,
                AppSpacing.xs,
                AppSpacing.xs,
                AppSpacing.xs,
              ),
              child: Row(
                children: [
                  AppTreeToggle(
                    expanded: row.expanded,
                    tooltip: toggleTip,
                    onPressed: row.locked ? null : onToggle,
                  ),
                  const SizedBox(width: 2),
                  issueTypeIconForGroup(group, jira),
                  const SizedBox(width: TileLimits.typeIconGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TicketTitle(name: group.name, jiraKey: group.key),
                        Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppFontSize.caption,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (group.status != null)
                    Padding(
                      padding: const EdgeInsets.only(left: AppSpacing.xs),
                      child: JiraStatusChip(
                        status: group.status!,
                        category: group.statusCategory,
                        maxWidth: 90,
                      ),
                    ),
                  AppIconButton(
                    icon: AppIcons.openExternal,
                    size: AppIconButtonSize.compact,
                    tooltip: 'Abrir ${group.key} en Jira',
                    onPressed: Uri.tryParse(group.url) == null
                        ? null
                        : () => launchUrl(Uri.parse(group.url)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
