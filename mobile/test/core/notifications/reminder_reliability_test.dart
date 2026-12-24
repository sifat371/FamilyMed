import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_check_card.dart';
import 'package:familymed/core/notifications/reminder_plan.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('notification ids do not collide across a large routine set', () {
    final ids = <int>{};
    for (var i = 0; i < 5000; i++) {
      ids.add(notificationIdForDose('dose-$i'));
    }
    expect(ids.length, 5000);
  });

  group('NotificationTapEvents', () {
    test(
      'holds a cold-start tap until the first listener subscribes',
      () async {
        final events = NotificationTapEvents();
        addTearDown(events.dispose);
        events.notifyDoseTapped('dose-cold');

        final first = await events.doseIds.first;
        expect(first, 'dose-cold');
      },
    );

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

    test(
      'a pending tap is delivered once, not replayed to later listeners',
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
      },
    );
  });

  group('ReminderCheckCard', () {
    Widget host(ReminderDiagnostics? diagnostics) {
      return ProviderScope(
        overrides: [
          reminderDiagnosticsProvider.overrideWithValue(diagnostics),
          reminderStatusProvider.overrideWith(
            (ref) async =>
                diagnostics == null ? null : await diagnostics.status(),
          ),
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

    testWidgets('shows blocked notifications and inexact timing honestly', (
      tester,
    ) async {
      final fake = _FakeDiagnostics(
        const ReminderStatus(
          notificationsEnabled: false,
          exactAlarmsAllowed: false,
        ),
      );
      await tester.pumpWidget(host(fake));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reminderCheckCard')), findsOneWidget);
      expect(
        find.text(
          'Notifications: blocked. Reminders cannot appear until you allow them.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('not allowed'), findsOneWidget);
      expect(
        find.byKey(const Key('openExactAlarmSettingsButton')),
        findsOneWidget,
      );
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

    testWidgets('a failing platform status shows an error, not a crash', (
      tester,
    ) async {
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
  Future<void> turnOnNotifications() async {}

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
