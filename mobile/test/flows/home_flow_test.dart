import 'dart:async';

import 'package:familymed/app/app.dart';
import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_family.dart';

void main() {
  late TestApp app;
  setUp(() => app = TestApp());

  testWidgets('a due medicine is one tap, and can be undone', (tester) async {
    final amma = app.family.addMember('Amma');
    final dose = app.family.addDose(app.family.addMedicine(amma, 'Napa'), -5);
    await app.pump(tester);

    expect(app.path, '/today');
    await tester.tapKey('takeDue');
    expect(app.family.log, ['taken dose-1 0m ago']);
    expect(find.byKey(const Key('homeCalm')), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(app.family.statusOf(dose), 'pending');
    expect(find.byKey(const Key('takeDue')), findsOneWidget);
  });

  testWidgets('a server that never answers does not hold up the start', (
    tester,
  ) async {
    app = TestApp(family: _SilentFamily());
    addTearDown(app.container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app.container,
        child: const FamilyMedApp(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(app.path, '/today');
  });

  testWidgets('snooze waits 15 minutes and leaves the screen calm', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    app.family.addDose(app.family.addMedicine(amma, 'Napa'), -5);
    await app.pump(tester);
    await tester.tapKey('snoozeDue');

    final wait = app.family.doses.single.snoozedUntil!.difference(
      DateTime.now(),
    );
    expect(wait.inMinutes, inInclusiveRange(14, 15));
    expect(find.byKey(const Key('homeCalm')), findsOneWidget);
  });

  testWidgets('a late dose is asked about; yes means it was on time', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    app.family.addDose(app.family.addMedicine(amma, 'Napa'), -180);
    await app.pump(tester);

    expect(find.byKey(const Key('takeDue')), findsNothing);
    await tester.tapKey('lateYes');
    expect(app.family.log, ['taken dose-1 180m ago']);
  });

  testWidgets('no to a late dose explains what not to do', (tester) async {
    final amma = app.family.addMember('Amma');
    app.family.addDose(app.family.addMedicine(amma, 'Napa'), -180);
    await app.pump(tester);
    await tester.tapKey('lateNo');

    expect(app.family.log, ['skipped dose-1 0m ago']);
    expect(find.byKey(const Key('lateNote')), findsOneWidget);
    await tester.tapKey('lateNoteOk');
    expect(find.byKey(const Key('homeCalm')), findsOneWidget);
  });

  testWidgets('an answer that cannot be kept is not shown as done', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    app.family.addDose(app.family.addMedicine(amma, 'Napa'), -5);
    app.family.failures['dose'] = 1;
    await app.pump(tester);
    await tester.tapKey('takeDue');

    expect(find.byKey(const Key('takeDue')), findsOneWidget);
    expect(find.text('Saved'), findsNothing);
  });

  testWidgets('tapping a reminder brings that person first', (tester) async {
    final amma = app.family.addMember('Amma');
    final abba = app.family.addMember('Abba', relationship: 'father');
    app.family.addDose(app.family.addMedicine(amma, 'Napa'), -30);
    final his = app.family.addDose(app.family.addMedicine(abba, 'Seclo'), -5);
    await app.pump(tester);
    expect(find.byKey(const Key('due-dose-1')), findsOneWidget);

    app.go('/family/${abba.id}');
    await tester.pumpAndSettle();
    app.container.read(notificationTapEventsProvider).notifyDoseTapped(his.id);
    await tester.pumpAndSettle();

    expect(app.path, '/today?dose=${his.id}');
    expect(find.byKey(const Key('due-dose-2')), findsOneWidget);
    expect(find.byKey(const Key('due-dose-1')), findsNothing);
  });

  testWidgets('blocked reminders are said plainly on the home screen', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    app.family.addDose(app.family.addMedicine(amma, 'Napa'), 60);
    app.family.notificationsAllowed = false;
    await app.pump(tester);
    expect(find.byKey(const Key('homeBlocked')), findsOneWidget);
    expect(find.byKey(const Key('homeCalm')), findsNothing);
    await tester.tapKey('turnOnReminders');
    expect(find.byKey(const Key('homeBlocked')), findsNothing);
    expect(find.byKey(const Key('homeCalm')), findsOneWidget);
    expect(app.family.alarms, hasLength(1));
  });

  testWidgets('reminders that may ring late are said until allowed', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    app.family.addDose(app.family.addMedicine(amma, 'Napa'), 60);
    app.family.onTimeAllowed = false;
    await app.pump(tester);
    expect(find.byKey(const Key('homeCalm')), findsOneWidget);
    expect(find.byKey(const Key('remindersLate')), findsOneWidget);
    await tester.tapKey('allowOnTime');
    // Back from the phone's settings.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('remindersLate')), findsNothing);
  });

  testWidgets('a new home explains itself and warns of nothing', (
    tester,
  ) async {
    app.family.notificationsAllowed = false;
    await app.pump(tester);
    expect(find.byKey(const Key('addFirstMedicine')), findsOneWidget);
    expect(find.byKey(const Key('howItWorks')), findsOneWidget);
    expect(find.byKey(const Key('remindersBlocked')), findsNothing);
  });

  testWidgets('a due dose comes before blocked reminders', (tester) async {
    final amma = app.family.addMember('Amma');
    app.family.addDose(app.family.addMedicine(amma, 'Napa'), -5);
    app.family.notificationsAllowed = false;
    await app.pump(tester);
    expect(find.byKey(const Key('takeDue')), findsOneWidget);
    expect(find.byKey(const Key('remindersBlocked')), findsOneWidget);
    await tester.tapKey('turnOnReminders');
    expect(find.byKey(const Key('remindersBlocked')), findsNothing);
    expect(find.byKey(const Key('takeDue')), findsOneWidget);
  });

  testWidgets('without a connection answers still work', (tester) async {
    final amma = app.family.addMember('Amma');
    final dose = app.family.addDose(app.family.addMedicine(amma, 'Napa'), -5);
    await app.pump(tester);
    app.family.offline = true;
    await tester.tapKey('takeDue');
    expect(app.family.statusOf(dose), 'taken');
    expect(find.byKey(const Key('offlineNotice')), findsOneWidget);
  });

  testWidgets('language changes at one tap and sign out returns to the start', (
    tester,
  ) async {
    app.family.addMember('Amma');
    await app.pump(tester);
    await tester.tapKey('openAccount');
    expect(find.text('rafi@example.com'), findsOneWidget);
    await tester.tapKey('switchLanguage');
    expect(app.family.language, 'bn');
    expect(find.text('সাইন আউট'), findsOneWidget);

    await tester.tapKey('accountSignOut');
    expect(app.path, '/welcome');
  });

  testWidgets('a language change that fails says so', (tester) async {
    app.family.addMember('Amma');
    app.family.failures['updateAccount'] = 1;
    await app.pump(tester);
    await tester.tapKey('openAccount');
    await tester.tapKey('switchLanguage');
    expect(find.byKey(const Key('accountSheetError')), findsOneWidget);
    expect(app.family.language, 'en');
  });

  testWidgets('a screen reader meets each person as one button', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final name in ['Amma', 'Abba']) {
      final member = app.family.addMember(name);
      app.family.addDose(app.family.addMedicine(member, 'Napa'), 60);
    }
    await app.pump(tester);
    for (final name in ['Amma', 'Abba']) {
      final row = tester.getSemantics(find.text(name).first);
      expect(row.label, startsWith(name));
      expect(row.label, isNot(contains(name == 'Amma' ? 'Abba' : 'Amma')));
      expect(row, isSemantics(isButton: true, hasTapAction: true));
    }
    handle.dispose();
  });
}

class _SilentFamily extends FakeFamily {
  @override
  Future<List<FamilyMember>> listMembers() =>
      Completer<List<FamilyMember>>().future;
}
