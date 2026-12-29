import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:familymed/features/schedules/domain/medicine_plan.dart';
import 'package:familymed/features/today/presentation/dose_text.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// The whole plan in one line: "8 AM, 8 PM · 1 tablet · After food · Until 22
/// Jan". This is what the user confirms, so nothing unusual is left out.
String planSummary(BuildContext context, MedicinePlan plan) {
  final l10n = AppLocalizations.of(context);
  final language = Localizations.localeOf(context).languageCode;
  String amount(PlanTime time) =>
      doseAmount(time.quantity, time.unit, language);
  final same = plan.times.map(amount).toSet().length <= 1;
  return [
    if (plan.times.isNotEmpty)
      plan.times
          .map(
            (time) => same
                ? formatShortTime(context, time.localTime)
                : '${formatShortTime(context, time.localTime)} '
                      '(${amount(time)})',
          )
          .join(', '),
    if (plan.times.isNotEmpty && same) amount(plan.times.first),
    ?mealLabel(l10n, plan.meal),
    ?repeatText(context, plan.repeat),
    if (plan.startDate.isAfter(DateTime.now()))
      l10n.fromDate(shortDate(context, plan.startDate)),
    if (plan.endDate != null) l10n.untilDate(shortDate(context, plan.endDate!)),
  ].join(' · ');
}

/// Null for every day, which needs no words.
String? repeatText(BuildContext context, ScheduleRepeat repeat) {
  final locale = Localizations.localeOf(context).toString();
  return switch (repeat.kind) {
    RepeatKind.daily => null,
    RepeatKind.interval => AppLocalizations.of(
      context,
    ).everyNDays(repeat.intervalDays),
    RepeatKind.weekdays =>
      repeat.weekdays.isEmpty
          ? null
          : (repeat.weekdays.toList()..sort())
                // 1 January 2024 was a Monday.
                .map(
                  (day) => DateFormat.E(locale).format(DateTime(2024, 1, day)),
                )
                .join(', '),
  };
}

String shortDate(BuildContext context, DateTime date) {
  final locale = Localizations.localeOf(context).toString();
  return date.year == DateTime.now().year
      ? DateFormat.MMMd(locale).format(date)
      : DateFormat.yMMMd(locale).format(date);
}
