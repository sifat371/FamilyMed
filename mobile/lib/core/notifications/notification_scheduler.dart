import 'package:familymed/features/today/domain/dose_projection.dart';

abstract interface class NotificationScheduler {
  Future<bool> requestPermission();

  /// Makes the phone's reminders match [doses]: sets, moves and removes
  /// alarms, and clears reminders already on screen that were answered.
  Future<void> reconcile(List<DoseProjection> doses);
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
  Future<bool> sendTestReminder({required String title, required String body});
}
