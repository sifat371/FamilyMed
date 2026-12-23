import 'dart:async';

import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/api/api_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class MedicineSuggestion {
  const MedicineSuggestion({
    required this.id,
    required this.brandName,
    this.genericName,
    this.strength,
    this.dosageForm,
    this.manufacturer,
  });

  factory MedicineSuggestion.fromJson(Map<String, dynamic> json) {
    return MedicineSuggestion(
      id: json['id'] as String? ?? '',
      brandName: json['brand_name'] as String? ?? '',
      genericName: json['generic_name'] as String?,
      strength: json['strength'] as String?,
      dosageForm: json['dosage_form'] as String?,
      manufacturer: json['manufacturer'] as String?,
    );
  }

  final String id;
  final String brandName;
  final String? genericName;
  final String? strength;
  final String? dosageForm;
  final String? manufacturer;
}

abstract interface class MedicineSearchRepository {
  /// Returns an empty list for queries shorter than two characters.
  Future<List<MedicineSuggestion>> search(String query, {int limit = 10});
}

class ApiMedicineSearchRepository implements MedicineSearchRepository {
  ApiMedicineSearchRepository(this._client);

  final ApiClient _client;

  @override
  Future<List<MedicineSuggestion>> search(String query, {int limit = 10}) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    final response = await _client.get<List<dynamic>>(
      '/medicines/search',
      queryParameters: {'q': q, 'limit': limit.clamp(1, 20)},
    );
    return (response.data ?? const [])
        .whereType<Map>()
        .map((item) => MedicineSuggestion.fromJson(
              Map<String, dynamic>.from(item),
            ))
        .where((item) => item.brandName.isNotEmpty)
        .toList(growable: false);
  }
}

final medicineSearchRepositoryProvider = Provider<MedicineSearchRepository>((
  ref,
) {
  return ApiMedicineSearchRepository(ref.watch(apiClientProvider));
});

/// Debounces typing, runs at most one search per pause, and drops any response
/// that is no longer the latest query. Failures clear suggestions silently so
/// the user can keep typing freely (offline or server error).
class MedicineSearchController {
  MedicineSearchController({
    required MedicineSearchRepository repository,
    required void Function(List<MedicineSuggestion>) onResults,
    this.debounce = const Duration(milliseconds: 350),
  })  : _repository = repository,
        _onResults = onResults;

  final MedicineSearchRepository _repository;
  final void Function(List<MedicineSuggestion>) _onResults;
  final Duration debounce;
  Timer? _timer;
  int _latest = 0;

  void query(String text) {
    _timer?.cancel();
    final sequence = ++_latest;
    final trimmed = text.trim();
    if (trimmed.length < 2) {
      _onResults(const []);
      return;
    }
    _timer = Timer(debounce, () => _run(sequence, trimmed));
  }

  Future<void> _run(int sequence, String query) async {
    try {
      final results = await _repository.search(query);
      if (sequence != _latest) return;
      _onResults(results);
    } on Object {
      if (sequence == _latest) _onResults(const []);
    }
  }

  void cancel() {
    _timer?.cancel();
    _latest++;
  }

  void dispose() => cancel();
}
