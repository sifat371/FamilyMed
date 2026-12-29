import 'dart:convert';
import 'dart:typed_data';

import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/features/prescriptions/data/prescription_image_picker.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/ocr/prescription_text_reader.dart';

final Uint8List onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

PrescriptionExtraction extraction({
  String id = 'ext-1',
  int position = 0,
  String rawText = 'Tab. Metformin 500 1+0+1',
  String confidence = 'likely',
  String status = 'suggested',
  String? readName = 'Metformin',
  String? readStrength = '500 mg',
  String? readForm,
  String? rawInstruction = '1+0+1 PC',
  String mealRelation = 'after_food',
  int? durationDays = 30,
  String? selectedCandidateId,
  String? memberMedicationId,
  List<ExtractionCandidate> candidates = const <ExtractionCandidate>[],
}) {
  return PrescriptionExtraction(
    id: id,
    prescriptionId: 'rx-1',
    position: position,
    rawText: rawText,
    confidence: confidence,
    status: status,
    readName: readName,
    readStrength: readStrength,
    readForm: readForm,
    rawInstruction: rawInstruction,
    mealRelation: mealRelation,
    durationDays: durationDays,
    selectedCandidateId: selectedCandidateId,
    memberMedicationId: memberMedicationId,
    candidates: candidates,
  );
}

Prescription prescriptionWith(
  List<PrescriptionExtraction> extractions, {
  String? engine,
  String status = 'needs_review',
}) {
  return Prescription(
    id: 'rx-1',
    familyMemberId: 'member-1',
    status: status,
    createdAt: DateTime(2026, 12, 23),
    medicineCount: 0,
    engine: engine,
    extractions: extractions,
  );
}

class FakePrescriptionRepository implements PrescriptionRepository {
  FakePrescriptionRepository({
    this.cloud = false,
    List<PrescriptionExtraction>? extractions,
  }) : extractions = extractions ?? <PrescriptionExtraction>[];

  final bool cloud;

  /// How often the server gives no answer about what it can do.
  int silentCapabilityCalls = 0;
  List<PrescriptionExtraction> extractions;

  /// Errors to throw on the next call, consumed in order.
  final List<Object> uploadErrors = <Object>[];
  final List<Object> extractErrors = <Object>[];
  final List<Object> confirmErrors = <Object>[];

  final List<String> uploadCreationIds = <String>[];
  final List<({String engine, String? ocrText, bool cloudConsent})>
  extractCalls = <({String engine, String? ocrText, bool cloudConsent})>[];
  final List<String> confirmCreationIds = <String>[];
  final List<String> selectedCandidates = <String>[];
  int rejectCalls = 0;
  int deleteCalls = 0;

  /// When set, confirm waits on this completer (used for double-tap tests).
  Future<void>? confirmGate;

  /// When set, extract waits on this future (used for in-flight double-tap tests).
  Future<void>? extractGate;

  @override
  Future<ScanCapabilities> capabilities() async {
    if (silentCapabilityCalls-- > 0) return ScanCapabilities.unavailable;
    return ScanCapabilities(cloudExtraction: cloud);
  }

  @override
  Future<List<Prescription>> listForMember(String memberId) async => const [];

  List<WaitingPrescription> waitingOnes = const [];

  @override
  Future<List<WaitingPrescription>> waiting() async => waitingOnes;

  @override
  Future<Prescription> upload(
    String memberId, {
    required String imagePath,
    required String creationId,
  }) async {
    uploadCreationIds.add(creationId);
    if (uploadErrors.isNotEmpty) throw uploadErrors.removeAt(0);
    return Prescription(
      id: 'rx-1',
      familyMemberId: memberId,
      status: 'uploaded',
      createdAt: DateTime(2026, 12, 23),
      medicineCount: 0,
    );
  }

  @override
  Future<Prescription> getPrescription(String prescriptionId) async {
    looks++;
    if (lookErrors.isNotEmpty) throw lookErrors.removeAt(0);
    return _inLine();
  }

  /// What the server says about the photo, one per look, before it is read.
  final List<String> line = <String>[];
  final List<Object> lookErrors = <Object>[];
  int looks = 0;

  Prescription _inLine({String? engine}) => line.isEmpty
      ? prescriptionWith(extractions, engine: engine)
      : prescriptionWith(const [], engine: engine, status: line.removeAt(0));

