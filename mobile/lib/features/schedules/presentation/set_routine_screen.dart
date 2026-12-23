import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:familymed/core/notifications/reminder_coordinator.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/prescriptions/domain/dose_pattern.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/schedules/data/schedule_repository.dart';
import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:familymed/features/schedules/presentation/repeat_fields.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class SetRoutineScreen extends ConsumerStatefulWidget {
  const SetRoutineScreen({
    super.key,
    required this.memberId,
    required this.medicationId,
    this.routinePrefill,
    this.blankFirstRow = false,
    this.progressLabel,
    this.saveLabel,
    this.prefillNotice,
    this.sourceNote,
    this.onSaved,
    this.onSkip,
    this.sourceInstruction,
    this.nonDaily = false,
  });

  final String memberId;
  final String medicationId;

  /// Prescription-derived defaults. Only applied when no routine exists yet.
  final RoutinePrefill? routinePrefill;

  /// Start with an empty row when the prescription pattern could not be read.
  final bool blankFirstRow;

  /// Replaces the default "Set routine" pill, e.g. "Medicine 1 of 2".
  final String? progressLabel;

  /// Replaces the default save label, e.g. "Next medicine".
  final String? saveLabel;

  /// Explains a prefill or a missing pattern. Shown above the form.
  final String? prefillNotice;

  /// Short line under the medicine name, e.g. "Confirmed from prescription".
  final String? sourceNote;

  /// When set, called after a successful save instead of the default navigation.
  final VoidCallback? onSaved;

  /// When set, the user may leave this medicine without a routine.
  final VoidCallback? onSkip;

  /// The written instruction, kept with the routine even when no time was filled in.
  final String? sourceInstruction;

  /// The prescription does not describe a daily medicine. The days must be
  /// chosen, and saving it as daily asks first.
  final bool nonDaily;

  @override
  ConsumerState<SetRoutineScreen> createState() => _SetRoutineScreenState();
}

