import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/features/history/data/history_repository.dart';
import 'package:familymed/features/history/domain/member_history.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/medications/presentation/medicine_detail.dart';
import 'package:familymed/features/schedules/data/schedule_repository.dart';
import 'package:familymed/features/schedules/domain/medicine_plan.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What was marked for one medicine. "Not marked" is not "not taken".
class Marks {
  int taken = 0;
  int skipped = 0;
  int notMarked = 0;

  int get total => taken + skipped + notMarked;
}

class DoctorLine {
  const DoctorLine(this.medicine, this.plan, this.marks);

  final MemberMedication medicine;
  final MedicinePlan plan;
  final Marks marks;
}

/// Everything about one person that a doctor or pharmacist asks for first.
class DoctorPage {
  const DoctorPage({required this.current, required this.past});

  final List<DoctorLine> current;

  /// The one that ended last comes first.
  final List<MemberMedication> past;
}

Map<String, Marks> marksByMedicine(
  MemberHistory history, {
  required DateTime now,
}) {
  final marks = <String, Marks>{};
  for (final item in history.days.expand((day) => day.doses)) {
    final dose = item.dose;
    final mark = marks.putIfAbsent(dose.memberMedicationId, Marks.new);
    switch (dose.statusAt(now)) {
      case 'taken':
        mark.taken++;
      case 'skipped':
        mark.skipped++;
      case 'missed':
        mark.notMarked++;
      case 'pending' when now.difference(dose.effectiveReminderAt) > lateAfter:
        mark.notMarked++;
      default:
      // Still to come, or its time has only just come.
    }
  }
  return marks;
}

/// Loaded fresh and all or nothing: a list with a medicine silently missing is
/// worse than no list.
final doctorPageProvider = FutureProvider.autoDispose
    .family<DoctorPage, String>((ref, memberId) async {
      ref.watch(authControllerProvider.select((auth) => auth.user?.id));
      final schedules = ref.watch(scheduleRepositoryProvider);
      final (medicines, history) = await (
        ref.watch(medicationRepositoryProvider).listMedications(memberId),
        ref.watch(historyRepositoryProvider).load(memberId),
      ).wait;
      final marks = marksByMedicine(history, now: DateTime.now());
      final current = medicines.where((item) => !isPastMedicine(item));
      return DoctorPage(
        current: await Future.wait([
          for (final item in current)
            schedules
                .getCurrentSchedule(item.id)
                .then(
                  (schedule) => DoctorLine(
                    item,
                    MedicinePlan.fromSaved(item, schedule),
                    marks[item.id] ?? Marks(),
                  ),
                ),
        ]),
        past: medicines.where(isPastMedicine).toList()
          ..sort(
            (a, b) =>
                (b.endDate ?? b.startDate).compareTo(a.endDate ?? a.startDate),
          ),
      );
    });
