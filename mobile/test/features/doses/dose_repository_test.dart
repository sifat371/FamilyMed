import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:familymed/core/database/app_database.dart';
import 'package:familymed/core/notifications/flutter_notification_scheduler.dart';
import 'package:familymed/core/notifications/reminder_background.dart';
import 'package:familymed/core/sync/sync_coordinator.dart';
import 'package:familymed/features/doses/data/dose_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:flutter_test/flutter_test.dart';

class NeverSyncTransport implements SyncTransport {
  @override
  Future<DoseProjection> submit(SyncOperationEnvelope operation) async {
    throw Exception('offline');
  }
}

/// Records what the reminders would see at the moment they are refreshed.
class RecordingReminders {
  RecordingReminders(this._db);

  final AppDatabase _db;
  final List<Map<String, String>> seen = [];

  Future<void> refresh() async {
    final rows = await _db.select(_db.cachedDoses).get();
    seen.add({
      for (final row in rows)
        row.doseId:
            '${row.status} ${row.effectiveReminderAt.toUtc().toIso8601String()}',
    });
  }
}

Future<void> seedDose(AppDatabase db, {String id = 'dose-1', String userId = ''}) async {
  await db
      .into(db.cachedDoses)
      .insert(
        CachedDosesCompanion.insert(
          doseId: id,
          userId: Value<String>(userId),
          scheduleId: 'schedule-1',
          memberId: 'member-1',
          medicationId: 'med-1',
          medicationName: 'Metformin',
          strength: const Value<String?>('500 mg'),
          quantityText: '1',
          unit: 'tablet',
          mealRelation: const Value<String?>('after_food'),
          scheduledAt: DateTime.utc(2026, 9, 23, 14),
          scheduledLocalDate: '2026-09-23',
          scheduledLocalTime: '20:00',
          timezone: 'Asia/Dhaka',
          status: 'pending',
          effectiveReminderAt: DateTime.utc(2026, 9, 23, 14),
          updatedAt: DateTime.utc(2026, 9, 23, 13),
        ),
      );
}