  @override
  Future<Uint8List> fetchImageBytes(String prescriptionId) async => onePixelPng;

  @override
  Future<Prescription> extract(
    String prescriptionId, {
    required String engine,
    String? ocrText,
    bool cloudConsent = false,
  }) async {
    extractCalls.add((
      engine: engine,
      ocrText: ocrText,
      cloudConsent: cloudConsent,
    ));
    final gate = extractGate;
    if (gate != null) await gate;
    if (extractErrors.isNotEmpty) throw extractErrors.removeAt(0);
    return _inLine(engine: engine);
  }

  @override
  Future<PrescriptionExtraction> selectCandidate(
    String extractionId, {
    String? candidateId,
  }) async {
    selectedCandidates.add(candidateId ?? 'manual');
    return _replace(
      extractionId,
      (old) => extraction(
        id: old.id,
        position: old.position,
        rawText: old.rawText,
        confidence: old.confidence,
        status: 'selected',
        readName: old.readName,
        readStrength: old.readStrength,
        rawInstruction: old.rawInstruction,
        mealRelation: old.mealRelation,
        durationDays: old.durationDays,
        selectedCandidateId: candidateId,
        candidates: old.candidates,
      ),
    );
  }

  @override
  Future<ConfirmedExtraction> confirm(
    String extractionId, {
    required String creationId,
    required String displayName,
    String? strength,
    String? dosageForm,
    required DateTime startDate,
    DateTime? endDate,
  }) async {
    confirmCreationIds.add(creationId);
    if (confirmErrors.isNotEmpty) throw confirmErrors.removeAt(0);
    final gate = confirmGate;
    if (gate != null) await gate;
    final updated = _replace(
      extractionId,
      (old) => extraction(
        id: old.id,
        position: old.position,
        rawText: old.rawText,
        confidence: old.confidence,
        status: 'confirmed',
        readName: old.readName,
        rawInstruction: old.rawInstruction,
        mealRelation: old.mealRelation,
        durationDays: old.durationDays,
        memberMedicationId: 'med-${old.position + 1}',
        candidates: old.candidates,
      ),
    );
    return ConfirmedExtraction(
      extraction: updated,
      medicationId: updated.memberMedicationId!,
      medicationStatus: 'draft',
    );
  }

  @override
  Future<PrescriptionExtraction> reject(String extractionId) async {
    rejectCalls++;
    return _replace(
      extractionId,
      (old) => extraction(
        id: old.id,
        position: old.position,
        rawText: old.rawText,
        confidence: old.confidence,
        status: 'rejected',
        readName: old.readName,
        candidates: old.candidates,
      ),
    );
  }

  @override
  Future<void> delete(String prescriptionId) async {
    deleteCalls++;
  }

  PrescriptionExtraction _replace(
    String id,
    PrescriptionExtraction Function(PrescriptionExtraction old) change,
  ) {
    final index = extractions.indexWhere((item) => item.id == id);
    if (index < 0) throw const ApiError(code: 'NOT_FOUND', message: 'Missing');
    final updated = change(extractions[index]);
    extractions = [...extractions]..[index] = updated;
    return updated;
  }
}

class FakeImagePicker implements PrescriptionImagePicker {
  FakeImagePicker({this.capturePath, this.galleryPath, this.lostPath});

  String? capturePath;
  String? galleryPath;
  String? lostPath;
  Object? captureError;
  int captureCalls = 0;
  Future<String?>? captureGate;

  @override
  Future<String?> capture() async {
    captureCalls++;
    final gate = captureGate;
    if (gate != null) await gate;
    if (captureError != null) throw captureError!;
    return capturePath;
  }

  @override
  Future<String?> pickFromGallery() async => galleryPath;

  @override
  Future<String?> retrieveLostPath() async {
    final path = lostPath;
    lostPath = null;
    return path;
  }
}

class FakeTextReader implements PrescriptionTextReader {
  FakeTextReader({this.text = 'Tab. Metformin 500 1+0+1', this.fail = false});

  final String text;
  final bool fail;
  int calls = 0;

  @override
  Future<PrescriptionOcrResult> readImage(String imagePath) async {
    calls++;
    if (fail) throw StateError('ocr failed');
    final rows = text.trim().isEmpty ? 0 : text.split('\n').length;
    return PrescriptionOcrResult(text: text, rowCount: rows);
  }
}
