import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/domain/dose_pattern.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/schedules/presentation/set_routine_screen.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Walks the confirmed medicines of one prescription, one routine at a time.
///
/// Each routine is saved only when the user taps save. A medicine with no
/// routine stays a draft, so the flow can be resumed from the profile.
class PrescriptionRoutineScreen extends ConsumerWidget {
  const PrescriptionRoutineScreen({
    super.key,
    required this.prescriptionId,
    this.index,
    this.medicationId,
  });

  final String prescriptionId;

  /// Position in the confirmed list (0-based), used by the review flow.
  final int? index;

  /// Resume entry: find the position of this medicine in the confirmed list.
  final String? medicationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final detail = ref.watch(prescriptionDetailProvider(prescriptionId));

    return detail.when(
      // Wait for fresh data after review; the previous copy has nothing confirmed yet.
      skipLoadingOnRefresh: false,
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: OutlinedButton.icon(
            onPressed: () =>
                ref.invalidate(prescriptionDetailProvider(prescriptionId)),
            icon: const Icon(Icons.refresh),
            label: Text(l10n.retry),
          ),
        ),
      ),
      data: (prescription) {
        final medicines = prescription.confirmedExtractions;
        final position = medicationId == null
            ? (index ?? 0)
            : medicines.indexWhere(
                (item) => item.memberMedicationId == medicationId,
              );
        if (position < 0 || position >= medicines.length) {
          // Nothing left to set up: go on to reminders for this person.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) {
              context.go('/family/${prescription.familyMemberId}/reminders');
            }
          });
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final extraction = medicines[position];
        return _RoutineStep(
          key: ValueKey('routine-${extraction.memberMedicationId}'),
          prescription: prescription,
          medicines: medicines,
          position: position,
          medicationId: extraction.memberMedicationId!,
          rawInstruction: extraction.rawInstruction,
          mealRelation: extraction.mealRelation,
        );
      },
    );
  }
}

/// Nothing is prefilled: say why, and show the written instruction so the user can set times from it.
String _unprefilledNotice(AppLocalizations l10n, String? rawInstruction) {
  final instruction = rawInstruction?.trim() ?? '';
  if (instruction.isEmpty) return l10n.rxPatternMissing;
  if (isNonDailyInstruction(instruction)) {
    return '${l10n.rxNonDailyNotSupported}\n${l10n.rxInstructionAskUser(instruction)}';
  }
  return l10n.rxInstructionAskUser(instruction);
}

class _RoutineStep extends ConsumerWidget {
  const _RoutineStep({
    super.key,
    required this.prescription,
    required this.medicines,
    required this.position,
    required this.medicationId,
    required this.rawInstruction,
    required this.mealRelation,
  });

  final Prescription prescription;
  final List<PrescriptionExtraction> medicines;
  final int position;
  final String medicationId;
  final String? rawInstruction;
  final String mealRelation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final medication = ref.watch(_routineMedicationProvider(medicationId));

    return medication.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: OutlinedButton.icon(
            onPressed: () =>
                ref.invalidate(_routineMedicationProvider(medicationId)),
            icon: const Icon(Icons.refresh),
            label: Text(l10n.retry),
          ),
        ),
      ),
      data: (value) {
        final prefill = buildRoutinePrefill(
          rawInstruction: rawInstruction,
          mealRelation: mealRelation,
        );
        final total = medicines.length;
        final isLast = position == total - 1;
        final routineBase =
            '/prescriptions/${prescription.id}/routines';

        void goNext() {
          if (!context.mounted) return;
          context.pushReplacement(
            isLast
                ? '/family/${prescription.familyMemberId}/reminders'
                : '$routineBase/${position + 1}',
          );
        }

        return SetRoutineScreen(
          onSkip: goNext,
          sourceInstruction: rawInstruction,
          nonDaily: isNonDailyInstruction(rawInstruction),
          memberId: prescription.familyMemberId,
          medicationId: medicationId,
          routinePrefill: prefill,
          blankFirstRow: prefill == null,
          progressLabel: l10n.rxMedicineOfTotal(position + 1, total),
          saveLabel: isLast ? l10n.rxActivateRoutines : l10n.rxNextMedicine,
          sourceNote: l10n.rxConfirmedFromPrescription,
          prefillNotice: prefill != null
              ? l10n.rxPatternPrefilled
              : _unprefilledNotice(l10n, rawInstruction),
          onSaved: goNext,
        );
      },
    );
  }
}

final _routineMedicationProvider =
    FutureProvider.autoDispose.family<MemberMedication, String>((ref, medicationId) {
  return ref.watch(medicationRepositoryProvider).getMedication(medicationId);
});

