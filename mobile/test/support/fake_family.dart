import 'package:familymed/app/app.dart';
import 'package:familymed/app/router.dart';
import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/auth/token_store.dart';
import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_background.dart';
import 'package:familymed/core/phone/phone_actions.dart';
import 'package:familymed/core/sync/sync_coordinator.dart';
import 'package:familymed/features/family/data/care_inbox.dart';
import 'package:familymed/features/family/data/sharing_repository.dart';
import 'package:familymed/features/family/domain/family_circle.dart';
import 'package:familymed/features/today/data/screen_choice.dart';
import 'package:familymed/features/account/data/account_repository.dart';
import 'package:familymed/features/auth/data/auth_repository.dart';
import 'package:familymed/features/auth/domain/auth_session.dart';
import 'package:familymed/features/auth/domain/current_user.dart';
import 'package:familymed/features/doses/data/dose_repository.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/history/data/history_repository.dart';
import 'package:familymed/features/history/domain/member_history.dart';
import 'package:familymed/features/medications/data/medication_lifecycle_repository.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/data/medicine_search_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/prescriptions/data/prescription_image_picker.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/data/prescription_temp_store.dart';
import 'package:familymed/features/prescriptions/ocr/prescription_text_reader.dart';
import 'package:familymed/features/schedules/data/notification_preference_repository.dart';
import 'package:familymed/features/schedules/data/schedule_repository.dart';
import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/today_member_group.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/prescriptions/support/prescription_fakes.dart';

