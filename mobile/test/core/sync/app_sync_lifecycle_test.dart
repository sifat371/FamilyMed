import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:familymed/app/app.dart';
import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/auth/token_store.dart';
import 'package:familymed/core/database/app_database.dart';
import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/sync/sync_coordinator.dart';
import 'package:familymed/features/auth/data/auth_repository.dart';
import 'package:familymed/features/auth/domain/auth_session.dart';
import 'package:familymed/features/auth/domain/current_user.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/prescriptions/data/prescription_image_picker.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/today_member_group.dart';
import 'package:familymed/app/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../features/prescriptions/support/prescription_fakes.dart';

class _TokenStore implements TokenStore {
  AuthTokens? tokens =
      const AuthTokens(accessToken: 'access', refreshToken: 'refresh');

  @override
  Future<void> clear() async => tokens = null;

  @override
  Future<AuthTokens?> read() async => tokens;

  @override
  Future<void> write(AuthTokens value) async => tokens = value;
}

class _AuthRepository implements AuthRepository {
  @override
  Future<AuthSession> googleSignIn({
    required String idToken,
    String? language,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> linkGoogle({required String idToken}) =>
      throw UnimplementedError();

  static const user = CurrentUser(
    id: 'user-1',
    name: 'Sifat',
    email: 'sifat@example.com',
    preferredLanguage: 'en',
    timezone: 'Asia/Dhaka',
  );

  @override
  Future<CurrentUser> me() async => user;

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async =>
      const AuthSession(
        user: user,
        tokens: AuthTokens(accessToken: 'access', refreshToken: 'refresh'),
      );

  @override
  Future<AuthSession> register({
    required String name,
    required String email,
    required String password,
    String? language,
  }) async =>
      const AuthSession(
        user: user,
        tokens: AuthTokens(accessToken: 'access', refreshToken: 'refresh'),
      );
}

class _TodayRepository implements TodayRepository {
  _TodayRepository({this.reminderDoses = const []});

  final List<DoseProjection> reminderDoses;
  int reminderLoads = 0;

  @override
  Future<List<DoseProjection>> cachedReminderDoses() async => const [];

  @override
  Future<List<DoseProjection>> loadReminderDoses({int days = 30}) async {
    reminderLoads++;
    return reminderDoses;
  }

  @override
  Future<TodayLoadResult> loadToday() async =>
      const TodayLoadResult(groups: <TodayMemberGroup>[], isOffline: false);
}

class _FamilyRepository implements FamilyRepository {
  @override
  Future<List<FamilyMember>> listMembers() async => const [
        FamilyMember(
          id: 'member-1',
          name: 'Mother',
          relationship: 'mother',
          preferredLanguage: 'en',
          timezone: 'Asia/Dhaka',
        ),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Scheduler implements NotificationScheduler {
  List<DoseProjection>? reconciled;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> reconcile(List<DoseProjection> doses) async {
    reconciled = List<DoseProjection>.from(doses);
  }

}

DoseProjection _reminderDose() {
  final scheduled = DateTime.utc(2026, 9, 23, 14);
  return DoseProjection(
    id: 'dose-reminder',
    scheduleId: 'schedule-1',
    familyMemberId: 'member-1',
    memberMedicationId: 'med-1',
    medicationName: 'Metformin',
    strength: '500 mg',
    scheduledAt: scheduled,
    scheduledLocalDate: '2026-09-23',
    scheduledLocalTime: '20:00',
    timezone: 'Asia/Dhaka',
    quantityText: '1',
    unit: 'tablet',
    mealRelation: 'after_food',
    status: 'upcoming',
    effectiveReminderAt: scheduled,
  );
}

class _Transport implements SyncTransport {
  int calls = 0;
  Object? error;

  @override
  Future<DoseProjection> submit(SyncOperationEnvelope operation) async {
    calls++;
    if (error != null) throw error!;
    final scheduled = DateTime.utc(2026, 9, 23, 14);
    return DoseProjection(
      id: operation.doseId,
      scheduleId: 'schedule-1',
      familyMemberId: 'member-1',
      memberMedicationId: 'med-1',
      medicationName: 'Metformin',
      strength: '500 mg',
      scheduledAt: scheduled,
      scheduledLocalDate: '2026-09-23',
      scheduledLocalTime: '20:00',
      timezone: 'Asia/Dhaka',
      quantityText: '1',
      unit: 'tablet',
      mealRelation: 'after_food',
      status: 'taken',
      effectiveReminderAt: scheduled,
    );
  }
}

Future<void> _seed(AppDatabase db, String operationId) async {
  await db.customInsert(
    'INSERT INTO sync_operations '
    '(operation_id, dose_id, action, payload_json, created_at, '
    'attempt_count, terminal_failure) VALUES (?, ?, ?, ?, ?, 0, 0)',
    variables: [
      Variable<String>(operationId),
      Variable<String>('dose-$operationId'),
      const Variable<String>('taken'),
      Variable<String>(jsonEncode(<String, dynamic>{
        'client_action_id': operationId,
        'occurred_at': '2026-09-23T14:05:00Z',
      })),
      Variable<DateTime>(DateTime.utc(2026, 9, 23, 14, 5)),
    ],
  );
}

void main() {
  testWidgets('authenticated restore and app resume drain queued actions',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final transport = _Transport();
    final todayRepository = _TodayRepository();
    final coordinator = SyncCoordinator(database: db, transport: transport);
    addTearDown(coordinator.dispose);
    await _seed(db, 'restore-action');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tokenStoreProvider.overrideWithValue(_TokenStore()),
          authRepositoryProvider.overrideWithValue(_AuthRepository()),
          prescriptionImagePickerProvider.overrideWithValue(FakeImagePicker()),
          todayRepositoryProvider.overrideWithValue(todayRepository),
          syncCoordinatorProvider.overrideWithValue(coordinator),
        ],
        child: const FamilyMedApp(locale: Locale('en')),
      ),
    );
    await tester.pumpAndSettle();

    expect(transport.calls, 1);
    expect(todayRepository.reminderLoads, 1);

    await _seed(db, 'resume-action');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(transport.calls, 2);
    expect(todayRepository.reminderLoads, 2);
  });

