import 'dart:async';

import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/auth/token_store.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/data/medicine_search_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/presentation/prescription_routine_screen.dart';
import 'package:familymed/features/prescriptions/presentation/review_prescription_screen.dart';
import 'package:familymed/features/schedules/data/schedule_repository.dart';
import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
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
  _Medications([this.current = const []]);

  final List<MemberMedication> current;

  @override
  Future<List<MemberMedication>> listMedications(String memberId) async =>
      current;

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
  final List<String> medicationIds = <String>[];

  @override
  Future<MedicationSchedule?> getCurrentSchedule(String medicationId) async =>
      null;

  @override
  Future<MedicationSchedule> createSchedule(
    String medicationId,
    ScheduleDraft draft,
  ) async {
    created.add(draft);
    medicationIds.add(medicationId);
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

/// Records every reconcile the real ReminderCoordinator sends to the platform.
class _RecordingScheduler implements NotificationScheduler {
  final List<List<DoseProjection>> reconciles = <List<DoseProjection>>[];

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> reconcile(List<DoseProjection> doses) async {
    reconciles.add(List.of(doses));
  }

}

/// Derives doses only from schedules the routine screen actually saved.
class _DosesFromSchedules implements TodayRepository {
  _DosesFromSchedules(this.schedules);

  final _Schedules schedules;

  @override
  Future<List<DoseProjection>> loadReminderDoses({int days = 30}) async {
    final doses = <DoseProjection>[];
    for (var i = 0; i < schedules.created.length; i++) {
      final draft = schedules.created[i];
      final medicationId = schedules.medicationIds[i];
      for (final time in draft.times) {
        doses.add(
          DoseProjection(
            id: 'schedule-${i + 1}-${time.localTime}',
            scheduleId: 'schedule-${i + 1}',
            familyMemberId: 'member-1',
            memberMedicationId: medicationId,
            medicationName: medicationId,
            scheduledAt: DateTime.utc(2026, 12, 24, 2),
            scheduledLocalDate: '2026-12-24',
            scheduledLocalTime: time.localTime,
            timezone: draft.timezone,
            quantityText: time.quantityText,
            unit: time.unit,
            status: 'scheduled',
            effectiveReminderAt: DateTime.utc(2026, 12, 24, 2),
          ),
        );
      }
    }
    return doses;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Search implements MedicineSearchRepository {
  @override
  Future<List<MedicineSuggestion>> search(
    String query, {
    int limit = 10,
  }) async => const [];
}

Widget _app({
  _Medications? medications,
  required FakePrescriptionRepository repository,
  required String initial,
  _Schedules? schedules,
  ReminderCoordinator? coordinator,
  GoRouter? router,
  Locale locale = const Locale('en'),
  double textScale = 1,
}) {
  router ??= GoRouter(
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
      medicationRepositoryProvider.overrideWithValue(
        medications ?? _Medications(),
      ),
      scheduleRepositoryProvider.overrideWithValue(schedules ?? _Schedules()),
      medicineSearchRepositoryProvider.overrideWithValue(_Search()),
      tokenStoreProvider.overrideWithValue(_Tokens()),
      // Reminder refresh is best-effort after a save; keep it from touching the plugin.
      reminderCoordinatorProvider.overrideWithValue(
        coordinator ??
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
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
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
    await tester.scrollUntilVisible(
      finder,
      120,
      scrollable: find.byType(Scrollable).first,
    );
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
  testWidgets(
    'a missing name must be typed before confirming, even if a line was read',
    (tester) async {
      _tall(tester);
      final repo = FakePrescriptionRepository(
        extractions: [
          extraction(
            readName: null,
            confidence: 'unsure',
            rawText: 'Tab. ??? 500',
          ),
        ],
      );
      await tester.pumpWidget(
        _app(repository: repo, initial: '/prescriptions/rx-1/review'),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('typeNameRequired-ext-1')), findsOneWidget);
      expect(
        find.text('We could not read a name. Type the medicine name yourself.'),
        findsOneWidget,
      );
      await _tapKey(tester, 'confirm-ext-1');
      expect(
        repo.confirmCreationIds,
        isEmpty,
        reason: 'empty name blocks confirm',
      );

      await tester.enterText(find.byKey(const Key('name-ext-1')), 'Metformin');
      await _tapKey(tester, 'confirm-ext-1');
      expect(repo.confirmCreationIds.length, 1);
    },
  );

  testWidgets('review always offers a working add-manually action', (
    tester,
  ) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: const []);
    await tester.pumpWidget(
      _app(repository: repo, initial: '/prescriptions/rx-1/review'),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('reviewAddManually')), findsOneWidget);
    expect(find.text('Add manually'), findsOneWidget);
  });

  testWidgets(
    'non-daily instruction shows the text and says daily only, with no prefill',
    (tester) async {
      _phone(tester);
      final repo = FakePrescriptionRepository(
        extractions: [
          extraction(
            id: 'ext-1',
            memberMedicationId: 'med-1',
            status: 'confirmed',
            rawInstruction: 'weekly 1 cap 8 weeks',
          ),
        ],
      );
      await tester.pumpWidget(
        _app(repository: repo, initial: '/prescriptions/rx-1/routines/0'),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('not a plain daily routine'), findsOneWidget);
      expect(find.textContaining('weekly 1 cap 8 weeks'), findsOneWidget);
    },
  );

  testWidgets(
    'damaged pattern shows the verbatim instruction and asks the user',
    (tester) async {
      _phone(tester);
      final repo = FakePrescriptionRepository(
        extractions: [
          extraction(
            id: 'ext-1',
            memberMedicationId: 'med-1',
            status: 'confirmed',
            rawInstruction: '1+1+l 5 days',
          ),
        ],
      );
      await tester.pumpWidget(
        _app(repository: repo, initial: '/prescriptions/rx-1/routines/0'),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'The prescription says: 1+1+l 5 days. Set the times and amounts yourself.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('not a plain daily routine'), findsNothing);
    },
  );

  testWidgets('a selected candidate is not a confirmed medicine', (
    tester,
  ) async {
    _tall(tester);
    final candidate = const ExtractionCandidate(
      id: 'c1',
      rank: 1,
      name: 'Metformin',
      strength: '500 mg',
      score: 0.9,
    );
    final repo = FakePrescriptionRepository(
      extractions: [
        extraction(candidates: [candidate]),
      ],
    );
    await tester.pumpWidget(
      _app(repository: repo, initial: '/prescriptions/rx-1/review'),
    );
    await tester.pumpAndSettle();

    await _tapKey(tester, 'candidate-c1');

    expect(repo.selectedCandidates, ['c1']);
    expect(repo.confirmCreationIds, isEmpty);
    expect(find.text('0 confirmed, 1 pending'), findsOneWidget);
    expect(find.text('Selected, not confirmed yet'), findsOneWidget);
    final continueButton = tester.widget<FilledButton>(
      find.byKey(const Key('reviewContinue')),
    );
    expect(
      continueButton.onPressed,
      isNull,
      reason: 'pending medicine blocks Continue',
    );
  });

  for (final (status, warns) in [('active', true), ('ended', false)]) {
    testWidgets('a medicine already $status ${warns ? 'warns' : 'adds'}', (
      tester,
    ) async {
      _tall(tester);
      final repo = FakePrescriptionRepository(extractions: [extraction()]);
      await tester.pumpWidget(
        _app(
          repository: repo,
          initial: '/prescriptions/rx-1/review',
          medications: _Medications([
            MemberMedication(
              id: 'old',
              familyMemberId: 'member-1',
              medicineMasterId: null,
              displayName: 'metformin ',
              strength: '500 mg',
              dosageForm: 'tablet',
              status: status,
              startDate: DateTime(2026, 12, 1),
              endDate: null,
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();
      await _tapKey(tester, 'confirm-ext-1');

      if (!warns) {
        expect(repo.confirmCreationIds.length, 1);
        return;
      }
      expect(repo.confirmCreationIds, isEmpty);
      await _tapKey(tester, 'cancelDuplicate');
      expect(repo.confirmCreationIds, isEmpty);

      await _tapKey(tester, 'confirm-ext-1');
      await _tapKey(tester, 'addDuplicate');
      expect(repo.confirmCreationIds.length, 1);
    });
  }

  testWidgets('confirming one medicine unblocks Continue and counts update', (
    tester,
  ) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [extraction()]);
    await tester.pumpWidget(
      _app(repository: repo, initial: '/prescriptions/rx-1/review'),
    );
    await tester.pumpAndSettle();

    expect(find.text('0 confirmed, 1 pending'), findsOneWidget);
    await _tapKey(tester, 'confirm-ext-1');

    expect(repo.confirmCreationIds.length, 1);
    expect(find.text('1 confirmed, 0 pending'), findsOneWidget);
    final continueButton = tester.widget<FilledButton>(
      find.byKey(const Key('reviewContinue')),
    );
    expect(continueButton.onPressed, isNotNull);
  });

  testWidgets('double tapping Confirm sends one request with one creation_id', (
    tester,
  ) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [extraction()]);
    final gate = Completer<void>();
    repo.confirmGate = gate.future;
    await tester.pumpWidget(
      _app(repository: repo, initial: '/prescriptions/rx-1/review'),
    );
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byKey(const Key('confirm-ext-1')));
    await tester.tap(find.byKey(const Key('confirm-ext-1')));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('confirm-ext-1')),
      warnIfMissed: false,
    );
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    expect(repo.confirmCreationIds.length, 1);
    expect(find.text('1 confirmed, 0 pending'), findsOneWidget);
  });

  testWidgets('removing a card is explicit and counts it out', (tester) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [extraction()]);
    await tester.pumpWidget(
      _app(repository: repo, initial: '/prescriptions/rx-1/review'),
    );
    await tester.pumpAndSettle();

    await _tapKey(tester, 'reject-ext-1');

    expect(repo.rejectCalls, 1);
    expect(find.text('Removed from this prescription.'), findsOneWidget);
    expect(find.text('0 confirmed, 0 pending'), findsOneWidget);
    final continueButton = tester.widget<FilledButton>(
      find.byKey(const Key('reviewContinue')),
    );
    expect(continueButton.onPressed, isNotNull);
  });

  testWidgets('leaving a medicine for later is explicit and visible', (
    tester,
  ) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [extraction()]);
    await tester.pumpWidget(
      _app(repository: repo, initial: '/prescriptions/rx-1/review'),
    );
    await tester.pumpAndSettle();

    await _tapKey(tester, 'leave-ext-1');

    expect(find.text('1 left for later'), findsOneWidget);
    expect(find.text('0 confirmed, 0 pending'), findsOneWidget);
    final continueButton = tester.widget<FilledButton>(
      find.byKey(const Key('reviewContinue')),
    );
    expect(continueButton.onPressed, isNotNull);
    expect(repo.confirmCreationIds, isEmpty);
  });

  testWidgets('an unreadable line never shows a guessed name as read', (
    tester,
  ) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(
      extractions: [
        extraction(
          rawText: '~~ ?? ~~',
          confidence: 'unreadable',
          readName: null,
          readStrength: null,
          rawInstruction: null,
          durationDays: null,
        ),
      ],
    );
    await tester.pumpWidget(
      _app(repository: repo, initial: '/prescriptions/rx-1/review'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unreadable'), findsOneWidget);
    expect(
      find.text(
        "We couldn't read this line clearly. Choose a suggestion or enter the medicine yourself.",
      ),
      findsOneWidget,
    );
    final nameField = tester.widget<TextField>(
      find.byKey(const Key('name-ext-1')),
    );
    expect(nameField.controller!.text, isEmpty);
  });

  testWidgets('review shows the original image and a counts footer', (
    tester,
  ) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [extraction()]);
    await tester.pumpWidget(
      _app(repository: repo, initial: '/prescriptions/rx-1/review'),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('originalImage')), findsOneWidget);
    expect(find.text('Human verification required'), findsWidgets);
    expect(find.text('Review Amma\'s medicines'), findsOneWidget);
    expect(
      find.text(
        'Check that every medicine on the paper is listed. Missing one? Add it manually.',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'multi-medicine routine walks medicine 1 of 2 to 2 of 2 then reminders',
    (tester) async {
      _tall(tester);
      final repo = FakePrescriptionRepository(
        extractions: [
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
        ],
      );
      final schedules = _Schedules();
      await tester.pumpWidget(
        _app(
          repository: repo,
          initial: '/prescriptions/rx-1/routines/0',
          schedules: schedules,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Medicine 1 of 2'), findsOneWidget);
      expect(find.text('Confirmed from prescription'), findsOneWidget);
      expect(
        find.text('Filled from the written dose. Check them before you save.'),
        findsNothing,
      );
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
      expect(
        find.text('8:00 PM'),
        findsNothing,
        reason: '1+0+0 only has a morning dose',
      );

      await tester.tap(find.text('Activate routines'));
      await tester.pumpAndSettle();

      expect(schedules.created.length, 2);
      expect(find.text('REMINDERS'), findsOneWidget);
    },
  );

  testWidgets(
    'saving routines schedules each reminder once, only for confirmed medicines',
    (tester) async {
      _tall(tester);
      final repo = FakePrescriptionRepository(
        extractions: [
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
          // Still pending: never confirmed, so it must never get a routine or a reminder.
          extraction(
            id: 'ext-3',
            position: 2,
            readName: 'Unconfirmed',
            rawText: 'Unconfirmed 10',
            rawInstruction: '1+0+1',
            mealRelation: 'unspecified',
            memberMedicationId: null,
            status: 'pending',
          ),
        ],
      );
      final schedules = _Schedules();
      final scheduler = _RecordingScheduler();
      final coordinator = ReminderCoordinator(
        todayRepository: () => _DosesFromSchedules(schedules),
        scheduler: scheduler,
      );
      await tester.pumpWidget(
        _app(
          repository: repo,
          initial: '/prescriptions/rx-1/routines/0',
          schedules: schedules,
          coordinator: coordinator,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next medicine'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Activate routines'));
      await tester.pumpAndSettle();

      // One save per confirmed medicine, and one reconcile per save. No extra reconciles.
      expect(schedules.created.length, 2);
      expect(scheduler.reconciles.length, 2);

      final finalDoses = scheduler.reconciles.last;
      final ids = finalDoses.map((dose) => dose.id).toList();
      expect(
        ids.toSet().length,
        ids.length,
        reason: 'no reminder is scheduled twice',
      );
      expect(
        finalDoses.length,
        3,
        reason: 'med-1 at morning and night, med-2 at morning',
      );
      expect(
        finalDoses
            .where((dose) => dose.memberMedicationId == 'med-1')
            .map((d) => d.scheduledLocalTime)
            .toList()
          ..sort(),
        ['08:00', '20:00'],
      );
      expect(
        finalDoses
            .where((dose) => dose.memberMedicationId == 'med-2')
            .map((d) => d.scheduledLocalTime)
            .toList(),
        ['08:00'],
      );
      expect(
        finalDoses.where(
          (dose) =>
              dose.memberMedicationId != 'med-1' &&
              dose.memberMedicationId != 'med-2',
        ),
        isEmpty,
        reason: 'an unconfirmed medicine never gets a reminder',
      );
    },
  );

  testWidgets(
    'leaving review and returning keeps the confirmed medicine and creates no duplicate',
    (tester) async {
      _tall(tester);
      final repo = FakePrescriptionRepository(extractions: [extraction()]);
      late GoRouter router;
      router = GoRouter(
        initialLocation: '/prescriptions/rx-1/review',
        routes: [
          GoRoute(
            path: '/prescriptions/:prescriptionId/review',
            builder: (context, state) => ReviewPrescriptionScreen(
              prescriptionId: state.pathParameters['prescriptionId']!,
            ),
          ),
          GoRoute(
            path: '/family/:memberId',
            builder: (context, state) => const Scaffold(body: Text('PROFILE')),
          ),
        ],
      );
      await tester.pumpWidget(
        _app(repository: repo, initial: '', router: router),
      );
      await tester.pumpAndSettle();

      await _tapKey(tester, 'confirm-ext-1');
      expect(find.text('1 confirmed, 0 pending'), findsOneWidget);
      expect(repo.confirmCreationIds.length, 1);

      // Back out of review, then come back.
      router.go('/family/member-1');
      await tester.pumpAndSettle();
      expect(find.text('PROFILE'), findsOneWidget);
      router.go('/prescriptions/rx-1/review');
      await tester.pumpAndSettle();

      expect(find.text('1 confirmed, 0 pending'), findsOneWidget);
      expect(
        find.byKey(const Key('confirm-ext-1')),
        findsNothing,
        reason: 'a confirmed card cannot be confirmed again',
      );
      expect(
        repo.confirmCreationIds.length,
        1,
        reason: 'returning never sends a second confirm',
      );
      expect(repo.extractions.where((e) => e.isConfirmed).length, 1);
    },
  );

  testWidgets(
    'an already-resolved confirm reloads the server state and keeps other unsaved text',
    (tester) async {
      _tall(tester);
      final repo = FakePrescriptionRepository(
        extractions: [
          extraction(id: 'ext-1'),
          extraction(
            id: 'ext-2',
            position: 1,
            readName: 'Other',
            rawText: 'Other 1',
          ),
        ],
      );
      await tester.pumpWidget(
        _app(repository: repo, initial: '/prescriptions/rx-1/review'),
      );
      await tester.pumpAndSettle();

      // Unsaved typing on the other card must survive the reload.
      await tester.enterText(find.byKey(const Key('strength-ext-2')), '77 mg');
      // The server already handled ext-1 elsewhere.
      repo.extractions = [
        extraction(
          id: 'ext-1',
          memberMedicationId: 'med-1',
          status: 'confirmed',
        ),
        extraction(
          id: 'ext-2',
          position: 1,
          readName: 'Other',
          rawText: 'Other 1',
        ),
      ];
      repo.confirmErrors.add(
        const ApiError(
          code: 'EXTRACTION_ALREADY_RESOLVED',
          message: 'raw',
          statusCode: 409,
        ),
      );

      await _tapKey(tester, 'confirm-ext-1');

      expect(find.text('1 confirmed, 1 pending'), findsOneWidget);
      expect(
        find.text(
          'This medicine was already handled. Showing the latest state.',
        ),
        findsOneWidget,
      );
      expect(find.text('77 mg'), findsOneWidget);
    },
  );

  testWidgets('stateful flow: confirm every medicine, Continue reaches routine 1 of 2, not a stale copy', (tester) async {
    _tall(tester);
    // Starts with two pending medicines; the fake updates its state on each confirm, like the server.
    final repo = FakePrescriptionRepository(extractions: [
      extraction(id: 'ext-1'),
      extraction(id: 'ext-2', position: 1, readName: 'Amlodipine', readStrength: '5 mg', rawText: 'Amlodipine 5', rawInstruction: '1+0+0', mealRelation: 'unspecified'),
    ]);
    await tester.pumpWidget(_app(repository: repo, initial: '/prescriptions/rx-1/review'));
    await tester.pumpAndSettle();

    await _tapKey(tester, 'confirm-ext-1');
    await _tapKey(tester, 'confirm-ext-2');
    expect(find.text('2 confirmed, 0 pending'), findsOneWidget);

    await _tapKey(tester, 'reviewContinue');

    expect(find.text('Medicine 1 of 2'), findsOneWidget,
        reason: 'continue must read the confirmed state, never a stale pre-confirm copy');
    expect(repo.confirmCreationIds.length, 2);
  });

  testWidgets('stateful flow: leave review after confirming, come back, Continue still reaches routines', (tester) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(extractions: [
      extraction(id: 'ext-1'),
    ]);
    late GoRouter router;
    router = GoRouter(
      initialLocation: '/prescriptions/rx-1/review',
      routes: [
        GoRoute(
          path: '/prescriptions/:prescriptionId/review',
          builder: (context, state) => ReviewPrescriptionScreen(
            prescriptionId: state.pathParameters['prescriptionId']!,
          ),
        ),
        GoRoute(
          path: '/prescriptions/:prescriptionId/routines/:index',
          builder: (context, state) => Scaffold(
            body: Text('ROUTINE ${state.pathParameters['index']}'),
          ),
        ),
        GoRoute(
          path: '/family/:memberId',
          builder: (context, state) => const Scaffold(body: Text('PROFILE')),
        ),
      ],
    );
    await tester.pumpWidget(_app(repository: repo, initial: '', router: router));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'confirm-ext-1');

    router.go('/family/member-1');
    await tester.pumpAndSettle();
    router.go('/prescriptions/rx-1/review');
    await tester.pumpAndSettle();
    expect(find.text('1 confirmed, 0 pending'), findsOneWidget);

    await _tapKey(tester, 'reviewContinue');
    expect(find.text('ROUTINE 0'), findsOneWidget);
    expect(repo.confirmCreationIds.length, 1, reason: 'no duplicate confirm after returning');
  });

  testWidgets('a weekly medicine is never silently saved as daily', (
    tester,
  ) async {
    _tall(tester);
    final schedules = _Schedules();
    final repo = FakePrescriptionRepository(
      extractions: [
        extraction(
          id: 'ext-1',
          memberMedicationId: 'med-1',
          status: 'confirmed',
          rawInstruction: '1 tab weekly',
        ),
        extraction(
          id: 'ext-2',
          position: 1,
          memberMedicationId: 'med-2',
          status: 'confirmed',
          rawInstruction: '1+0+1',
        ),
      ],
    );
    await tester.pumpWidget(
      _app(
        repository: repo,
        initial: '/prescriptions/rx-1/routines/0',
        schedules: schedules,
      ),
    );
    await tester.pumpAndSettle();

    // The written instruction is kept, and the quantity is left to the user.
    expect(find.widgetWithText(TextFormField, '1 tab weekly'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(1), '1');
    // The days are not guessed, and must be chosen.
    await tester.tap(find.text('Next medicine'));
    await tester.pumpAndSettle();
    expect(find.text('Choose at least one day.'), findsOneWidget);
    expect(schedules.created, isEmpty);

    await tester.tap(find.byKey(const Key('repeatKind')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Every day').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next medicine'));
    await tester.pumpAndSettle();
    expect(find.text('Remind every day?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cancelDaily')));
    await tester.pumpAndSettle();
    expect(schedules.created, isEmpty);

    // Skipping moves on without a routine.
    await tester.tap(find.byKey(const Key('skipRoutine')));
    await tester.pumpAndSettle();
    expect(find.text('Medicine 2 of 2'), findsOneWidget);
    expect(schedules.created, isEmpty);

    // A plain daily medicine saves without the warning.
    await tester.tap(find.text('Activate routines'));
    await tester.pumpAndSettle();
    expect(find.text('Remind every day?'), findsNothing);
    expect(schedules.medicationIds, ['med-2']);
  });

  testWidgets('a missing dose pattern asks the user and prefills nothing', (
    tester,
  ) async {
    _tall(tester);
    final repo = FakePrescriptionRepository(
      extractions: [
        extraction(
          id: 'ext-1',
          memberMedicationId: 'med-1',
          status: 'confirmed',
          rawInstruction: null,
        ),
      ],
    );
    await tester.pumpWidget(
      _app(repository: repo, initial: '/prescriptions/rx-1/routines/0'),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'We couldn\'t find a dose pattern like 1+0+1 in the prescription. Set the times and amounts yourself.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('8:00 AM'),
      findsOneWidget,
      reason: 'one blank row to fill in',
    );
    final quantity = tester.widget<TextFormField>(
      find.byType(TextFormField).at(1),
    );
    expect(quantity.controller?.text ?? '', isEmpty);
  });

  testWidgets('Bangla at 360x640 with 1.5x text does not overflow on review', (
    tester,
  ) async {
    _phone(tester);
    final repo = FakePrescriptionRepository(
      extractions: [
        extraction(),
        extraction(
          id: 'ext-2',
          position: 1,
          rawText:
              'Tab. Amlodipine 5 mg 1+0+0 very long line to wrap across rows',
          readName: 'Amlodipine',
          confidence: 'unsure',
        ),
      ],
    );
    await tester.pumpWidget(
      _app(
        repository: repo,
        initial: '/prescriptions/rx-1/review',
        locale: const Locale('bn'),
        textScale: 1.5,
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('reviewContinue')), findsOneWidget);
  });

  testWidgets(
    'Bangla at 360x640 with 1.5x text does not overflow on the routine step',
    (tester) async {
      _phone(tester);
      final repo = FakePrescriptionRepository(
        extractions: [
          extraction(
            id: 'ext-1',
            memberMedicationId: 'med-1',
            status: 'confirmed',
            rawInstruction: '1+0+1 PC',
          ),
        ],
      );
      await tester.pumpWidget(
        _app(
          repository: repo,
          initial: '/prescriptions/rx-1/routines/0',
          locale: const Locale('bn'),
          textScale: 1.5,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    },
  );
}
