import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/features/family/domain/family_circle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_family.dart';

const _rafi = CirclePerson(userId: 'user-1', name: 'Rafi Ahmed', role: 'owner');
const _amma = CirclePerson(
  userId: 'user-2',
  name: 'Amma',
  role: 'self',
  memberId: 'member-1',
);
const _mitu = CirclePerson(userId: 'user-3', name: 'Mitu', role: 'viewer');

FamilyCircle _circle(List<CirclePerson> people, {String myRole = 'owner'}) =>
    FamilyCircle(id: 'family-1', name: 'Home', myRole: myRole, people: people);

void main() {
  late TestApp app;
  setUp(() => app = TestApp());

  testWidgets('the tabs lead to medicines and family, back leads home', (
    tester,
  ) async {
    app.family.addMedicine(app.family.addMember('Amma'), 'Napa');
    await app.pump(tester);
    await tester.tapKey('tabMedicines');
    expect(app.path, '/medicines');
    await tester.tapKey('medicine-med-1');
    expect(find.byKey(const Key('medicineSheetTitle')), findsOneWidget);
    await tester.tapKey('medicineDone');
    await tester.tapKey('tabFamily');
    expect(app.path, '/family');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(app.path, '/today');
  });

  testWidgets('a code for her own phone is made and sent', (tester) async {
    app.family.addMember('Amma');
    await app.pump(tester, at: '/family');
    await tester.tapKey('invite');
    await tester.tapKey('invite-member-1');
    await tester.tapKey('makeCode');
    expect(app.sharing.log, ['invite self member-1']);
    expect(find.text('K7QM-4TXH'), findsOneWidget);
    await tester.tapKey('sendCode');
    expect(app.phone.sent.single, contains('K7QM-4TXH'));
  });

  testWidgets('a person with their own phone is not offered again', (
    tester,
  ) async {
    app.family.addMember('Amma', ownPhone: 'user-2');
    await app.pump(tester, at: '/families/family-1/invite');
    expect(find.byKey(const Key('invite-member-1')), findsNothing);
    expect(find.byKey(const Key('invite-viewer')), findsOneWidget);
  });

  testWidgets('nothing is joined before the terms are read and agreed to', (
    tester,
  ) async {
    app.sharing.invitation = const InvitationPreview(
      familyName: 'Home',
      invitedBy: 'Rafi',
      role: 'self',
      people: ['Amma'],
      seenBy: ['Rafi', 'Mitu'],
    );
    await app.pump(tester, at: '/today');
    await tester.tapKey('haveCode');
    await tester.enterText(find.byKey(const Key('joinCode')), 'k7qm4txh');
    await tester.pump();
    await tester.tapKey('lookAtInvitation');
    expect(find.textContaining('Rafi, Mitu can see'), findsOneWidget);
    expect(find.textContaining('Rafi is told after 1 hour'), findsOneWidget);
    expect(app.sharing.log, isEmpty);

    await tester.tapKey('agreeToJoin');
    expect(app.sharing.log, ['accept k7qm4txh']);
    expect(app.path, '/today');
  });

  testWidgets('a wrong code says so and joins nothing', (tester) async {
    await app.pump(tester, at: '/join');
    await tester.enterText(find.byKey(const Key('joinCode')), 'WRONG');
    await tester.pump();
    await tester.tapKey('lookAtInvitation');
    expect(find.byKey(const Key('joinError')), findsOneWidget);
    expect(find.byKey(const Key('agreeToJoin')), findsNothing);
  });

  testWidgets('the alert goes to one chosen person after a chosen time', (
    tester,
  ) async {
    app.sharing.families = [
      _circle([_rafi, _amma, _mitu]),
    ];
    app.family.addMember(
      'Amma',
      ownPhone: 'user-2',
      alertUserId: 'user-1',
      alertAfterMinutes: 60,
    );
    await app.pump(tester, at: '/family');
    expect(find.textContaining('tell Rafi Ahmed after 1 hour'), findsOneWidget);
    expect(app.watching, isTrue);

    await tester.tapKey('alert-member-1');
    // She cannot be the one who is told about herself.
    expect(find.byKey(const Key('tell-user-2')), findsNothing);
    await tester.tapKey('tell-user-3');
    await tester.tapKey('wait-120');
    await tester.tapKey('saveAlert');
    expect(app.sharing.log, ['alert member-1 user-3 120']);

    await tester.tapKey('alert-member-1');
    await tester.tapKey('tell-nobody');
    await tester.tapKey('saveAlert');
    expect(app.sharing.log.last, 'alert member-1 null null');
  });

  testWidgets('sharing ends only after a second yes', (tester) async {
    app.sharing.families = [
      _circle([_rafi, _mitu]),
    ];
    await app.pump(tester, at: '/family');
    await tester.tapKey('account-user-3');
    await tester.tapKey('removePerson');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(app.sharing.log, isEmpty);
    await tester.tapKey('account-user-3');
    await tester.tapKey('removePerson');
    await tester.tapKey('confirmFamilyChange');
    expect(app.sharing.log, ['remove user-3']);
  });

  testWidgets(
    'an empty family of one\'s own is not shown beside a joined one',
    (tester) async {
      app.family.addMember('Amma', ownPhone: 'user-1');
      app.sharing.families = [
        const FamilyCircle(
          id: 'own',
          name: 'Own',
          myRole: 'owner',
          people: [_rafi],
        ),
        _circle([_mitu, _rafi], myRole: 'self'),
      ];
      await app.pump(tester, at: '/family');
      expect(find.byKey(const Key('invite')), findsNothing);
      expect(find.byKey(const Key('leaveFamily')), findsOneWidget);
    },
  );

  testWidgets('anyone who joined can leave, and a failure is said', (
    tester,
  ) async {
    app.sharing
      ..families = [
        _circle([_amma, _rafi], myRole: 'caregiver'),
      ]
      ..error = const ApiError(code: 'NETWORK_ERROR', message: 'Offline');
    await app.pump(tester, at: '/family');
    expect(find.byKey(const Key('invite')), findsNothing);
    await tester.tapKey('leaveFamily');
    await tester.tapKey('confirmFamilyChange');
    expect(find.text('That did not work. Try again.'), findsOneWidget);
  });

  group('who only looks', () {
    setUp(() => app.family.myRole = 'viewer');

    testWidgets('is asked nothing and offered no change', (tester) async {
      final amma = app.family.addMember('Amma');
      final napa = app.family.addMedicine(amma, 'Napa');
      app.family.addDose(napa, -180);
      await app.pump(tester);
      expect(find.byKey(const Key('homeUnmarked')), findsOneWidget);
      expect(find.byKey(const Key('lateYes')), findsNothing);
      expect(find.byKey(const Key('homeAddMedicine')), findsNothing);

      app.go('/family/member-1');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('editPerson')), findsNothing);
      expect(find.byKey(const Key('personAddMedicine')), findsNothing);
      await tester.tapKey('medicine-med-1');
      expect(find.byKey(const Key('stopMedicine')), findsNothing);
      await tester.tap(find.byKey(const Key('taken-dose-1')));
      await tester.pumpAndSettle();
      expect(app.family.log, isEmpty);
    });
  });

  testWidgets('a person with their own phone is asked there first', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma', ownPhone: 'user-2');
    app.family.addDose(app.family.addMedicine(amma, 'Napa'), -5);
    await app.pump(tester);
    expect(find.byKey(const Key('takeDue')), findsNothing);
    expect(find.byKey(const Key('homeCalm')), findsOneWidget);
    expect(find.text('Everyone is looked after'), findsNothing);
  });

  testWidgets('Home never says all is done while her medicine is unmarked', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma', ownPhone: 'user-2');
    app.family.addDose(app.family.addMedicine(amma, 'Napa'), -25);
    await app.pump(tester);
    expect(find.byKey(const Key('homeUnmarked')), findsOneWidget);
    expect(find.text('Amma: Not marked yet'), findsOneWidget);
    expect(find.textContaining('may have been taken'), findsOneWidget);
    expect(find.byKey(const Key('homeCalm')), findsNothing);
  });

  testWidgets('after an hour the carer can write down what she said', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma', ownPhone: 'user-2');
    app.family.addDose(app.family.addMedicine(amma, 'Napa'), -90);
    await app.pump(tester);
    expect(find.textContaining('Not marked on Amma’s phone'), findsOneWidget);
    await tester.tapKey('lateYes');
    expect(app.family.log, ['taken dose-1 90m ago']);
  });

  testWidgets('the strip says who gave the medicine and when', (tester) async {
    final amma = app.family.addMember('Amma');
    app.family.addDose(
      app.family.addMedicine(amma, 'Napa'),
      -120,
      status: 'taken',
      answeredBy: 'Mitu',
    );
    await app.pump(tester);
    expect(find.textContaining('Mitu, '), findsOneWidget);
  });
}
