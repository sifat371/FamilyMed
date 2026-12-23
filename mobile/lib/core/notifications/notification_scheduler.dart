import 'package:familymed/features/today/domain/dose_projection.dart';

/// Android allows roughly 500 AlarmManager alarms per app. Keep headroom for
/// the plugin's own bookkeeping and for other alarms the system may hold.
const int maxScheduledReminders = 400;

abstract interface class NotificationScheduler {
  Future<bool> requestPermission();
  Future<void> reconcile(List<DoseProjection> doses);
  Future<void> scheduleDose(DoseProjection dose);
  Future<void> cancelDose(String doseId);

  /// Reschedules [dose] at its (already updated) `effectiveReminderAt`.
  Future<void> snoozeDose(DoseProjection dose);
}

/// What the phone currently allows. Used by the "Reminder check" section.
class ReminderStatus {
  const ReminderStatus({
    required this.notificationsEnabled,
    required this.exactAlarmsAllowed,
  });

  final bool notificationsEnabled;
  final bool exactAlarmsAllowed;
}

/// Diagnostics and user-initiated actions that only the platform scheduler can
/// perform. Kept separate so simple fakes need not implement it.
abstract interface class ReminderDiagnostics {
  Future<ReminderStatus> status();
  Future<void> openExactAlarmSettings();
  Future<bool> sendTestReminder({
    required String title,
    required String body,
  });
}

/// Picks the doses that should hold a platform alarm: not final, not already
/// past, soonest first, capped so that several members over the scheduling
/// window cannot exceed the platform's alarm limit.
List<DoseProjection> selectDosesForScheduling(
  List<DoseProjection> doses, {
  required DateTime now,
  int limit = maxScheduledReminders,
}) {
  final candidates = doses
      .where((dose) => !isFinalDoseStatus(dose.status))
      .where((dose) => !dose.effectiveReminderAt.isBefore(now))
      .toList()
    ..sort((a, b) => a.effectiveReminderAt.compareTo(b.effectiveReminderAt));
  return candidates.length <= limit
      ? candidates
      : candidates.sublist(0, limit);
}

bool isFinalDoseStatus(String status) =>
    status == 'taken' || status == 'skipped' || status == 'missed';

int notificationIdForDose(String doseId) {
  var hash = 0x811c9dc5;
  for (final codeUnit in doseId.codeUnits) {
    hash ^= codeUnit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}