/// One family on a pretend server, behind every repository the screens use, so
/// tests can run the real app from tap to saved medicine.
class FakeFamily
    implements
        FamilyRepository,
        MedicationRepository,
        MedicationLifecycleRepository,
        ScheduleRepository,
        NotificationPreferenceRepository,
        TodayRepository,
        HistoryRepository,
        MedicineSearchRepository,
        DoseRepository,
        AccountRepository,
        NotificationScheduler,
        ReminderDiagnostics {
  FakeFamily({this.language = 'en'});

  String language;
  final members = <FamilyMember>[];
  final medicines = <MemberMedication>[];
  final schedules = <MedicationSchedule>[];
  final doses = <DoseProjection>[];
  final remindersOn = <String>{};
  List<MedicineSuggestion> suggestions = const [];

  /// Every change that reached the server or the phone's queue, in order.
  final log = <String>[];

  bool offline = false;

  /// What the signed-in account may do.
  String myRole = 'owner';

  /// Fails the next calls whose name is a key, that many times.
  final failures = <String, int>{};

  bool notificationsAllowed = true;
  bool onTimeAllowed = true;

  void _reach(String call) {
    final left = failures[call] ?? 0;
    if (left > 0) failures[call] = left - 1;
    if (offline || left > 0) {
      throw const ApiError(code: 'NETWORK_ERROR', message: 'Offline');
    }
  }

  // ---- building a situation ----

  FamilyMember addMember(
    String name, {
    String relationship = 'mother',
    String timezone = 'Asia/Dhaka',
    String? ownPhone,
    String? alertUserId,
    int? alertAfterMinutes,
  }) {
    final member = FamilyMember(
      familyId: 'family-1',
      linkedUserId: ownPhone,
      alertUserId: alertUserId,
      alertAfterMinutes: alertAfterMinutes,
      id: 'member-${members.length + 1}',
      name: name,
      relationship: relationship,
      preferredLanguage: 'bn',
      timezone: timezone,
    );
    members.add(member);
    return member;
  }

  MemberMedication addMedicine(
    FamilyMember member,
    String name, {
    String? strength,
    String status = 'active',
    List<String> times = const ['08:00'],
    ScheduleRepeat repeat = const ScheduleRepeat(),
    String? instruction,
    DateTime? endDate,
    MedicineStock? stock,
  }) {
    final medicine = MemberMedication(
      stock: stock,
      id: 'med-${medicines.length + 1}',
      familyMemberId: member.id,
      medicineMasterId: null,
      displayName: name,
      strength: strength,
      dosageForm: 'Tablet',
      status: status,
      startDate: DateTime(2026, 12),
      endDate: endDate,
    );
    medicines.add(medicine);
    if (status != 'draft') {
      schedules.add(
        MedicationSchedule(
          id: 'schedule-${medicine.id}',
          memberMedicationId: medicine.id,
          rawInstruction: instruction,
          mealRelation: 'after_food',
          timezone: member.timezone,
          startDate: DateTime(2026, 12),
          endDate: endDate,
          repeat: repeat,
          status: status,
          times: [
            for (final (index, time) in times.indexed)
              ScheduleTimeEntry(
                id: '$index',
                period: 'morning',
                localTime: time,
                quantityText: '1',
                unit: 'tablet',
                sortOrder: index,
              ),
          ],
        ),
      );
    }
    return medicine;
  }

  /// A dose [fromNow] minutes away; negative is in the past.
  DoseProjection addDose(
    MemberMedication medicine,
    int fromNow, {
    String status = 'pending',
    String localTime = '08:00',
    String? answeredBy,
  }) {
    final at = DateTime.now().toUtc().add(Duration(minutes: fromNow));
    final dose = DoseProjection(
      id: 'dose-${doses.length + 1}',
      scheduleId: 'schedule-${medicine.id}',
      familyMemberId: medicine.familyMemberId,
      familyMemberName: members
          .firstWhere((m) => m.id == medicine.familyMemberId)
          .name,
      memberMedicationId: medicine.id,
      medicationName: medicine.displayName,
      strength: medicine.strength,
      scheduledAt: at,
      scheduledLocalDate: at
          .add(const Duration(hours: 6))
          .toIso8601String()
          .substring(0, 10),
      scheduledLocalTime: localTime,
      timezone: 'Asia/Dhaka',
      quantityText: '1',
      unit: 'tablet',
      mealRelation: 'after_food',
      status: status,
      answeredByUserId: answeredBy == null ? null : 'user-2',
      answeredByName: answeredBy,
      takenAt: status == 'taken' ? at : null,
      snoozedUntil: null,
      effectiveReminderAt: at,
    );
    doses.add(dose);
    return dose;
  }

  String statusOf(DoseProjection dose) =>
      doses.firstWhere((item) => item.id == dose.id).status;

  void _setStatus(Iterable<String> ids, String status, {DateTime? until}) {
    for (final (index, dose) in doses.indexed) {
      if (!ids.contains(dose.id)) continue;
      doses[index] = DoseProjection(
        id: dose.id,
        scheduleId: dose.scheduleId,
        familyMemberId: dose.familyMemberId,
        familyMemberName: dose.familyMemberName,
        memberMedicationId: dose.memberMedicationId,
        medicationName: dose.medicationName,
        strength: dose.strength,
        scheduledAt: dose.scheduledAt,
        scheduledLocalDate: dose.scheduledLocalDate,
        scheduledLocalTime: dose.scheduledLocalTime,
        timezone: dose.timezone,
        quantityText: dose.quantityText,
        unit: dose.unit,
        mealRelation: dose.mealRelation,
        status: status,
        snoozedUntil: until,
        effectiveReminderAt: until ?? dose.scheduledAt,
      );
    }
  }

  // ---- family ----

  @override
  Future<List<FamilyMember>> listMembers() async {
    _reach('listMembers');
    return [...members];
  }

  @override
  Future<FamilyMember> getMember(String id) async {
    _reach('getMember');
    return members.firstWhere((member) => member.id == id);
  }

  @override
  Future<FamilyMember> createMember({
    required String name,
    required String relationship,
    DateTime? dateOfBirth,
    required String preferredLanguage,
    required String timezone,
  }) async {
    _reach('createMember');
    log.add('person $name $relationship $timezone');
    return addMember(name, relationship: relationship, timezone: timezone);
  }

  @override
  Future<FamilyMember> updateMember(
    String id, {
    String? name,
    String? relationship,
    DateTime? dateOfBirth,
    String? preferredLanguage,
    String? timezone,
  }) async {
    _reach('updateMember');
    final index = members.indexWhere((member) => member.id == id);
    final old = members[index];
    return members[index] = FamilyMember(
      id: id,
      name: name ?? old.name,
      relationship: relationship ?? old.relationship,
      preferredLanguage: preferredLanguage ?? old.preferredLanguage,
      timezone: timezone ?? old.timezone,
    );
  }

  // ---- medicines ----

  @override
  Future<List<MemberMedication>> listMedications(String memberId) async {
    _reach('listMedications');
    return medicines.where((m) => m.familyMemberId == memberId).toList();
  }

  @override
  Future<MemberMedication> getMedication(String id) async {
    _reach('getMedication');
    return medicines.firstWhere(
      (medicine) => medicine.id == id,
      orElse: () => throw const ApiError(
        code: 'NOT_FOUND',
        message: 'Missing',
        statusCode: 404,
      ),
    );
  }

  @override
  Future<MemberMedication> createMedication(
    String memberId, {
    required String displayName,
    String? strength,
    String? dosageForm,
    required DateTime startDate,
    DateTime? endDate,
    String? creationId,
  }) async {
    _reach('createMedication');
    final known = medicines.where((m) => m.id == creationId).firstOrNull;
    if (known != null) return known;
    log.add('medicine $displayName');
    final medicine = MemberMedication(
      id: creationId ?? 'med-${medicines.length + 1}',
      familyMemberId: memberId,
      medicineMasterId: null,
      displayName: displayName,
      strength: strength,
      dosageForm: dosageForm,
      status: 'draft',
      startDate: startDate,
      endDate: endDate,
    );
    medicines.add(medicine);
    return medicine;
  }

  MemberMedication _changeMedicine(
    String id, {
    String? name,
    String? strength,
    String? form,
    String? status,
    DateTime? start,
    DateTime? end,
    bool clearEnd = false,
    MedicineStock? Function()? stock,
  }) {
    final index = medicines.indexWhere((medicine) => medicine.id == id);
    final old = medicines[index];
    return medicines[index] = MemberMedication(
      id: id,
      familyMemberId: old.familyMemberId,
      medicineMasterId: null,
      displayName: name ?? old.displayName,
      strength: strength ?? old.strength,
      dosageForm: form ?? old.dosageForm,
      status: status ?? old.status,
      startDate: start ?? old.startDate,
      endDate: clearEnd ? null : end ?? old.endDate,
      stock: stock == null ? old.stock : stock(),
    );
  }

  @override
  Future<MemberMedication> updateMedication(
    String id, {
    String? displayName,
    String? strength,
    String? dosageForm,
    DateTime? startDate,
    DateTime? endDate,
    bool clearEndDate = false,
  }) async {
    _reach('updateMedication');
    log.add('details $displayName');
    return _changeMedicine(
      id,
      name: displayName,
      strength: strength,
      form: dosageForm,
      start: startDate,
      end: endDate,
      clearEnd: clearEndDate,
    );
  }

  @override
  Future<MemberMedication> countStock(
    String id,
    double quantity,
    String unit,
  ) async {
    _reach('countStock');
    log.add('counted $quantity $unit');
    return _changeMedicine(
      id,
      stock: () => MedicineStock(unit: unit, left: quantity),
    );
  }

  @override
  Future<MemberMedication> stopCountingStock(String id) async {
    _reach('countStock');
    log.add('stopped counting');
    return _changeMedicine(id, stock: () => null);
  }

  @override
  Future<List<RunningLow>> runningLow() async {
    _reach('runningLow');
    return [
      for (final item in medicines)
        if (item.stock?.buySoon ?? false)
          RunningLow(
            medicationId: item.id,
            memberId: item.familyMemberId,
            name: item.displayName,
            strength: item.strength,
            stock: item.stock!,
          ),
    ];
  }

  Future<MemberMedication> _lifecycle(String id, String status) async {
    _reach('lifecycle');
    log.add('$status ${medicines.firstWhere((m) => m.id == id).displayName}');
    return _changeMedicine(id, status: status);
  }

  @override
  Future<MemberMedication> pause(String medicationId) =>
      _lifecycle(medicationId, 'paused');

  @override
  Future<MemberMedication> resume(String medicationId) =>
      _lifecycle(medicationId, 'active');

  @override
  Future<MemberMedication> end(String medicationId) =>
      _lifecycle(medicationId, 'ended');

  @override
  Future<List<MedicineSuggestion>> search(
    String query, {
    int limit = 10,
  }) async {
    _reach('search');
    return suggestions
        .where(
          (item) =>
              item.brandName.toLowerCase().startsWith(query.toLowerCase()),
        )
        .toList();
  }

  // ---- routines ----

  @override
  Future<MedicationSchedule?> getCurrentSchedule(String medicationId) async {
    _reach('getCurrentSchedule');
    return schedules
        .where((schedule) => schedule.memberMedicationId == medicationId)
        .firstOrNull;
  }

  MedicationSchedule _schedule(
    String id,
    String medicationId,
    ScheduleDraft draft,
  ) {
    final name = medicines
        .firstWhere((medicine) => medicine.id == medicationId)
        .displayName;
    final times = [
      for (final time in draft.times)
        '${time.localTime}x${time.quantityText}${time.unit}',
    ].join(' ');
    final days = switch (draft.repeat.kind) {
      RepeatKind.daily => 'daily',
      RepeatKind.weekdays =>
        'on ${(draft.repeat.weekdays.toList()..sort()).join(',')}',
      RepeatKind.interval => 'every ${draft.repeat.intervalDays}',
    };
    log.add('routine $name $times ${draft.mealRelation} $days');
    return MedicationSchedule(
      id: id,
      memberMedicationId: medicationId,
      rawInstruction: draft.rawInstruction,
      mealRelation: draft.mealRelation,
      timezone: draft.timezone,
      startDate: draft.startDate,
      endDate: draft.endDate,
      repeat: draft.repeat,
      status: 'active',
      times: [
        for (final (index, time) in draft.times.indexed)
          ScheduleTimeEntry(
            id: '$index',
            period: time.period,
            localTime: time.localTime,
            quantityText: time.quantityText,
            unit: time.unit,
            sortOrder: index,
          ),
      ],
    );
  }

  @override
  Future<MedicationSchedule> createSchedule(
    String medicationId,
    ScheduleDraft draft,
  ) async {
    _reach('createSchedule');
    final schedule = _schedule('schedule-$medicationId', medicationId, draft);
    schedules.add(schedule);
    _changeMedicine(medicationId, status: 'active');
    return schedule;
  }

  @override
  Future<MedicationSchedule> updateSchedule(
    String scheduleId,
    ScheduleDraft draft,
  ) async {
    _reach('updateSchedule');
    final index = schedules.indexWhere((item) => item.id == scheduleId);
    return schedules[index] = _schedule(
      scheduleId,
      schedules[index].memberMedicationId,
      draft,
    );
  }

  @override
  Future<NotificationPreference> getPreference(String memberId) async {
    _reach('getPreference');
    return NotificationPreference(
      memberId: memberId,
      enabled: remindersOn.contains(memberId),
      defaultSnoozeMinutes: 15,
    );
  }

  @override
  Future<NotificationPreference> updatePreference(
    String memberId, {
    bool? enabled,
    int? defaultSnoozeMinutes,
  }) async {
    _reach('updatePreference');
    log.add('reminders ${enabled! ? 'on' : 'off'}');
    enabled ? remindersOn.add(memberId) : remindersOn.remove(memberId);
    return getPreference(memberId);
  }

  // ---- today and history ----

  Iterable<DoseProjection> _today(FamilyMember member) => doses.where(
    (dose) =>
        dose.familyMemberId == member.id &&
        dose.scheduledAt.isAfter(
          DateTime.now().subtract(const Duration(hours: 20)),
        ),
  );

  @override
  Future<TodayLoadResult> loadToday() async => TodayLoadResult(
    isOffline: offline,
    groups: [
      for (final member in members)
        TodayMemberGroup(
          memberId: member.id,
          name: member.name,
          relationship: member.relationship,
          localDate: '2026-12-24',
          timezone: member.timezone,
          myRole: myRole,
          hasOwnPhone:
              member.linkedUserId != null && member.linkedUserId != 'user-1',
          takenCount: _today(member).where((d) => d.status == 'taken').length,
          totalCount: _today(member).length,
          doses: _today(member).toList(),
        ),
    ],
  );

  @override
  Future<List<DoseProjection>> loadReminderDoses({int days = 30}) async {
    _reach('loadReminderDoses');
    return cachedReminderDoses();
  }

  @override
  Future<List<DoseProjection>> cachedReminderDoses() async => doses
      .where((dose) => dose.effectiveReminderAt.isAfter(DateTime.now()))
      .toList();

  @override
  Future<MemberHistory> load(
    String memberId, {
    DateTime? from,
    DateTime? to,
  }) async {
    _reach('history');
    final byDay = <String, List<HistoryDose>>{};
    for (final dose in doses.where((d) => d.familyMemberId == memberId)) {
      (byDay[dose.scheduledLocalDate] ??= []).add(
        HistoryDose(dose: dose, events: const []),
      );
    }
    final today = DateTime.now().toUtc().add(const Duration(hours: 6));
    return MemberHistory(
      memberId: memberId,
      memberName: members.firstWhere((m) => m.id == memberId).name,
      timezone: 'Asia/Dhaka',
      fromDate: '2026-11-25',
      toDate: today.toIso8601String().substring(0, 10),
      markedAdherencePercentage: null,
      days: [
        for (final MapEntry(:key, :value) in byDay.entries)
          HistoryDay(localDate: key, doses: value),
      ],
    );
  }

  // ---- answers: these are queued on the phone, so they work offline ----

  Future<void> _record(String what, List<String> ids, DateTime at) async {
    if ((failures['dose'] ?? 0) > 0) {
      failures['dose'] = failures['dose']! - 1;
      throw StateError('The phone could not save the answer');
    }
    final minutes = DateTime.now().toUtc().difference(at).inMinutes;
    log.add('$what ${ids.join('+')} ${minutes}m ago');
  }

  @override
  Future<void> markTaken(String doseId, {required DateTime occurredAt}) =>
      markAllTaken([doseId], occurredAt: occurredAt);

  @override
  Future<void> markAllTaken(
    List<String> doseIds, {
    required DateTime occurredAt,
  }) async {
    await _record('taken', doseIds, occurredAt);
    _setStatus(doseIds, 'taken');
  }

  @override
  Future<void> skip(String doseId, {required DateTime occurredAt}) async {
    await _record('skipped', [doseId], occurredAt);
    _setStatus([doseId], 'skipped');
  }

  @override
  Future<void> snoozeAll(
    List<String> doseIds, {
    required DateTime occurredAt,
    required DateTime snoozedUntil,
  }) async {
    await _record('snoozed', doseIds, occurredAt);
    _setStatus(doseIds, 'snoozed', until: snoozedUntil);
  }

  @override
  Future<void> reopen(
    List<String> doseIds, {
    required DateTime occurredAt,
  }) async {
    await _record('reopened', doseIds, occurredAt);
    _setStatus(doseIds, 'pending');
  }

  @override
  Future<void> correct(
    String doseId, {
    required DateTime occurredAt,
    required String newStatus,
    required DateTime effectiveAt,
    String? reason,
    DoseProjection? historyDose,
  }) async {
    await _record('corrected $newStatus', [doseId], effectiveAt);
    _setStatus([doseId], newStatus);
  }

  // ---- account ----

  @override
  Future<CurrentUser> update({
    required String name,
    required String language,
  }) async {
    _reach('updateAccount');
    this.language = language;
    return user(name: name);
  }

  CurrentUser user({String name = 'Rafi Ahmed'}) => CurrentUser(
    id: 'user-1',
    name: name,
    email: 'rafi@example.com',
    preferredLanguage: language,
    timezone: 'Asia/Dhaka',
  );

  // ---- the phone's reminders ----

  List<DoseProjection> alarms = const [];
  int permissionRequests = 0;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return notificationsAllowed;
  }

  @override
  Future<void> turnOnNotifications() async {
    notificationsAllowed = true;
  }

  @override
  Future<void> reconcile(List<DoseProjection> doses) async => alarms = doses;

  @override
  Future<ReminderStatus> status() async => ReminderStatus(
    notificationsEnabled: notificationsAllowed,
    exactAlarmsAllowed: onTimeAllowed,
  );

  @override
  Future<void> openExactAlarmSettings() async => onTimeAllowed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeTokens implements TokenStore {
  FakeTokens({bool signedIn = true})
    : tokens = signedIn
          ? const AuthTokens(accessToken: 'access', refreshToken: 'refresh')
          : null;

  AuthTokens? tokens;

  @override
  Future<void> clear() async => tokens = null;

  @override
  Future<AuthTokens?> read() async => tokens;

  @override
  Future<void> write(AuthTokens value) async => tokens = value;
}

