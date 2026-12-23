// Overflow matrix: each screen at 360x640 with 1.5x text, English and Bangla.
// Any RenderFlex overflow or thrown exception fails the test.
import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:familymed/core/database/app_database.dart';
import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_check_card.dart';
import 'package:familymed/core/sync/sync_coordinator.dart';
import 'package:familymed/features/account/presentation/about_card.dart';
import 'package:familymed/features/auth/presentation/login_screen.dart';
import 'package:familymed/features/auth/presentation/register_screen.dart';
import 'package:familymed/features/doses/data/dose_repository.dart';
import 'package:familymed/features/doses/presentation/dose_action_screen.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/family/presentation/add_family_member_screen.dart';
import 'package:familymed/features/family/presentation/edit_family_member_screen.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/data/medicine_search_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/medications/presentation/add_manual_medication_screen.dart';
import 'package:familymed/features/medications/presentation/edit_medication_screen.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/today_member_group.dart';
import 'package:familymed/features/today/presentation/today_screen.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _longName = 'Grandmother Rahima Khatun Begum Ahmed Sherif Chowdhury';
const _longMedicine = 'Amlodipine Besylate Extended Release Tablets Ultra';

// ---- harness ---------------------------------------------------------------

Widget _app(Locale locale, Widget home, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          size: const Size(360, 640),
          textScaler: const TextScaler.linear(1.5),
        ),
        child: child!,
      ),
      home: home,
    ),
  );
}

Future<void> _pumpScreen(
  WidgetTester tester,
  Locale locale,
  Widget home, {
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(_app(locale, home, overrides: overrides));
  // Bounded pumps: spinners and timers never settle.
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
  // Guard against a silently failed build: the screen must have rendered.
  expect(find.byType(Scaffold), findsWidgets);
}

const _locales = [Locale('en'), Locale('bn')];

// ---- fakes -----------------------------------------------------------------

DoseProjection _dose(String id, String member, String medicine, String status,
    {String? memberName}) {
  return DoseProjection(
    id: id,
    scheduleId: 'schedule-$id',
    familyMemberId: member,
    familyMemberName: memberName,
    memberMedicationId: 'med-$id',
    medicationName: medicine,
    strength: '500 mg',
    scheduledAt: DateTime.utc(2026, 12, 23, 2),
    scheduledLocalDate: '2026-12-23',
    scheduledLocalTime: '08:00',
    timezone: 'Asia/Dhaka',
    quantityText: '1',
    unit: 'tablet',
    mealRelation: 'after_food',
    status: status,
    effectiveReminderAt: DateTime.utc(2026, 12, 23, 2),
  );
}

class _FakeToday implements TodayRepository {
  _FakeToday(this.result);
  final TodayLoadResult result;

  @override
  Future<TodayLoadResult> loadToday() async => result;

  @override
  Future<List<DoseProjection>> loadReminderDoses({int days = 30}) async =>
      const [];

  @override
  Future<List<DoseProjection>> cachedReminderDoses() async => const [];
}

TodayLoadResult _busyToday() {
  const statuses = ['taken', 'skipped', 'missed', 'pending', 'snoozed'];
  final groups = <TodayMemberGroup>[];
  for (var m = 0; m < 3; m++) {
    final name = m == 0 ? _longName : 'Member ${m + 1}';
    final doses = [
      for (var d = 0; d < statuses.length; d++)
        _dose('m$m-d$d', 'member-$m', _longMedicine, statuses[d],
            memberName: name),
    ];
    groups.add(TodayMemberGroup(
      memberId: 'member-$m',
      name: name,
      relationship: 'mother',
      localDate: '2026-12-23',
      timezone: 'Asia/Dhaka',
      takenCount: 1,
      totalCount: doses.length,
      doses: doses,
    ));
  }
  return TodayLoadResult(isOffline: true, groups: groups);
}

class _FakeFamily implements FamilyRepository {
  @override
  Future<List<FamilyMember>> listMembers() async => const [];

  @override
  Future<FamilyMember> createMember({
    required String name,
    required String relationship,
    DateTime? dateOfBirth,
    required String preferredLanguage,
    required String timezone,
  }) async =>
      throw UnimplementedError();

  @override
  Future<FamilyMember> getMember(String id) async => const FamilyMember(
        id: 'member-1',
        name: _longName,
        relationship: 'grandmother',
        preferredLanguage: 'bn',
        timezone: 'Asia/Dhaka',
      );

  @override
  Future<FamilyMember> updateMember(
    String id, {
    String? name,
    String? relationship,
    DateTime? dateOfBirth,
    String? preferredLanguage,
    String? timezone,
  }) async =>
      throw UnimplementedError();
}

class _FakeMedications implements MedicationRepository {
  @override
  Future<List<MemberMedication>> listMedications(String memberId) async =>
      const [];

  @override
  Future<MemberMedication> createMedication(
    String memberId, {
    required String displayName,
    String? strength,
    String? dosageForm,
    required DateTime startDate,
    DateTime? endDate,
    String? creationId,
  }) async =>
      throw UnimplementedError();

  @override
  Future<MemberMedication> getMedication(String id) async => MemberMedication(
        id: id,
        familyMemberId: 'member-1',
        medicineMasterId: null,
        displayName: _longMedicine,
        strength: '10 mg',
        dosageForm: 'tablet',
        status: 'active',
        startDate: DateTime(2026, 12, 1),
        endDate: null,
      );

  @override
  Future<MemberMedication> updateMedication(
    String id, {
    String? displayName,
    String? strength,
    String? dosageForm,
    DateTime? startDate,
    DateTime? endDate,
  }) async =>
      throw UnimplementedError();
}

class _NoSearch implements MedicineSearchRepository {
  @override
  Future<List<MedicineSuggestion>> search(String query, {int limit = 10}) async =>
      const [];
}

class _ReadyDiagnostics implements ReminderDiagnostics {
  @override
  Future<ReminderStatus> status() async => const ReminderStatus(
        notificationsEnabled: false,
        exactAlarmsAllowed: false,
      );

  @override
  Future<void> openExactAlarmSettings() async {}

  @override
  Future<bool> sendTestReminder({required String title, required String body}) async =>
      true;
}

class _OfflineTransport implements SyncTransport {
  @override
  Future<DoseProjection> submit(SyncOperationEnvelope operation) {
    throw Exception('offline');
  }
}

class _NoopScheduler implements NotificationScheduler {
  @override
  Future<void> cancelDose(String doseId) async {}
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> reconcile(List<DoseProjection> doses) async {}
  @override
  Future<void> scheduleDose(DoseProjection dose) async {}
  @override
  Future<void> snoozeDose(DoseProjection dose) async {}
}

Future<DoseRepository> _doseRepository() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.customInsert(
    'INSERT INTO cached_doses '
    '(dose_id, schedule_id, member_id, medication_id, medication_name, '
    'strength, quantity_text, unit, meal_relation, scheduled_at, '
    'scheduled_local_date, scheduled_local_time, timezone, status, '
    'effective_reminder_at, updated_at) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    variables: [
      const Variable<String>('dose-1'),
      const Variable<String>('schedule-1'),
      const Variable<String>('member-1'),
      const Variable<String>('med-1'),
      const Variable<String>(_longMedicine),
      const Variable<String>('500 mg'),
      const Variable<String>('1'),
      const Variable<String>('tablet'),
      const Variable<String>('after_food'),
      Variable<DateTime>(DateTime.utc(2026, 12, 23, 14)),
      const Variable<String>('2026-12-23'),
      const Variable<String>('20:00'),
      const Variable<String>('Asia/Dhaka'),
      const Variable<String>('pending'),
      Variable<DateTime>(DateTime.utc(2026, 12, 23, 14)),
      Variable<DateTime>(DateTime.utc(2026, 12, 23, 13)),
    ],
  );
  return DoseRepository(
    database: db,
    syncCoordinator:
        SyncCoordinator(database: db, transport: _OfflineTransport()),
    notificationScheduler: _NoopScheduler(),
    idFactory: () => 'action-1',
  );
}

