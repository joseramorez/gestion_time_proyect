import 'package:flutter/material.dart';
import 'package:gestion_time_proyect/config/theme/theme.dart';
import 'package:gestion_time_proyect/domain/entities/tree_row.dart';

/// Sangra una fila según su profundidad en el árbol y le dibuja los conectores (├ └ y las
/// líneas verticales de los ancestros que continúan). La sangría real se recorta en ventanas
/// estrechas (`TileLimits.indentFor`); los conectores van en el margen de la lista, así que
/// siguen marcando el nivel aunque casi no haya sangría.
class TreeIndent extends StatelessWidget {
  const TreeIndent({super.key, required this.row, required this.child});

  final TreeRow row;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (row.depth == 0) return child;
    final color = Theme.of(context).colorScheme.outlineVariant;
    return LayoutBuilder(
      builder: (context, c) {
        final windowWidth = c.maxWidth + 2 * TileLimits.listInset;
        final indent = TileLimits.indentFor(row.depth, windowWidth);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: EdgeInsets.only(left: indent),
              child: child,
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: TreeConnectorPainter(
                    depth: row.depth,
                    isLast: row.isLast,
                    guides: row.guides,
                    windowWidth: windowWidth,
                    color: color,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Dibuja los conectores de una fila: una vertical por cada ancestro que tiene más
/// hermanos por debajo, y el codo propio (├ si hay más hermanos, └ si es el último). Las
/// líneas suben `gap` píxeles por encima de la tarjeta para unirse con la fila anterior.
class TreeConnectorPainter extends CustomPainter {
  const TreeConnectorPainter({
    required this.depth,
    required this.isLast,
    required this.guides,
    required this.windowWidth,
    required this.color,
    this.gap = AppSpacing.sm,
  });

  final int depth;
  final bool isLast;
  final List<bool> guides;
  final double windowWidth;
  final Color color;

  /// Separación entre filas, que la línea tiene que cruzar.
  final double gap;

  /// Columna de la línea de un nivel (nivel 1 = hijos de una raíz).
  double columnOf(int level) =>
      TileLimits.indentFor(level, windowWidth) - TileLimits.connectorGap;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = TileLimits.connectorStroke
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final mid = size.height / 2;

    // Ancestros cuya rama sigue por debajo: la línea pasa por toda la fila.
    for (var i = 0; i < guides.length; i++) {
      if (!guides[i]) continue;
      final x = columnOf(i + 1);
      canvas.drawLine(Offset(x, -gap), Offset(x, size.height), paint);
    }

    // Codo propio.
    final x = columnOf(depth);
    canvas.drawLine(
      Offset(x, -gap),
      Offset(x, isLast ? mid : size.height),
      paint,
    );
    canvas.drawLine(
      Offset(x, mid),
      Offset(x + TileLimits.connectorGap - 1, mid),
      paint,
    );
  }

  @override
  bool shouldRepaint(TreeConnectorPainter old) =>
      old.depth != depth ||
      old.isLast != isLast ||
      old.windowWidth != windowWidth ||
      old.color != color ||
      old.guides.length != guides.length ||
      !_sameGuides(old.guides);

  bool _sameGuides(List<bool> other) {
    for (var i = 0; i < guides.length; i++) {
      if (other[i] != guides[i]) return false;
    }
    return true;
  }
}
