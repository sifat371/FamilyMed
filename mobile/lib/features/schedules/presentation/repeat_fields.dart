import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// "How often": every day, certain weekdays, or every few days.
class RepeatFields extends StatelessWidget {
  const RepeatFields({
    super.key,
    required this.repeat,
    required this.startDate,
    required this.lastStartDate,
    required this.onChanged,
    required this.onStartDateChanged,
  });

  final ScheduleRepeat repeat;

  /// Every few days is counted from here.
  final DateTime startDate;
  final DateTime? lastStartDate;
  final ValueChanged<ScheduleRepeat> onChanged;
  final ValueChanged<DateTime> onStartDateChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<RepeatKind>(
          key: const Key('repeatKind'),
          isExpanded: true,
          initialValue: repeat.kind,
          decoration: InputDecoration(labelText: l10n.howOften),
          items: [
            for (final (kind, label) in [
              (RepeatKind.daily, l10n.repeatDaily),
              (RepeatKind.weekdays, l10n.repeatWeekdays),
              (RepeatKind.interval, l10n.repeatInterval),
            ])
              DropdownMenuItem(
                value: kind,
                child: Text(label, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (kind) {
            if (kind != null) onChanged(repeat.withKind(kind));
          },
        ),
        if (repeat.kind == RepeatKind.weekdays) ...[
          const SizedBox(height: 14),
          Text(l10n.chooseDays, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final day in _weekOrder(context))
                FilterChip(
                  key: Key('weekday$day'),
                  label: Text(_dayName(context, day)),
                  // Filled instead of ticked, so the row does not move.
                  showCheckmark: false,
                  selectedColor: Theme.of(context).colorScheme.primary,
                  labelStyle: TextStyle(
                    color: repeat.weekdays.contains(day)
                        ? Theme.of(context).colorScheme.onPrimary
                        : Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                  selected: repeat.weekdays.contains(day),
                  onSelected: (_) => onChanged(repeat.toggleWeekday(day)),
                ),
            ],
          ),
        ],
        if (repeat.kind == RepeatKind.interval) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              IconButton.filledTonal(
                key: const Key('fewerDays'),
                tooltip: l10n.fewerDays,
                onPressed: repeat.intervalDays > ScheduleRepeat.minInterval
                    ? () => onChanged(
                        repeat.withInterval(repeat.intervalDays - 1),
                      )
                    : null,
                icon: const Icon(Icons.remove),
              ),
              Expanded(
                child: Text(
                  l10n.everyNDays(repeat.intervalDays),
                  key: const Key('intervalLabel'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton.filledTonal(
                key: const Key('moreDays'),
                tooltip: l10n.moreDays,
                onPressed: repeat.intervalDays < ScheduleRepeat.maxInterval
                    ? () => onChanged(
                        repeat.withInterval(repeat.intervalDays + 1),
                      )
                    : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          const SizedBox(height: 14),
          InkWell(
            key: const Key('intervalStart'),
            onTap: () => _pickStart(context),
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: l10n.intervalFrom,
                suffixIcon: const Icon(Icons.calendar_today_outlined),
              ),
              child: Text(
                MaterialLocalizations.of(context).formatMediumDate(startDate),
              ),
            ),
          ),
          const SizedBox(height: 10),
          // "Every 2 days" is read in more than one way. Real dates are not.
          Text(
            l10n.comingDoseDays(
              repeat
                  .comingDays(from: startDate, today: DateTime.now())
                  .map(MaterialLocalizations.of(context).formatMediumDate)
                  .join(' · '),
            ),
            key: const Key('comingDoseDays'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ],
    );
  }

  Future<void> _pickStart(BuildContext context) async {
    final today = DateUtils.dateOnly(DateTime.now());
    var first = today.subtract(const Duration(days: 30));
    if (startDate.isBefore(first)) first = startDate;
    var last = lastStartDate ?? today.add(const Duration(days: 60));
    if (startDate.isAfter(last)) last = startDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: startDate,
      firstDate: first,
      lastDate: last,
      helpText: AppLocalizations.of(context).intervalFrom,
    );
    if (picked != null) onStartDateChanged(picked);
  }

  /// ISO weekdays, starting on the day this language's calendars start.
  static List<int> _weekOrder(BuildContext context) {
    final first = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    return [for (var i = 0; i < 7; i++) (first + i + 6) % 7 + 1];
  }

  static String _dayName(BuildContext context, int isoDay) =>
      // 1 January 2024 was a Monday.
      DateFormat.E(
        Localizations.localeOf(context).toString(),
      ).format(DateTime(2024, 1, isoDay));
}
