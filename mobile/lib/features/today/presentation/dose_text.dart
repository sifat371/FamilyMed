import 'package:familymed/core/formatters/bangla_grammar.dart';
import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

bool _isBangla(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'bn';

String nameWithStrength(String name, String? strength) =>
    strength == null || strength.trim().isEmpty ? name : '$name $strength';

String doseMedicineName(DoseProjection dose) =>
    nameWithStrength(dose.medicationName, dose.strength);

/// Null when nothing was said about food.
String? mealLabel(AppLocalizations l10n, String? meal) => switch (meal) {
  'after_food' => l10n.afterFood,
  'before_food' => l10n.beforeFood,
  'with_food' => l10n.withFood,
  _ => null,
};

/// "1 tablet, After food".
String doseInstruction(BuildContext context, DoseProjection dose) => [
  doseAmount(
    dose.quantityText,
    dose.unit,
    Localizations.localeOf(context).languageCode,
  ),
  ?mealLabel(AppLocalizations.of(context), dose.mealRelation),
].join(', ');

String doseStatusLabel(AppLocalizations l10n, String status) =>
    switch (status) {
      'taken' => l10n.takenStatus,
      'skipped' || 'missed' => l10n.missedShort,
      'pending' => l10n.pendingStatus,
      _ => l10n.upcomingStatus,
    };

/// "Amma’s evening medicine".
String dueTitle(BuildContext context, PersonDay person) {
  final l10n = AppLocalizations.of(context);
  final name = person.group.name;
  final owner = person.isSelf
      ? l10n.ownerSelf
      : _isBangla(context)
      ? banglaPossessive(name)
      : '$name’s';
  return l10n.homeDue(
    owner,
    _dayPart(context, person.due.first.scheduledLocalTime),
  );
}

String _dayPart(BuildContext context, String localTime) {
  final l10n = AppLocalizations.of(context);
  final hour = timeOfDayFromLocalTime(localTime).hour;
  // Bangla says রাত from eight; English keeps "evening" for longer.
  final night = _isBangla(context) ? 20 : 22;
  final evening = _isBangla(context) ? 18 : 17;
  if (hour < 4 || hour >= night) return l10n.partNight;
  if (hour < 12) return l10n.partMorning;
  return hour < evening ? l10n.partAfternoon : l10n.partEvening;
}

/// "Did Amma take the 2 PM Napa?"
String lateQuestion(
  BuildContext context,
  PersonDay person,
  DoseProjection dose,
) {
  final l10n = AppLocalizations.of(context);
  final time = formatShortTime(context, dose.scheduledLocalTime);
  final when = !_isBangla(context)
      ? time
      : time.endsWith('টা')
      ? '$timeর'
      : '$time-এর';
  final medicine = doseMedicineName(dose);
  return person.isSelf
      ? l10n.homeLateSelf(when, medicine)
      : l10n.homeLate(person.group.name, when, medicine);
}

/// "8 PM", "Tomorrow, 8 AM" or "Fri, 8 AM", on the clock where they live.
String upcomingWhen(
  BuildContext context,
  DoseProjection dose, {
  required DateTime now,
}) {
  final l10n = AppLocalizations.of(context);
  final time = formatShortInstant(
    context,
    dose.effectiveReminderAt,
    dose.timezone,
  );
  final today = localDayInTimezone(now, dose.timezone);
  final day = localDayInTimezone(dose.effectiveReminderAt, dose.timezone);
  final days = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  if (days <= 0) return time;
  if (days == 1) return '${l10n.tomorrowLabel}, $time';
  final locale = Localizations.localeOf(context).toString();
  final label = days < 7
      ? DateFormat.E(locale).format(day)
      : DateFormat.MMMd(locale).format(day);
  return '$label, $time';
}
