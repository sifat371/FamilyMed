import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/features/today/presentation/dose_text.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

bool isPastMedicine(MemberMedication item) =>
    item.status == 'ended' || item.status == 'completed';

/// The line under a medicine's name: how it is taken, or when it comes next.
String? medicineDetail(
  BuildContext context,
  MemberMedication item, {
  required PersonDay? day,
  required DoseProjection? next,
  required DateTime now,
}) {
  final l10n = AppLocalizations.of(context);
  if (item.status == 'draft') return l10n.chooseTimes;
  if (item.status == 'paused') return l10n.pausedStatus;
  final today = day?.doses
      .where((dose) => dose.memberMedicationId == item.id)
      .firstOrNull;
  if (today != null) return doseInstruction(context, today);
  return next == null
      ? null
      : l10n.nextDoseOn(upcomingWhen(context, next, now: now));
}

/// The next saved reminder of each medicine.
Map<String, DoseProjection> nextDoses(
  Iterable<DoseProjection> saved, {
  required DateTime now,
}) {
  final next = <String, DoseProjection>{};
  for (final dose in saved) {
    if (dose.effectiveReminderAt.isAfter(now)) {
      next.putIfAbsent(dose.memberMedicationId, () => dose);
    }
  }
  return next;
}
