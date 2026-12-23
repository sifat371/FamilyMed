import 'dart:async';

import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/features/medications/data/medicine_search_repository.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/medications/presentation/add_manual_medication_screen.dart';
import 'package:familymed/features/medications/presentation/edit_medication_screen.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  group('EditMedicationScreen suggestions', () {
    Widget host(MedicineSearchRepository search) {
      return ProviderScope(
        overrides: [
          medicineSearchRepositoryProvider.overrideWithValue(search),
          medicationRepositoryProvider.overrideWithValue(
            _EditMedicationRepository(),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const EditMedicationScreen(
            memberId: 'member-1',
            medicationId: 'med-1',
          ),
        ),
      );
    }

    testWidgets('loading the existing medicine does not trigger a search',
        (tester) async {
      final repo = _ScriptedSearch((_) async => [_napa()]);
      await tester.pumpWidget(host(repo));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));

      expect(repo.queries, isEmpty);
      expect(find.byKey(const Key('medicineSuggestions')), findsNothing);
    });

    testWidgets('typing suggests, and picking fills editable fields',
        (tester) async {
      final repo = _ScriptedSearch((_) async => [_napa()]);
      await tester.pumpWidget(host(repo));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('editMedicationName')),
        'nap',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byKey(const Key('medicineSuggestions')), findsOneWidget);

      await tester.tap(find.byKey(const Key('medicineSuggestion-m-napa')));
      await tester.pump();
      expect(find.text('Napa'), findsWidgets);
      await tester.enterText(
        find.byKey(const Key('editMedicationStrength')),
        '250 mg',
      );
      await tester.pump();
      expect(find.text('250 mg'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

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

  group('AddManualMedicationScreen suggestions', () {
    Widget host(MedicineSearchRepository search) {
      return ProviderScope(
        overrides: [
          medicineSearchRepositoryProvider.overrideWithValue(search),
          medicationRepositoryProvider.overrideWithValue(
            _UnusedMedicationRepository(),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const AddManualMedicationScreen(memberId: 'member-1'),
        ),
      );
    }

    testWidgets('picking a suggestion fills fields and keeps them editable',
        (tester) async {
      final repo = _ScriptedSearch((_) async => [_napa()]);
      await tester.pumpWidget(host(repo));

      await tester.enterText(find.byKey(const Key('medicationName')), 'nap');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      expect(find.byKey(const Key('medicineSuggestions')), findsOneWidget);
      await tester.tap(find.byKey(const Key('medicineSuggestion-m-napa')));
      await tester.pump();

      expect(find.text('Napa'), findsWidgets);
      expect(
        tester
            .widget<EditableText>(find.descendant(
              of: find.byKey(const Key('medicationStrength')),
              matching: find.byType(EditableText),
            ))
            .controller
            .text,
        '500 mg',
      );
      // Applying a suggestion must not start another search.
      await tester.pump(const Duration(milliseconds: 400));
      expect(repo.queries, ['nap']);

      await tester.enterText(
        find.byKey(const Key('medicationStrength')),
        '250 mg',
      );
      await tester.pump();
      expect(find.text('250 mg'), findsOneWidget);
    });

    testWidgets('offline search leaves free typing working', (tester) async {
      final repo = _ScriptedSearch(
        (_) async => throw const ApiError(
          code: 'NETWORK',
          message: 'offline',
          statusCode: 0,
        ),
      );
      await tester.pumpWidget(host(repo));

      await tester.enterText(
        find.byKey(const Key('medicationName')),
        'My own medicine',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      expect(find.byKey(const Key('medicineSuggestions')), findsNothing);
      expect(find.text('My own medicine'), findsOneWidget);
    });
  });
}

class _EditMedicationRepository extends _UnusedMedicationRepository {
  @override
  Future<MemberMedication> getMedication(String id) async => MemberMedication(
        id: id,
        familyMemberId: 'member-1',
        medicineMasterId: null,
        displayName: 'Existing medicine',
        strength: '10 mg',
        dosageForm: 'tablet',
        status: 'active',
        startDate: DateTime(2026, 12, 1),
        endDate: null,
      );
}

class _UnusedMedicationRepository implements MedicationRepository {
  @override
  Future<List<MemberMedication>> listMedications(String memberId) =>
      throw UnimplementedError();

  @override
  Future<MemberMedication> createMedication(
    String memberId, {
    required String displayName,
    String? strength,
    String? dosageForm,
    required DateTime startDate,
    DateTime? endDate,
    String? creationId,
  }) =>
      throw UnimplementedError();

  @override
  Future<MemberMedication> getMedication(String id) =>
      throw UnimplementedError();

  @override
  Future<MemberMedication> updateMedication(
    String id, {
    String? displayName,
    String? strength,
    String? dosageForm,
    DateTime? startDate,
    DateTime? endDate,
  }) =>
      throw UnimplementedError();
}
