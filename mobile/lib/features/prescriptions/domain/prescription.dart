/// Domain models for prescription capture and extraction.
///
/// Mirrors the API contract in docs/CLOSED_TESTING_PLAN.md. Extraction never
/// activates a medicine: `selected` is not `confirmed`.
library;

DateTime? _parseDate(Object? value) {
  if (value == null) return null;
  return DateTime.parse(value as String);
}

String? _nullableString(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

class Prescription {
  const Prescription({
    required this.id,
    required this.familyMemberId,
    required this.status,
    required this.createdAt,
    required this.medicineCount,
    this.prescriptionDate,
    this.doctorName,
    this.facilityName,
    this.engine,
    this.extractions = const <PrescriptionExtraction>[],
  });

  factory Prescription.fromJson(Map<String, dynamic> json) {
    final rawExtractions = json['extractions'];
    return Prescription(
      id: json['id'] as String,
      familyMemberId: json['family_member_id'] as String,
      status: json['status'] as String,
      prescriptionDate: _parseDate(json['prescription_date']),
      doctorName: _nullableString(json['doctor_name']),
      facilityName: _nullableString(json['facility_name']),
      engine: _nullableString(json['engine']),
      createdAt: DateTime.parse(json['created_at'] as String),
      medicineCount: (json['medicine_count'] as num?)?.toInt() ?? 0,
      extractions: rawExtractions is List
          ? rawExtractions
              .map((item) => PrescriptionExtraction.fromJson(
                    Map<String, dynamic>.from(item as Map),
                  ))
              .toList(growable: false)
          : const <PrescriptionExtraction>[],
    );
  }

  final String id;
  final String familyMemberId;

  /// uploaded | processing | needs_review | verified | failed
  final String status;
  final DateTime? prescriptionDate;
  final String? doctorName;
  final String? facilityName;
  final String? engine;
  final DateTime createdAt;
  final int medicineCount;

  /// Only populated by the detail endpoint.
  final List<PrescriptionExtraction> extractions;

  /// Extractions that still need a human decision.
  List<PrescriptionExtraction> get pendingExtractions => extractions
      .where((item) => item.isPending)
      .toList(growable: false);

  /// Confirmed medicines in prescription order, with a member medication id.
  List<PrescriptionExtraction> get confirmedExtractions => extractions
      .where((item) => item.isConfirmed && item.memberMedicationId != null)
      .toList(growable: false);
}

class PrescriptionExtraction {
  const PrescriptionExtraction({
    required this.id,
    required this.prescriptionId,
    required this.position,
    required this.rawText,
    required this.confidence,
    required this.status,
    this.readName,
    this.readStrength,
    this.readForm,
    this.rawInstruction,
    this.mealRelation = 'unspecified',
    this.durationDays,
    this.selectedCandidateId,
    this.memberMedicationId,
    this.candidates = const <ExtractionCandidate>[],
  });

  factory PrescriptionExtraction.fromJson(Map<String, dynamic> json) {
    final rawCandidates = json['candidates'];
    return PrescriptionExtraction(
      id: json['id'] as String,
      prescriptionId: json['prescription_id'] as String,
      position: (json['position'] as num?)?.toInt() ?? 0,
      rawText: _nullableString(json['raw_text']) ?? '',
      confidence: json['confidence'] as String? ?? 'unreadable',
      status: json['status'] as String? ?? 'suggested',
      readName: _nullableString(json['read_name']),
      readStrength: _nullableString(json['read_strength']),
      readForm: _nullableString(json['read_form']),
      rawInstruction: _nullableString(json['raw_instruction']),
      mealRelation: json['meal_relation'] as String? ?? 'unspecified',
      durationDays: (json['duration_days'] as num?)?.toInt(),
      selectedCandidateId: _nullableString(json['selected_candidate_id']),
      memberMedicationId: _nullableString(json['member_medication_id']),
      candidates: rawCandidates is List
          ? rawCandidates
              .map((item) => ExtractionCandidate.fromJson(
                    Map<String, dynamic>.from(item as Map),
                  ))
              .toList(growable: false)
          : const <ExtractionCandidate>[],
    );
  }

  final String id;
  final String prescriptionId;
  final int position;

  /// The text as the reader saw it. Shown as "as read", never as a verified name.
  final String rawText;

  /// likely | unsure | unreadable
  final String confidence;

  /// suggested | selected | confirmed | corrected | rejected
  final String status;
  final String? readName;
  final String? readStrength;
  final String? readForm;
  final String? rawInstruction;

  /// before_food | after_food | with_food | any | unspecified
  final String mealRelation;
  final int? durationDays;
  final String? selectedCandidateId;
  final String? memberMedicationId;
  final List<ExtractionCandidate> candidates;

  bool get isUnreadable => confidence == 'unreadable' || readName == null;
  bool get isConfirmed => status == 'confirmed' || status == 'corrected';
  bool get isRejected => status == 'rejected';
  bool get isPending => !isConfirmed && !isRejected;

  ExtractionCandidate? get selectedCandidate {
    for (final candidate in candidates) {
      if (candidate.id == selectedCandidateId) return candidate;
    }
    return null;
  }
}

class ExtractionCandidate {
  const ExtractionCandidate({
    required this.id,
    required this.rank,
    required this.name,
    required this.score,
    this.strength,
    this.dosageForm,
    this.genericName,
    this.medicineMasterId,
  });

  factory ExtractionCandidate.fromJson(Map<String, dynamic> json) {
    return ExtractionCandidate(
      id: json['id'] as String,
      rank: (json['rank'] as num?)?.toInt() ?? 0,
      name: json['name'] as String,
      strength: _nullableString(json['strength']),
      dosageForm: _nullableString(json['dosage_form']),
      genericName: _nullableString(json['generic_name']),
      medicineMasterId: _nullableString(json['medicine_master_id']),
      score: (json['score'] as num?)?.toDouble() ?? 0,
    );
  }

  final String id;
  final int rank;
  final String name;
  final String? strength;
  final String? dosageForm;
  final String? genericName;
  final String? medicineMasterId;
  final double score;
}

class MedicineSearchResult {
  const MedicineSearchResult({
    required this.id,
    required this.brandName,
    this.genericName,
    this.strength,
    this.dosageForm,
    this.manufacturer,
  });

  factory MedicineSearchResult.fromJson(Map<String, dynamic> json) {
    return MedicineSearchResult(
      id: json['id'] as String,
      brandName: json['brand_name'] as String,
      genericName: _nullableString(json['generic_name']),
      strength: _nullableString(json['strength']),
      dosageForm: _nullableString(json['dosage_form']),
      manufacturer: _nullableString(json['manufacturer']),
    );
  }

  final String id;
  final String brandName;
  final String? genericName;
  final String? strength;
  final String? dosageForm;
  final String? manufacturer;
}

class ScanCapabilities {
  const ScanCapabilities({required this.cloudExtraction});

  factory ScanCapabilities.fromJson(Map<String, dynamic> json) {
    return ScanCapabilities(
      cloudExtraction: json['cloud_extraction'] == true,
    );
  }

  /// Used when the capability request fails: cloud is never assumed.
  static const unavailable = ScanCapabilities(cloudExtraction: false);

  final bool cloudExtraction;
}

class ConfirmedExtraction {
  const ConfirmedExtraction({
    required this.extraction,
    required this.medicationId,
    required this.medicationStatus,
  });

  final PrescriptionExtraction extraction;
  final String medicationId;
  final String medicationStatus;
}

/// Local scan hand-off between the scan, check and processing screens.
///
/// [creationId] is generated once per scan and reused for every retry, so the
/// server treats repeated uploads of the same photo as one prescription.
class PrescriptionScanInput {
  const PrescriptionScanInput({
    required this.imagePath,
    required this.creationId,
    this.ocrText,
  });

  final String imagePath;
  final String creationId;
  final String? ocrText;

  PrescriptionScanInput withOcrText(String text) {
    return PrescriptionScanInput(
      imagePath: imagePath,
      creationId: creationId,
      ocrText: text,
    );
  }
}
