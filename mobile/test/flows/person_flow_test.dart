import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_family.dart';

void main() {
  late TestApp app;
  setUp(() => app = TestApp());

  Future<void> open(WidgetTester tester) async {
    await app.pump(tester, at: '/family/member-1');
  }

  testWidgets('shows today, what is paused, and what still needs times', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    final napa = app.family.addMedicine(amma, 'Napa', strength: '500 mg');
    app.family
      ..addMedicine(amma, 'Seclo', status: 'paused')
      ..addMedicine(amma, 'Monas', status: 'draft')
      ..addMedicine(amma, 'Oldmed', status: 'ended')
      ..addDose(napa, -300, status: 'taken')
      ..addDose(napa, -5, localTime: '20:00');
    await open(tester);

    expect(find.text('Napa 500 mg'), findsOneWidget);
    expect(find.textContaining('Taken', findRichText: true), findsWidgets);
    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('Choose times'), findsOneWidget);
    expect(find.text('Oldmed'), findsNothing);
    await tester.tapKey('pastMedicines');
    expect(find.text('Oldmed'), findsOneWidget);
    expect(find.byKey(const Key('week')), findsOneWidget);
  });

  testWidgets('a wrong answer is corrected in the medicine sheet', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    final napa = app.family.addMedicine(amma, 'Napa');
    final dose = app.family.addDose(napa, -300, status: 'taken');
    await open(tester);
    await tester.tapKey('medicine-${napa.id}');
    await tester.tapKey('missed-${dose.id}');
    expect(app.family.statusOf(dose), 'skipped');
    expect(app.family.log.single, startsWith('corrected skipped'));

    await tester.tapKey('missed-${dose.id}');
    expect(app.family.log, hasLength(1), reason: 'already the answer');
  });

  testWidgets('taking a due dose from the sheet records now, not the plan', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    final napa = app.family.addMedicine(amma, 'Napa');
    final due = app.family.addDose(napa, -20);
    await open(tester);
    await tester.tapKey('medicine-${napa.id}');
    await tester.tapKey('taken-${due.id}');
    expect(app.family.log, ['taken dose-1 0m ago']);
  });

  testWidgets('answers work without a connection; the rest offers a retry', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    final napa = app.family.addMedicine(amma, 'Napa');
    final due = app.family.addDose(napa, -20);
    app.family.offline = true;
    await app.pump(tester, at: '/family/member-1?medicine=${napa.id}');
    await tester.tapKey('taken-${due.id}');
    expect(app.family.statusOf(due), 'taken');
    expect(find.byKey(const Key('medicineDone')), findsNothing);

    app.family.offline = false;
    await tester.tap(find.text('Retry').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('medicineDone')), findsOneWidget);
  });

  testWidgets('changing the times keeps the days, dates and instruction', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    final weekly = app.family.addMedicine(
      amma,
      'Alendronate',
      repeat: const ScheduleRepeat(kind: RepeatKind.weekdays, weekdays: {5}),
      instruction: '1 tab weekly',
      endDate: DateTime(2027, 3),
    );
    await open(tester);
    await tester.tapKey('medicine-${weekly.id}');
    expect(find.text('Done'), findsOneWidget);
    await tester.tapKey('time-20:00');
    expect(find.text('Save'), findsOneWidget);
    await tester.tapKey('medicineDone');

    expect(app.family.log, [
      'routine Alendronate 08:00x1tablet 20:00x1tablet after_food on 5',
    ]);
    final saved = app.family.schedules.single;
    expect(saved.rawInstruction, '1 tab weekly');
    expect(saved.endDate, DateTime(2027, 3));
  });

  testWidgets('a failed save keeps the sheet and the change', (tester) async {
    final amma = app.family.addMember('Amma');
    final napa = app.family.addMedicine(amma, 'Napa');
    await open(tester);
    await tester.tapKey('medicine-${napa.id}');
    await tester.tapKey('time-20:00');
    app.family.failures['updateSchedule'] = 1;
    await tester.tapKey('medicineDone');
    expect(find.byKey(const Key('medicineError')), findsOneWidget);
    expect(app.family.log, isEmpty);
    await tester.tapKey('medicineDone');
    expect(app.family.log, hasLength(1));
    expect(find.byKey(const Key('medicineDone')), findsNothing);
  });

  testWidgets('stopping is confirmed first; pausing can be taken back', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    final napa = app.family.addMedicine(amma, 'Napa');
    await open(tester);
    await tester.tapKey('medicine-${napa.id}');
    await tester.tapKey('pauseMedicine');
    await tester.tapKey('medicine-${napa.id}');
    await tester.tapKey('pauseMedicine');
    expect(app.family.log, ['paused Napa', 'active Napa']);

    await tester.tapKey('medicine-${napa.id}');
    await tester.tapKey('stopMedicine');
    expect(app.family.log, hasLength(2));
    await tester.tapKey('confirmStop');
    expect(app.family.log.last, 'ended Napa');
    expect(find.byKey(Key('medicine-${napa.id}')), findsNothing);
  });

  testWidgets('a medicine without times gets them here', (tester) async {
    final amma = app.family.addMember('Amma');
    final monas = app.family.addMedicine(amma, 'Monas', status: 'draft');
    await open(tester);
    await tester.tapKey('medicine-${monas.id}');
    await tester.tapKey('time-20:00');
    await tester.tapKey('medicineDone');
    expect(app.family.log.single, startsWith('routine Monas 20:00'));
  });

  testWidgets('reminders for one person can be turned off', (tester) async {
    app.family
      ..addMember('Amma')
      ..remindersOn.add('member-1');
    await app.pump(tester, at: '/family/member-1/edit');
    await tester.tapKey('personReminders');
    expect(app.family.remindersOn, isEmpty);

    app.family.failures['updatePreference'] = 1;
    await tester.tapKey('personReminders');
    final after = tester.widget<SwitchListTile>(
      find.byKey(const Key('personReminders')),
    );
    expect(after.value, isFalse, reason: 'it was not saved');
  });
}
