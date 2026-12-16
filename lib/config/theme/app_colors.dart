import 'package:flutter/material.dart';

/// Colores que no salen del `ColorScheme` de Material. Los que sí salen (primario,
/// error, superficies…) se leen del tema; aquí solo va lo propio de la app.
abstract final class AppColors {
  /// Verde de "éxito" / ticket terminado. Un solo verde en claro y otro en
  /// oscuro, para que el texto mantenga el contraste sobre el fondo teñido.
  static const Color _success = Color(0xFF2E9E5B);
  static const Color _successOnDark = Color(0xFF8BEBB2);
  static const Color _successOnLight = Color(0xFF14602F);

  /// Acentos por tipo de ticket (franja y tinte de las cabeceras de grupo). Un tono para
  /// fondo claro y otro para oscuro, para que se lean igual en ambos temas.
  static Color issueEpic(Brightness b) =>
      b == Brightness.dark ? const Color(0xFFB794F6) : const Color(0xFF7A3FD0);
  static Color issueStory(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF7BD88F) : const Color(0xFF2E8B45);
  static Color issueTask(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF7FB8FF) : const Color(0xFF1F6FD6);
  static Color issueBug(Brightness b) =>
      b == Brightness.dark ? const Color(0xFFFF8F85) : const Color(0xFFC9362B);
  static Color issueSubtask(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF8AD6E8) : const Color(0xFF1B7F94);

  /// Color de relleno (se usa con transparencia).
  static Color success() => _success;

  /// Color del texto/icono sobre un fondo teñido de éxito.
  static Color onSuccess(Brightness brightness) =>
      brightness == Brightness.dark ? _successOnDark : _successOnLight;
}
