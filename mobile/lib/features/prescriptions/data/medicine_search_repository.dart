import 'package:familymed/core/api/api_client.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Searches the curated medicine list. Results are suggestions only.
abstract interface class MedicineSearchRepository {
  Future<List<MedicineSearchResult>> search(String query, {int limit = 10});
}

class ApiMedicineSearchRepository implements MedicineSearchRepository {
  ApiMedicineSearchRepository(this._client);

  final ApiClient _client;

  @override
  Future<List<MedicineSearchResult>> search(String query, {int limit = 10}) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return const <MedicineSearchResult>[];
    final response = await _client.get<List<dynamic>>(
      '/medicines/search',
      queryParameters: {'q': trimmed, 'limit': limit.clamp(1, 20)},
    );
    return (response.data ?? const <dynamic>[])
        .map((item) => MedicineSearchResult.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList(growable: false);
  }
}

final medicineSearchRepositoryProvider = Provider<MedicineSearchRepository>((ref) {
  return ApiMedicineSearchRepository(ref.watch(apiClientProvider));
});
