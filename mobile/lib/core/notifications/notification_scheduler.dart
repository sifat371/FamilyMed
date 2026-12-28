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

/// Shows news from another phone. False when the phone keeps it quiet.
abstract interface class CareNotifier {
  Future<bool> showCareNotice(
    String eventId, {
    required String title,
    required String body,
  });
}

/// Diagnostics and user-initiated actions that only the platform scheduler can
/// perform. Kept separate so simple fakes need not implement it.
abstract interface class ReminderDiagnostics {
  Future<ReminderStatus> status();

  /// Asks for permission. Where Android no longer asks, opens the phone's own
  /// settings page instead, so the button always leads somewhere.
  Future<void> turnOnNotifications();
  Future<void> openExactAlarmSettings();
  Future<bool> sendTestReminder({required String title, required String body});
}