void main() {
  test(
    'history snapshot does not overwrite an existing queued action',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await seedDose(db);
      final coordinator = SyncCoordinator(
        database: db,
        transport: NeverSyncTransport(),
      );
      addTearDown(coordinator.dispose);
      var sequence = 0;
      final repository = DoseRepository(
        database: db,
        syncCoordinator: coordinator,
        refreshReminders: () async {},
        idFactory: () => 'action-${++sequence}',
      );
      final historySnapshot = await repository.cachedDose('dose-1');
      final now = DateTime.now().toUtc();
      await repository.markTaken('dose-1', occurredAt: now);
      await repository.correct(
        'dose-1',
        occurredAt: now,
        newStatus: 'skipped',
        effectiveAt: now,
        historyDose: historySnapshot,
      );
      final actions = await db.select(db.syncOperations).get();
      final correction = actions.singleWhere(
        (item) => item.action == 'correct',
      );
      expect(
        (jsonDecode(correction.payloadJson) as Map)['_previous']['status'],
        'taken',
      );
      expect(actions, hasLength(2));
      expect((await repository.cachedDose('dose-1'))!.status, 'skipped');
    },
  );

  test(
    'mark taken updates cache immediately and queues one stable action',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await seedDose(db);
      final reminders = RecordingReminders(db);
      final coordinator = SyncCoordinator(
        database: db,
        transport: NeverSyncTransport(),
      );
      final repository = DoseRepository(
        database: db,
        syncCoordinator: coordinator,
        refreshReminders: reminders.refresh,
        idFactory: () => 'action-1',
      );

      await repository.markTaken(
        'dose-1',
        occurredAt: DateTime.utc(2026, 9, 23, 14, 5),
      );

      final dose = await (db.select(
        db.cachedDoses,
      )..where((row) => row.doseId.equals('dose-1'))).getSingle();
      final operations = await db.select(db.syncOperations).get();
      expect(dose.status, 'taken');
      expect(operations, hasLength(1));
      expect(operations.single.operationId, 'action-1');
      expect(
        operations.single.payloadJson,
        contains('"client_action_id":"action-1"'),
      );
      expect(reminders.seen.single['dose-1'], startsWith('taken'));
    },
  );

  test('snooze remains pending and reschedules notification', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await seedDose(db);
    final reminders = RecordingReminders(db);
    final coordinator = SyncCoordinator(
      database: db,
      transport: NeverSyncTransport(),
    );
    final repository = DoseRepository(
      database: db,
      syncCoordinator: coordinator,
      refreshReminders: reminders.refresh,
      idFactory: () => 'action-snooze',
    );
    final snoozedUntil = DateTime.utc(2026, 9, 23, 14, 20);

    await repository.snooze(
      'dose-1',
      occurredAt: DateTime.utc(2026, 9, 23, 14, 5),
      snoozedUntil: snoozedUntil,
    );

    final dose = await (db.select(
      db.cachedDoses,
    )..where((row) => row.doseId.equals('dose-1'))).getSingle();
    expect(dose.status, 'pending');
    expect(dose.snoozedUntil?.toUtc(), snoozedUntil);
    expect(reminders.seen.single['dose-1'], 'pending 2026-09-23T14:20:00.000Z');
  });

  test('skip updates cache and cancels notification', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await seedDose(db);
    final reminders = RecordingReminders(db);
    final coordinator = SyncCoordinator(
      database: db,
      transport: NeverSyncTransport(),
    );
    final repository = DoseRepository(
      database: db,
      syncCoordinator: coordinator,
      refreshReminders: reminders.refresh,
      idFactory: () => 'action-skip',
    );

    await repository.skip(
      'dose-1',
      occurredAt: DateTime.utc(2026, 9, 23, 14, 5),
    );

    final dose = await (db.select(
      db.cachedDoses,
    )..where((row) => row.doseId.equals('dose-1'))).getSingle();
    expect(dose.status, 'skipped');
    expect(reminders.seen.single['dose-1'], startsWith('skipped'));
  });

  group('a button on the reminder', () {
    late AppDatabase db;
    late RecordingReminders reminders;
    late DoseRepository repository;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      for (final id in ['dose-1', 'dose-2', 'dose-3']) {
        await seedDose(db, id: id, userId: 'user-1');
      }
      await seedDose(db, id: 'someone-else', userId: 'user-2');
      reminders = RecordingReminders(db);
      final sync = SyncCoordinator(
        database: db,
        transport: NeverSyncTransport(),
        userId: 'user-1',
      );
      addTearDown(sync.dispose);
      repository = DoseRepository(
        database: db,
        syncCoordinator: sync,
        refreshReminders: reminders.refresh,
        userId: 'user-1',
      );
    });

    Future<Map<String, String>> statuses() async => {
      for (final row in await db.select(db.cachedDoses).get())
        row.doseId: row.status,
    };

    test('All taken answers every listed dose once, even offline', () async {
      final now = DateTime.utc(2026, 9, 23, 14, 1);
      await applyReminderAction(
        repository,
        actionId: takenActionId,
        doseIds: ['dose-1', 'dose-2', 'unknown', 'someone-else'],
        now: now,
      );
      // Pressing it again on a repeat must not record a second dose.
      await applyReminderAction(
        repository,
        actionId: takenActionId,
        doseIds: ['dose-1', 'dose-2'],
        now: now,
      );
      expect(await statuses(), {
        'dose-1': 'taken',
        'dose-2': 'taken',
        'dose-3': 'pending',
        'someone-else': 'pending',
      });
      expect(await db.select(db.syncOperations).get(), hasLength(2));
      expect(reminders.seen, hasLength(1));
    });

    test('In 15 minutes moves the reminder and keeps the dose open', () async {
      await applyReminderAction(
        repository,
        actionId: snoozeActionId,
        doseIds: ['dose-1'],
        now: DateTime.utc(2026, 9, 23, 14, 1),
      );
      expect(
        reminders.seen.single['dose-1'],
        'pending 2026-09-23T14:16:00.000Z',
      );
    });

    test('an unknown button changes nothing', () async {
      await applyReminderAction(
        repository,
        actionId: null,
        doseIds: ['dose-1'],
        now: DateTime.utc(2026, 9, 23, 14, 1),
      );
      expect((await statuses())['dose-1'], 'pending');
    });
  });

  test('undo opens the doses again and queues it after the answer', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await seedDose(db);
    await seedDose(db, id: 'dose-2');
    final reminders = RecordingReminders(db);
    final coordinator = SyncCoordinator(
      database: db,
      transport: NeverSyncTransport(),
    );
    addTearDown(coordinator.dispose);
    var sequence = 0;
    final repository = DoseRepository(
      database: db,
      syncCoordinator: coordinator,
      refreshReminders: reminders.refresh,
      idFactory: () => 'action-${++sequence}',
    );
    final now = DateTime.now().toUtc();
    await repository.markAllTaken(['dose-1', 'dose-2'], occurredAt: now);
    await repository.reopen(['dose-1', 'dose-2'], occurredAt: now);

    // The reminders are set again for both.
    expect(
      reminders.seen.last.values,
      everyElement(startsWith('pending 2026-09-23T14:00')),
    );
    final undo = (await db.select(db.syncOperations).get())
        .where((item) => item.action == 'correct')
        .toList();
    expect(undo, hasLength(2));
    expect((jsonDecode(undo.first.payloadJson) as Map)['new_status'], 'pending');
  });

  test('a late reply to the answer does not bring back an undone dose', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await seedDose(db);
    final transport = _SlowTransport();
    final coordinator = SyncCoordinator(database: db, transport: transport);
    addTearDown(coordinator.dispose);
    var sequence = 0;
    final repository = DoseRepository(
      database: db,
      syncCoordinator: coordinator,
      refreshReminders: () async {},
      idFactory: () => 'action-${++sequence}',
    );
    transport.template = (await repository.cachedDose('dose-1'))!;
    final now = DateTime.now().toUtc();
    final taking = repository.markAllTaken(['dose-1'], occurredAt: now);
    await transport.started.future;
    final undoing = repository.reopen(['dose-1'], occurredAt: now);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    transport.release.complete();
    await taking;
    await undoing;
    await coordinator.drain();

    expect(transport.actions, ['taken', 'correct']);
    expect((await repository.cachedDose('dose-1'))!.status, 'pending');
    expect(await db.select(db.syncOperations).get(), isEmpty);
  });
}

class _SlowTransport implements SyncTransport {
  final started = Completer<void>();
  final release = Completer<void>();
  final List<String> actions = [];
  late DoseProjection template;

  @override
  Future<DoseProjection> submit(SyncOperationEnvelope operation) async {
    actions.add(operation.action);
    if (operation.action == 'correct') {
      return template.copyWith(status: 'pending');
    }
    started.complete();
    await release.future;
    return template.copyWith(status: 'taken');
  }
}