// ---- matrix ----------------------------------------------------------------

void main() {
  for (final locale in _locales) {
    final tag = locale.languageCode;

    testWidgets('Today busy state fits ($tag)', (tester) async {
      await _pumpScreen(
        tester,
        locale,
        const TodayScreen(),
        overrides: [
          todayRepositoryProvider
              .overrideWithValue(_FakeToday(_busyToday())),
        ],
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Dose action with long medicine name fits ($tag)',
        (tester) async {
      final repository = await _doseRepository();
      await _pumpScreen(
        tester,
        locale,
        DoseActionScreen(doseId: 'dose-1', repository: repository),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Me reminder check and about fit ($tag)', (tester) async {
      await _pumpScreen(
        tester,
        locale,
        const Scaffold(
          body: SingleChildScrollView(
            child: Column(children: [ReminderCheckCard(), AboutCard()]),
          ),
        ),
        overrides: [
          reminderDiagnosticsProvider.overrideWithValue(_ReadyDiagnostics()),
          reminderStatusProvider.overrideWith(
            (ref) async => const ReminderStatus(
              notificationsEnabled: false,
              exactAlarmsAllowed: false,
            ),
          ),
        ],
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Login fits ($tag)', (tester) async {
      await _pumpScreen(tester, locale, const LoginScreen());
      expect(tester.takeException(), isNull);
    });

    testWidgets('Register fits ($tag)', (tester) async {
      await _pumpScreen(tester, locale, const RegisterScreen());
      expect(tester.takeException(), isNull);
    });

    testWidgets('Add family member fits ($tag)', (tester) async {
      await _pumpScreen(
        tester,
        locale,
        const AddFamilyMemberScreen(),
        overrides: [
          familyRepositoryProvider.overrideWithValue(_FakeFamily()),
        ],
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Edit family member fits ($tag)', (tester) async {
      await _pumpScreen(
        tester,
        locale,
        const EditFamilyMemberScreen(memberId: 'member-1'),
        overrides: [
          familyRepositoryProvider.overrideWithValue(_FakeFamily()),
        ],
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Add medicine fits ($tag)', (tester) async {
      await _pumpScreen(
        tester,
        locale,
        const AddManualMedicationScreen(memberId: 'member-1'),
        overrides: [
          medicineSearchRepositoryProvider.overrideWithValue(_NoSearch()),
          medicationRepositoryProvider.overrideWithValue(_FakeMedications()),
        ],
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Edit medicine fits ($tag)', (tester) async {
      await _pumpScreen(
        tester,
        locale,
        const EditMedicationScreen(memberId: 'member-1', medicationId: 'med-1'),
        overrides: [
          medicineSearchRepositoryProvider.overrideWithValue(_NoSearch()),
          medicationRepositoryProvider.overrideWithValue(_FakeMedications()),
        ],
      );
      expect(tester.takeException(), isNull);
    });
  }
}
