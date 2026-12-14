import 'package:gestion_time_proyect/domain/entities/project.dart';

/// Corte hacia Jira: `sentMs` ya quedó registrado como worklog. Se descuenta del
/// cronómetro y se suma al total enviado (`jiraLoggedMs`).
///
/// **El cronómetro siempre se detiene** al confirmarse el envío (aunque corriera); quien
/// lo llama decide si luego se vuelve a poner en marcha.
///
///  * Si se envió **menos** de lo medido, lo que sobra se conserva.
///  * Si se envió **más**, el cronómetro queda en cero.
///  * Con `reset`, el cronómetro **queda en cero** aunque sobrara tiempo (p. ej. los
///    segundos que no se suben).
///
/// El tiempo que pasó mientras estaba abierto el diálogo o durante la llamada de red
/// cuenta como medido hasta este instante (`now`).
class ApplyJiraCut {
  const ApplyJiraCut();

  Project call(
    Project project,
    int sentMs,
    DateTime now, {
    bool reset = false,
  }) {
    final remaining = reset
        ? 0
        : (project.elapsed(now).inMilliseconds - sentMs).clamp(0, 1 << 62);
    return project.copyWith(
      accumulatedMs: remaining,
      startedAtMs: () => null,
      // Sin nada que quede, el tiempo vuelve a empezar al volver a iniciarlo.
      timeSinceMs: () => remaining == 0 ? null : project.timeSinceMs,
      jiraLoggedMs: project.jiraLoggedMs + sentMs,
    );
  }
}
