// Draws the main screens to PNG files, to look at a design change in seconds:
//   flutter test tool/render_screens_test.dart
// Output: build/screens/. Not part of the test suite; it checks nothing.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:familymed/app/app_shell.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/auth/auth_state.dart';
import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_settings.dart';
import 'package:familymed/features/account/presentation/account_screen.dart';
import 'package:familymed/features/auth/domain/current_user.dart';
import 'package:familymed/features/auth/presentation/login_screen.dart';
import 'package:familymed/features/doses/data/dose_repository.dart';
import 'package:familymed/features/doses/presentation/dose_action_screen.dart';
import 'package:familymed/features/family/presentation/add_family_member_screen.dart';
import 'package:familymed/features/family/presentation/who_do_you_care_for_screen.dart';
import 'package:familymed/features/medications/presentation/add_manual_medication_screen.dart';
import 'package:familymed/features/schedules/data/schedule_repository.dart';
import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:familymed/features/schedules/presentation/set_routine_screen.dart';
import 'package:familymed/features/welcome/presentation/welcome_screen.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/family/presentation/family_list_screen.dart';
import 'package:familymed/features/family/presentation/member_profile_screen.dart';
import 'package:familymed/features/history/domain/member_history.dart';
import 'package:familymed/features/history/presentation/history_screen.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/today_member_group.dart';
import 'package:familymed/features/today/presentation/today_screen.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime.now();

DoseProjection _dose(
  String member,
  String name,
  String strength,
  int minutesFromNow,
  String status, {
  String unit = 'Tablet',
  String? meal = 'after_food',
  int? snoozedFor,
}) {
  final at = _now.add(Duration(minutes: minutesFromNow));
  final time =
      '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  final snooze = snoozedFor == null
      ? null
      : _now.add(Duration(minutes: snoozedFor));
  return DoseProjection(
    id: '$member-$name-$minutesFromNow',
    scheduleId: '$member-$name',
    familyMemberId: member,
    familyMemberName: member,
    memberMedicationId: name,
    medicationName: name,
    strength: strength,
    scheduledAt: at,
    scheduledLocalDate: at.toIso8601String().substring(0, 10),
    scheduledLocalTime: time,
    timezone: 'Asia/Dhaka',
    quantityText: '1',
    unit: unit,
    mealRelation: meal,
    status: status,
    snoozedUntil: snooze,
    effectiveReminderAt: snooze ?? at,
  );
}

TodayMemberGroup _group(String name, List<DoseProjection> doses) =>
    TodayMemberGroup(
      memberId: name,
      name: name,
      relationship: 'parent',
      localDate: '2026-12-24',
      timezone: 'Asia/Dhaka',
      takenCount: doses.where((dose) => dose.status == 'taken').length,
      totalCount: doses.length,
      doses: doses,
    );

List<TodayMemberGroup> _today(String amma, String abba) => [
  _group(amma, [
    _dose(amma, 'Metformin', '500 mg', -300, 'taken'),
    _dose(amma, 'Amlodipine', '5 mg', -299, 'taken'),
    _dose(amma, 'Napa', '500 mg', -3, 'pending'),
    _dose(
      amma,
      'Seclo',
      '20 mg',
      -3,
      'pending',
      unit: 'Capsule',
      meal: 'before_food',
    ),
    _dose(amma, 'Metformin', '500 mg', 240, 'upcoming'),
  ]),
  _group(abba, [
    for (var i = 0; i < 4; i++)
      _dose(abba, 'Losartan', '50 mg', -400 + i, 'taken'),
    _dose(abba, 'Ecosprin', '75 mg', -200, 'missed'),
    _dose(abba, 'Montair', '10 mg', 30, 'upcoming', meal: null),
  ]),
];

FamilyMember _member(String name, String relation) => FamilyMember(
  id: name,
  name: name,
  relationship: relation,
  preferredLanguage: 'bn',
  timezone: 'Asia/Dhaka',
);

MemberMedication _med(String name, String strength, String form, String s) =>
    MemberMedication(
      id: name,
      familyMemberId: 'm',
      medicineMasterId: null,
      displayName: name,
      strength: strength,
      dosageForm: form,
      status: s,
      startDate: _now,
      endDate: null,
    );

MemberHistory _history(String name) => MemberHistory(
  memberId: name,
  memberName: name,
  timezone: 'Asia/Dhaka',
  fromDate: '2026-11-25',
  toDate: _now.toIso8601String().substring(0, 10),
  markedAdherencePercentage: '86',
  days: [
    for (var d = 0; d < 7; d++)
      HistoryDay(
        localDate: _now
            .subtract(Duration(days: d))
            .toIso8601String()
            .substring(0, 10),
        doses: [
          HistoryDose(
            dose: _dose(name, 'Napa', '500 mg', -400, 'taken'),
            events: const [],
          ),
          HistoryDose(
            dose: _dose(
              name,
              'Seclo',
              '20 mg',
              -200,
              d == 2
                  ? 'missed'
                  : d == 4
                  ? 'skipped'
                  : 'taken',
            ),
            events: [
              if (d == 0)
                DoseHistoryEvent(
                  action: 'snoozed',
                  occurredAt: _now,
                  recordedAt: _now,
                  metadata: const {},
                ),
            ],
          ),
        ],
      ),
  ],
);

