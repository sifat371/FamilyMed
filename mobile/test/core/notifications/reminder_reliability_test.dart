import 'dart:async';

import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_check_card.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

DoseProjection _dose(String id, DateTime at, {String status = 'upcoming'}) {
  return DoseProjection(
    id: id,
    scheduleId: 'schedule-$id',
    familyMemberId: 'member',
    memberMedicationId: 'med',
    medicationName: 'Napa',
    scheduledAt: at,
    scheduledLocalDate: '2026-12-24',
    scheduledLocalTime: '08:00',
    timezone: 'Asia/Dhaka',
    quantityText: '1',
    unit: 'tablet',
    status: status,
    effectiveReminderAt: at,
  );
}

void main() {
  final now = DateTime.utc(2026, 12, 24, 0);

  group('selectDosesForScheduling', () {
    test('drops final and past doses and orders soonest first', () {
      final doses = [
        _dose('late', now.add(const Duration(hours: 5))),
        _dose('taken', now.add(const Duration(hours: 1)), status: 'taken'),
        _dose('past', now.subtract(const Duration(minutes: 1))),
        _dose('soon', now.add(const Duration(hours: 1))),
      ];
      final chosen = selectDosesForScheduling(doses, now: now);
      expect(chosen.map((d) => d.id), ['soon', 'late']);
    });

    test('caps the platform alarm count when several members share a window',
        () {
      // Six members, four doses a day, 30 days: 720 candidate alarms.
      final doses = <DoseProjection>[];
      for (var member = 0; member < 6; member++) {
        for (var day = 0; day < 30; day++) {
          for (var slot = 0; slot < 4; slot++) {
            doses.add(_dose(
              'm$member-d$day-s$slot',
              now.add(Duration(days: day, hours: 6 * slot + member)),
            ));
          }
        }
      }
      final chosen = selectDosesForScheduling(doses, now: now);
      expect(chosen.length, maxScheduledReminders);
      expect(maxScheduledReminders, lessThanOrEqualTo(450));
      // The cap keeps the nearest reminders, so the earliest one is kept.
      expect(chosen.first.effectiveReminderAt, now);
    });
  });

  test('notification ids do not collide across a large routine set', () {
    final ids = <int>{};
    for (var i = 0; i < 5000; i++) {
      ids.add(notificationIdForDose('dose-$i'));
    }
    expect(ids.length, 5000);
  });

  group('NotificationTapEvents', () {
    test('holds a cold-start tap until the first listener subscribes',
        () async {
      final events = NotificationTapEvents();
      addTearDown(events.dispose);
      events.notifyDoseTapped('dose-cold');

      final first = await events.doseIds.first;
      expect(first, 'dose-cold');
    });

    test('delivers a warm tap to a live listener', () async {
      final events = NotificationTapEvents();
      addTearDown(events.dispose);
      final received = <String>[];
      final sub = events.doseIds.listen(received.add);
      addTearDown(sub.cancel);

      events.notifyDoseTapped('dose-warm');
      await Future<void>.delayed(Duration.zero);

      expect(received, ['dose-warm']);
    });

    test('a pending tap is delivered once, not replayed to later listeners',
        () async {
      final events = NotificationTapEvents();
      addTearDown(events.dispose);
      events.notifyDoseTapped('dose-once');

      final firstRound = <String>[];
      final sub = events.doseIds.listen(firstRound.add);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      final secondRound = <String>[];
      final sub2 = events.doseIds.listen(secondRound.add);
      addTearDown(sub2.cancel);
      await Future<void>.delayed(Duration.zero);

      expect(firstRound, ['dose-once']);
      expect(secondRound, isEmpty);
    });
  });

  group('ReminderCheckCard', () {
    Widget host(ReminderDiagnostics? diagnostics) {
      return ProviderScope(
        overrides: [
          reminderDiagnosticsProvider.overrideWithValue(diagnostics),
          reminderStatusProvider.overrideWith((ref) async => diagnostics == null
              ? null
              : await diagnostics.status()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const Scaffold(
            body: SingleChildScrollView(child: ReminderCheckCard()),
          ),
        ),
      );
    }

    testWidgets('is hidden when no platform diagnostics exist', (tester) async {
      await tester.pumpWidget(host(null));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reminderCheckCard')), findsNothing);
    });

    testWidgets('shows blocked notifications and inexact timing honestly',
        (tester) async {
      final fake = _FakeDiagnostics(
        const ReminderStatus(
          notificationsEnabled: false,
          exactAlarmsAllowed: false,
        ),
      );
      await tester.pumpWidget(host(fake));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reminderCheckCard')), findsOneWidget);
      expect(find.text('Notifications: blocked. Reminders cannot appear until you allow them.'),
          findsOneWidget);
      expect(find.textContaining('not allowed'), findsOneWidget);
      expect(find.byKey(const Key('openExactAlarmSettingsButton')),
          findsOneWidget);
      expect(find.byKey(const Key('allowNotificationsButton')), findsOneWidget);
    });

    testWidgets('sending a test reminder reports success', (tester) async {
      final fake = _FakeDiagnostics(
        const ReminderStatus(
          notificationsEnabled: true,
          exactAlarmsAllowed: true,
        ),
      );
      await tester.pumpWidget(host(fake));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('sendTestReminderButton')));
      await tester.pumpAndSettle();

      expect(fake.testSent, 1);
      expect(find.text('Test reminder sent.'), findsOneWidget);
    });

    testWidgets('a failing platform status shows an error, not a crash',
        (tester) async {
      final fake = _FakeDiagnostics(
        const ReminderStatus(
          notificationsEnabled: true,
          exactAlarmsAllowed: true,
        ),
        statusError: true,
      );
      await tester.pumpWidget(host(fake));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reminderCheckError')), findsOneWidget);
    });
  });
}

class _FakeDiagnostics implements ReminderDiagnostics {
  _FakeDiagnostics(this.current, {this.statusError = false});

  final ReminderStatus current;
  final bool statusError;
  int testSent = 0;

  @override
  Future<ReminderStatus> status() async {
    if (statusError) throw StateError('platform unavailable');
    return current;
  }

  @override
  Future<void> openExactAlarmSettings() async {}

  @override
  Future<bool> sendTestReminder({
    required String title,
    required String body,
  }) async {
    testSent++;
    return true;
  }
}
