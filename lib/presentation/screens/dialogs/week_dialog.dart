import 'dart:async';

import 'package:flutter/material.dart';

import 'package:gestion_time_proyect/config/theme/theme.dart';
import 'package:gestion_time_proyect/core/utils/duration_format.dart';
import 'package:gestion_time_proyect/domain/entities/day_key.dart';
import 'package:gestion_time_proyect/domain/entities/week_summary.dart';
import 'package:gestion_time_proyect/presentation/viewModels/daily_controller.dart';
import 'package:gestion_time_proyect/presentation/viewModels/weekly_controller.dart';
import 'package:gestion_time_proyect/widgets/widgets.dart';

const _dayNames = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
const _months = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

/// «14 al 20 de dic» o «30 de nov al 6 de dic» para la semana que empieza el lunes `monday`.
String weekRangeLabel(String monday) {
  final a = dayStartOf(monday);
  final b = DateTime(a.year, a.month, a.day + 6);
  return a.month == b.month
      ? '${a.day} al ${b.day} de ${_months[b.month - 1]}'
      : '${a.day} de ${_months[a.month - 1]} al ${b.day} de ${_months[b.month - 1]}';
}

/// Detalle del acumulado de la semana: lo registrado en Jira cada día (lunes a domingo) y
/// por ticket. Al abrirlo relee Jira si lo leído es viejo (más de 1 minuto) o no hay nada.
Future<void> showWeekDialog(
  BuildContext context,
  WeeklyController weekly,
  DailyController daily,
) {
  final s = weekly.summary;
  if (s == null ||
      weekly.now.difference(s.fetchedAt) > const Duration(minutes: 1)) {
    unawaited(weekly.refresh());
  }
  return showFittedDialog<void>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: Listenable.merge([weekly, daily]),
      builder: (_, _) => AlertDialog(
        title: Text('Semana del ${weekRangeLabel(weekly.currentWeek)}'),
        content: AppDialogBody(
          child: _Body(weekly: weekly, daily: daily),
        ),
        actions: [
          TextButton(
            onPressed: weekly.loading ? null : weekly.refresh,
            child: const Text('Actualizar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    ),
  );
}

class _Body extends StatelessWidget {
  const _Body({required this.weekly, required this.daily});

  final WeeklyController weekly;
  final DailyController daily;

  static String _hm(int seconds) =>
      seconds < 60 ? '—' : formatHoursMinutes(Duration(seconds: seconds));

  static String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final summary = weekly.summary;
    final pending = daily.ticketsTotal;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (weekly.loading) const LinearProgressIndicator(),
        if (weekly.error != null) ...[
          Text(
            weekly.error!,
            style: TextStyle(color: scheme.error, fontSize: AppFontSize.label),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (summary == null && !weekly.loading && weekly.error == null)
          const Text('Aún no se ha leído Jira. Pulsa Actualizar.'),
        if (summary != null) ...[
          _total(scheme, summary),
          const SizedBox(height: AppSpacing.sm),
          AppPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AppSectionLabel('Por día'),
                for (var i = 0; i < summary.days.length; i++)
                  _dayRow(context, summary, i),
              ],
            ),
          ),
          if (summary.tickets.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            AppPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppSectionLabel('Por ticket'),
                  for (final t in summary.tickets) _ticketRow(context, t),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Actualizado a las ${_clock(summary.fetchedAt)}. Es lo registrado en Jira '
            'por ti, de lunes a domingo (días según la zona de tu perfil de Jira).',
            style: TextStyle(
              fontSize: AppFontSize.caption,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        if (pending.inSeconds >= 60) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'En los cronómetros ahora (sin contar aquí hasta que lo subas): '
            '${formatHoursMinutes(pending)}.',
            style: TextStyle(
              fontSize: AppFontSize.caption,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _total(ColorScheme scheme, WeekSummary s) => Row(
    children: [
      Text(
        'Total',
        style: TextStyle(
          fontSize: AppFontSize.label,
          color: scheme.onSurfaceVariant,
        ),
      ),
      const Spacer(),
      Text(
        _hm(s.totalSeconds),
        style: TextStyle(
          fontSize: AppFontSize.title,
          fontWeight: FontWeight.w700,
          color: scheme.primary,
        ),
      ),
    ],
  );

  Widget _dayRow(BuildContext context, WeekSummary s, int i) {
    final scheme = Theme.of(context).colorScheme;
    final day = s.days[i];
    final seconds = s.secondsByDay[day] ?? 0;
    final most = s.secondsByDay.values.fold(0, (a, b) => a > b ? a : b);
    final fraction = most == 0 ? 0.0 : seconds / most;
    final isToday = day == daily.today;
    final flex = (fraction * 1000).round();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: Text(
              '${_dayNames[i]} ${dayStartOf(day).day}',
              style: TextStyle(
                fontSize: AppFontSize.label,
                fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                color: isToday ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 6,
                child: Row(
                  children: [
                    if (flex > 0)
                      Expanded(
                        flex: flex,
                        child: ColoredBox(color: scheme.primary),
                      ),
                    if (flex < 1000)
                      Expanded(
                        flex: 1000 - flex,
                        child: ColoredBox(
                          color: scheme.surfaceContainerHighest,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            width: 64,
            child: Text(
              _hm(seconds),
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: AppFontSize.label,
                fontWeight: FontWeight.w600,
                color: isToday ? scheme.primary : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ticketRow(BuildContext context, WeekTicket t) {
    final scheme = Theme.of(context).colorScheme;
    final perDay = [
      for (final e in t.secondsByDay.entries)
        '${_dayNames[dayStartOf(e.key).weekday - 1]} ${_hm(e.value)}',
    ].join(' · ');
    return Tooltip(
      message: '${t.key} ${t.summary}\n$perDay',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Text(
              t.key,
              style: const TextStyle(
                fontSize: AppFontSize.label,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                t.summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppFontSize.label,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              _hm(t.total),
              style: const TextStyle(
                fontSize: AppFontSize.label,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