class _SetRoutineScreenState extends ConsumerState<SetRoutineScreen> {
  final _formKey = GlobalKey<FormState>();
  final _instruction = TextEditingController();
  final List<_RoutineRow> _rows = <_RoutineRow>[_RoutineRow()];
  String _mealRelation = 'unspecified';
  late ScheduleRepeat _repeat = ScheduleRepeat(
    kind: widget.nonDaily ? RepeatKind.weekdays : RepeatKind.daily,
  );
  DateTime? _startDate;
  String? _scheduleId;
  MedicationSchedule? _existingSchedule;
  bool _loading = false;
  bool _initializing = true;
  bool _loadFailed = false;
  MemberMedication? _medication;
  String? _memberTimezone;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_loadExisting);
  }

  Future<void> _loadExisting() async {
    setState(() {
      _initializing = true;
      _loadFailed = false;
      _error = null;
    });
    try {
      final schedule = await ref
          .read(scheduleRepositoryProvider)
          .getCurrentSchedule(widget.medicationId);
      if (!mounted) return;
      final medication = await ref
          .read(medicationRepositoryProvider)
          .getMedication(widget.medicationId);
      if (!mounted) return;
      _medication = medication;
      if (schedule == null) {
        final member = await ref
            .read(familyRepositoryProvider)
            .getMember(widget.memberId);
        if (!mounted) return;
        _memberTimezone = member.timezone;
        _startDate = medication.startDate;
        final prefill = widget.routinePrefill;
        if (prefill != null) {
          _instruction.text = prefill.rawInstruction;
          _mealRelation = prefill.mealRelation;
          for (final row in _rows) {
            row.dispose();
          }
          _rows
            ..clear()
            ..addAll(
              prefill.times.map(
                (item) => _RoutineRow(
                  time: item.localTime,
                  quantity: item.quantity,
                  unit: medication.dosageForm ?? '',
                ),
              ),
            );
        } else if (widget.blankFirstRow) {
          _instruction.text = widget.sourceInstruction ?? '';
          for (final row in _rows) {
            row.dispose();
          }
          _rows
            ..clear()
            ..add(_RoutineRow(quantity: '', unit: medication.dosageForm ?? ''));
        }
        return;
      }
      _scheduleId = schedule.id;
      _existingSchedule = schedule;
      _repeat = schedule.repeat;
      _startDate = schedule.startDate;
      _instruction.text = schedule.rawInstruction ?? '';
      _mealRelation = schedule.mealRelation ?? 'unspecified';
      for (final row in _rows) {
        row.dispose();
      }
      _rows
        ..clear()
        ..addAll(
          schedule.times.map(
            (item) => _RoutineRow(
              time: item.localTime,
              quantity: compactQuantity(item.quantityText),
              unit: item.unit,
            ),
          ),
        );
      setState(() {});
    } on Object {
      if (mounted) {
        setState(() {
          _loadFailed = true;
          _error = AppLocalizations.of(context).networkError;
        });
      }
    } finally {
      if (mounted) setState(() => _initializing = false);
    }
  }

  @override
  void dispose() {
    _instruction.dispose();
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_initializing ||
        _loadFailed ||
        _loading ||
        !_formKey.currentState!.validate()) {
      return;
    }
    final clocks = _rows.map((row) => row.time).toList();
    if (clocks.toSet().length != clocks.length) {
      setState(
        () => _error = AppLocalizations.of(context).duplicateReminderTimes,
      );
      return;
    }
    if (!_repeat.isComplete) {
      setState(() => _error = AppLocalizations.of(context).chooseDaysError);
      return;
    }
    if (widget.nonDaily &&
        _repeat.kind == RepeatKind.daily &&
        !await _confirmDaily()) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final existing = _existingSchedule;
      final draft = ScheduleDraft(
        rawInstruction: _instruction.text,
        mealRelation: _mealRelation,
        timezone: existing?.timezone ?? _memberTimezone!,
        startDate: _startDate!,
        endDate: existing == null ? _medication!.endDate : existing.endDate,
        repeat: _repeat,
        times: _rows
            .map(
              (row) => ScheduleDraftTime(
                period: _periodForTime(row.time),
                localTime: row.time,
                quantityText: row.quantity.text.trim(),
                unit: row.unit.text.trim(),
              ),
            )
            .toList(growable: false),
      );
      final isNewRoutine = _scheduleId == null;
      if (isNewRoutine) {
        await ref
            .read(scheduleRepositoryProvider)
            .createSchedule(widget.medicationId, draft);
      } else {
        await ref
            .read(scheduleRepositoryProvider)
            .updateSchedule(_scheduleId!, draft);
      }
      try {
        await ref.read(reminderCoordinatorProvider).refresh();
      } on Object {
        // The routine is already saved; reminder refresh is best-effort.
      }
      ref.invalidate(todayProvider);
      ref.invalidate(memberMedicationsProvider(widget.memberId));
      if (!mounted) return;
      final onSaved = widget.onSaved;
      if (onSaved != null) {
        onSaved();
        return;
      }
      if (isNewRoutine) {
        context.pushReplacement(
          '/family/${widget.memberId}/medications/${widget.medicationId}/reminders',
        );
      } else {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/today');
        }
      }
    } on ApiError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// A weekly medicine taken daily can be dangerous, so this is never a silent save.
  Future<bool> _confirmDaily() async {
    final l10n = AppLocalizations.of(context);
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.rxDailyWarningTitle),
        content: Text(l10n.rxDailyWarningBody(widget.sourceInstruction ?? '')),
        actions: [
          TextButton(
            key: const Key('saveAsDaily'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.rxSaveAsDaily),
          ),
          FilledButton(
            key: const Key('cancelDaily'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.rxDailyGoBack),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  String _periodForTime(String localTime) {
    final hour = int.tryParse(localTime.split(':').first) ?? 0;
    if (hour >= 5 && hour < 12) return 'morning';
    if (hour >= 12 && hour < 17) return 'afternoon';
    if (hour >= 17 && hour < 21) return 'evening';
    return 'night';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  children: [
                    if (_initializing) const LinearProgressIndicator(),
                    if (widget.progressLabel != null) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FamilyMedPill(label: widget.progressLabel!),
                      ),
                      const SizedBox(height: 14),
                    ],
                    Text(
                      l10n.setRoutine,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    if (_medication != null) ...[
                      const SizedBox(height: 16),
                      FamilyMedSoftCard(
                        color: widget.sourceNote == null
                            ? FamilyMedColors.primarySoft
                            : FamilyMedColors.successSoft,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              [
                                _medication!.displayName,
                                _medication!.strength,
                              ].whereType<String>().join(' '),
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            if (widget.sourceNote != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                widget.sourceNote!,
                                key: const Key('routineSourceNote'),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    if (widget.prefillNotice != null) ...[
                      const SizedBox(height: 14),
                      FamilyMedSoftCard(
                        key: const Key('routinePrefillNotice'),
                        color: FamilyMedColors.warningSoft,
                        child: Text(
                          widget.prefillNotice!,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      l10n.reminderPrescriptionDisclaimer,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: FamilyMedColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              key: const Key('routineInstruction'),
                              controller: _instruction,
                              decoration: InputDecoration(
                                labelText: l10n.sourceInstruction,
                                hintText: l10n.sourceInstructionHint,
                              ),
                            ),
                            const SizedBox(height: 14),
                            DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: _mealRelation,
                              decoration: InputDecoration(
                                labelText: l10n.mealRelation,
                              ),
                              items:
                                  <String, String>{
                                        'unspecified': l10n.unspecified,
                                        'before_food': l10n.beforeFood,
                                        'after_food': l10n.afterFood,
                                        'with_food': l10n.withFood,
                                        'none': l10n.noMealRelation,
                                      }.entries
                                      .map(
                                        (entry) => DropdownMenuItem(
                                          value: entry.key,
                                          child: Text(
                                            entry.value,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      )
                                      .toList(growable: false),
                              onChanged: (value) {
                                if (value != null) {
                                  setState(() => _mealRelation = value);
                                }
                              },
                            ),
                            if (!_initializing && _startDate != null) ...[
                              const SizedBox(height: 14),
                              RepeatFields(
                                repeat: _repeat,
                                startDate: _startDate!,
                                lastStartDate: _existingSchedule == null
                                    ? _medication?.endDate
                                    : _existingSchedule!.endDate,
                                onChanged: (value) => setState(() {
                                  _repeat = value;
                                  _error = null;
                                }),
                                onStartDateChanged: (value) =>
                                    setState(() => _startDate = value),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FamilyMedSectionLabel(l10n.reminderTime),
                        TextButton.icon(
                          key: const Key('addReminderTimeButton'),
                          onPressed: _rows.length >= 8
                              ? null
                              : () => setState(() => _rows.add(_RoutineRow())),
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(l10n.addReminderTime),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (var index = 0; index < _rows.length; index++)
                      _RoutineRowFields(
                        index: index,
                        row: _rows[index],
                        canRemove: _rows.length > 1,
                        onTimeChanged: (value) {
                          setState(() => _rows[index].time = value);
                        },
                        onRemove: () {
                          setState(() {
                            final row = _rows.removeAt(index);
                            row.dispose();
                          });
                        },
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null) ...[
                      Text(
                        _error!,
                        key: const Key('routineError'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton(
                      onPressed: _loading || _initializing || _loadFailed
                          ? null
                          : _submit,
                      child: _loading
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(widget.saveLabel ?? l10n.saveRoutine),
                    ),
                    if (widget.onSkip != null)
                      TextButton(
                        key: const Key('skipRoutine'),
                        onPressed: _loading ? null : widget.onSkip,
                        child: Text(l10n.rxSkipRoutine),
                      ),
                    if (_loadFailed)
                      TextButton(
                        onPressed: _loadExisting,
                        child: Text(l10n.retry),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoutineRow {
  _RoutineRow({
    this.time = '08:00',
    String quantity = '1',
    String unit = 'tablet',
  }) : quantity = TextEditingController(text: quantity),
       unit = TextEditingController(text: unit);

  String time;
  final TextEditingController quantity;
  final TextEditingController unit;

  void dispose() {
    quantity.dispose();
    unit.dispose();
  }
}

class _RoutineRowFields extends StatelessWidget {
  const _RoutineRowFields({
    required this.index,
    required this.row,
    required this.canRemove,
    required this.onTimeChanged,
    required this.onRemove,
  });

  final int index;
  final _RoutineRow row;
  final bool canRemove;
  final ValueChanged<String> onTimeChanged;
  final VoidCallback onRemove;

  Future<void> _pickTime(BuildContext context) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: timeOfDayFromLocalTime(row.time),
      helpText: AppLocalizations.of(context).reminderTime,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (picked != null) {
      onTimeChanged(localTimeFromTimeOfDay(picked));
    }
  }

  static const _padding = EdgeInsets.symmetric(horizontal: 12, vertical: 16);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            flex: 9,
            child: InkWell(
              key: Key('routineTime$index'),
              onTap: () => _pickTime(context),
              borderRadius: BorderRadius.circular(4),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: l10n.reminderTime,
                  contentPadding: _padding,
                  suffixIcon: const Icon(Icons.schedule),
                ),
                child: Text(
                  formatLocalTime12h(context, row.time),
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: TextFormField(
              controller: row.quantity,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: l10n.quantity,
                contentPadding: _padding,
              ),
              validator: (value) {
                final parsed = double.tryParse(value?.trim() ?? '');
                return parsed != null && parsed > 0
                    ? null
                    : l10n.requiredFieldError;
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: TextFormField(
              controller: row.unit,
              decoration: InputDecoration(
                labelText: l10n.unitLabel,
                contentPadding: _padding,
              ),
              validator: (value) => (value?.trim().isNotEmpty ?? false)
                  ? null
                  : l10n.requiredFieldError,
            ),
          ),
          if (canRemove) ...[
            const SizedBox(width: 4),
            IconButton(
              key: Key('removeRoutineTime$index'),
              onPressed: onRemove,
              tooltip: l10n.removeReminderTime,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ],
      ),
    );
  }
}
