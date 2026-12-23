import 'package:familymed/features/doses/data/dose_repository.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/today_member_group.dart';
import 'package:familymed/features/today/presentation/today_screen.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeTodayRepository implements TodayRepository {
  FakeTodayRepository(this.result);

  final TodayLoadResult result;

  @override
  Future<TodayLoadResult> loadToday() async => result;

  @override
  Future<List<DoseProjection>> loadReminderDoses({int days = 30}) async =>
      result.groups.expand((group) => group.doses).toList(growable: false);

  @override
  Future<List<DoseProjection>> cachedReminderDoses() async =>
      result.groups.expand((group) => group.doses).toList(growable: false);
}

DoseProjection dose({
  required String id,
  String? medicationId,
  required String name,
  required String status,
  required String localTime,
  DateTime? snoozedUntil,
  DateTime? effectiveReminderAt,
  DateTime? scheduledAt,
}) {
  return DoseProjection(
    id: id,
    scheduleId: 'schedule-$id',
    familyMemberId: 'member-1',
    memberMedicationId: medicationId ?? 'med-$id',
    medicationName: name,
    strength: name == 'Metformin' ? '500 mg' : '5 mg',
    scheduledAt: scheduledAt ?? DateTime.utc(2026, 9, 23, 2),
    scheduledLocalDate: '2026-09-23',
    scheduledLocalTime: localTime,
    timezone: 'Asia/Dhaka',
    quantityText: '1',
    unit: 'tablet',
    mealRelation: 'after_food',
    status: status,
    snoozedUntil: snoozedUntil,
    effectiveReminderAt:
        effectiveReminderAt ?? DateTime.utc(2026, 9, 23, 2),
  );
}

TodayLoadResult result({required bool offline}) {
  return TodayLoadResult(
    isOffline: offline,
    groups: [
      TodayMemberGroup(
        memberId: 'member-1',
        name: 'Amma',
        relationship: 'mother',
        localDate: '2026-09-23',
        timezone: 'Asia/Dhaka',
        takenCount: 2,
        totalCount: 3,
        doses: [
          dose(id: '1', name: 'Metformin', status: 'taken', localTime: '08:00'),
          dose(id: '2', name: 'Amlodipine', status: 'taken', localTime: '08:00'),
          dose(id: '3', name: 'Metformin', status: 'pending', localTime: '20:00'),
        ],
      ),
    ],
  );
}

