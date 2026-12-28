/// What is left at home: an estimate from the last count and the doses since.
class MedicineStock {
  const MedicineStock({
    required this.unit,
    required this.left,
    this.runsOutOn,
    this.buySoon = false,
  });

  factory MedicineStock.fromJson(Map<String, dynamic> json) => MedicineStock(
    unit: json['unit'] as String,
    left: json['left'] == null ? null : double.parse('${json['left']}'),
    runsOutOn: json['runs_out_on'] == null
        ? null
        : DateTime.parse(json['runs_out_on'] as String),
    buySoon: json['buy_soon'] as bool,
  );

  final String unit;

  /// Null when the count cannot be right any more: count again.
  final double? left;

  /// The day of the first dose there is not enough for.
  final DateTime? runsOutOn;
  final bool buySoon;
}

/// A medicine to buy in the coming days.
class RunningLow {
  const RunningLow({
    required this.medicationId,
    required this.memberId,
    required this.name,
    required this.strength,
    required this.stock,
  });

  factory RunningLow.fromJson(Map<String, dynamic> json) => RunningLow(
    medicationId: json['medication_id'] as String,
    memberId: json['family_member_id'] as String,
    name: json['display_name'] as String,
    strength: json['strength'] as String?,
    stock: MedicineStock.fromJson(
      Map<String, dynamic>.from(json['stock'] as Map),
    ),
  );

  final String medicationId;
  final String memberId;
  final String name;
  final String? strength;
  final MedicineStock stock;
}

class MemberMedication {
  const MemberMedication({
    required this.id,
    required this.familyMemberId,
    required this.medicineMasterId,
    required this.displayName,
    required this.strength,
    required this.dosageForm,
    required this.status,
    required this.startDate,
    required this.endDate,
    this.prescriptionId,
    this.extractionId,
    this.rawInstruction,
    this.mealRelation,
    this.stock,
  });

  factory MemberMedication.fromJson(Map<String, dynamic> json) {
    return MemberMedication(
      id: json['id'] as String,
      familyMemberId: json['family_member_id'] as String,
      medicineMasterId: json['medicine_master_id'] as String?,
      displayName: json['display_name'] as String,
      strength: json['strength'] as String?,
      dosageForm: json['dosage_form'] as String?,
      status: json['status'] as String,
      startDate: DateTime.parse(json['start_date'] as String),
      endDate: json['end_date'] == null
          ? null
          : DateTime.parse(json['end_date'] as String),
      prescriptionId: json['prescription_id'] as String?,
      extractionId: json['extraction_id'] as String?,
      rawInstruction: json['raw_instruction'] as String?,
      mealRelation: json['meal_relation'] as String?,
      stock: json['stock'] == null
          ? null
          : MedicineStock.fromJson(
              Map<String, dynamic>.from(json['stock'] as Map),
            ),
    );
  }

  final String id;
  final String familyMemberId;
  final String? medicineMasterId;
  final String displayName;
  final String? strength;
  final String? dosageForm;
  final String status;
  final DateTime startDate;
  final DateTime? endDate;

  /// Set when the medicine came from a prescription extraction.
  final String? prescriptionId;
  final String? extractionId;
  final String? rawInstruction;
  final String? mealRelation;

  /// Null until somebody counted it.
  final MedicineStock? stock;
}
