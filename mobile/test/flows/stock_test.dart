import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_family.dart';

void main() {
  late TestApp app;
  setUp(() => app = TestApp());

  final low = MedicineStock(
    unit: 'tablet',
    left: 4,
    runsOutOn: DateTime(2027, 1, 2),
    buySoon: true,
  );

  Future<void> type(WidgetTester tester, String number) async {
    await tester.enterText(find.byKey(const Key('stockNumber')), number);
    await tester.tapKey('stockSave');
  }

  testWidgets('counting, buying more and stopping, on one sheet', (
    tester,
  ) async {
    final napa = app.family.addMedicine(app.family.addMember('Amma'), 'Napa');
    await app.pump(tester, at: '/family/member-1?medicine=${napa.id}');
    expect(find.byKey(const Key('boughtMore')), findsNothing);

    await tester.tapKey('countStock');
    await type(tester, '-3');
    expect(app.family.log, isEmpty);
    await type(tester, '১২,৫');
    expect(find.text('About 12½ tablets left'), findsOneWidget);

    await tester.tapKey('boughtMore');
    expect(find.byKey(const Key('stopCounting')), findsNothing);
    await type(tester, '30');
    expect(find.text('About 42½ tablets left'), findsOneWidget);

    await tester.tapKey('countStock');
    await tester.tapKey('stopCounting');
    expect(find.byKey(const Key('stockText')), findsNothing);
    expect(app.family.log, [
      'counted 12.5 tablet',
      'counted 42.5 tablet',
      'stopped counting',
    ]);
  });

  testWidgets('a failed count says so and changes nothing', (tester) async {
    final napa = app.family.addMedicine(
      app.family.addMember('Amma'),
      'Napa',
      stock: low,
    );
    await app.pump(tester, at: '/family/member-1?medicine=${napa.id}');
    app.family.failures['countStock'] = 1;
    await tester.tapKey('countStock');
    await type(tester, '30');
    expect(find.byKey(const Key('stockError')), findsOneWidget);
    expect(find.text('About 4 tablets left'), findsOneWidget);
  });

  testWidgets('counting keeps a change of the times that is not saved yet', (
    tester,
  ) async {
    final napa = app.family.addMedicine(app.family.addMember('Amma'), 'Napa');
    await app.pump(tester, at: '/family/member-1?medicine=${napa.id}');
    await tester.tapKey('time-20:00');
    await tester.tapKey('countStock');
    await type(tester, '30');
    await tester.tapKey('medicineDone');
    expect(app.family.log, [
      'counted 30.0 tablet',
      'routine Napa 08:00x1tablet 20:00x1tablet after_food daily',
    ]);
  });

  testWidgets('Home and the lists say what to buy, and nothing before', (
    tester,
  ) async {
    final amma = app.family.addMember('Amma');
    final napa = app.family.addMedicine(amma, 'Napa', stock: low);
    app.family
      ..addMedicine(
        amma,
        'Seclo',
        stock: const MedicineStock(unit: 'capsule', left: 60),
      )
      ..addDose(napa, 300, status: 'upcoming');
    await app.pump(tester);
    expect(find.text('Amma: Napa'), findsOneWidget);
    expect(find.textContaining('Seclo'), findsNothing);

    app.go('/medicines');
    await tester.pumpAndSettle();
    expect(find.text('Buy soon: About 4 tablets left'), findsOneWidget);
    expect(find.textContaining('capsules'), findsNothing);

    app.go('/today');
    await tester.pumpAndSettle();
    await tester.tapKey('low-${napa.id}');
    expect(find.text('Buy soon: Runs out on Sat, Jan 2'), findsOneWidget);
  });

  testWidgets('a count that no longer fits asks for a new one', (tester) async {
    final napa = app.family.addMedicine(
      app.family.addMember('Amma'),
      'Napa',
      stock: const MedicineStock(unit: 'tablet', left: null),
    );
    await app.pump(tester, at: '/family/member-1?medicine=${napa.id}');
    expect(find.textContaining('Please count again'), findsOneWidget);
    expect(find.byKey(const Key('boughtMore')), findsNothing);
  });

  testWidgets('somebody who may only look sees it and cannot change it', (
    tester,
  ) async {
    app.family.myRole = 'viewer';
    final napa = app.family.addMedicine(
      app.family.addMember('Amma'),
      'Napa',
      stock: low,
    );
    await app.pump(tester, at: '/family/member-1?medicine=${napa.id}');
    expect(find.text('About 4 tablets left'), findsOneWidget);
    expect(find.byKey(const Key('countStock')), findsNothing);
  });
}
