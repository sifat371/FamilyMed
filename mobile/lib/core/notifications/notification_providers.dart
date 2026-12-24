import 'dart:async';

import 'package:familymed/core/notifications/flutter_notification_scheduler.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Delivers dose taps from notifications. A tap that arrives before anyone is
/// listening (cold start) is held until the first listener subscribes, so it
/// is not lost. Only the most recent unseen tap is kept.
class NotificationTapEvents {
  final StreamController<String> _controller =
      StreamController<String>.broadcast();
  String? _pending;

  Stream<String> get doseIds => Stream<String>.multi((controller) {
    final pending = _pending;
    if (pending != null) {
      _pending = null;
      controller.add(pending);
    }
    final subscription = _controller.stream.listen(
      controller.add,
      onError: controller.addError,
    );
    controller.onCancel = subscription.cancel;
  });

  void notifyDoseTapped(String doseId) {
    if (_controller.hasListener) {
      _controller.add(doseId);
    } else {
      _pending = doseId;
    }
  }

  Future<void> dispose() => _controller.close();
}

final notificationTapEventsProvider = Provider<NotificationTapEvents>((ref) {
  final events = NotificationTapEvents();
  ref.onDispose(() => unawaited(events.dispose()));
  return events;
});

final notificationDoseTapProvider = StreamProvider<String>((ref) {
  return ref.watch(notificationTapEventsProvider).doseIds;
});

final notificationSchedulerProvider = Provider<NotificationScheduler>((ref) {
  final tapEvents = ref.watch(notificationTapEventsProvider);
  return FlutterNotificationScheduler(
    onDoseTapped: tapEvents.notifyDoseTapped,
    loadSettings: () => ref.read(reminderSettingsStoreProvider).load(),
  );
});

/// Diagnostics for the Me screen. Null when the scheduler is a test fake.
final reminderDiagnosticsProvider = Provider<ReminderDiagnostics?>((ref) {
  final scheduler = ref.watch(notificationSchedulerProvider);
  return scheduler is ReminderDiagnostics
      ? scheduler as ReminderDiagnostics
      : null;
});

/// True only when the phone is known to keep reminders quiet.
final remindersBlockedProvider = Provider.autoDispose<bool>((ref) {
  final status = ref.watch(reminderStatusProvider).valueOrNull;
  return status != null && !status.notificationsEnabled;
});

/// Reminders ring, but Android may hold them back to save battery.
final remindersLateProvider = Provider.autoDispose<bool>((ref) {
  final status = ref.watch(reminderStatusProvider).valueOrNull;
  return status != null &&
      status.notificationsEnabled &&
      !status.exactAlarmsAllowed;
});

final reminderStatusProvider = FutureProvider.autoDispose<ReminderStatus?>((
  ref,
) async {
  final diagnostics = ref.watch(reminderDiagnosticsProvider);
  return diagnostics?.status();
});
