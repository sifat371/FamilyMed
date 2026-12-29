import 'dart:async';

import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/features/medications/data/medicine_search_repository.dart';
import 'package:familymed/features/prescriptions/data/prescription_image_picker.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/setup/data/setup_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/prescriptions/support/prescription_fakes.dart';
import '../support/fake_family.dart';

const _offline = ApiError(code: 'NETWORK_ERROR', message: 'Offline');

TestApp _app(
  List<PrescriptionExtraction> lines, {
  bool cloud = false,
  FakeFamily? family,
  FakeImagePicker? picker,
}) {
  late final TestApp app;
  final prescriptions = _LinkedPrescriptions(
    lines,
    cloud: cloud,
    onConfirm: (id, name, strength, form, start, end) =>
        app.family.createMedication(
          app.family.members.first.id,
          displayName: name,
          strength: strength,
          dosageForm: form,
          startDate: start,
          endDate: end,
          creationId: id,
        ),
  );
  return app = TestApp(
    family: family,
    prescriptions: prescriptions,
    picker: picker ?? FakeImagePicker(capturePath: photoPath),
  );
}

/// Confirmed lines become medicines of the same pretend family.
class _LinkedPrescriptions extends FakePrescriptionRepository {
  _LinkedPrescriptions(
    List<PrescriptionExtraction> lines, {
    required super.cloud,
    required this.onConfirm,
  }) : super(extractions: lines);

  final Future<void> Function(
    String medicationId,
    String name,
    String? strength,
    String? form,
    DateTime start,
    DateTime? end,
  )
  onConfirm;

  @override
  Future<ConfirmedExtraction> confirm(
    String extractionId, {
    required String creationId,
    required String displayName,
    String? strength,
    String? dosageForm,
    required DateTime startDate,
    DateTime? endDate,
  }) async {
    final result = await super.confirm(
      extractionId,
      creationId: creationId,
      displayName: displayName,
      startDate: startDate,
    );
    await onConfirm(
      result.medicationId,
      displayName,
      strength,
      dosageForm,
      startDate,
      endDate,
    );
    return result;
  }
}

Finder _start() => find.byKey(const Key('startReminders'));

bool _canStart(WidgetTester tester) =>
    tester.widget<FilledButton>(_start()).onPressed != null;

