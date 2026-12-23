import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/features/medications/data/medicine_search_repository.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared by the add and edit medicine screens. Typing in the name field runs a
/// debounced search; picking a suggestion fills name, strength and form, which
/// stay editable. Failures leave free typing untouched.
mixin MedicineSuggestionsMixin<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  TextEditingController get medicineNameController;
  TextEditingController get medicineStrengthController;
  TextEditingController get medicineDosageFormController;

  List<MedicineSuggestion> suggestions = const [];
  bool _applyingSuggestion = false;
  MedicineSearchController? _search;

  void initSuggestions() {
    _search = MedicineSearchController(
      repository: ref.read(medicineSearchRepositoryProvider),
      onResults: (results) {
        if (!mounted) return;
        setState(() => suggestions = results);
      },
    );
    medicineNameController.addListener(_onNameChanged);
  }

  void disposeSuggestions() {
    medicineNameController.removeListener(_onNameChanged);
    _search?.dispose();
  }

  void _onNameChanged() {
    if (_applyingSuggestion) return;
    _search?.query(medicineNameController.text);
  }

  void applySuggestion(MedicineSuggestion suggestion) {
    _search?.cancel();
    _applyingSuggestion = true;
    setState(() {
      medicineNameController.text = suggestion.brandName;
      medicineStrengthController.text = suggestion.strength ?? '';
      medicineDosageFormController.text = suggestion.dosageForm ?? '';
      suggestions = const [];
    });
    _applyingSuggestion = false;
  }

  /// Runs [fill] without starting a suggestion search, for values loaded from
  /// the server (the existing medicine on the edit screen).
  void fillWithoutSearch(void Function() fill) {
    _search?.cancel();
    _applyingSuggestion = true;
    try {
      fill();
    } finally {
      _applyingSuggestion = false;
    }
  }

  Widget suggestionPanel() {
    if (suggestions.isEmpty) return const SizedBox.shrink();
    return MedicineSuggestionList(
      suggestions: suggestions,
      onPick: applySuggestion,
    );
  }
}

class MedicineSuggestionList extends StatelessWidget {
  const MedicineSuggestionList({
    super.key,
    required this.suggestions,
    required this.onPick,
  });

  final List<MedicineSuggestion> suggestions;
  final ValueChanged<MedicineSuggestion> onPick;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Card(
      key: const Key('medicineSuggestions'),
      margin: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              l10n.ctMedicineSuggestionsLabel,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: FamilyMedColors.textPrimary,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              l10n.ctMedicineSuggestionHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          for (final suggestion in suggestions)
            ListTile(
              key: Key('medicineSuggestion-${suggestion.id}'),
              dense: true,
              title: Text(suggestion.brandName),
              subtitle: Text(
                [
                  if (suggestion.strength?.isNotEmpty ?? false)
                    suggestion.strength!,
                  if (suggestion.dosageForm?.isNotEmpty ?? false)
                    suggestion.dosageForm!,
                  if (suggestion.genericName?.isNotEmpty ?? false)
                    suggestion.genericName!,
                ].join(' · '),
              ),
              onTap: () => onPick(suggestion),
            ),
        ],
      ),
    );
  }
}
