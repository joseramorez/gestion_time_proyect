import 'package:gestion_time_proyect/domain/entities/day_key.dart';

/// Decide la hora de inicio (`started`) del worklog que se envía a Jira según el día
/// trabajado que eligió el usuario.
///
/// - **Hoy**: `ahora − duración` (el tiempo termina en este momento).
/// - **Un día anterior**: la hora real en que el cronómetro salió de cero si cae en ese
///   día (`timeSinceMs`); si no se sabe, las 09:00 de ese día en la zona `utcOffset`
///   (México = −6 h), para que Jira lo muestre en el día correcto.
///
/// Es un instante (`DateTime`); cómo se escribe (zona/offset) lo decide la capa de datos.
class WorklogStart {
  const WorklogStart();

  /// Hora local (en la zona de trabajo) a la que se asume que empezó el día cuando no se
  /// sabe la real.
  static const defaultStartHour = 9;

  DateTime call({
    required String day,
    required String today,
    required DateTime now,
    required int seconds,
    int? timeSinceMs,
    Duration utcOffset = Duration.zero,
  }) {
    if (day.compareTo(today) >= 0) {
      return now.subtract(Duration(seconds: seconds));
    }
    if (timeSinceMs != null) {
      final since = DateTime.fromMillisecondsSinceEpoch(timeSinceMs);
      if (dayKey(since) == day) return since;
    }
    final parts = day.split('-');
    return DateTime.utc(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
      defaultStartHour,
    ).subtract(utcOffset);
  }
}