void main() {
  testWidgets('from the first photo to running reminders in four taps', (
    tester,
  ) async {
    final app = _app([
      extraction(),
      extraction(
        id: 'ext-2',
        position: 1,
        readName: 'Seclo',
        readStrength: '20 mg',
        rawInstruction: '1+0+1 AC',
        mealRelation: 'before_food',
      ),
    ]);
    await app.pump(tester);

    expect(app.path, '/today', reason: 'a new user starts at home');
    await tester.tapKey('addFirstMedicine');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    expect(find.text('Is this right?'), findsOneWidget);
    expect(find.text('Metformin 500 mg'), findsOneWidget);
    expect(app.family.medicines, isEmpty, reason: 'nothing before Start');

    await tester.tapKey('startReminders');
    expect(app.path, '/today');
    expect(app.family.log, [
      'person Amma mother Asia/Dhaka',
      'medicine Metformin',
      'routine Metformin 08:00x1dose 20:00x1dose after_food daily',
      'medicine Seclo',
      'routine Seclo 08:00x1dose 20:00x1dose before_food daily',
      'reminders on',
    ]);
    expect(app.family.permissionRequests, 1);
    expect(app.photos.deleted, [photoPath]);
  });

  testWidgets('without a person the photo waits, and says why', (tester) async {
    final app = _app([extraction()]);
    await app.pump(tester, at: '/add');
    await tester.tapKey('takePhoto');
    expect(app.picker.captureCalls, 0);
    expect(app.path, '/add');

    await tester.tapKey('for-other');
    await tester.tapKey('takePhoto');
    expect(app.picker.captureCalls, 0, reason: 'someone else needs a name');
    await tester.enterText(find.byKey(const Key('newPersonName')), 'Khala');
    await tester.tapKey('takePhoto');
    expect(app.family.members.single.name, 'Khala');
  });

  testWidgets('an unclear name must be chosen, never assumed', (tester) async {
    final app = _app([
      extraction(
        confidence: 'uncertain',
        readName: 'Naqa',
        readStrength: '500 mg',
        candidates: const [
          ExtractionCandidate(
            id: 'c1',
            name: 'Napa',
            strength: '500 mg',
            rank: 0,
            score: 0.8,
          ),
          ExtractionCandidate(
            id: 'c2',
            name: 'Napa',
            strength: '1000 mg',
            rank: 1,
            score: 0.8,
          ),
        ],
      ),
    ]);
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');

    expect(find.byKey(const Key('question-name')), findsOneWidget);
    expect(_canStart(tester), isFalse);
    expect(
      find.byKey(const Key('name-Napa 1000 mg')),
      findsNothing,
      reason: 'the paper says 500 mg',
    );
    await tester.tapKey('name-Napa 500 mg');
    expect(_canStart(tester), isTrue);
    await tester.tapKey('startReminders');
    expect(app.prescriptions.selectedCandidates, ['c1']);
    expect(app.family.medicines.single.displayName, 'Napa');
  });

  testWidgets('an unreadable line shows the paper text and no made-up name', (
    tester,
  ) async {
    final app = _app([
      extraction(confidence: 'unreadable', readName: null, rawText: 'T~b x#'),
    ]);
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    expect(find.textContaining('T~b x#'), findsOneWidget);
    await tester.tapKey(
      'leaveOut-${app.container.read(setupProvider).lines.single.creationId}',
    );
    expect(_canStart(tester), isFalse, reason: 'nothing is left to start');
  });

  testWidgets('a weekly medicine is never quietly daily', (tester) async {
    final app = _app([
      extraction(readName: 'Alendronate', rawInstruction: '1 tab weekly'),
    ]);
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    expect(find.byKey(const Key('question-days')), findsOneWidget);
    expect(_canStart(tester), isFalse);

    final id = app.container.read(setupProvider).lines.single.creationId;
    await tester.tapKey('chooseDays-$id');
    await tester.tapKey('time-08:00');
    await tester.tapKey('repeatKind');
    await tester.tap(find.text('Every day').last);
    await tester.pumpAndSettle();
    await tester.tapKey('planDone');
    expect(find.byKey(const Key('cancelDaily')), findsOneWidget);
    await tester.tapKey('cancelDaily');
    expect(_canStart(tester), isFalse);
  });

  testWidgets('a medicine that is already there is asked about', (
    tester,
  ) async {
    final family = FakeFamily();
    final amma = family.addMember('Amma');
    family.addMedicine(amma, 'Metformin', strength: '500 mg');
    final app = _app([extraction()], family: family);
    await app.pump(tester, at: '/add?person=${amma.id}');
    await tester.tapKey('takePhoto');

    expect(find.byKey(const Key('question-duplicate')), findsOneWidget);
    expect(_canStart(tester), isFalse);
    final id = app.container.read(setupProvider).lines.single.creationId;
    await tester.tapKey('different-$id');
    expect(_canStart(tester), isTrue);
  });

  testWidgets('a typed medicine asks its times and guesses nothing', (
    tester,
  ) async {
    final family = FakeFamily()
      ..suggestions = const [
        MedicineSuggestion(
          id: 's1',
          brandName: 'Napa',
          strength: '500 mg',
          dosageForm: 'Tablet',
        ),
      ];
    final app = _app(const [], family: family);
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-father');
    await tester.tapKey('typeName');
    await tester.enterText(find.byKey(const Key('medicineNameField')), 'Nap');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tapKey('medicineSuggestion-s1');

    // The times sheet opens by itself; leaving it empty is not accepted.
    await tester.tapKey('planDone');
    expect(find.byKey(const Key('planError')), findsOneWidget);
    await tester.tapKey('time-20:00');
    await tester.tapKey('planDone');
    await tester.tapKey('startReminders');
    expect(app.family.log, [
      'person Abba father Asia/Dhaka',
      'medicine Napa',
      'routine Napa 20:00x1tablet unspecified daily',
      'reminders on',
    ]);
  });

  testWidgets('without a connection the photo is kept and tried again', (
    tester,
  ) async {
    final app = _app([extraction()]);
    app.prescriptions.uploadErrors.add(_offline);
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    expect(find.byKey(const Key('readProblem')), findsOneWidget);

    await tester.tapKey('readAgain');
    expect(find.text('Metformin 500 mg'), findsOneWidget);
    expect(app.picker.captureCalls, 1);
    expect(app.prescriptions.uploadCreationIds.toSet(), hasLength(1));
    expect(app.family.members, hasLength(1));
  });

  testWidgets('an eye drop among tablets says what it is', (tester) async {
    final app = _app([
      extraction(
        confidence: 'unsure',
        readName: 'Filmet So',
        readStrength: null,
        candidates: const [
          ExtractionCandidate(
            id: 'c1',
            name: 'Filmet',
            strength: '500 mg',
            dosageForm: 'Tablet',
            rank: 0,
            score: 95,
          ),
          ExtractionCandidate(
            id: 'c2',
            name: 'Filmet',
            strength: '0.50%',
            dosageForm: 'Ophthalmic Solution',
            rank: 1,
            score: 95,
          ),
        ],
      ),
    ]);
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    expect(find.text('Filmet 500 mg · Tablet'), findsOneWidget);
    expect(find.text('Filmet 0.50% · Ophthalmic Solution'), findsOneWidget);
  });

  testWidgets('a photo without readable names leads to typing them', (
    tester,
  ) async {
    final app = _app(const []);
    await app.pump(tester);
    await tester.tapKey('addFirstMedicine');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    final type = find.byKey(const Key('typeName'));
    expect(tester.widget(type), isA<FilledButton>());
    expect(find.byKey(const Key('retake')), findsOneWidget);
    expect(find.byKey(const Key('readAgain')), findsNothing);

    await tester.tapKey('closeAdd');
    expect(app.path, '/today');
  });

  testWidgets('AI reads first when it is there, after a yes for this photo', (
    tester,
  ) async {
    final app = _app([extraction()], cloud: true);
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    expect(app.prescriptions.uploadCreationIds, isEmpty);
    expect(app.prescriptions.extractCalls, isEmpty);
    await tester.tapKey('cloudConsentAgree');
    expect(app.prescriptions.extractCalls.single, (
      engine: 'cloud',
      ocrText: null,
      cloudConsent: true,
    ));
    expect(find.text('Is this right?'), findsOneWidget);
  });

  testWidgets('a dose that steps down becomes two routines in a row', (
    tester,
  ) async {
    PrescriptionExtraction step(int position, String pattern) => extraction(
      id: 'ext-${position + 1}',
      position: position,
      readName: 'Predcort',
      readStrength: '20 mg',
      rawInstruction: '$pattern 4 days',
      mealRelation: 'after_food',
      durationDays: 4,
    );
    final app = _app([step(0, '2+0+0'), step(1, '1+0+0')], cloud: true);
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    await tester.tapKey('cloudConsentAgree');
    expect(find.byKey(const Key('question-duplicate')), findsNothing);
    // Only the second step is checked: the first also says "From" while the
    // person's day is ahead of the phone's (Dhaka against UTC).
    expect(find.textContaining('1 dose · After food · From '), findsOneWidget);
    await tester.tapKey('startReminders');

    final [first, second] = app.family.medicines;
    expect(second.startDate.difference(first.endDate!).inHours, 24);
    expect(second.endDate!.difference(second.startDate).inDays, 3);
    expect(app.family.log.where((entry) => entry.startsWith('routine')), [
      startsWith('routine Predcort 08:00x2'),
      startsWith('routine Predcort 08:00x1'),
    ]);
  });

  testWidgets('when AI cannot read it, the phone still tries', (tester) async {
    for (final code in ['EXTRACTION_FAILED', 'EXTRACTION_RATE_LIMITED']) {
      final app = _app([extraction()], cloud: true);
      app.prescriptions.extractErrors.add(ApiError(code: code, message: ''));
      await app.pump(tester, at: '/add');
      await tester.tapKey('for-mother');
      await tester.tapKey('takePhoto');
      await tester.tapKey('cloudConsentAgree');
      expect(
        [for (final c in app.prescriptions.extractCalls) c.engine],
        ['cloud', 'on_device'],
      );
      expect(find.text('Is this right?'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a server that was asleep does not hide the AI reading', (
    tester,
  ) async {
    final app = _app([extraction()], cloud: true);
    app.prescriptions.silentCapabilityCalls = 1;
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    expect(find.byKey(const Key('cloudConsentAgree')), findsOneWidget);
  });

  testWidgets('an unread photo offers a new one, and the cloud only if asked', (
    tester,
  ) async {
    final app = _app(const [], cloud: true);
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    await tester.tapKey('cloudConsentCancel');
    expect(app.prescriptions.extractCalls.single.cloudConsent, isFalse);
    await tester.tapKey('readWithCloud');
    expect(
      app.prescriptions.extractCalls,
      hasLength(1),
      reason: 'nothing leaves before the consent sheet is answered',
    );
  });

  testWidgets('camera refusal is explained and the other ways stay', (
    tester,
  ) async {
    final app = _app(const []);
    app.picker.captureError = const PrescriptionPickException(
      PickFailure.cameraPermission,
    );
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    expect(find.byKey(const Key('addError')), findsOneWidget);
    expect(find.byKey(const Key('typeName')), findsOneWidget);
  });

  testWidgets('a photo Android kept is offered, for a person the user names', (
    tester,
  ) async {
    final app = _app([
      extraction(),
    ], picker: FakeImagePicker(lostPath: photoPath));
    app.family.addMember('Amma');
    await app.pump(tester, at: '/add');
    expect(app.path, '/add');
    await tester.tapKey('useKeptPhoto');
    expect(app.prescriptions.uploadCreationIds, isEmpty);
    await tester.tapKey('for-member-1');
    await tester.tapKey('useKeptPhoto');
    expect(find.text('Metformin 500 mg'), findsOneWidget);
  });

  testWidgets('an interrupted start goes on without doubling anything', (
    tester,
  ) async {
    final app = _app([
      extraction(),
      extraction(id: 'ext-2', position: 1, readName: 'Seclo'),
    ]);
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    app.prescriptions.confirmErrors.add(_offline);
    await tester.tapKey('startReminders');
    expect(find.byKey(const Key('checkNote')), findsOneWidget);
    expect(app.path, isNot('/today'));

    app.family.failures['updatePreference'] = 1;
    await tester.tapKey('startReminders');
    expect(app.path, isNot('/today'));
    await tester.tapKey('startReminders');
    expect(app.path, '/today');
    expect(app.family.medicines.map((m) => m.displayName), [
      'Metformin',
      'Seclo',
    ]);
    expect(app.family.schedules, hasLength(2));
  });

  testWidgets('leaving while a photo is read does not disturb the next one', (
    tester,
  ) async {
    final gate = Completer<void>();
    final app = _app([extraction()]);
    app.prescriptions.extractGate = gate.future;
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tap(find.byKey(const Key('takePhoto')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('readingPhoto')), findsOneWidget);

    app.container.read(setupProvider.notifier).begin();
    gate.complete();
    await tester.pumpAndSettle();
    expect(app.container.read(setupProvider).lines, isEmpty);
    expect(app.path, '/add');
  });

  testWidgets('a photo that stands in line is waited for, never sent again', (
    tester,
  ) async {
    final app = _app([extraction()]);
    app.prescriptions
      ..line.addAll(['queued', 'processing', 'processing'])
      ..lookErrors.add(
        const ApiError(code: 'NETWORK_ERROR', message: 'A short gap'),
      );
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tap(find.byKey(const Key('takePhoto')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('readingCanLeave')), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Metformin 500 mg'), findsOneWidget);
    expect(app.prescriptions.extractCalls, hasLength(1));
    expect(app.prescriptions.looks, 4);
  });

  testWidgets('a photo the server gave up on asks for a new one', (
    tester,
  ) async {
    final app = _app([extraction()]);
    app.prescriptions.line.addAll(['queued', 'failed']);
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tap(find.byKey(const Key('takePhoto')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('readingPhoto')), findsNothing);
    expect(app.container.read(setupProvider).readProblem, ReadProblem.unread);
  });

  testWidgets('Home shows a photo that is ready, and opens it', (tester) async {
    final family = FakeFamily()..addMember('Amma');
    final app = _app([extraction()], family: family);
    app.prescriptions.waitingOnes = const [
      WaitingPrescription(id: 'rx-1', memberName: 'Amma', ready: false),
    ];
    await app.pump(tester);
    await tester.tapKey('waiting-rx-1');
    expect(app.path, '/today');

    app.prescriptions.waitingOnes = const [
      WaitingPrescription(id: 'rx-1', memberName: 'Amma', ready: true),
    ];
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.tapKey('waiting-rx-1');
    expect(app.path, '/prescriptions/rx-1/review');
  });

  testWidgets('an unfinished prescription opens where it stopped', (
    tester,
  ) async {
    final family = FakeFamily()..addMember('Amma');
    final app = _app([
      extraction(),
      extraction(id: 'ext-2', position: 1, status: 'rejected'),
    ], family: family);
    await app.pump(tester, at: '/prescriptions/rx-1/review');
    expect(find.text('Metformin 500 mg'), findsOneWidget);
    expect(app.container.read(setupProvider).lines, hasLength(1));
    await tester.tapKey('seePhoto');
    expect(find.byKey(const Key('photoZoom')), findsOneWidget);
  });

  testWidgets('start sends one request however often it is pressed', (
    tester,
  ) async {
    final gate = Completer<void>();
    final app = _app([extraction()]);
    app.prescriptions.confirmGate = gate.future;
    await app.pump(tester, at: '/add');
    await tester.tapKey('for-mother');
    await tester.tapKey('takePhoto');
    await tester.tap(_start());
    await tester.pump();
    await tester.tap(_start(), warnIfMissed: false);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(app.prescriptions.confirmCreationIds, hasLength(1));
    expect(app.path, '/today');
  });
}
