import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:familymed/core/database/app_database.dart';
import 'package:familymed/core/sync/sync_coordinator.dart';
import 'package:familymed/features/doses/data/dose_answers.dart';
import 'package:familymed/features/doses/data/dose_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_family.dart';

class _NoConnection implements SyncTransport {
  @override
  Future<DoseProjection> submit(SyncOperationEnvelope operation) async =>
      throw Exception('offline');
}

/// What the buttons really write to the phone's queue.
void main() {
  test(
    'a late yes is queued with the planned time, a snooze with now',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final sync = SyncCoordinator(
        database: db,
        transport: _NoConnection(),
        userId: 'user-1',
      );
      addTearDown(sync.dispose);
      final family = FakeFamily();
      final napa = family.addMedicine(family.addMember('Amma'), 'Napa');
      final late_ = family.addDose(napa, -180);
      final due = family.addDose(napa, -5);
      for (final dose in [late_, due]) {
        await db
            .into(db.cachedDoses)
            .insert(
              CachedDosesCompanion.insert(
                userId: const Value('user-1'),
                doseId: dose.id,
                scheduleId: dose.scheduleId,
                memberId: dose.familyMemberId,
                medicationId: dose.memberMedicationId,
                medicationName: dose.medicationName,
                quantityText: dose.quantityText,
                unit: dose.unit,
                scheduledAt: dose.scheduledAt,
                scheduledLocalDate: dose.scheduledLocalDate,
                scheduledLocalTime: dose.scheduledLocalTime,
                timezone: dose.timezone,
                status: dose.status,
                effectiveReminderAt: dose.effectiveReminderAt,
                updatedAt: DateTime.now(),
              ),
            );
      }
      final app = TestApp(
        family: family,
        overrides: [
          doseRepositoryProvider.overrideWithValue(
            DoseRepository(
              database: db,
              syncCoordinator: sync,
              refreshReminders: () async {},
              userId: 'user-1',
            ),
          ),
        ],
      );
      addTearDown(app.container.dispose);
      final answers = app.container.read(doseAnswersProvider.notifier);

      expect(await answers.taken([late_], atScheduledTime: true), isTrue);
      expect(await answers.snooze([due]), isTrue);

      final queue = await db.select(db.syncOperations).get();
      expect(queue.map((item) => item.action), ['taken', 'snooze']);
      Map<String, dynamic> payload(int index) =>
          jsonDecode(queue[index].payloadJson) as Map<String, dynamic>;
      final taken = DateTime.parse(payload(0)['occurred_at'] as String);
      expect(taken.difference(late_.scheduledAt).inSeconds.abs(), lessThan(1));
      final asked = DateTime.parse(payload(1)['occurred_at'] as String);
      final until = DateTime.parse(payload(1)['snoozed_until'] as String);
      expect(until.difference(asked), const Duration(minutes: 15));
    },
  );
}
