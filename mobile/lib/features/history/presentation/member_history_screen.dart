import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/history/data/history_repository.dart';
import 'package:familymed/features/history/domain/member_history.dart';
import 'package:familymed/features/today/presentation/dose_text.dart';
import 'package:familymed/features/today/data/screen_choice.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class MemberHistoryScreen extends StatefulWidget {
  const MemberHistoryScreen({
    super.key,
    required this.memberId,
    required this.repository,
  });

  final String memberId;
  final HistoryRepository repository;

  @override
  State<MemberHistoryScreen> createState() => _MemberHistoryScreenState();
}

class _MemberHistoryScreenState extends State<MemberHistoryScreen> {
  MemberHistory? _history;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final history = await widget.repository.load(widget.memberId);
      if (!mounted) return;
      setState(() => _history = history);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final history = _history;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.allRecords),
        actions: [
          IconButton(
            onPressed: _load,
            tooltip: l10n.retry,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: _error != null
            ? FamilyMedLoadError(onRetry: _load)
            : history == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                children: [
                  FamilyMedSoftCard(
                    child: Row(
                      children: [
                        FamilyMedAvatar(
                          name: history.memberName,
                          size: 52,
                          onSoftCard: true,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                history.memberName,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 2),
                              if (_percentage(history) != null)
                                Text(
                                  l10n.markedAdherence,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Before the first answer there is nothing to count.
                        if (_percentage(history) case final share?)
                          Text(
                            share,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(color: FamilyMedColors.primary),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  ...historyDays(context, history, onChanged: _load),
                ],
              ),
      ),
    );
  }

  String? _percentage(MemberHistory history) {
    final value = history.markedAdherencePercentage;
    if (value == null) return null;
    final text = '${compactQuantity(value)}%';
    return Localizations.localeOf(context).languageCode == 'bn'
        ? banglaDigits(text)
        : text;
  }
}

/// The last week at a glance, then each day with its doses in one card.
List<Widget> historyDays(
  BuildContext context,
  MemberHistory history, {
  required Future<void> Function() onChanged,
}) {
  final l10n = AppLocalizations.of(context);
  final days = history.days.where((day) => day.doses.isNotEmpty).toList();
  if (days.isEmpty) return [Text(l10n.noHistoryYet)];
  return [
    _WeekStrip(history: history),
    for (final day in days) ...[
      const SizedBox(height: 20),
      Text(
        _dayTitle(context, history, day.localDate),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (index, item) in day.doses.indexed) ...[
              if (index > 0) const Divider(height: 1, indent: 64),
              HistoryDoseRow(item: item, onChanged: onChanged),
            ],
          ],
        ),
      ),
    ],
  ];
}

String _dayTitle(BuildContext context, MemberHistory history, String date) {
  final l10n = AppLocalizations.of(context);
  final day = DateTime.parse(date);
  final today = DateTime.parse(history.toDate);
  return switch (DateUtils.dateOnly(today).difference(day).inHours) {
    0 => l10n.todayLabel,
    > 20 && < 28 => l10n.yesterdayLabel,
    _ => MaterialLocalizations.of(context).formatMediumDate(day),
  };
}

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.history});

  final MemberHistory history;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    final today = DateTime.parse(history.toDate);
    final byDate = {for (final day in history.days) day.localDate: day.doses};
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.lastSevenDays, style: text.labelMedium),
            const SizedBox(height: 12),
            Row(
              children: [
                for (var back = 6; back >= 0; back--)
                  Expanded(
                    child: _day(
                      context,
                      DateTime(today.year, today.month, today.day - back),
                      byDate,
                      locale,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _day(
    BuildContext context,
    DateTime date,
    Map<String, List<HistoryDose>> byDate,
    String locale,
  ) {
    final l10n = AppLocalizations.of(context);
    final statuses = [
      for (final item
          in byDate[DateFormat('yyyy-MM-dd', 'en').format(date)] ??
              const <HistoryDose>[])
        item.dose.status,
    ];
    // The most important thing about the day decides its mark.
    final status = [
      'missed',
      'skipped',
      'pending',
      'upcoming',
      'taken',
    ].where(statuses.contains).firstOrNull;
    return Semantics(
      label:
          '${DateFormat.EEEE(locale).format(date)}: '
          '${status == null ? l10n.noHistoryYet : doseStatusLabel(l10n, status)}',
      excludeSemantics: true,
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              DateFormat.E(locale).format(date),
              maxLines: 1,
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.15),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 6),
          status == null
              ? const SizedBox.square(
                  dimension: 32,
                  child: Icon(
                    Icons.circle,
                    size: 6,
                    color: FamilyMedColors.border,
                  ),
                )
              : DoseStatusIcon(status, size: 32),
        ],
      ),
    );
  }
}

class HistoryDoseRow extends ConsumerWidget {
  const HistoryDoseRow({
    super.key,
    required this.item,
    required this.onChanged,
  });

  final HistoryDose item;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final dose = item.dose;
    // Being due or taken is already said by the status itself.
    final notes = {
      for (final event in item.events)
        if (event.action == 'corrected')
          _correction(l10n, event)
        else if (event.action == 'snoozed')
          l10n.snoozedEvent,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        children: [
          DoseStatusIcon(dose.status),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  doseMedicineName(dose),
                  style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  '${formatLocalTime12h(context, dose.scheduledLocalTime)} • '
                  '${doseStatusLabel(l10n, dose.status)}',
                  style: text.bodySmall?.copyWith(
                    color: doseStatusLook(dose.status).color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (notes.isNotEmpty)
                  Text(notes.join(' • '), style: text.bodySmall),
              ],
            ),
          ),
          if (_isFinal(dose.status) &&
              ref.watch(canChangeProvider(dose.familyMemberId)))
            IconButton(
              key: Key('correct-${dose.id}'),
              tooltip: l10n.correctRecord,
              icon: const Icon(
                Icons.edit_outlined,
                size: 20,
                color: FamilyMedColors.textSecondary,
              ),
              onPressed: () async {
                await context.push(
                  '/doses/${dose.id}/correct?status=${dose.status}',
                  extra: dose,
                );
                if (context.mounted) await onChanged();
              },
            ),
        ],
      ),
    );
  }

  /// What the record said before, so a correction never hides anything.
  String _correction(AppLocalizations l10n, DoseHistoryEvent event) {
    final before = event.metadata['previous_status'];
    final after = event.metadata['new_status'];
    if (before is! String || after is! String) return l10n.correctedEvent;
    return l10n.changedFromTo(
      doseStatusLabel(l10n, before),
      doseStatusLabel(l10n, after),
    );
  }

  bool _isFinal(String status) =>
      status == 'taken' || status == 'skipped' || status == 'missed';
}
