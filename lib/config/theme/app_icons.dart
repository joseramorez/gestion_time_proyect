import 'package:flutter/material.dart';

/// Todos los iconos de la app, con nombre por su **función** y no por su forma.
/// Ninguna pantalla usa `Icons.algo` directamente: si un icono cambia (o se
/// quiere otro conjunto), se cambia aquí y cambia en toda la app.
abstract final class AppIcons {
  // Barra superior
  static const IconData pin = Icons.push_pin_outlined;
  static const IconData pinActive = Icons.push_pin;
  static const IconData jira = Icons.cloud_sync_outlined;
  static const IconData settings = Icons.settings_outlined;
  static const IconData search = Icons.search_rounded;
  static const IconData clear = Icons.close_rounded;
  static const IconData filter = Icons.filter_list_rounded;
  static const IconData sort = Icons.sort_rounded;
  static const IconData opacity = Icons.opacity;
  static const IconData add = Icons.add;

  // Cronómetro y acciones de la tarjeta
  static const IconData play = Icons.play_arrow_rounded;
  static const IconData pause = Icons.pause_rounded;
  static const IconData reset = Icons.restart_alt_rounded;
  static const IconData info = Icons.info_outline_rounded;
  static const IconData cutToJira = Icons.cloud_upload_outlined;

  // Edición
  static const IconData edit = Icons.edit_outlined;
  static const IconData delete = Icons.delete_outline_rounded;

  // Datos de un ticket
  static const IconData timer = Icons.timer_outlined;
  static const IconData sentToJira = Icons.cloud_done_outlined;
  static const IconData jiraTicket = Icons.task_alt_rounded;
  static const IconData link = Icons.link_rounded;
  static const IconData openExternal = Icons.open_in_new_rounded;

  // Tipo de ticket de Jira: iconos propios de respaldo, para cuando aún no se tiene el
  // icono oficial de Jira (o no se pudo descargar).
  static const IconData issueTypeEpic = Icons.bolt_rounded;
  static const IconData issueTypeStory = Icons.bookmark_rounded;
  static const IconData issueTypeTask = Icons.check_box_outlined;
  static const IconData issueTypeBug = Icons.bug_report_outlined;
  static const IconData issueTypeSubtask =
      Icons.subdirectory_arrow_right_rounded;
  static const IconData issueTypeOther = Icons.label_outline_rounded;

  // Jerarquía de la lista (plegar y desplegar las ramas)
  /// Chevron que gira al desplegar (un solo icono).
  static const IconData treeExpand = Icons.chevron_right_rounded;

  /// Ticket padre de uno de la lista (en el detalle).
  static const IconData parent = Icons.account_tree_outlined;

  // Vista simple
  /// Volver de la vista simple a la completa.
  static const IconData restoreView = Icons.open_in_full_rounded;

  // Utilidades
  static const IconData copy = Icons.copy;
  static const IconData copied = Icons.check;

  /// Marca la opción vigente de una lista (p. ej. el estado actual de un ticket).
  static const IconData current = Icons.check_rounded;
}