class FakeAuth implements AuthRepository {
  FakeAuth(this.family);

  final FakeFamily family;

  AuthSession get _session => AuthSession(
    user: family.user(),
    tokens: const AuthTokens(accessToken: 'access', refreshToken: 'refresh'),
  );

  @override
  Future<CurrentUser> me() async => family.user();

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async => _session;

  @override
  Future<AuthSession> register({
    required String name,
    required String email,
    required String password,
    String? language,
  }) async {
    // As on the server: a new account keeps the language it was made in.
    family.language = language ?? family.language;
    return _session;
  }

  @override
  Future<AuthSession> googleSignIn({
    required String idToken,
    String? language,
  }) async => _session;

  @override
  Future<void> linkGoogle({required String idToken}) async {}
}

class _NothingToSync implements SyncCoordinator {
  @override
  Future<void> drain() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Keeps photos where the test put them, without touching the disk.
class FakePhotoStore implements PrescriptionTempStore {
  final deleted = <String>[];

  @override
  Future<String> adopt(String sourcePath, String creationId) async =>
      sourcePath;

  @override
  Future<void> delete(String path) async => deleted.add(path);

  @override
  Future<void> clearStale() async {}
}

class FakeScreenChoice implements ScreenChoiceStore {
  bool? simple;

  @override
  Future<bool?> load() async => simple;

