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
}
