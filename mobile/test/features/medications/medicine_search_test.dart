import 'dart:async';

import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/features/medications/data/medicine_search_repository.dart';
import 'package:flutter_test/flutter_test.dart';

MedicineSuggestion _napa() => const MedicineSuggestion(
      id: 'm-napa',
      brandName: 'Napa',
      genericName: 'Paracetamol',
      strength: '500 mg',
      dosageForm: 'tablet',
    );

class _ScriptedSearch implements MedicineSearchRepository {
  _ScriptedSearch(this.responder);

  final Future<List<MedicineSuggestion>> Function(String query) responder;
  final List<String> queries = [];

  @override
  Future<List<MedicineSuggestion>> search(String query, {int limit = 10}) {
    queries.add(query);
    return responder(query);
  }
}

void main() {
  group('MedicineSearchController', () {
    test('drops a slow response for an older query', () async {
      final slow = Completer<List<MedicineSuggestion>>();
      final repo = _ScriptedSearch((query) {
        if (query == 'pa') return slow.future;
        return Future.value([_napa()]);
      });
      final seen = <List<MedicineSuggestion>>[];
      final controller = MedicineSearchController(
        repository: repo,
        onResults: seen.add,
        debounce: const Duration(milliseconds: 1),
      );
      addTearDown(controller.dispose);

      controller.query('pa');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      controller.query('par');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      slow.complete([const MedicineSuggestion(id: 'x', brandName: 'Stale')]);
      await Future<void>.delayed(const Duration(milliseconds: 5));

      expect(seen.expand((list) => list).map((s) => s.brandName), ['Napa']);
    });

    test('debounces typing into a single request', () async {
      final repo = _ScriptedSearch((_) async => [_napa()]);
      final controller = MedicineSearchController(
        repository: repo,
        onResults: (_) {},
        debounce: const Duration(milliseconds: 20),
      );
      addTearDown(controller.dispose);

      for (final text in ['n', 'na', 'nap', 'napa']) {
        controller.query(text);
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(repo.queries, ['napa']);
    });

    test('short queries clear results without a request', () {
      final repo = _ScriptedSearch((_) async => [_napa()]);
      List<MedicineSuggestion>? last;
      final controller = MedicineSearchController(
        repository: repo,
        onResults: (list) => last = list,
      );
      addTearDown(controller.dispose);

      controller.query(' a ');

      expect(last, isEmpty);
      expect(repo.queries, isEmpty);
    });

    test('a failing search falls back silently to no suggestions', () async {
      final repo = _ScriptedSearch(
        (_) async => throw const ApiError(
          code: 'NETWORK',
          message: 'offline',
          statusCode: 0,
        ),
      );
      final seen = <List<MedicineSuggestion>>[];
      final controller = MedicineSearchController(
        repository: repo,
        onResults: seen.add,
        debounce: const Duration(milliseconds: 1),
      );
      addTearDown(controller.dispose);

      controller.query('napa');
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(seen, [isEmpty]);
    });
  });
}
