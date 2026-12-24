import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/notifications/flutter_notification_scheduler.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_plan.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeNotificationScheduler implements NotificationScheduler {
  bool permission = false;
  final List<String> scheduled = <String>[];

  @override
  Future<bool> requestPermission() async => permission;

  @override
  Future<void> reconcile(List<DoseProjection> doses) async {
    scheduled
      ..clear()
      ..addAll(doses.map((dose) => dose.id));
  }
}

void main() {
  test('production notification provider resolves a scheduler', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      () => container.read(notificationSchedulerProvider),
      returnsNormally,
    );
  });

  test('notification IDs are deterministic and positive', () {
    expect(
      notificationIdForDose('dose-123'),
      notificationIdForDose('dose-123'),
    );
    expect(notificationIdForDose('dose-123'), greaterThanOrEqualTo(0));
    expect(notificationIdForDose('dose-123'), lessThan(0x80000000));
  });

  test(
    'notification abstraction remains fakeable when permission is denied',
    () async {
      final scheduler = FakeNotificationScheduler();
      expect(await scheduler.requestPermission(), isFalse);
      expect(scheduler.scheduled, isEmpty);
    },
  );

  test('production scheduler forwards dose notification payload', () {
    String? tappedDoseId;
    final scheduler = FlutterNotificationScheduler(
      onDoseTapped: (doseId) => tappedDoseId = doseId,
    );

    scheduler.handleNotificationPayload('dose:dose-123');

    expect(tappedDoseId, 'dose-123');

    scheduler.handleNotificationPayload('doses:dose-7|1790000000000|1');
    expect(tappedDoseId, 'dose-7');
    scheduler.handleNotificationPayload('doses:dose-7,dose-8|1790000000000|1');
    expect(tappedDoseId, todayTapTarget);
  });

  test('production scheduler forwards notification app launch details', () {
    String? tappedDoseId;
    final scheduler = FlutterNotificationScheduler(
      onDoseTapped: (doseId) => tappedDoseId = doseId,
    );

    scheduler.handleNotificationAppLaunchDetails(
      const NotificationAppLaunchDetails(
        true,
        notificationResponse: NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: 'dose:dose-launch',
        ),
      ),
    );

    expect(tappedDoseId, 'dose-launch');
  });

  test('notification title identifies family member and medicine', () {
    final dose = DoseProjection(
      id: 'dose-1',
      scheduleId: 'schedule-1',
      familyMemberId: 'member-1',
      familyMemberName: 'Amma',
      memberMedicationId: 'med-1',
      medicationName: 'Napa',
      strength: '500',
      scheduledAt: DateTime.utc(2026, 9, 24, 17),
      scheduledLocalDate: '2026-09-24',
      scheduledLocalTime: '23:00',
      timezone: 'Asia/Dhaka',
      quantityText: '1',
      unit: 'tablet',
      status: 'upcoming',
      effectiveReminderAt: DateTime.utc(2026, 9, 24, 17),
    );

    expect(notificationTitleForDose(dose), 'Amma · Napa 500');
  });
}
