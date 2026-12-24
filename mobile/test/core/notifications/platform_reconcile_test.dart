import 'package:familymed/core/notifications/flutter_notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_plan.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

/// Plays the phone: remembers alarms, and shows them when told to.
class _Phone {
  final pending = <int, Map<Object?, Object?>>{};
  final shown = <int, Map<Object?, Object?>>{};
  final calls = <String>[];

  Future<Object?> handle(MethodCall call) async {
    final args = call.arguments;
    switch (call.method) {
      case 'zonedSchedule':
        calls.add('schedule');
        pending[(args as Map)['id'] as int] = args;
      case 'cancel':
        calls.add('cancel');
        pending.remove((args as Map)['id']);
        shown.remove(args['id']);
      case 'show':
        calls.add('show');
        shown[(args as Map)['id'] as int] = args;
      case 'pendingNotificationRequests':
        return [
          for (final item in pending.values)
            {
              for (final key in ['id', 'title', 'body', 'payload'])
                key: item[key],
            },
        ];
      case 'getActiveNotifications':
        return [
          for (final item in shown.values)
            {
              'id': item['id'],
              'channelId': doseReminderChannelId,
              'title': item['title'],
              'body': item['body'],
            },
        ];
      case 'initialize' ||
          'areNotificationsEnabled' ||
          'canScheduleExactNotifications':
        return true;
    }
    return null;
  }

  void ring(int id) => shown[id] = pending.remove(id)!;
}

DoseProjection _dose(String id, DateTime at, {String status = 'pending'}) =>
    DoseProjection(
      id: id,
      scheduleId: 'schedule-$id',
      familyMemberId: 'amma',
      familyMemberName: 'Amma',
      memberMedicationId: 'med-$id',
      medicationName: 'Med $id',
      scheduledAt: at,
      scheduledLocalDate: '2026-12-24',
      scheduledLocalTime: '08:00',
      timezone: 'Asia/Dhaka',
      quantityText: '1',
      unit: 'tablet',
      status: status,
      effectiveReminderAt: at,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Phone phone;
  late FlutterNotificationScheduler scheduler;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    phone = _Phone();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          phone.handle,
        );
    scheduler = FlutterNotificationScheduler();
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test(
    'an unchanged routine is not set again; a new process sets it once',
    () async {
      final doses = [_dose('a', DateTime.now().add(const Duration(hours: 2)))];
      await scheduler.reconcile(doses);
      expect(phone.pending, hasLength(3));
      phone.calls.clear();
      await scheduler.reconcile(doses);
      expect(phone.calls, isEmpty);
      await FlutterNotificationScheduler().reconcile(doses);
      expect(phone.calls.where((c) => c == 'schedule'), hasLength(3));
      phone.calls.clear();
      await FlutterNotificationScheduler(
        trustSavedAlarms: true,
      ).reconcile(doses);
      expect(phone.calls, isEmpty, reason: 'a button press stays quick');
    },
  );

  test('the reminder carries Taken and In 15 minutes', () async {
    await scheduler.reconcile([
      _dose('a', DateTime.now().add(const Duration(hours: 2))),
    ]);
    final details = phone.pending.values.first['platformSpecifics']! as Map;
    final actions = details['actions'] as List;
    expect(actions.map((a) => (a as Map)['id']), [
      takenActionId,
      snoozeActionId,
    ]);
    expect(actions.map((a) => (a as Map)['title']), ['Taken', 'In 15 minutes']);
  });

  test('taking a medicine clears its reminder and its repeats', () async {
    final at = DateTime.now().add(const Duration(milliseconds: 400));
    await scheduler.reconcile([_dose('a', at), _dose('b', at)]);
    final first =
        phone.pending.values.firstWhere(
              (item) => !(item['title']! as String).startsWith('Still'),
            )['id']!
            as int;
    phone.ring(first);
    await Future<void>.delayed(const Duration(milliseconds: 500));

    // One of two taken: the reminder on screen is corrected, silently.
    await scheduler.reconcile([
      _dose('a', at, status: 'taken'),
      _dose('b', at),
    ]);
    expect(phone.shown[first]!['title'], 'Amma · Med b');
    expect(
      (phone.shown[first]!['platformSpecifics']! as Map)['silent'],
      isTrue,
    );
    expect(phone.pending, hasLength(2));
    expect(
      doseIdsFromPayload(phone.pending.values.first['payload'] as String),
      ['b'],
    );

    await scheduler.reconcile([]);
    expect(phone.shown, isEmpty);
    expect(phone.pending, isEmpty);
  });
}
