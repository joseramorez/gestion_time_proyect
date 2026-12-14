import 'package:flutter/material.dart';
import 'package:gestion_time_proyect/config/theme/theme.dart';
import 'package:gestion_time_proyect/domain/entities/issue_type_kind.dart';
import 'package:gestion_time_proyect/domain/entities/project.dart';
import 'package:gestion_time_proyect/domain/usecases/classify_issue_type.dart';
import 'package:gestion_time_proyect/presentation/viewModels/jira_controller.dart';
import 'package:gestion_time_proyect/widgets/widgets.dart';

/// Icono propio de respaldo para un tipo de ticket (por su nombre y nivel).
IconData issueTypeFallbackIcon(String? name, int? level) =>
    switch (const ClassifyIssueType()(name, level)) {
      IssueTypeKind.epic => AppIcons.issueTypeEpic,
      IssueTypeKind.story => AppIcons.issueTypeStory,
      IssueTypeKind.task => AppIcons.issueTypeTask,
      IssueTypeKind.bug => AppIcons.issueTypeBug,
      IssueTypeKind.subtask => AppIcons.issueTypeSubtask,
      IssueTypeKind.other => AppIcons.issueTypeOther,
    };

/// Icono del tipo de `project`: el oficial de Jira cuando ya se descargó y, mientras
/// tanto, el de respaldo. Solo este icono se repinta cuando llega la imagen.
Widget issueTypeIconFor(
  Project project,
  JiraController jira, {
  double size = TileLimits.typeIcon,
}) => ListenableBuilder(
  listenable: jira,
  builder: (_, _) => IssueTypeIcon(
    bytes: jira.typeIconFor(project),
    fallback: issueTypeFallbackIcon(
      project.jiraIssueType,
      project.jiraIssueTypeLevel,
    ),
    tooltip: project.jiraIssueType,
    size: size,
  ),
);