  @override
  Future<void> save(bool simple) async => this.simple = simple;
}

class FakePhone implements PhoneActions {
  final spoken = <String>[];
  final sent = <String>[];

  @override
  Future<bool> canSpeak(String languageCode) async => true;

  @override
  Future<void> speak(String text, String languageCode) async =>
      spoken.add(text);

  @override
  Future<void> stopSpeaking() async {}

  @override
  Future<void> sendText(String text) async => sent.add(text);
}

/// The accounts around the family. Rafi, "user-1", is signed in.
class FakeSharing implements SharingRepository {
  List<FamilyCircle> families = const [
    FamilyCircle(
      id: 'family-1',
      name: 'Rafi Ahmed',
      myRole: 'owner',
      people: [
        CirclePerson(userId: 'user-1', name: 'Rafi Ahmed', role: 'owner'),
      ],
    ),
  ];
  InvitationPreview? invitation;
  final log = <String>[];
  ApiError? error;

  void _do(String what) {
    if (error case final error?) throw error;
    log.add(what);
  }

  @override
  Future<List<FamilyCircle>> circles() async => families;

  @override
  Future<Invitation> invite(
    String familyId, {
    required String role,
    String? memberId,
  }) async {
    _do('invite $role ${memberId ?? '-'}');
    return Invitation(
      id: 'invitation-1',
      role: role,
      memberId: memberId,
      expiresAt: DateTime.now().add(const Duration(hours: 48)),
      code: 'K7QM-4TXH',
    );
  }

