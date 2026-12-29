import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/core/widgets/foil_strip.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// One pocket for each time of the day. Doses at the same time are one act, so
/// a pocket is only empty when all of them have an answer.
List<Pocket> dayPockets(BuildContext context, PersonDay day, {String? myId}) {
  final l10n = AppLocalizations.of(context);
  final times = <String, List<DoseProjection>>{};
  for (final dose in day.doses) {
    (times[dose.scheduledLocalTime] ??= []).add(dose);
  }
  return [
    for (final MapEntry(key: time, value: doses) in times.entries)
      () {
        final states = {for (final dose in doses) dose: _state(day, dose)};
        // What still needs somebody is shown first.
        final state = const [
          PocketState.now,
          PocketState.notMarked,
          PocketState.later,
          PocketState.skipped,
          PocketState.taken,
        ].firstWhere(states.values.contains);
        final dose = states.entries.firstWhere((e) => e.value == state).key;
        return Pocket(
          medicine: dose.medicationName,
          state: state,
          label: formatShortTime(context, time),
          note: switch (state) {
            PocketState.taken =>
              answeredBy(context, dose, myId: myId) ?? l10n.pocketTaken,
            PocketState.skipped => l10n.pocketSkipped,
            PocketState.now => l10n.pocketNow,
            PocketState.notMarked => l10n.pocketNotMarked,
            PocketState.later => l10n.momentLater,
          },
        );
      }(),
  ];
}

PocketState _state(PersonDay day, DoseProjection dose) =>
    switch (day.momentOf(dose)) {
      DoseMoment.taken => PocketState.taken,
      // The app closes a dose nobody answered. That is not a "no".
      DoseMoment.missed when dose.status == 'missed' => PocketState.notMarked,
      DoseMoment.missed => PocketState.skipped,
      DoseMoment.due => PocketState.now,
      DoseMoment.late => PocketState.notMarked,
      DoseMoment.later => PocketState.later,
    };

/// "Rafi, 8:05 AM", when somebody else gave the answer.
String? answeredBy(
  BuildContext context,
  DoseProjection dose, {
  required String? myId,
}) {
  final name = dose.answeredByName;
  if (name == null || dose.answeredByUserId == myId) return null;
  final at = dose.takenAt ?? dose.skippedAt;
  if (at == null) return name;
  return AppLocalizations.of(
    context,
  ).markedBy(name, formatShortInstant(context, at, dose.timezone));
}