class _Auth extends StateNotifier<AuthState> implements AuthController {
  _Auth(String name)
    : super(
        AuthState.authenticated(
          CurrentUser(
            id: 'u',
            name: name,
            email: 'demo@example.com',
            preferredLanguage: 'bn',
            timezone: 'Asia/Dhaka',
          ),
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Doses implements DoseRepository {
  _Doses(this.dose);
  final DoseProjection dose;

  @override
  Future<DoseProjection?> cachedDose(String doseId) async => dose;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Schedules implements ScheduleRepository {
  @override
  Future<MedicationSchedule?> getCurrentSchedule(String id) async =>
      MedicationSchedule(
        id: 's',
        memberMedicationId: 'm',
        rawInstruction: '1 tab weekly',
        mealRelation: 'after_food',
        timezone: 'Asia/Dhaka',
        startDate: _now,
        repeat: const ScheduleRepeat(
          kind: RepeatKind.weekdays,
          weekdays: {1, 5},
        ),
        status: 'active',
        times: const [
          ScheduleTimeEntry(
            id: 't',
            period: 'morning',
            localTime: '08:00',
            quantityText: '1',
            unit: 'Tablet',
            sortOrder: 0,
          ),
        ],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Medications implements MedicationRepository {
  @override
  Future<MemberMedication> getMedication(String id) async =>
      _med('Alendronate', '70 mg', 'Tablet', 'active');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Diagnostics implements ReminderDiagnostics {
  @override
  Future<ReminderStatus> status() async => const ReminderStatus(
    notificationsEnabled: true,
    exactAlarmsAllowed: true,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _loadFonts() async {
  // The test runner sits somewhere under <flutter>/bin/cache.
  var cache = File(Platform.resolvedExecutable).parent;
  while (cache.path.split('/').last != 'cache') {
    cache = cache.parent;
  }
  final icons = File(
    '${cache.path}/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  final loader = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
  await loader.load();
  for (final family in ['Inter', 'HindSiliguri']) {
    final font = FontLoader(family);
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      font.addFont(rootBundle.load('assets/fonts/$family-$weight.ttf'));
    }
    await font.load();
  }
}

void main() {
  setUpAll(_loadFonts);

  for (final (language, small) in [
    ('en', false),
    ('bn', false),
    ('en', true),
    ('bn', true),
  ]) {
    // The small one is a 360x640 phone with text at 150%.
    final suffix = '$language${small ? '_small' : ''}';
    final bn = language == 'bn';
    final amma = bn ? 'আম্মা' : 'Amma';
    final abba = bn ? 'আব্বা' : 'Abba';
    final screens = <String, (String, Widget)>{
      'today': ('/today', const TodayScreen()),
      'family': ('/family', const FamilyListScreen()),
      'member': ('/family/m', const MemberProfileScreen(memberId: 'm')),
      'history': ('/history', const HistoryScreen()),
      'me': ('/me', const AccountScreen()),
      'dose': (
        '/doses/d',
        DoseActionScreen(
          doseId: 'd',
          repository: _Doses(_dose(amma, 'Napa', '500 mg', -3, 'pending')),
        ),
      ),
      'dose_taken': (
        '/doses/d',
        DoseActionScreen(
          doseId: 'd',
          repository: _Doses(_dose(amma, 'Napa', '500 mg', -3, 'taken')),
        ),
      ),
      'routine': (
        '/family/m/medications/x/routine',
        const SetRoutineScreen(memberId: 'm', medicationId: 'x'),
      ),
      'welcome': ('/x/edit', const WelcomeScreen()),
      'care_for': ('/x/edit', const WhoDoYouCareForScreen()),
      'add_member': ('/x/edit', const AddFamilyMemberScreen()),
      'add_medicine': (
        '/x/edit',
        const AddManualMedicationScreen(memberId: 'm'),
      ),
      'login': ('/x/edit', const LoginScreen()),
    };
    for (final MapEntry(key: name, value: (location, screen))
        in screens.entries) {
      testWidgets('$name $suffix', (tester) async {
        tester.view.physicalSize = small
            ? const Size(720, 1280)
            : const Size(780, 1688);
        if (small) {
          tester.platformDispatcher.textScaleFactorTestValue = 1.5;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        }
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final boundary = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith((ref) => _Auth('Rafi')),
              scheduleRepositoryProvider.overrideWithValue(_Schedules()),
              medicationRepositoryProvider.overrideWithValue(_Medications()),
              reminderDiagnosticsProvider.overrideWithValue(_Diagnostics()),
              reminderSettingsProvider.overrideWith(
                (ref) async => const ReminderSettings(),
              ),
              todayProvider.overrideWith(
                (ref) async => TodayLoadResult(
                  groups: _today(amma, abba),
                  isOffline: false,
                ),
              ),
              familyMembersProvider.overrideWith(
                (ref) async => [
                  _member(amma, 'parent'),
                  _member(abba, 'parent'),
                  _member(bn ? 'রাফি' : 'Rafi', 'child'),
                ],
              ),
              familyMemberProvider.overrideWith(
                (ref, id) async => _member(amma, 'parent'),
              ),
              memberMedicationsProvider.overrideWith(
                (ref, id) async => [
                  _med('Metformin', '500 mg', 'Tablet', 'active'),
                  _med('Seclo', '20 mg', 'Capsule', 'draft'),
                  _med('Losartan', '50 mg', 'Tablet', 'paused'),
                ],
              ),
              memberPrescriptionsProvider.overrideWith(
                (ref, id) async => const [],
              ),
              familyHistoryProvider.overrideWith(
                (ref) async => [_history(amma)],
              ),
            ],
            child: RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: FamilyMedTheme.light,
                locale: Locale(language),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: AppShell(location: location, child: screen),
              ),
            ),
          ),
        );
        await tester.runAsync(() async {
          for (final element in find.byType(Image).evaluate()) {
            await precacheImage((element.widget as Image).image, element);
          }
        });
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        await tester.runAsync(() async {
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await render.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('build/screens/${name}_$suffix.png')
            ..createSync(recursive: true)
            ..writeAsBytesSync(bytes!.buffer.asUint8List());
        });
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