  @override
  Future<void> cancelInvitation(String familyId, String invitationId) async =>
      _do('cancel $invitationId');

  @override
  Future<InvitationPreview> preview(String code) async {
    if (invitation == null) {
      throw const ApiError(code: 'INVITATION_NOT_FOUND', message: 'Wrong');
    }
    return invitation!;
  }

  @override
  Future<void> accept(String code) async => _do('accept $code');

  @override
  Future<void> removePerson(String familyId, String userId) async =>
      _do('remove $userId');

  @override
  Future<void> handOver(String familyId, String userId) async =>
      _do('owner $userId');

  @override
  Future<void> setAlert(
    String memberId, {
    String? userId,
    int? afterMinutes,
  }) async => _do('alert $memberId $userId $afterMinutes');
}

/// The running app over a [FakeFamily].
class TestApp {
  TestApp({
    FakeFamily? family,
    FakePrescriptionRepository? prescriptions,
    FakeImagePicker? picker,
    FakeTextReader? reader,
    bool signedIn = true,
    List<Override> overrides = const [],
  }) : family = family ?? FakeFamily(),
       prescriptions = prescriptions ?? FakePrescriptionRepository(),
       picker = picker ?? FakeImagePicker(),
       reader = reader ?? FakeTextReader() {
    container = ProviderContainer(
      overrides: [
        tokenStoreProvider.overrideWithValue(FakeTokens(signedIn: signedIn)),
        authRepositoryProvider.overrideWithValue(FakeAuth(this.family)),
        familyRepositoryProvider.overrideWithValue(this.family),
        medicationRepositoryProvider.overrideWithValue(this.family),
        medicationLifecycleRepositoryProvider.overrideWithValue(this.family),
        medicineSearchRepositoryProvider.overrideWithValue(this.family),
        scheduleRepositoryProvider.overrideWithValue(this.family),
        notificationPreferenceRepositoryProvider.overrideWithValue(this.family),
        todayRepositoryProvider.overrideWithValue(this.family),
        historyRepositoryProvider.overrideWithValue(this.family),
        doseRepositoryProvider.overrideWithValue(this.family),
        accountRepositoryProvider.overrideWithValue(this.family),
        notificationSchedulerProvider.overrideWithValue(this.family),
        syncCoordinatorProvider.overrideWithValue(_NothingToSync()),
        syncEventsProvider.overrideWith((ref) => const Stream.empty()),
        prescriptionRepositoryProvider.overrideWithValue(this.prescriptions),
        prescriptionImagePickerProvider.overrideWithValue(this.picker),
        prescriptionTextReaderProvider.overrideWithValue(this.reader),
        prescriptionTempStoreProvider.overrideWithValue(photos),
        screenChoiceStoreProvider.overrideWithValue(screenChoice),
        phoneActionsProvider.overrideWithValue(phone),
        sharingRepositoryProvider.overrideWithValue(sharing),
        careInboxProvider.overrideWithValue(null),
        watchFamilyProvider.overrideWithValue(
          ({required on}) async => watching = on,
        ),
        ...overrides,
      ],
    );
  }

  final FakeFamily family;
  final FakePrescriptionRepository prescriptions;
  final FakeImagePicker picker;
  final FakeTextReader reader;
  final photos = FakePhotoStore();
  final screenChoice = FakeScreenChoice();
  final phone = FakePhone();
  final sharing = FakeSharing();
  late final ProviderContainer container;

  /// Whether Android was asked to look for news while the app is closed.
  bool? watching;

  String get path => container.read(routerProvider).state.uri.toString();

  void go(String location) => container.read(routerProvider).go(location);

  /// A phone of ordinary size, unless [size] and [textScale] say otherwise.
  Future<void> pump(
    WidgetTester tester, {
    String? at,
    Size size = const Size(400, 860),
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const FamilyMedApp(),
      ),
    );
    await tester.pumpAndSettle();
    if (at != null) {
      go(at);
      await tester.pumpAndSettle();
    }
  }
}

extension TapByKey on WidgetTester {
  Future<void> tapKey(String key) async {
    final finder = find.byKey(Key(key));
    await ensureVisible(finder);
    await pumpAndSettle();
    await tap(finder);
    await pumpAndSettle();
  }
}

/// Files the tests refer to but never read.
const photoPath = '/nowhere/photo.jpg';
