import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_family.dart';

void main() {
  late TestApp app;
  setUp(() => app = TestApp());

  testWidgets('the page lists what is taken, how, and what was marked', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    final napa = app.family.addMedicine(
      amma,
      'Napa',
      strength: '500 mg',
      times: ['08:00', '20:00'],
    );
    app.family.addDose(napa, -3000, status: 'taken');
    app.family.addDose(napa, -2000, status: 'skipped');
    app.family.addDose(napa, -1500, status: 'missed');
    app.family.addDose(napa, -90);
    // Its time has only just come, and one is still ahead: neither counts.
    app.family.addDose(napa, -5);
    app.family.addDose(napa, 300, status: 'upcoming');
    app.family.addMedicine(
      amma,
      'Methotrexate',
      repeat: const ScheduleRepeat(kind: RepeatKind.weekdays, weekdays: {5}),
    );
    app.family.addMedicine(amma, 'Seclo', status: 'paused');
    app.family.addMedicine(
      amma,
      'Azith',
      status: 'ended',
      endDate: DateTime(2026, 12, 5),
    );
    await app.pump(tester, at: '/family/member-1');
    await tester.scrollUntilVisible(
      find.byKey(const Key('openDoctorPage')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tapKey('openDoctorPage');
    expect(app.path, '/family/member-1/doctor');

    await tester.tapKey('sendDoctorPage');
    final sent = app.phone.sent.single;
    expect(sent, startsWith('Amma: medicines, '));
    expect(sent, contains('Napa 500 mg'));
    expect(sent, contains('Every day · 8 AM, 8 PM'));
    expect(
      sent,
      contains('1 of 4 marked as taken, 1 marked as not taken, 2 not marked'),
    );
    // A weekly medicine must never look like a daily one.
    expect(sent, matches(RegExp(r'Methotrexate.*\n8 AM.*Fri')));
    expect(sent, matches(RegExp(r'Seclo.*\nPaused')));
    expect(sent.indexOf('Azith'), greaterThan(sent.indexOf('Past medicines')));
    expect(sent, contains('does not mean that a dose was not taken'));
  });

  testWidgets('a medicine without times says so', (tester) async {
    final amma = app.family.addMember('Amma');
    app.family.addMedicine(amma, 'Napa', status: 'draft', times: const []);
    await app.pump(tester, at: '/family/member-1/doctor');
    expect(find.text('No times chosen'), findsOneWidget);
  });

  testWidgets('one failed part shows no list at all, and a retry', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    app.family
      ..addMedicine(amma, 'Napa')
      ..addMedicine(amma, 'Seclo')
      ..failures['getCurrentSchedule'] = 1;
    await app.pump(tester, at: '/family/member-1/doctor');
    expect(find.textContaining('Napa'), findsNothing);
    expect(find.textContaining('Seclo'), findsNothing);
    expect(find.byKey(const Key('sendDoctorPage')), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Napa'), findsOneWidget);
    expect(find.textContaining('Seclo'), findsOneWidget);
  });

  testWidgets('nothing is offered to send when nothing is written down', (
    tester,
  ) async {
    app.family.addMember('Amma');
    await app.pump(tester, at: '/family/member-1/doctor');
    expect(find.byKey(const Key('doctorNothing')), findsOneWidget);
    expect(find.byKey(const Key('sendDoctorPage')), findsNothing);
  });
}
