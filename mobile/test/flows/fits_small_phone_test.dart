import 'package:familymed/features/prescriptions/data/prescription_image_picker.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/prescriptions/support/prescription_fakes.dart';
import '../support/fake_family.dart';

const _long = 'Amlodipine + Atorvastatin + Olmesartan Extended Release';

/// Every screen on a small phone with large text, in both languages. An
/// overflow throws, so reaching the end is the check.
void main() {
  for (final language in ['en', 'bn']) {
    TestApp build({bool signedIn = true, bool withPeople = true}) {
      final family = FakeFamily(language: language);
      if (withPeople) {
        final amma = family.addMember('Mst. Rahima Khatun Chowdhury');
        final abba = family.addMember('আব্দুর রহমান', relationship: 'father');
        final first = family.addMedicine(amma, _long, strength: '5 + 10 mg');
        final second = family.addMedicine(
          amma,
          'নাপা এক্সটেন্ড',
          strength: '৬৬৫ মি.গ্রা.',
          instruction: '1+1+1 after food for 30 days',
        );
        family
          ..addMedicine(amma, _long, status: 'paused')
          ..addMedicine(amma, _long, status: 'draft')
          ..addMedicine(amma, _long, status: 'ended')
          ..addDose(first, -400, status: 'taken')
          ..addDose(first, -5, localTime: '20:30')
          ..addDose(second, -5, localTime: '20:30')
          ..addDose(second, 400, localTime: '23:30')
          ..addDose(family.addMedicine(abba, _long), -200);
      }
      return TestApp(
        family: family,
        signedIn: signedIn,
        picker: FakeImagePicker(capturePath: photoPath),
        prescriptions: FakePrescriptionRepository(
          cloud: true,
          extractions: [
            extraction(readName: _long),
            extraction(
              id: 'e2',
              position: 1,
              confidence: 'uncertain',
              readName: _long,
              candidates: const [
                ExtractionCandidate(id: 'c', name: _long, rank: 0, score: 0.7),
              ],
            ),
            extraction(id: 'e3', position: 2, readName: _long),
            extraction(
              id: 'e4',
              position: 3,
              readName: 'Alendronate',
              rawInstruction: 'one tablet once weekly on an empty stomach',
            ),
            extraction(
              id: 'e5',
              position: 4,
              readName: 'Seclo',
              rawInstruction: null,
            ),
          ],
        ),
      );
    }

    Future<void> small(WidgetTester tester, TestApp app, {String? at}) =>
        app.pump(tester, at: at, size: const Size(360, 640), textScale: 1.5);

    Future<void> scrollThrough(WidgetTester tester, [String? page]) async {
      final error = tester.takeException();
      expect(
        error,
        isNull,
        reason: '$page ${error is FlutterError ? error.toStringDeep() : ''}',
      );
      for (var i = 0; i < 8; i++) {
        if (find.byType(Scrollable).evaluate().isEmpty) return;
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull, reason: page);
    }

    testWidgets('[$language] pages fit', (tester) async {
      final app = build();
      await small(tester, app);
      await scrollThrough(tester);
      for (final page in [
        '/family/member-1',
        '/family/member-1/edit',
        '/family/member-1/history',
        '/family/member-1/prescriptions',
        '/prescriptions/rx-1',
        '/doses/dose-1/correct?status=taken',
        '/add',
        '/prescriptions/rx-1/review',
        '/account',
        '/reminder-help',
      ]) {
        app.go(page);
        await tester.pumpAndSettle();
        await scrollThrough(tester, page);
      }
    });

    testWidgets('[$language] ways in fit', (tester) async {
      final app = build(signedIn: false);
      await small(tester, app);
      for (final page in ['/welcome', '/login', '/register']) {
        app.go(page);
        await tester.pumpAndSettle();
        await scrollThrough(tester, page);
      }
    });

    testWidgets('[$language] sheets fit', (tester) async {
      final app = build();
      await small(tester, app);
      await tester.tapKey('openAccount');
      await scrollThrough(tester);
      app.go('/family/member-1?medicine=med-2');
      await tester.pumpAndSettle();
      await tester.tapKey('planDetails');
      await scrollThrough(tester);
    });

    testWidgets('[$language] each home moment fits', (tester) async {
      final app = build();
      await small(tester, app);
      await tester.tapKey('takeDue');
      await tester.tapKey('lateNo');
      await tester.tapKey('lateNoteOk');
      expect(find.byKey(const Key('homeCalm')), findsOneWidget);
      await scrollThrough(tester);
    });

    testWidgets('[$language] the first medicine and a failed photo fit', (
      tester,
    ) async {
      final app = build(withPeople: false);
      app.picker.captureError = const PrescriptionPickException(
        PickFailure.cameraPermission,
      );
      app.prescriptions.extractions = [];
      await small(tester, app, at: '/today');
      await tester.tapKey('addFirstMedicine');
      await tester.tapKey('for-other');
      await tester.enterText(find.byKey(const Key('newPersonName')), 'Khala');
      await tester.tapKey('takePhoto');
      await scrollThrough(tester);
      app.picker.captureError = null;
      await tester.tapKey('takePhoto');
      await scrollThrough(tester);
      await tester.tapKey('cloudConsentCancel');
      expect(find.byKey(const Key('readProblem')), findsOneWidget);
      await tester.tapKey('typeName');
      await tester.enterText(find.byKey(const Key('medicineNameField')), _long);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await tester.tapKey('useTypedName');
      await scrollThrough(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
