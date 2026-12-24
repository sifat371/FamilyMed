import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/core/widgets/pick_chip.dart';
import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:familymed/features/schedules/domain/medicine_plan.dart';
import 'package:familymed/features/schedules/presentation/plan_text.dart';
import 'package:familymed/features/schedules/presentation/repeat_fields.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// When a medicine is taken, and behind one tap, how much, with what and on
/// which days.
class PlanEditor extends StatelessWidget {
  const PlanEditor({
    super.key,
    required this.plan,
    required this.onChanged,
    this.open = false,
  });

  final MedicinePlan plan;
  final ValueChanged<MedicinePlan> onChanged;

  /// Shows the days at once, when they are the question.
  final bool open;

  static const usualTimes = ['08:00', '13:00', '20:00', '22:00'];
  static const _usualAmounts = ['0.5', '1', '2'];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final times = {
      ...usualTimes,
      for (final time in plan.times) time.localTime,
    }.toList()..sort();
    final repeat = RepeatFields(
      repeat: plan.repeat,
      startDate: plan.startDate,
      lastStartDate: plan.endDate,
      onChanged: (repeat) => onChanged(plan.withRepeat(repeat)),
      onStartDateChanged: (date) => onChanged(plan.withStart(date)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.remindAt, style: text.bodySmall),
        const SizedBox(height: 6),
        PickChips(
          children: [
            for (final time in times)
              PickChip(
                key: Key('time-$time'),
                label: formatShortTime(context, time),
                selected: plan.hasTime(time),
                onTap: () => onChanged(plan.toggleTime(time)),
              ),
            PickChip(
              key: const Key('otherTime'),
              label: l10n.otherTime,
              selected: false,
              onTap: plan.times.length >= MedicinePlan.maxTimes
                  ? null
                  : () => _pickTime(context),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const Key('planDetails'),
            initiallyExpanded: open,
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: Text(
              l10n.amountFoodDays,
              style: text.bodyLarge?.copyWith(
                color: FamilyMedColors.primary,
                fontWeight: FontWeight.w500,
              ),
            ),
            children: [
              if (open) ...[repeat, const SizedBox(height: 14)],
              for (final time in plan.times) _amounts(context, time),
              PickChips(
                children: [
                  for (final (value, label) in [
                    ('unspecified', l10n.anyTime),
                    ('before_food', l10n.beforeFood),
                    ('after_food', l10n.afterFood),
                    ('with_food', l10n.withFood),
                  ])
                    PickChip(
                      key: Key('meal-$value'),
                      label: label,
                      selected: value == _shownMeal,
                      onTap: () => onChanged(plan.withMeal(value)),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (!open) repeat,
              const SizedBox(height: 12),
              if (plan.repeat.kind != RepeatKind.interval) ...[
                _DateField(
                  key: const Key('planStart'),
                  label: l10n.startDate,
                  value: plan.startDate,
                  first: DateTime(2000),
                  onPicked: (date) => onChanged(plan.withStart(date)),
                ),
                const SizedBox(height: 12),
              ],
              _DateField(
                key: const Key('planEnd'),
                label: l10n.endDate,
                value: plan.endDate,
                first: plan.startDate,
                onPicked: (date) => onChanged(plan.withEnd(date)),
                onCleared: () => onChanged(plan.withEnd(null)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// "none" and "unspecified" both mean that food does not matter here.
  String get _shownMeal => plan.meal == 'none' ? 'unspecified' : plan.meal;

  Widget _amounts(BuildContext context, PlanTime time) {
    final l10n = AppLocalizations.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final current = compactQuantity(time.quantity);
    final usual = _usualAmounts.contains(current);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            plan.times.length == 1
                ? l10n.amountTitle
                : l10n.amountAt(formatShortTime(context, time.localTime)),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          PickChips(
            children: [
              for (final amount in _usualAmounts)
                PickChip(
                  key: Key('amount-${time.localTime}-$amount'),
                  label: amount == current
                      ? doseAmount(amount, time.unit, language)
                      : shortAmount(amount, language),
                  selected: amount == current,
                  onTap: () =>
                      onChanged(plan.withAmount(time.localTime, amount)),
                ),
              PickChip(
                key: Key('amount-${time.localTime}-other'),
                label: usual
                    ? l10n.otherAmount
                    : doseAmount(time.quantity, time.unit, language),
                selected: !usual,
                onTap: () => _typeAmount(context, time),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickTime(BuildContext context) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 8, minute: 0),
      helpText: AppLocalizations.of(context).reminderTime,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
        child: child!,
      ),
    );
    if (picked == null) return;
    final time = localTimeFromTimeOfDay(picked);
    if (!plan.hasTime(time)) onChanged(plan.toggleTime(time));
  }

  Future<void> _typeAmount(BuildContext context, PlanTime time) async {
    final answer = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _AmountDialog(time: time),
    );
    if (answer == null) return;
    onChanged(plan.withAmount(time.localTime, answer.$1, unit: answer.$2));
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    super.key,
    required this.label,
    required this.value,
    required this.first,
    required this.onPicked,
    this.onCleared,
  });

  final String label;
  final DateTime? value;
  final DateTime first;
  final ValueChanged<DateTime> onPicked;
  final VoidCallback? onCleared;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final value = this.value;
    return InkWell(
      onTap: () async {
        final today = DateUtils.dateOnly(DateTime.now());
        final initial = value ?? (today.isBefore(first) ? first : today);
        final picked = await showDatePicker(
          context: context,
          initialDate: initial.isBefore(first) ? first : initial,
          firstDate: first,
          lastDate: DateTime(2100),
          helpText: label,
        );
        if (picked != null) onPicked(picked);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: value != null && onCleared != null
              ? IconButton(
                  tooltip: l10n.clearEnd,
                  onPressed: onCleared,
                  icon: const Icon(Icons.close_rounded),
                )
              : const Icon(Icons.calendar_today_outlined),
        ),
        child: Text(
          value == null ? l10n.noEndDate : shortDate(context, value),
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ),
    );
  }
}

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.time});

  final PlanTime time;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final _quantity = TextEditingController(
    text: compactQuantity(widget.time.quantity),
  );
  late final _unit = TextEditingController(text: widget.time.unit);
  bool _wrong = false;

  @override
  void dispose() {
    _quantity.dispose();
    _unit.dispose();
    super.dispose();
  }

  void _save() {
    // A Bangla keyboard writes Bangla digits, and often a comma.
    final typed = latinDigits(_quantity.text).trim().replaceAll(',', '.');
    final value = double.tryParse(typed);
    final unit = _unit.text.trim();
    if (value == null || value <= 0 || value > 1000 || unit.isEmpty) {
      setState(() => _wrong = true);
      return;
    }
    Navigator.of(context).pop((compactQuantity('$value'), unit));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.amountTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('amountQuantity'),
            controller: _quantity,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: l10n.quantity,
              errorText: _wrong ? l10n.requiredFieldError : null,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('amountUnit'),
            controller: _unit,
            maxLength: 40,
            decoration: InputDecoration(
              labelText: l10n.unitLabel,
              counterText: '',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('amountSave'),
          style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
          onPressed: _save,
          child: Text(l10n.saveLabel),
        ),
      ],
    );
  }
}