Future<void> pumpToday(
  WidgetTester tester, {
  required TodayLoadResult loadResult,
  DoseRepository? doses,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        todayRepositoryProvider.overrideWithValue(FakeTodayRepository(loadResult)),
        if (doses != null) doseRepositoryProvider.overrideWithValue(doses),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: TodayScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

TodayLoadResult emptyResult() {
  return const TodayLoadResult(
    isOffline: false,
    groups: <TodayMemberGroup>[],
  );
}

void main() {
  testWidgets('renders family dose summary with text statuses', (tester) async {
    await pumpToday(tester, loadResult: result(offline: false));

    // Once with what is due now, once with the whole day.
    expect(find.text('Amma'), findsNWidgets(2));
    expect(find.text('Due now'), findsOneWidget);
    expect(find.text('2/3 taken'), findsOneWidget);
    expect(find.text('8:00 AM • Metformin 500 mg'), findsOneWidget);
    expect(find.text('8:00 AM • Amlodipine 5 mg'), findsOneWidget);
    expect(find.text('8:00 PM • Metformin 500 mg'), findsOneWidget);
    expect(find.byKey(const Key('takeDue-member-1')), findsOneWidget);
  });

  testWidgets('empty Today offers Family setup actions', (tester) async {
    await pumpToday(tester, loadResult: emptyResult());

    expect(find.text('No doses scheduled for today.'), findsOneWidget);
    expect(find.byKey(const Key('openFamilyButton')), findsOneWidget);
    expect(find.byKey(const Key('addFamilyMemberFromTodayButton')), findsOneWidget);
  });

  testWidgets('renders cached today with offline indicator', (tester) async {
    await pumpToday(tester, loadResult: result(offline: true));

    expect(find.text('Offline — showing saved doses'), findsOneWidget);
    expect(find.text('Amma'), findsNWidgets(2));
    expect(find.byKey(const Key('doseCard-3')), findsOneWidget);
  });

  testWidgets('snoozed dose explains effective reminder time', (tester) async {
    // 8:15 PM in Dhaka on a day that is still ahead.
    final day = DateTime.now().toUtc().add(const Duration(days: 2));
    final until = DateTime.utc(day.year, day.month, day.day, 14, 15);
    final snoozed = TodayLoadResult(
      isOffline: false,
      groups: [
        TodayMemberGroup(
          memberId: 'member-1',
          name: 'Amma',
          relationship: 'mother',
          localDate: '2026-09-23',
          timezone: 'Asia/Dhaka',
          takenCount: 0,
          totalCount: 1,
          doses: [
            dose(
              id: 'snoozed',
              name: 'Metformin',
              status: 'pending',
              localTime: '20:00',
              snoozedUntil: until,
              effectiveReminderAt: until,
            ),
          ],
        ),
      ],
    );

    await pumpToday(tester, loadResult: snoozed);

    expect(find.text('Snoozed until 8:15 PM'), findsOneWidget);
    expect(find.textContaining('8:00 PM • Metformin 500 mg'), findsOneWidget);
  });


  testWidgets('snoozed dose ordering matches its visible effective time',
      (tester) async {
    final ordered = TodayLoadResult(
      isOffline: false,
      groups: [
        TodayMemberGroup(
          memberId: 'member-1',
          name: 'Amma',
          relationship: 'mother',
          localDate: '2026-09-23',
          timezone: 'Asia/Dhaka',
          takenCount: 0,
          totalCount: 2,
          doses: [
            dose(
              id: 'later-scheduled',
              name: 'Amlodipine',
              status: 'pending',
              localTime: '20:10',
              effectiveReminderAt: DateTime.utc(2026, 9, 23, 14, 10),
            ),
            dose(
              id: 'earlier-snoozed',
              name: 'Metformin',
              status: 'pending',
              localTime: '20:00',
              snoozedUntil: DateTime.utc(2026, 9, 23, 14, 15),
              effectiveReminderAt: DateTime.utc(2026, 9, 23, 14, 15),
            ),
          ],
        ),
      ],
    );

    await pumpToday(tester, loadResult: ordered);

    final amlodipine = tester.getTopLeft(find.textContaining('Amlodipine 5 mg')).dy;
    final metformin = tester.getTopLeft(find.textContaining('Metformin 500 mg')).dy;
    expect(amlodipine, lessThan(metformin));
    // Its snooze is over, so it is simply due.
    expect(find.textContaining('Snoozed until'), findsNothing);
    expect(find.textContaining('8:00 PM • Metformin 500 mg'), findsOneWidget);
  });

  testWidgets('one tap answers everything due, and Undo opens it again', (
    tester,
  ) async {
    final doses = _RecordingDoses();
    await pumpToday(
      tester,
      loadResult: result(offline: false),
      doses: doses,
    );

    await tester.tap(find.byKey(const Key('takeDue-member-1')));
    await tester.pump();
    // Shown at once, before anything is saved.
    expect(find.text('3/3 taken'), findsOneWidget);
    expect(find.byKey(const Key('dueCard-member-1')), findsNothing);
    await tester.pumpAndSettle();
    expect(doses.taken, ['3']);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(doses.reopened, ['3']);
    expect(find.byKey(const Key('dueCard-member-1')), findsOneWidget);
  });

  testWidgets('several due medicines can be answered one by one', (
    tester,
  ) async {
    final doses = _RecordingDoses();
    await pumpToday(
      tester,
      loadResult: TodayLoadResult(
        isOffline: false,
        groups: [
          _group([
            dose(id: 'a', name: 'Napa', status: 'pending', localTime: '08:00'),
            dose(id: 'b', name: 'Seclo', status: 'pending', localTime: '08:00'),
          ]),
        ],
      ),
      doses: doses,
    );

    expect(find.text('Mark all as taken'), findsOneWidget);
    await tester.tap(find.byKey(const Key('takeDose-b')));
    await tester.pumpAndSettle();
    expect(doses.taken, ['b']);
  });

  testWidgets('one tap never records several doses of the same medicine', (
    tester,
  ) async {
    await pumpToday(
      tester,
      loadResult: TodayLoadResult(
        isOffline: false,
        groups: [
          _group([
            for (final (id, time) in [('a', '08:00'), ('b', '14:00')])
              dose(
                id: id,
                medicationId: 'napa',
                name: 'Napa',
                status: 'pending',
                localTime: time,
              ),
          ]),
        ],
      ),
    );
    expect(find.byKey(const Key('takeDue-member-1')), findsNothing);
    expect(find.byKey(const Key('takeDose-a')), findsOneWidget);
    expect(find.byKey(const Key('takeDose-b')), findsOneWidget);
  });

  testWidgets('says what comes next, and when the day is finished', (
    tester,
  ) async {
    final soon = DateTime.now().toUtc().add(const Duration(hours: 1));
    await pumpToday(
      tester,
      loadResult: TodayLoadResult(
        isOffline: false,
        groups: [
          _group([
            dose(
              id: 'a',
              name: 'Napa',
              status: 'upcoming',
              localTime: '08:00',
              effectiveReminderAt: soon,
              scheduledAt: soon,
            ),
          ]),
        ],
      ),
    );
    expect(find.byKey(const Key('nextDose')), findsOneWidget);
    expect(find.byKey(const Key('allDone')), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await pumpToday(
      tester,
      loadResult: TodayLoadResult(
        isOffline: false,
        groups: [
          _group([
            dose(id: 'a', name: 'Napa', status: 'taken', localTime: '08:00'),
          ]),
        ],
      ),
    );
    expect(find.byKey(const Key('allDone')), findsOneWidget);
  });

  testWidgets('a long list of taken doses folds and opens', (tester) async {
    await pumpToday(
      tester,
      loadResult: TodayLoadResult(
        isOffline: false,
        groups: [
          _group([
            for (var i = 1; i <= 5; i++)
              dose(
                id: '$i',
                name: 'Medicine$i',
                status: 'taken',
                localTime: '08:00',
              ),
          ]),
        ],
      ),
    );
    int shown() => find.textContaining(' 5 mg').evaluate().length;
    expect(shown(), lessThan(5));
    await tester.ensureVisible(find.byKey(const Key('showAllTaken')));
    await tester.tap(find.byKey(const Key('showAllTaken')));
    await tester.pumpAndSettle();
    expect(shown(), 5);
  });
}

TodayMemberGroup _group(List<DoseProjection> doses) => TodayMemberGroup(
  memberId: 'member-1',
  name: 'Amma',
  relationship: 'mother',
  localDate: '2026-09-23',
  timezone: 'Asia/Dhaka',
  takenCount: doses.where((dose) => dose.status == 'taken').length,
  totalCount: doses.length,
  doses: doses,
);

class _RecordingDoses implements DoseRepository {
  final List<String> taken = [];
  final List<String> reopened = [];

  @override
  Future<void> markAllTaken(
    List<String> doseIds, {
    required DateTime occurredAt,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    taken.addAll(doseIds);
  }

  @override
  Future<void> reopen(
    List<String> doseIds, {
    required DateTime occurredAt,
  }) async => reopened.addAll(doseIds);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
