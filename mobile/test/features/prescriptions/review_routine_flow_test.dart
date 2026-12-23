import 'dart:async';

import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/auth/token_store.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/prescriptions/data/medicine_search_repository.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/presentation/prescription_routine_screen.dart';
import 'package:familymed/features/prescriptions/presentation/review_prescription_screen.dart';
import 'package:familymed/features/schedules/data/schedule_repository.dart';
import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/prescription_fakes.dart';

class _Tokens implements TokenStore {
  @override
  Future<void> clear() async {}

  @override
  Future<AuthTokens?> read() async => null;

  @override
  Future<void> write(AuthTokens tokens) async {}
}

class _Family implements FamilyRepository {
  @override
  Future<FamilyMember> getMember(String id) async => FamilyMember(
        id: id,
        name: 'Amma',
        relationship: 'mother',
        dateOfBirth: null,
        preferredLanguage: 'en',
        timezone: 'Asia/Dhaka',
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Medications implements MedicationRepository {
  @override
  Future<MemberMedication> getMedication(String id) async => MemberMedication(
        id: id,
        familyMemberId: 'member-1',
        medicineMasterId: null,
        displayName: id == 'med-1' ? 'Metformin' : 'Amlodipine',
        strength: id == 'med-1' ? '500 mg' : '5 mg',
        dosageForm: 'tablet',
        status: 'draft',
        startDate: DateTime(2026, 12, 23),
        endDate: null,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Schedules implements ScheduleRepository {
  final List<ScheduleDraft> created = <ScheduleDraft>[];

  @override
  Future<MedicationSchedule?> getCurrentSchedule(String medicationId) async => null;

  @override
  Future<MedicationSchedule> createSchedule(
    String medicationId,
    ScheduleDraft draft,
  ) async {
    created.add(draft);
    return MedicationSchedule(
      id: 'schedule-${created.length}',
      memberMedicationId: medicationId,
      rawInstruction: draft.rawInstruction,
      mealRelation: draft.mealRelation,
      timezone: draft.timezone,
      startDate: draft.startDate,
      endDate: draft.endDate,
      status: 'active',
      times: const [],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _NoopScheduler implements NotificationScheduler {
  @override
  dynamic noSuchMethod(Invocation invocation) async {}
}

class _Search implements MedicineSearchRepository {
  @override
  Future<List<MedicineSearchResult>> search(String query, {int limit = 10}) async =>
      const [];
}

Widget _app({
  required FakePrescriptionRepository repository,
  required String initial,
  _Schedules? schedules,
  Locale locale = const Locale('en'),
  double textScale = 1,
}) {
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(
        path: '/prescriptions/:prescriptionId/review',
        builder: (context, state) => ReviewPrescriptionScreen(
          prescriptionId: state.pathParameters['prescriptionId']!,
        ),
      ),
      GoRoute(
        path: '/prescriptions/:prescriptionId/routines/:index',
        builder: (context, state) => PrescriptionRoutineScreen(
          prescriptionId: state.pathParameters['prescriptionId']!,
          index: int.parse(state.pathParameters['index']!),
        ),
      ),
      GoRoute(
        path: '/family/:memberId/reminders',
        builder: (context, state) => const Scaffold(body: Text('REMINDERS')),
      ),
      GoRoute(
        path: '/family/:memberId',
        builder: (context, state) => const Scaffold(body: Text('PROFILE')),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      prescriptionRepositoryProvider.overrideWithValue(repository),
      familyRepositoryProvider.overrideWithValue(_Family()),
      medicationRepositoryProvider.overrideWithValue(_Medications()),
      scheduleRepositoryProvider.overrideWithValue(schedules ?? _Schedules()),
      medicineSearchRepositoryProvider.overrideWithValue(_Search()),
      tokenStoreProvider.overrideWithValue(_Tokens()),
      // Reminder refresh is best-effort after a save; keep it from touching the plugin.
      reminderCoordinatorProvider.overrideWithValue(
        ReminderCoordinator(
          todayRepository: () => throw StateError('no today in tests'),
          scheduler: _NoopScheduler(),
        ),
      ),
    ],
    child: MaterialApp.router(
      locale: locale,
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('bn')],
    ),
  );
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(finder, 120, scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(finder);
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  await _scrollTo(tester, find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void _tall(WidgetTester tester) {
  // Behaviour tests: tall enough that every card is built and tappable without scrolling.
  _size(tester, const Size(360, 2600));
}

void _phone(WidgetTester tester) {
  _size(tester, const Size(360, 640));
}

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget debugApp(FakePrescriptionRepository repo) =>
    _app(repository: repo, initial: '/prescriptions/rx-1/review');

void main() {
  testWidgets('a missing name must be typed before confirming, even if a line was read', (tester) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [
      extraction(readName: null, confidence: 'unsure', rawText: 'Tab. ??? 500'),
    ]);
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/review'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('typeNameRequired-ext-1')), findsOneWidget);
    expect(find.text('We could not read a name. Type the medicine name yourself.'), findsOneWidget);
    await _tapKey(tester, 'confirm-ext-1');
    expect(repo.confirmCreationIds, isEmpty, reason: 'empty name blocks confirm');

    await tester.enterText(find.byKey(const Key('name-ext-1')), 'Metformin');
    await _tapKey(tester, 'confirm-ext-1');
    expect(repo.confirmCreationIds.length, 1);
  });

  testWidgets('review always offers a working add-manually action', (tester) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: const []);
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/review'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('reviewAddManually')), findsOneWidget);
    expect(find.text('Add manually'), findsOneWidget);
  });

  testWidgets('non-daily instruction shows the text and says daily only, with no prefill', (tester) async {
    _phone(tester);
    final repo = FakePrescriptionRepository(extractions: [
      extraction(
        id: 'ext-1',
        memberMedicationId: 'med-1',
        status: 'confirmed',
        rawInstruction: 'weekly 1 cap 8 weeks',
      ),
    ]);
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/routines/0'));
    await tester.pumpAndSettle();

    expect(find.textContaining('not a plain daily routine'), findsOneWidget);
    expect(find.textContaining('weekly 1 cap 8 weeks'), findsOneWidget);
  });

  testWidgets('damaged pattern shows the verbatim instruction and asks the user', (tester) async {
    _phone(tester);
    final repo = FakePrescriptionRepository(extractions: [
      extraction(
        id: 'ext-1',
        memberMedicationId: 'med-1',
        status: 'confirmed',
        rawInstruction: '1+1+l 5 days',
      ),
    ]);
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/routines/0'));
    await tester.pumpAndSettle();

    expect(
      find.text('The prescription says: 1+1+l 5 days. Set the times and amounts yourself.'),
      findsOneWidget,
    );
    expect(find.textContaining('not a plain daily routine'), findsNothing);
  });

  testWidgets('a selected candidate is not a confirmed medicine', (tester) async {
    _tall(tester);
    final candidate = const ExtractionCandidate(
      id: 'c1',
      rank: 1,
      name: 'Metformin',
      strength: '500 mg',
      score: 0.9,
    );
    final repo = FakePrescriptionRepository(extractions: [
      extraction(candidates: [candidate]),
    ]);
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/review'));
    await tester.pumpAndSettle();

    await _tapKey(tester, 'candidate-c1');

    expect(repo.selectedCandidates, ['c1']);
    expect(repo.confirmCreationIds, isEmpty);
    expect(find.text('0 confirmed, 1 pending'), findsOneWidget);
    expect(find.text('Selected, not confirmed yet'), findsOneWidget);
    final continueButton = tester.widget<FilledButton>(find.byKey(const Key('reviewContinue')));
    expect(continueButton.onPressed, isNull, reason: 'pending medicine blocks Continue');
  });

  testWidgets('confirming one medicine unblocks Continue and counts update', (tester) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [extraction()]);
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/review'));
    await tester.pumpAndSettle();

    expect(find.text('0 confirmed, 1 pending'), findsOneWidget);
    await _tapKey(tester, 'confirm-ext-1');

    expect(repo.confirmCreationIds.length, 1);
    expect(find.text('1 confirmed, 0 pending'), findsOneWidget);
    final continueButton = tester.widget<FilledButton>(find.byKey(const Key('reviewContinue')));
    expect(continueButton.onPressed, isNotNull);
  });

  testWidgets('double tapping Confirm sends one request with one creation_id', (tester) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [extraction()]);
    final gate = Completer<void>();
    repo.confirmGate = gate.future;
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/review'));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byKey(const Key('confirm-ext-1')));
    await tester.tap(find.byKey(const Key('confirm-ext-1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirm-ext-1')), warnIfMissed: false);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    expect(repo.confirmCreationIds.length, 1);
    expect(find.text('1 confirmed, 0 pending'), findsOneWidget);
  });

