import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:familymed/core/api/api_client.dart';
import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Upper bound we allow before uploading. The server limit is 8 MB; we stay well under.
const maxPrescriptionUploadBytes = 7 * 1024 * 1024;

abstract interface class PrescriptionRepository {
  Future<ScanCapabilities> capabilities();

  Future<List<Prescription>> listForMember(String memberId);

  /// Photos that are being read, or wait to be checked.
  Future<List<WaitingPrescription>> waiting();

  /// Uploads the photo. Re-uploading with the same [creationId] returns the same prescription.
  Future<Prescription> upload(
    String memberId, {
    required String imagePath,
    required String creationId,
  });

  Future<Prescription> getPrescription(String prescriptionId);

  /// Fetches the original image into memory. Never written to disk.
  Future<Uint8List> fetchImageBytes(String prescriptionId);

  Future<Prescription> extract(
    String prescriptionId, {
    required String engine,
    String? ocrText,
    bool cloudConsent = false,
  });

  Future<PrescriptionExtraction> selectCandidate(
    String extractionId, {
    String? candidateId,
  });

  Future<ConfirmedExtraction> confirm(
    String extractionId, {
    required String creationId,
    required String displayName,
    String? strength,
    String? dosageForm,
    required DateTime startDate,
    DateTime? endDate,
  });

  Future<PrescriptionExtraction> reject(String extractionId);

  Future<void> delete(String prescriptionId);
}

class ApiPrescriptionRepository implements PrescriptionRepository {
  ApiPrescriptionRepository(this._client);

  final ApiClient _client;

  @override
  Future<ScanCapabilities> capabilities() async {
    try {
      final response = await _client.get<Map<String, dynamic>>('/capabilities');
      return ScanCapabilities.fromJson(response.data ?? const {});
    } on ApiError {
      return ScanCapabilities.unavailable;
    }
  }

  @override
  Future<List<Prescription>> listForMember(String memberId) async {
    final response = await _client.get<List<dynamic>>(
      '/family-members/$memberId/prescriptions',
    );
    return (response.data ?? const <dynamic>[])
        .map(
          (item) =>
              Prescription.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList(growable: false);
  }

  @override
  Future<List<WaitingPrescription>> waiting() async {
    final response = await _client.get<List<dynamic>>('/prescriptions/waiting');
    return [
      for (final item in response.data ?? const <dynamic>[])
        WaitingPrescription.fromJson(Map<String, dynamic>.from(item as Map)),
    ];
  }

  @override
  Future<Prescription> upload(
    String memberId, {
    required String imagePath,
    required String creationId,
  }) async {
    final file = File(imagePath);
    final size = await file.length();
    if (size > maxPrescriptionUploadBytes) {
      throw const ApiError(
        code: 'IMAGE_TOO_LARGE',
        message: 'This photo is too large. Try again with a closer photo.',
      );
    }
    final form = FormData.fromMap({
      'creation_id': creationId,
      'image': await MultipartFile.fromFile(
        imagePath,
        filename: 'prescription.jpg',
      ),
    });
    final response = await _client.post<Map<String, dynamic>>(
      '/family-members/$memberId/prescriptions',
      data: form,
    );
    return Prescription.fromJson(response.data!);
  }

  @override
  Future<Prescription> getPrescription(String prescriptionId) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/prescriptions/$prescriptionId',
    );
    return Prescription.fromJson(response.data!);
  }

  @override
  Future<Uint8List> fetchImageBytes(String prescriptionId) {
    return _client.getBytes('/prescriptions/$prescriptionId/image');
  }

  @override
  Future<Prescription> extract(
    String prescriptionId, {
    required String engine,
    String? ocrText,
    bool cloudConsent = false,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/prescriptions/$prescriptionId/extract',
      data: {
        'engine': engine,
        'ocr_text': ocrText,
        'cloud_consent': cloudConsent,
        // The server answers at once; the reading itself may take a minute.
        'wait': false,
      },
    );
    return Prescription.fromJson(response.data!);
  }

  @override
  Future<PrescriptionExtraction> selectCandidate(
    String extractionId, {
    String? candidateId,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/extractions/$extractionId/select',
      data: {'candidate_id': candidateId},
    );
    return PrescriptionExtraction.fromJson(response.data!);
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
    final response = await _client.post<Map<String, dynamic>>(
      '/extractions/$extractionId/confirm',
      data: {
        'creation_id': creationId,
        'display_name': displayName.trim(),
        'strength': _nullableText(strength),
        'dosage_form': _nullableText(dosageForm),
        'start_date': _dateOnly(startDate),
        'end_date': endDate == null ? null : _dateOnly(endDate),
      },
    );
    final body = response.data!;
    final medication = MemberMedication.fromJson(
      Map<String, dynamic>.from(body['medication'] as Map),
    );
    return ConfirmedExtraction(
      extraction: PrescriptionExtraction.fromJson(
        Map<String, dynamic>.from(body['extraction'] as Map),
      ),
      medicationId: medication.id,
      medicationStatus: medication.status,
    );
  }

  @override
  Future<PrescriptionExtraction> reject(String extractionId) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/extractions/$extractionId/reject',
    );
    return PrescriptionExtraction.fromJson(response.data!);
  }

  @override
  Future<void> delete(String prescriptionId) async {
    await _client.delete<void>('/prescriptions/$prescriptionId');
  }

  String? _nullableText(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  String _dateOnly(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}

final prescriptionRepositoryProvider = Provider<PrescriptionRepository>((ref) {
  return ApiPrescriptionRepository(ref.watch(apiClientProvider));
});

/// Prescriptions for a member. Scoped to the signed-in user so sign-out or an account switch refetches.
// autoDispose: each visit re-reads the server, so a stale confirm state is never shown.
final memberPrescriptionsProvider = FutureProvider.autoDispose
    .family<List<Prescription>, String>((ref, memberId) {
      ref.watch(authControllerProvider.select((auth) => auth.user?.id));
      return ref.watch(prescriptionRepositoryProvider).listForMember(memberId);
    });

/// For Home. Empty when it cannot be known: it is a courtesy, not a warning.
final waitingPrescriptionsProvider =
    FutureProvider.autoDispose<List<WaitingPrescription>>((ref) async {
      ref.watch(authControllerProvider.select((auth) => auth.user?.id));
      try {
        return await ref.watch(prescriptionRepositoryProvider).waiting();
      } on Object {
        return const [];
      }
    });

/// Never kept between visits: review changes it, and a stale copy would hide confirmed medicines.
final prescriptionDetailProvider = FutureProvider.autoDispose
    .family<Prescription, String>((ref, prescriptionId) {
      ref.watch(authControllerProvider.select((auth) => auth.user?.id));
      return ref
          .watch(prescriptionRepositoryProvider)
          .getPrescription(prescriptionId);
    });

/// Asked again on every visit: a sleeping server must not hide the better
/// reading until the app is restarted.
final scanCapabilitiesProvider = FutureProvider.autoDispose<ScanCapabilities>((
  ref,
) {
  ref.watch(authControllerProvider.select((auth) => auth.user?.id));
  return ref.watch(prescriptionRepositoryProvider).capabilities();
});
