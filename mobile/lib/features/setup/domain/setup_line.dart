import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/prescriptions/domain/dose_pattern.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/schedules/domain/medicine_plan.dart';

/// What only the user can decide about a line. In the order it is asked.
enum SetupQuestion { name, duplicate, days, times }

/// One medicine on the "Is this right?" list.
class SetupLine {
  const SetupLine({
    required this.creationId,
    required this.plan,
    this.extraction,
    this.candidateId,
    this.nameSettled = true,
    this.duplicateSettled = false,
    this.medicationId,
  });

  factory SetupLine.fromExtraction(
    PrescriptionExtraction extraction, {
    required String creationId,
    required DateTime today,
    DateTime? startDate,
  }) => SetupLine(
    creationId: creationId,
    extraction: extraction,
    // Only a clear match may go unasked. The list itself is still confirmed.
    nameSettled:
        extraction.isConfirmed ||
        (extraction.confidence == 'likely' && !extraction.isUnreadable),
    medicationId: extraction.memberMedicationId,
    plan: planFromPrescription(
      name: extraction.readName ?? '',
      strength: extraction.readStrength,
      form: extraction.readForm,
      rawInstruction: extraction.rawInstruction,
      mealRelation: extraction.mealRelation,
      durationDays: extraction.durationDays,
      today: startDate ?? today,
    ),
  );

  /// Sent with every attempt, so a lost reply never adds a medicine twice.
  final String creationId;
  final MedicinePlan plan;
  final PrescriptionExtraction? extraction;
  final String? candidateId;
  final bool nameSettled;
  final bool duplicateSettled;

  /// Known once the server has the medicine.
  final String? medicationId;

  bool get writtenAsNonDaily => isNonDailyInstruction(plan.rawInstruction);

  SetupLine copyWith({
    MedicinePlan? plan,
    String? candidateId,
    bool? nameSettled,
    bool? duplicateSettled,
    String? medicationId,
  }) => SetupLine(
    creationId: creationId,
    extraction: extraction,
    plan: plan ?? this.plan,
    candidateId: candidateId ?? this.candidateId,
    nameSettled: nameSettled ?? this.nameSettled,
    duplicateSettled: duplicateSettled ?? this.duplicateSettled,
    medicationId: medicationId ?? this.medicationId,
  );

  SetupQuestion? question({
    required List<MemberMedication> existing,
    required List<SetupLine> before,
  }) {
    if (!nameSettled || plan.name.trim().isEmpty) return SetupQuestion.name;
    if (!duplicateSettled && _isOnTheList(existing, before)) {
      return SetupQuestion.duplicate;
    }
    if (!plan.repeat.isComplete) return SetupQuestion.days;
    if (plan.times.isEmpty) return SetupQuestion.times;
    return null;
  }

  /// Scanning the same paper twice must not quietly double someone's doses.
  bool _isOnTheList(List<MemberMedication> existing, List<SetupLine> before) {
    final wanted = plan.name.trim().toLowerCase();
    return existing.any(
          (item) =>
              item.id != medicationId &&
              item.status != 'ended' &&
              item.status != 'completed' &&
              item.displayName.trim().toLowerCase() == wanted,
        ) ||
        before.any(
          (line) =>
              line.plan.name.trim().toLowerCase() == wanted &&
              !_oneAfterTheOther(line.plan, plan),
        );
  }

  /// Steps of one course ("2 for 4 days, then 1 for 4 days") are no repeat.
  static bool _oneAfterTheOther(MedicinePlan first, MedicinePlan next) {
    final end = first.endDate;
    return end != null && next.startDate.isAfter(end);
  }
}

/// When each line begins. The AI writes a changing dose as neighbouring lines
/// of the same medicine; each step begins the day after the one before it ends.
/// [endOf] gives the end of a step that was saved earlier.
Map<String, DateTime> stepStarts(
  List<PrescriptionExtraction> extractions, {
  required DateTime today,
  required DateTime? Function(PrescriptionExtraction step) endOf,
}) {
  String nameOf(PrescriptionExtraction item) =>
      item.readName?.trim().toLowerCase() ?? '';
  final starts = <String, DateTime>{};
  for (final (index, item) in extractions.indexed) {
    starts[item.id] = today;
    if (index == 0) continue;
    final before = extractions[index - 1];
    final days = before.durationDays;
    if (nameOf(item).isEmpty || nameOf(item) != nameOf(before)) continue;
    if (days == null || days < 1) continue;
    final from = starts[before.id]!;
    final end =
        endOf(before) ?? DateTime(from.year, from.month, from.day + days - 1);
    final next = DateTime(end.year, end.month, end.day + 1);
    if (next.isAfter(today)) starts[item.id] = next;
  }
  return starts;
}
