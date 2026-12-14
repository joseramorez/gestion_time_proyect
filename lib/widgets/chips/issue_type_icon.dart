import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Icono del tipo de un ticket (Tarea, Error, Historia…).
///
/// Muestra el icono oficial de Jira (`bytes`, un PNG) y, mientras no se tenga o si la
/// imagen no se puede pintar, el icono de respaldo `fallback`. Siempre mide `size` ×
/// `size`, así que la fila no salta cuando llega la imagen.
class IssueTypeIcon extends StatelessWidget {
  const IssueTypeIcon({
    super.key,
    required this.fallback,
    this.bytes,
    this.tooltip,
    this.size = 16,
  });

  final IconData fallback;
  final Uint8List? bytes;

  /// Texto al pasar el cursor (el nombre del tipo).
  final String? tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget placeholder() => Icon(fallback, size: size, color: color);

    final data = bytes;
    final icon = SizedBox(
      width: size,
      height: size,
      child: data == null
          ? placeholder()
          : ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Image.memory(
                data,
                width: size,
                height: size,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => placeholder(),
              ),
            ),
    );
    return tooltip == null ? icon : Tooltip(message: tooltip!, child: icon);
  }
}
