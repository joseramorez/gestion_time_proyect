import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gestion_time_proyect/domain/entities/day_key.dart';
import 'package:gestion_time_proyect/domain/entities/week_summary.dart';
import 'package:gestion_time_proyect/domain/entities/worklog_entry.dart';
import 'package:gestion_time_proyect/domain/usecases/summarize_week.dart';

/// Lee los registros de trabajo del usuario entre dos fechas (`to` no incluido); devuelve
/// la lista o el texto del error (ver `JiraController.myWorklogs`).
typedef WorklogFetcher =
    Future<({List<WorklogEntry> entries, String? error})> Function(
      DateTime from,
      DateTime to,
    );

/// Acumulado de la **semana** (lunes a domingo) de lo registrado en Jira por el usuario.
///
/// La fuente es Jira, no la base local: cuenta lo que se haya cargado desde cualquier sitio.
/// `refresh` lee y calcula (nunca lanza); un error se queda en `error` y se conserva lo
/// último bien leído. Al cambiar de semana, lo leído de la anterior deja de mostrarse.
class WeeklyController extends ChangeNotifier {
  WeeklyController({
    required this._fetch,
    this._canFetch = _always,
    this._clock = DateTime.now,
    this._debounce = const Duration(seconds: 5),
  });

  static bool _always() => true;

  final WorklogFetcher _fetch;
  final bool Function() _canFetch;
  final DateTime Function() _clock;
  final Duration _debounce;

  WeekSummary? _summary;
  bool _loading = false;
  bool _again = false;
  bool _disposed = false;
  String? _error;
  Timer? _timer;

  /// ¿Se puede leer Jira ahora (sesión iniciada)? Sin esto la interfaz no muestra nada.
  bool get enabled => _canFetch();

  bool get loading => _loading;
  String? get error => _error;

  /// El reloj del controlador (el de la interfaz usa este mismo).
  DateTime get now => _clock();

  /// Lunes (`YYYY-MM-DD`) de la semana en curso.
  String get currentWeek => mondayOf(dayKey(_clock()));

  /// Lo leído de la semana **en curso**; `null` si aún no se leyó o si lo leído es de una
  /// semana anterior.
  WeekSummary? get summary {
    final s = _summary;
    return s != null && s.weekStart == currentWeek ? s : null;
  }

  /// Lee Jira y recalcula la semana. Si ya hay una lectura en marcha, pide otra al terminar
  /// (por si entre tanto se subió algo).
  Future<void> refresh() async {
    if (!_canFetch()) return;
    if (_loading) {
      _again = true;
      return;
    }
    _loading = true;
    _error = null;
    _notify();
    final monday = currentWeek;
    final start = dayStartOf(monday);
    final end = DateTime(start.year, start.month, start.day + 7);
    try {
      final r = await _fetch(start, end);
      if (r.error != null) {
        _error = r.error;
      } else {
        _summary = const SummarizeWeek()(r.entries, monday, _clock());
      }
    } catch (e) {
      _error = 'Error inesperado al leer Jira: $e';
    } finally {
      _loading = false;
      _notify();
    }
    if (_again && !_disposed) {
      _again = false;
      await refresh();
    }
  }

  /// La sesión de Jira cambió (se inició o se cerró): al cerrarla se olvida lo leído; al
  /// iniciarla se lee la semana.
  void sessionChanged() {
    if (_canFetch()) {
      refresh();
    } else {
      _summary = null;
      _error = null;
      _notify();
    }
  }

  /// Igual que `refresh`, pero esperando unos segundos y juntando varias peticiones en una:
  /// tras subir tiempo, el índice de búsqueda de Jira tarda un poco en ver el registro nuevo.
  void refreshSoon() {
    _timer?.cancel();
    _timer = Timer(_debounce, refresh);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
