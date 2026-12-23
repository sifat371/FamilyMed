import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:flutter/material.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

bool _timeZonesInitialized = false;

void _ensureTimeZones() {
  if (_timeZonesInitialized) return;
  tzdata.initializeTimeZones();
  _timeZonesInitialized = true;
}

TimeOfDay timeOfDayFromLocalTime(String value) {
  final parts = value.split(':');
  final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
  final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  return TimeOfDay(
    hour: hour.clamp(0, 23).toInt(),
    minute: minute.clamp(0, 59).toInt(),
  );
}

String localTimeFromTimeOfDay(TimeOfDay value) {
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// Bangla has no AM or PM: people say "রাত ৮:০০". Without that word a dose
/// time could be read as either half of the day.
String formatTime12h(BuildContext context, TimeOfDay time) {
  if (Localizations.localeOf(context).languageCode != 'bn') {
    return MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(time, alwaysUse24HourFormat: false);
  }
  final part = switch (time.hour) {
    < 4 => 'রাত',
    < 6 => 'ভোর',
    < 12 => 'সকাল',
    < 15 => 'দুপুর',
    < 18 => 'বিকাল',
    < 20 => 'সন্ধ্যা',
    _ => 'রাত',
  };
  final hour = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
  final minute = time.minute.toString().padLeft(2, '0');
  return '$part ${banglaDigits('$hour:$minute')}';
}

String formatLocalTime12h(BuildContext context, String value) {
  return formatTime12h(context, timeOfDayFromLocalTime(value));
}

String formatInstantInTimezone12h(
  BuildContext context,
  DateTime value,
  String timezoneName,
) {
  _ensureTimeZones();
  final location = tz.getLocation(timezoneName);
  final local = tz.TZDateTime.from(value.toUtc(), location);
  return formatTime12h(
    context,
    TimeOfDay(hour: local.hour, minute: local.minute),
  );
}