  for (final signedIn in [true, false]) {
    testWidgets(
        'a reminder tap that starts the app '
        '${signedIn ? 'opens its dose' : 'is dropped when signed out'}',
        (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final sync = SyncCoordinator(database: db, transport: _Transport());
      addTearDown(sync.dispose);
      // The tap is known before the session is restored, as on a cold start.
      final taps = NotificationTapEvents()..notifyDoseTapped('dose-reminder');
      addTearDown(taps.dispose);
      final tokens = _TokenStore();
      if (!signedIn) tokens.tokens = null;
      final container = ProviderContainer(
        overrides: [
          tokenStoreProvider.overrideWithValue(tokens),
          authRepositoryProvider.overrideWithValue(_AuthRepository()),
          prescriptionImagePickerProvider.overrideWithValue(FakeImagePicker()),
          todayRepositoryProvider.overrideWithValue(_TodayRepository()),
          familyRepositoryProvider.overrideWithValue(_FamilyRepository()),
          syncCoordinatorProvider.overrideWithValue(sync),
          notificationSchedulerProvider.overrideWithValue(_Scheduler()),
          notificationTapEventsProvider.overrideWithValue(taps),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const FamilyMedApp(locale: Locale('en')),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        container.read(routerProvider).state.uri.toString(),
        signedIn ? '/today?dose=dose-reminder' : '/welcome',
      );
    });
  }

  testWidgets('terminal sync failure is visible to the caregiver', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final transport = _Transport()
      ..error = const ApiError(
        code: 'VALIDATION_ERROR',
        message: 'invalid action',
        statusCode: 422,
      );
    final coordinator = SyncCoordinator(database: db, transport: transport);
    addTearDown(coordinator.dispose);
    await _seed(db, 'terminal-action');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tokenStoreProvider.overrideWithValue(_TokenStore()),
          authRepositoryProvider.overrideWithValue(_AuthRepository()),
          prescriptionImagePickerProvider.overrideWithValue(FakeImagePicker()),
          todayRepositoryProvider.overrideWithValue(_TodayRepository()),
          syncCoordinatorProvider.overrideWithValue(coordinator),
        ],
        child: const FamilyMedApp(locale: Locale('en')),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('could not be saved'),
      findsOneWidget,
    );
  });
  testWidgets('reminder refresh clears notifications for an empty server feed',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final coordinator = SyncCoordinator(
      database: db,
      transport: _Transport(),
    );
    addTearDown(coordinator.dispose);
    final todayRepository = _TodayRepository();
    final scheduler = _Scheduler();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tokenStoreProvider.overrideWithValue(_TokenStore()),
          authRepositoryProvider.overrideWithValue(_AuthRepository()),
          prescriptionImagePickerProvider.overrideWithValue(FakeImagePicker()),
          todayRepositoryProvider.overrideWithValue(todayRepository),
          syncCoordinatorProvider.overrideWithValue(coordinator),
          notificationSchedulerProvider.overrideWithValue(scheduler),
        ],
        child: const FamilyMedApp(locale: Locale('en')),
      ),
    );
    await tester.pumpAndSettle();

    expect(todayRepository.reminderLoads, 1);
    expect(scheduler.reconciled, isEmpty);
  });

  testWidgets('logout cancels medication notifications from the previous account',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final coordinator = SyncCoordinator(
      database: db,
      transport: _Transport(),
    );
    addTearDown(coordinator.dispose);
    final scheduler = _Scheduler();
    final todayRepository = _TodayRepository(
      reminderDoses: [_reminderDose()],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tokenStoreProvider.overrideWithValue(_TokenStore()),
          authRepositoryProvider.overrideWithValue(_AuthRepository()),
          prescriptionImagePickerProvider.overrideWithValue(FakeImagePicker()),
          todayRepositoryProvider.overrideWithValue(todayRepository),
          syncCoordinatorProvider.overrideWithValue(coordinator),
          notificationSchedulerProvider.overrideWithValue(scheduler),
        ],
        child: const FamilyMedApp(locale: Locale('en')),
      ),
    );
    await tester.pumpAndSettle();

    expect(scheduler.reconciled?.map((dose) => dose.id), <String>['dose-reminder']);

    await ProviderScope.containerOf(
      tester.element(find.byType(FamilyMedApp)),
    ).read(authControllerProvider.notifier).logout();
    await tester.pumpAndSettle();

    expect(scheduler.reconciled, isEmpty);
  });

}
