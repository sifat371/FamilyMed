import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_family.dart';

void main() {
  late TestApp app;
  setUp(() {
    app = TestApp();
    app.family.myRole = 'self';
  });

  testWidgets('her own phone shows one large answer and no tabs', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma', ownPhone: 'user-1');
    app.family
      ..addDose(app.family.addMedicine(amma, 'Napa'), -5)
      ..addDose(app.family.addMedicine(amma, 'Seclo'), -5);
    await app.pump(tester);
    expect(find.byKey(const Key('simpleHome')), findsOneWidget);
    expect(find.byKey(const Key('tabFamily')), findsNothing);
    expect(tester.getSize(find.byKey(const Key('takeDue'))).height, 76);

    // It speaks to her, not about her.
    expect(find.textContaining('Your '), findsOneWidget);
    await tester.tapKey('readAloud');
    expect(app.phone.spoken.single, allOf(contains('Napa'), contains('Seclo')));

    await tester.tapKey('takeDue');
    expect(app.family.log, ['taken dose-1+dose-2 0m ago']);
    expect(find.text('All done for now'), findsOneWidget);
  });

  testWidgets('"not now" rings again later or writes down a no', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma', ownPhone: 'user-1');
    app.family.addDose(app.family.addMedicine(amma, 'Napa'), -5);
    await app.pump(tester);
    await tester.tapKey('notNow');
    await tester.tapKey('snoozeDue');
    expect(app.family.log.single, startsWith('snoozed dose-1'));

    app.family.addDose(app.family.medicines.single, -4);
    app.go('/family');
    await tester.pumpAndSettle();
    app.go('/today');
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    await tester.tapKey('notNow');
    await tester.tapKey('willNotTake');
    expect(app.family.log.last, startsWith('skipped dose-2'));
  });

  testWidgets('it promises to ring only when the phone may ring', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma', ownPhone: 'user-1');
    app.family
      ..addDose(app.family.addMedicine(amma, 'Napa'), 90)
      ..notificationsAllowed = false;
    await app.pump(tester);
    const promise = 'This phone will ring when it is time.';
    expect(find.textContaining(promise), findsNothing);
    await tester.tapKey('turnOnReminders');
    expect(find.textContaining(promise), findsOneWidget);
  });

  testWidgets('the full screen is one choice away, and stays', (tester) async {
    app.family.addMember('Amma', ownPhone: 'user-1');
    await app.pump(tester);
    await tester.tapKey('openAccount');
    await tester.tapKey('switchScreen');
    expect(find.byKey(const Key('simpleHome')), findsNothing);
    expect(find.byKey(const Key('tabFamily')), findsOneWidget);
    expect(app.screenChoice.simple, isFalse);
  });
}
