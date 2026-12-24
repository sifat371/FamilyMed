import 'package:familymed/core/widgets/medicine_mark.dart';
import 'package:familymed/core/widgets/sheet.dart';
import 'package:familymed/features/medications/data/medicine_search_repository.dart';
import 'package:familymed/features/today/presentation/dose_text.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef MedicineName = ({String name, String? strength, String? form});

/// Finds a medicine by the first letters on its strip. Any name can also be
/// used exactly as typed, so an unknown medicine or no internet never blocks.
Future<MedicineName?> pickMedicineName(
  BuildContext context, {
  String initial = '',
}) => showFamilyMedSheet<MedicineName>(
  context,
  builder: (_) => _MedicineNameSheet(initial: initial),
);

class _MedicineNameSheet extends ConsumerStatefulWidget {
  const _MedicineNameSheet({required this.initial});

  final String initial;

  @override
  ConsumerState<_MedicineNameSheet> createState() => _MedicineNameSheetState();
}

class _MedicineNameSheetState extends ConsumerState<_MedicineNameSheet> {
  late final _text = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );
  late final MedicineSearchController _search;
  List<MedicineSuggestion> _results = const [];

  @override
  void initState() {
    super.initState();
    _search = MedicineSearchController(
      repository: ref.read(medicineSearchRepositoryProvider),
      onResults: (results) {
        if (mounted) setState(() => _results = results);
      },
    );
    if (widget.initial.isNotEmpty) {
      // The first word finds more than a misread whole line.
      _search.query(widget.initial.split(' ').first);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _text.dispose();
    super.dispose();
  }

  void _useTyped() {
    final typed = _text.text.trim();
    if (typed.isEmpty) return;
    Navigator.of(context).pop((name: typed, strength: null, form: null));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final typed = _text.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.medicineName, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 14),
        TextField(
          key: const Key('medicineNameField'),
          controller: _text,
          autofocus: true,
          autocorrect: false,
          maxLength: 200,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: l10n.stripLabel,
            counterText: '',
          ),
          onChanged: (value) {
            setState(() {});
            _search.query(value);
          },
          onSubmitted: (_) => _useTyped(),
        ),
        const SizedBox(height: 8),
        for (final item in _results.take(5))
          MedicineLine(
            key: Key('medicineSuggestion-${item.id}'),
            name: nameWithStrength(item.brandName, item.strength),
            detail: [
              if (item.dosageForm?.isNotEmpty ?? false) item.dosageForm!,
              if (item.genericName?.isNotEmpty ?? false) item.genericName!,
            ].join(' · '),
            onTap: () => Navigator.of(context).pop((
              name: item.brandName,
              strength: item.strength,
              form: item.dosageForm,
            )),
          ),
        if (typed.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              l10n.stripHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton(
              key: const Key('useTypedName'),
              onPressed: _useTyped,
              child: Text(l10n.useTyped(typed), textAlign: TextAlign.center),
            ),
          ),
      ],
    );
  }
}
