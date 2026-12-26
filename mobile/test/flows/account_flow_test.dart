import 'package:familymed/core/auth/auth_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_family.dart';

void main() {
  late TestApp app;
  setUp(() => app = TestApp(family: FakeFamily()..addMember('Amma')));

  String? userName() => app.container.read(authControllerProvider).user?.name;

  testWidgets('the name is saved, and kept on the page when that fails', (
    tester,
  ) async {
    app.family.failures['updateAccount'] = 1;
    await app.pump(tester);
    await tester.tapKey('openAccount');
    await tester.tapKey('openAccountPage');
    await tester.enterText(find.byKey(const Key('accountName')), 'Rafi A.');
    await tester.tap(find.text('Save account'));
    await tester.pumpAndSettle();
    expect(userName(), 'Rafi Ahmed');
    expect(find.text('Rafi A.'), findsOneWidget);

    await tester.tap(find.text('Save account'));
    await tester.pumpAndSettle();
    expect(userName(), 'Rafi A.');
    expect(app.family.language, 'en', reason: 'only the name was changed');
  });

  testWidgets('deleting the account needs the password and can be cancelled', (
    tester,
  ) async {
    await app.pump(tester, at: '/account');
    await tester.scrollUntilVisible(
      find.byKey(const Key('deleteAccountButton')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tapKey('deleteAccountButton');
    final confirm = find.widgetWithText(FilledButton, 'Delete permanently');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('deleteAccountPassword')),
      'password123',
    );
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(userName(), isNotNull);
  });

  testWidgets('after sign out no page opens without signing in', (
    tester,
  ) async {
    await app.pump(tester);
    await tester.tapKey('openAccount');
    await tester.tapKey('accountSignOut');
    for (final page in [
      '/today',
      '/add',
      '/add/check',
      '/account',
      '/reminder-help',
      '/family/member-1',
      '/family/member-1/history',
      '/prescriptions/rx-1',
    ]) {
      app.go(page);
      await tester.pumpAndSettle();
      expect(app.path, '/welcome', reason: page);
    }
  });

  testWidgets('back leads from a person to home, and from a first photo too', (
    tester,
  ) async {
    await app.pump(tester);
    await tester.tapKey('person-member-1');
    expect(app.path, '/family/member-1');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(app.path, '/today');

    app.go('/add');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(app.path, '/today');
  });

  testWidgets('Bangla chosen before signing up stays after it', (tester) async {
    app = TestApp(signedIn: false);
    await app.pump(tester);
    expect(find.text('Get started'), findsOneWidget);
    await tester.tapKey('welcomeLanguage');
    expect(find.text('Get started'), findsNothing);
    expect(find.text('Use English'), findsOneWidget);

    await tester.tapKey('welcomeStart');
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Rafi');
    await tester.enterText(fields.at(1), 'rafi@example.com');
    await tester.enterText(fields.at(2), 'password123');
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(app.family.language, 'bn');
    expect(app.path, '/today');
    expect(find.text('Add the first medicine'), findsNothing);
  });

  testWidgets('counts are written in Bangla digits', (tester) async {
    app.family.language = 'bn';
    final amma = app.family.members.first;
    for (final name in ['Napa', 'Seclo', 'Losartan']) {
      app.family.addDose(app.family.addMedicine(amma, name), 60);
    }
    await app.pump(tester);
    expect(find.textContaining('৩টি ওষুধ', findRichText: true), findsWidgets);
    expect(find.textContaining('3টি', findRichText: true), findsNothing);
  });
}
