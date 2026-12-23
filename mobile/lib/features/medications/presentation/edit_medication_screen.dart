import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/presentation/medicine_suggestions.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class EditMedicationScreen extends ConsumerStatefulWidget {
  const EditMedicationScreen({
    super.key,
    required this.memberId,
    required this.medicationId,
  });

  final String memberId;
  final String medicationId;

  @override
  ConsumerState<EditMedicationScreen> createState() =>
      _EditMedicationScreenState();
}

class _EditMedicationScreenState extends ConsumerState<EditMedicationScreen>
    with MedicineSuggestionsMixin<EditMedicationScreen> {
  @override
  TextEditingController get medicineNameController => _nameController;
  @override
  TextEditingController get medicineStrengthController => _strengthController;
  @override
  TextEditingController get medicineDosageFormController =>
      _dosageFormController;

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _strengthController = TextEditingController();
  final _dosageFormController = TextEditingController();
  final _startDateController = TextEditingController();
  final _endDateController = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    initSuggestions();
    Future<void>.microtask(_load);
  }

  Future<void> _load() async {
    try {
      final medication = await ref
          .read(medicationRepositoryProvider)
          .getMedication(widget.medicationId);
      if (!mounted) return;
      fillWithoutSearch(() {
        _nameController.text = medication.displayName;
        _strengthController.text = medication.strength ?? '';
        _dosageFormController.text = medication.dosageForm ?? '';
      });
      _startDateController.text = _dateOnly(medication.startDate);
      _endDateController.text =
          medication.endDate == null ? '' : _dateOnly(medication.endDate!);
    } on ApiError catch (error) {
      if (!mounted) return;
      _errorMessage = error.message;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    disposeSuggestions();
    _nameController.dispose();
    _strengthController.dispose();
    _dosageFormController.dispose();
    _startDateController.dispose();
    _endDateController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final startDate = _parseDate(_startDateController.text)!;
    final endDate = _endDateController.text.trim().isEmpty
        ? null
        : _parseDate(_endDateController.text);

    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    try {
      await ref.read(medicationRepositoryProvider).updateMedication(
            widget.medicationId,
            displayName: _nameController.text.trim(),
            strength: _strengthController.text,
            dosageForm: _dosageFormController.text,
            startDate: startDate,
            endDate: endDate,
          );
      ref.invalidate(memberMedicationsProvider(widget.memberId));
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/family/${widget.memberId}');
      }
    } on ApiError catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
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
      appBar: AppBar(title: Text(l10n.editMedicine)),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        key: const Key('editMedicationName'),
                        controller: _nameController,
                        textInputAction: TextInputAction.next,
                        decoration:
                            InputDecoration(labelText: l10n.medicineName),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                                ? l10n.requiredFieldError
                                : null,
                      ),
                      suggestionPanel(),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('editMedicationStrength'),
                        controller: _strengthController,
                        textInputAction: TextInputAction.next,
                        decoration:
                            InputDecoration(labelText: l10n.strengthLabel),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('editMedicationDosageForm'),
                        controller: _dosageFormController,
                        textInputAction: TextInputAction.next,
                        decoration:
                            InputDecoration(labelText: l10n.dosageForm),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('editMedicationStartDate'),
                        controller: _startDateController,
                        readOnly: true,
                        onTap: _saving ? null : _pickStartDate,
                        decoration: InputDecoration(
                          labelText: l10n.startDate,
                          suffixIcon:
                              const Icon(Icons.calendar_today_outlined),
                        ),
                        validator: _validateStartDate,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('editMedicationEndDate'),
                        controller: _endDateController,
                        readOnly: true,
                        onTap: _saving ? null : _pickEndDate,
                        decoration: InputDecoration(
                          labelText: l10n.endDate,
                          suffixIcon:
                              const Icon(Icons.calendar_today_outlined),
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
                        onPressed: _saving ? null : _save,
                        child: _saving
                            ? const SizedBox.square(
                                dimension: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(l10n.saveChanges),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
