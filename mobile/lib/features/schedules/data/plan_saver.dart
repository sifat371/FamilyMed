import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/schedules/data/schedule_repository.dart';
import 'package:familymed/features/schedules/domain/medicine_plan.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Saves a [MedicinePlan] over a medicine the server already has. Safe to run
/// again after an interruption: it only ever moves towards the plan.
class PlanSaver {
  PlanSaver(this._ref);

  final Ref _ref;

  Future<void> save(
    MemberMedication saved,
    MedicinePlan plan, {
    required String timezone,
  }) async {
    // The medicine's own end date also limits its doses, so it goes first.
    if (!plan.sameDetailsAs(saved)) {
      await _ref
          .read(medicationRepositoryProvider)
          .updateMedication(
            saved.id,
            displayName: plan.name.trim(),
            strength: plan.strength ?? '',
            dosageForm: plan.form ?? '',
            startDate: plan.startDate,
            endDate: plan.endDate,
            clearEndDate: plan.endDate == null,
          );
    }
    final schedules = _ref.read(scheduleRepositoryProvider);
    final current = await schedules.getCurrentSchedule(saved.id);
    // A routine keeps the clock it was made for.
    final draft = plan.toDraft(current?.timezone ?? timezone);
    if (current == null) {
      await schedules.createSchedule(saved.id, draft);
    } else {
      await schedules.updateSchedule(current.id, draft);
    }
  }

  /// Everything that shows medicines, and the phone's alarms, after a change.
  Future<void> refresh(String memberId) async {
    try {
      await _ref.read(reminderCoordinatorProvider).refresh();
    } on Object {
      // The plan is saved; alarms are set again the next time the app opens.
    }
    _ref.invalidate(memberMedicationsProvider(memberId));
    _ref.invalidate(runningLowProvider);
    _ref.invalidate(todayProvider);
  }
}

final planSaverProvider = Provider<PlanSaver>(PlanSaver.new);