  testWidgets('removing a card is explicit and counts it out', (tester) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [extraction()]);
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/review'));
    await tester.pumpAndSettle();

    await _tapKey(tester, 'reject-ext-1');

    expect(repo.rejectCalls, 1);
    expect(find.text('Removed from this prescription.'), findsOneWidget);
    expect(find.text('0 confirmed, 0 pending'), findsOneWidget);
    final continueButton = tester.widget<FilledButton>(find.byKey(const Key('reviewContinue')));
    expect(continueButton.onPressed, isNotNull);
  });

  testWidgets('leaving a medicine for later is explicit and visible', (tester) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [extraction()]);
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/review'));
    await tester.pumpAndSettle();

    await _tapKey(tester, 'leave-ext-1');

    expect(find.text('1 left for later'), findsOneWidget);
    expect(find.text('0 confirmed, 0 pending'), findsOneWidget);
    final continueButton = tester.widget<FilledButton>(find.byKey(const Key('reviewContinue')));
    expect(continueButton.onPressed, isNotNull);
    expect(repo.confirmCreationIds, isEmpty);
  });

  testWidgets('an unreadable line never shows a guessed name as read', (tester) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [
      extraction(
        rawText: '~~ ?? ~~',
        confidence: 'unreadable',
        readName: null,
        readStrength: null,
        rawInstruction: null,
        durationDays: null,
      ),
    ]);
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/review'));
    await tester.pumpAndSettle();

    expect(find.text('Unreadable'), findsOneWidget);
    expect(
      find.text("We couldn't read this line clearly. Choose a suggestion or enter the medicine yourself."),
      findsOneWidget,
    );
    final nameField = tester.widget<TextField>(find.byKey(const Key('name-ext-1')));
    expect(nameField.controller!.text, isEmpty);
  });

  testWidgets('review shows the original image and a counts footer', (tester) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [extraction()]);
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/review'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('originalImage')), findsOneWidget);
    expect(find.text('Human verification required'), findsWidgets);
    expect(find.text('Review Amma\'s medicines'), findsOneWidget);
    expect(find.text('Check that every medicine on the paper is listed. Missing one? Add it manually.'), findsOneWidget);
  });

  testWidgets('multi-medicine routine walks medicine 1 of 2 to 2 of 2 then reminders', (tester) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [
      extraction(
        id: 'ext-1',
        position: 0,
        memberMedicationId: 'med-1',
        status: 'confirmed',
      ),
      extraction(
        id: 'ext-2',
        position: 1,
        readName: 'Amlodipine',
        readStrength: '5 mg',
        rawText: 'Amlodipine 5',
        rawInstruction: '1+0+0',
        mealRelation: 'unspecified',
        memberMedicationId: 'med-2',
        status: 'confirmed',
      ),
    ]);
    final schedules = _Schedules();
    await tester.pumpWidget(_app(
      repository: repo,
      initial: '/prescriptions/rx-1/routines/0',
      schedules: schedules,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Medicine 1 of 2'), findsOneWidget);
    expect(find.text('Confirmed from prescription'), findsOneWidget);
    expect(find.text('Filled from the written dose. Check them before you save.'), findsNothing);
    expect(find.text('Filled from the written dose.'), findsNothing);
    expect(find.text('Next medicine'), findsOneWidget);
    expect(find.text('8:00 AM'), findsOneWidget);
    expect(find.text('8:00 PM'), findsOneWidget);

    await tester.tap(find.text('Next medicine'));
    await tester.pumpAndSettle();

    expect(schedules.created.length, 1);
    expect(schedules.created.single.rawInstruction, '1+0+1 PC');
    expect(schedules.created.single.mealRelation, 'after_food');
    expect(find.text('Medicine 2 of 2'), findsOneWidget);
    expect(find.text('Activate routines'), findsOneWidget);
    expect(find.text('8:00 AM'), findsOneWidget);
    expect(find.text('8:00 PM'), findsNothing, reason: '1+0+0 only has a morning dose');

    await tester.tap(find.text('Activate routines'));
    await tester.pumpAndSettle();

    expect(schedules.created.length, 2);
    expect(find.text('REMINDERS'), findsOneWidget);
  });

  testWidgets('a missing dose pattern asks the user and prefills nothing', (tester) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [
      extraction(
        id: 'ext-1',
        memberMedicationId: 'med-1',
        status: 'confirmed',
        rawInstruction: null,
      ),
    ]);
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/routines/0'));
    await tester.pumpAndSettle();

    expect(find.text('We couldn\'t find a dose pattern like 1+0+1 in the prescription. Set the times and amounts yourself.'), findsOneWidget);
    expect(find.text('8:00 AM'), findsOneWidget, reason: 'one blank row to fill in');
    final quantity = tester.widget<TextFormField>(find.byType(TextFormField).at(1));
    expect(quantity.controller?.text ?? '', isEmpty);
  });

  testWidgets('Bangla at 360x640 with 1.5x text does not overflow on review', (tester) async {
    _phone(tester);
    final repo = FakePrescriptionRepository(extractions: [
      extraction(),
      extraction(
        id: 'ext-2',
        position: 1,
        rawText: 'Tab. Amlodipine 5 mg 1+0+0 very long line to wrap across rows',
        readName: 'Amlodipine',
        confidence: 'unsure',
      ),
    ]);
    await tester.pumpWidget(_app(
      repository: repo,
      initial: '/prescriptions/rx-1/review',
      locale: const Locale('bn'),
      textScale: 1.5,
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('reviewContinue')), findsOneWidget);
  });

  testWidgets('Bangla at 360x640 with 1.5x text does not overflow on the routine step', (tester) async {
    _phone(tester);
    final repo = FakePrescriptionRepository(extractions: [
      extraction(
        id: 'ext-1',
        memberMedicationId: 'med-1',
        status: 'confirmed',
        rawInstruction: '1+0+1 PC',
      ),
    ]);
    await tester.pumpWidget(_app(
      repository: repo,
      initial: '/prescriptions/rx-1/routines/0',
      locale: const Locale('bn'),
      textScale: 1.5,
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
