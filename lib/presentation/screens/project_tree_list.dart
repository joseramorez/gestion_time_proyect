import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gestion_time_proyect/config/theme/theme.dart';
import 'package:gestion_time_proyect/domain/entities/tree_row.dart';
import 'package:gestion_time_proyect/presentation/screens/tree_connectors.dart';

/// La lista jerárquica. Dibuja las filas con su sangría y sus conectores y anima el plegado:
/// cuando entre un build y el siguiente cambia **un único bloque contiguo** de filas (se
/// desplegó o se plegó una rama), el bloque entra o sale con una transición de altura. Los
/// demás cambios (búsqueda, filtros, sincronización) se aplican sin animación.
///
/// Al plegar, las filas que salen se conservan un momento (`AppMotion.tree`) para poder
/// animarlas; por eso este widget guarda el estado.
class ProjectTreeList extends StatefulWidget {
  const ProjectTreeList({
    super.key,
    required this.rows,
    required this.rowBuilder,
  });

  final List<TreeRow> rows;

  /// Dibuja el contenido de una fila (sin sangría ni conectores).
  final Widget Function(BuildContext context, TreeRow row) rowBuilder;

  /// Un bloque mayor que esto se aplica sin animar (p. ej. plegar «todo» de golpe).
  static const maxAnimatedRows = 30;

  @override
  State<ProjectTreeList> createState() => _ProjectTreeListState();
}

class _ProjectTreeListState extends State<ProjectTreeList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: AppMotion.tree,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _anim,
    curve: Curves.easeOutCubic,
  );

  /// Claves de las filas que están entrando (se acaba de desplegar su rama).
  Set<String> _entering = const {};

  /// Filas que acaban de salir (se acaba de plegar su rama), y dónde van en la lista nueva.
  List<TreeRow> _exiting = const [];
  int _exitAt = 0;

  @override
  void initState() {
    super.initState();
    _anim.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() {
          _entering = const {};
          _exiting = const [];
        });
      }
    });
  }

  @override
  void didUpdateWidget(ProjectTreeList old) {
    super.didUpdateWidget(old);
    final before = [for (final r in old.rows) r.key];
    final after = [for (final r in widget.rows) r.key];
    if (listEquals(before, after)) return;

    // Prefijo y sufijo comunes: lo que queda en medio es el bloque que cambió.
    var prefix = 0;
    while (prefix < before.length &&
        prefix < after.length &&
        before[prefix] == after[prefix]) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < before.length - prefix &&
        suffix < after.length - prefix &&
        before[before.length - 1 - suffix] ==
            after[after.length - 1 - suffix]) {
      suffix++;
    }
    final removed = before.length - prefix - suffix;
    final inserted = after.length - prefix - suffix;
    final single = (removed == 0) != (inserted == 0);
    final size = removed + inserted;

    if (single && size <= ProjectTreeList.maxAnimatedRows) {
      if (inserted > 0) {
        _entering = {...after.sublist(prefix, prefix + inserted)};
        _exiting = const [];
      } else {
        _entering = const {};
        _exiting = old.rows.sublist(prefix, prefix + removed);
        _exitAt = prefix;
      }
      _anim.forward(from: 0);
    } else {
      _entering = const {};
      _exiting = const [];
      _anim.stop();
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    // Filas a pintar: las actuales y, mientras dura la animación, las que salen.
    final shown = <({TreeRow row, bool leaving})>[
      for (var i = 0; i < rows.length; i++) ...[
        if (_exiting.isNotEmpty && i == _exitAt)
          for (final r in _exiting) (row: r, leaving: true),
        (row: rows[i], leaving: false),
      ],
      if (_exiting.isNotEmpty && _exitAt >= rows.length)
        for (final r in _exiting) (row: r, leaving: true),
    ];

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      itemCount: shown.length,
      itemBuilder: (context, i) {
        final item = shown[i];
        final animated = item.leaving || _entering.contains(item.row.key);
        final Animation<double> factor = !animated
            ? kAlwaysCompleteAnimation
            : item.leaving
            ? ReverseAnimation(_curve)
            : _curve;
        return SizeTransition(
          key: ValueKey('${item.row.key}${item.leaving ? '#out' : ''}'),
          sizeFactor: factor,
          alignment: Alignment.topCenter,
          child: Padding(
            // El hueco entre filas va dentro de la fila: así se anima con ella.
            padding: EdgeInsets.fromLTRB(
              TileLimits.listInset,
              i == 0 ? AppSpacing.xs : AppSpacing.sm,
              TileLimits.listInset,
              0,
            ),
            child: TreeIndent(
              row: item.row,
              child: item.leaving
                  ? IgnorePointer(child: widget.rowBuilder(context, item.row))
                  : widget.rowBuilder(context, item.row),
            ),
          ),
        );
      },
    );
  }
}
