import 'package:drift/native.dart';
import 'package:familymed/app/app.dart';
import 'package:familymed/app/router.dart';
import 'package:familymed/core/database/app_database.dart';
import 'package:familymed/core/notifications/notification_providers.dart';
import 'package:familymed/core/sync/sync_coordinator.dart';
import 'package:familymed/features/doses/data/dose_repository.dart';
import 'package:familymed/features/history/data/history_repository.dart';
import 'package:familymed/features/history/domain/member_history.dart';
import 'package:familymed/features/history/presentation/correct_record_screen.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../core/notifications/notification_scheduler_test.dart'
    show FakeNotificationScheduler;
import '../../support/fake_family.dart';

class _HistoryServer implements HistoryRepository, SyncTransport {
  int loads = 0;
  int corrections = 0;
  bool failRefresh = false;
  DoseProjection dose = DoseProjection(
    id: 'historical-dose',
    scheduleId: 'schedule',
    familyMemberId: 'member-1',
    memberMedicationId: 'medicine',
    medicationName: 'History medicine',
    scheduledAt: DateTime.utc(2026, 9, 23, 2),
    scheduledLocalDate: '2026-09-23',
    scheduledLocalTime: '08:00',
    timezone: 'Asia/Dhaka',
    quantityText: '1',
    unit: 'tablet',
    status: 'taken',
    effectiveReminderAt: DateTime.utc(2026, 9, 23, 2),
  );

  @override
  Future<MemberHistory> load(
    String memberId, {
    DateTime? from,
    DateTime? to,
  }) async {
    loads++;
    if (failRefresh) throw Exception('History unavailable');
    return MemberHistory(
      memberId: memberId,
      memberName: 'Amma',
      timezone: 'Asia/Dhaka',
      fromDate: '2026-09-01',
      toDate: '2026-10-09',
      markedAdherencePercentage: null,
      days: [
        HistoryDay(
          localDate: '2026-09-23',
          doses: [HistoryDose(dose: dose, events: const [])],
        ),
      ],
    );
  }

  @override
  Future<DoseProjection> submit(SyncOperationEnvelope operation) async {
    expect(operation.action, 'correct');
    corrections++;
    dose = dose.copyWith(status: operation.payload['new_status'] as String);
    return dose;
  }
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  _HistoryServer server,
) async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final scheduler = FakeNotificationScheduler();
  final sync = SyncCoordinator(
    database: db,
    transport: server,
    userId: 'user-1',
  );
  addTearDown(sync.dispose);
  final family = FakeFamily()..addMember('Amma');
  final container = TestApp(
    family: family,
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      notificationSchedulerProvider.overrideWithValue(scheduler),
      syncCoordinatorProvider.overrideWithValue(sync),
      historyRepositoryProvider.overrideWithValue(server),
      doseRepositoryProvider.overrideWithValue(
        DoseRepository(
          database: db,
          syncCoordinator: sync,
          refreshReminders: () async {},
          userId: 'user-1',
        ),
      ),
    ],
  ).container;
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const FamilyMedApp(locale: Locale('en')),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  for (final path in ['/family/member-1/history']) {
    for (final save in [true, false]) {
      testWidgets(
        '$path correction ${save ? 'saves and refreshes' : 'cancels and returns'} through real routes',
        (tester) async {
          final server = _HistoryServer();
          final container = await _pump(tester, server);
          container.read(routerProvider).go(path);
          await tester.pumpAndSettle();
          final before = server.loads;
          await tester.ensureVisible(find.byTooltip('Correct record'));
          await tester.tap(find.byTooltip('Correct record'));
          await tester.pumpAndSettle();
          expect(find.byType(CorrectRecordScreen), findsOneWidget);
          if (save) {
            await tester.tap(find.byKey(const Key('correctNotTaken')));
            await tester.ensureVisible(find.text('Save correction'));
            await tester.tap(find.text('Save correction'));
          } else {
            await tester.tap(find.byType(BackButton));
          }
          await tester.pumpAndSettle();
          expect(find.byType(CorrectRecordScreen), findsNothing);
          expect(
            container
                .read(routerProvider)
                .routeInformationProvider
                .value
                .uri
                .path,
            path,
          );
          expect(server.loads, greaterThan(before));
          expect(server.corrections, save ? 1 : 0);
          expect(
            find.textContaining(save ? 'Not taken' : 'Taken'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'failed history refresh after correction offers retry without uncaught errors',
    (tester) async {
      final server = _HistoryServer();
      final container = await _pump(tester, server);
      container.read(routerProvider).go('/family/member-1/history');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Correct record'));
      await tester.pumpAndSettle();
      server.failRefresh = true;
      await tester.tap(find.byKey(const Key('correctNotTaken')));
      await tester.tap(find.text('Save correction'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Retry'), findsOneWidget);
      server.failRefresh = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Not taken'), findsOneWidget);
      expect(server.corrections, 1);
    },
  );
}
