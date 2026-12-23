import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/data/medicine_search_repository.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

class AddManualMedicationScreen extends ConsumerStatefulWidget {
  const AddManualMedicationScreen({super.key, required this.memberId});

  final String memberId;

  @override
  ConsumerState<AddManualMedicationScreen> createState() =>
      _AddManualMedicationScreenState();
}

class _AddManualMedicationScreenState
    extends ConsumerState<AddManualMedicationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _strengthController = TextEditingController();
  final _dosageFormController = TextEditingController();
  final _startDateController = TextEditingController();
  final _endDateController = TextEditingController();
  // A stable idempotency token throughout the form's lifetime.
  final String _creationId = const Uuid().v4();
  bool _submitting = false;
  String? _errorMessage;
  List<MedicineSuggestion> _suggestions = const [];
  // Set while a suggestion is being applied, so filling the fields does not
  // start another search.
  bool _applyingSuggestion = false;
  late final MedicineSearchController _search;

  @override
  void initState() {
    super.initState();
    _startDateController.text = _dateOnly(DateTime.now());
    _search = MedicineSearchController(
      repository: ref.read(medicineSearchRepositoryProvider),
      onResults: (results) {
        if (!mounted) return;
        setState(() => _suggestions = results);
      },
    );
    _nameController.addListener(_onNameChanged);
  }

  void _onNameChanged() {
    if (_applyingSuggestion) return;
    _search.query(_nameController.text);
  }

  void _applySuggestion(MedicineSuggestion suggestion) {
    _search.cancel();
    _applyingSuggestion = true;
    setState(() {
      _nameController.text = suggestion.brandName;
      _strengthController.text = suggestion.strength ?? '';
      _dosageFormController.text = suggestion.dosageForm ?? '';
      _suggestions = const [];
    });
    _applyingSuggestion = false;
  }

  @override
  void dispose() {
    _search.dispose();
    _nameController.removeListener(_onNameChanged);
    _nameController.dispose();
    _strengthController.dispose();
    _dosageFormController.dispose();
    _startDateController.dispose();
    _endDateController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    final startDate = _parseDate(_startDateController.text)!;
    final endDate = _endDateController.text.trim().isEmpty
        ? null
        : _parseDate(_endDateController.text);

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    try {
      final medication = await ref
          .read(medicationRepositoryProvider)
          .createMedication(
            widget.memberId,
            displayName: _nameController.text.trim(),
            strength: _strengthController.text,
            dosageForm: _dosageFormController.text,
            startDate: startDate,
            endDate: endDate,
            creationId: _creationId,
          );
      ref.invalidate(memberMedicationsProvider(widget.memberId));
      if (!mounted) return;
      context.pushReplacement(
        '/family/${widget.memberId}/medications/${medication.id}/routine',
      );
    } on ApiError catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  DateTime? _parseDate(String value) {
    final trimmed = value.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(trimmed)) return null;
    final parsed = DateTime.tryParse(trimmed);
    if (parsed == null || _dateOnly(parsed) != trimmed) return null;
    return parsed;
  }

  String _dateOnly(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  Future<void> _pickStartDate() async {
    final current = _parseDate(_startDateController.text) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked == null) return;
    setState(() {
      _startDateController.text = _dateOnly(picked);
      final end = _parseDate(_endDateController.text);
      if (end != null && end.isBefore(picked)) {
        _endDateController.clear();
      }
    });
  }

  Future<void> _pickEndDate() async {
    final start = _parseDate(_startDateController.text) ?? DateTime.now();
    final current = _parseDate(_endDateController.text) ?? start;
    final initial = current.isBefore(start) ? start : current;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: start,
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked == null) return;
    setState(() => _endDateController.text = _dateOnly(picked));
  }

  String? _validateStartDate(String? value) {
    final l10n = AppLocalizations.of(context);
    if (value == null || value.trim().isEmpty) return l10n.requiredFieldError;
    return _parseDate(value) == null ? l10n.invalidDateError : null;
  }

  String? _validateEndDate(String? value) {
    final l10n = AppLocalizations.of(context);
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final end = _parseDate(trimmed);
    if (end == null) return l10n.invalidDateError;
    final start = _parseDate(_startDateController.text);
    if (start != null && end.isBefore(start)) return l10n.invalidDateRange;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.addMedicationManually)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const Key('medicationName'),
                  controller: _nameController,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: l10n.medicineName),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return l10n.requiredFieldError;
                    }
                    return null;
                  },
                ),
                if (_suggestions.isNotEmpty)
                  _SuggestionList(
                    suggestions: _suggestions,
                    onPick: _applySuggestion,
                  ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('medicationStrength'),
                  controller: _strengthController,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: l10n.strengthLabel,
                    hintText: l10n.strengthHint,
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('medicationDosageForm'),
                  controller: _dosageFormController,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: l10n.dosageForm,
                    hintText: l10n.dosageFormHint,
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('medicationStartDate'),
                  controller: _startDateController,
                  readOnly: true,
                  onTap: _submitting ? null : _pickStartDate,
                  decoration: InputDecoration(
                    labelText: l10n.startDate,
                    suffixIcon: const Icon(Icons.calendar_today_outlined),
                  ),
                  validator: _validateStartDate,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('medicationEndDate'),
                  controller: _endDateController,
                  readOnly: true,
                  onTap: _submitting ? null : _pickEndDate,
                  decoration: InputDecoration(
                    labelText: l10n.endDate,
                    suffixIcon: _endDateController.text.isEmpty
                        ? const Icon(Icons.calendar_today_outlined)
                        : IconButton(
                            onPressed: _submitting
                                ? null
                                : () => setState(_endDateController.clear),
                            icon: const Icon(Icons.clear),
                          ),
                  ),
                  validator: _validateEndDate,
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _errorMessage!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 28),
                FilledButton(
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n.saveMedicine),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


class _SuggestionList extends StatelessWidget {
  const _SuggestionList({required this.suggestions, required this.onPick});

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
              style: Theme.of(context).textTheme.labelLarge,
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
