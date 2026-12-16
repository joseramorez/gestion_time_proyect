import 'package:flutter/material.dart';
import 'package:gestion_time_proyect/config/theme/app_icons.dart';
import 'package:gestion_time_proyect/config/theme/app_limits.dart';
import 'package:gestion_time_proyect/config/theme/app_tokens.dart';

/// Chevron para plegar o desplegar una rama de la lista jerárquica: apunta a la derecha
/// plegado y gira hacia abajo al desplegar. Como `AppIconButton`, **exige `tooltip`**.
/// `onPressed: null` lo deshabilita (p. ej. la rama está desplegada a la fuerza porque hay
/// un ticket en marcha dentro).
class AppTreeToggle extends StatelessWidget {
  const AppTreeToggle({
    super.key,
    required this.expanded,
    required this.tooltip,
    required this.onPressed,
  });

  final bool expanded;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: AnimatedRotation(
        turns: expanded ? 0.25 : 0,
        duration: AppMotion.tree,
        curve: Curves.easeOut,
        child: const Icon(AppIcons.treeExpand),
      ),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(TileLimits.treeToggle),
        minimumSize: const Size.square(TileLimits.treeToggle),
        padding: EdgeInsets.zero,
        iconSize: 20,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}
