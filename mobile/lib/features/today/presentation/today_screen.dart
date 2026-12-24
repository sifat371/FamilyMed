import 'dart:async';

import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/doses/data/dose_repository.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/today_member_group.dart';
import 'package:familymed/features/today/presentation/dose_card.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> {
  Timer? _refreshTimer;

  /// Shown as taken at once, while the answer is saved and sent.
  final Set<String> _justTaken = {};

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      ref.invalidate(todayProvider);
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _take(List<DoseProjection> doses) async {
    final ids = [for (final dose in doses) dose.id];
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repository = ref.read(doseRepositoryProvider);
    setState(() => _justTaken.addAll(ids));
    unawaited(HapticFeedback.mediumImpact());
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.markedTakenNotice),
          duration: const Duration(seconds: 6),
          persist: false,
          action: SnackBarAction(
            label: l10n.undo,
            onPressed: () => unawaited(_undo(repository, ids, messenger)),
          ),
        ),
      );
    try {
      await repository.markAllTaken(ids, occurredAt: DateTime.now().toUtc());
    } on Object {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.networkError)));
    }
    await _settle(ids);
  }

  Future<void> _undo(
    DoseRepository repository,
    List<String> ids,
    ScaffoldMessengerState messenger,
  ) async {
    final failed = AppLocalizations.of(context).undoFailed;
    setState(() => _justTaken.removeAll(ids));
    try {
      await repository.reopen(ids, occurredAt: DateTime.now().toUtc());
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
    await _settle(ids);
  }

  /// Hands over from the immediate picture to the saved one.
  Future<void> _settle(List<String> ids) async {
    if (!mounted) return;
    ref.invalidate(todayProvider);
    try {
      await ref.read(todayProvider.future);
    } on Object {
      // The screen already offers a retry.
    }
    if (mounted) setState(() => _justTaken.removeAll(ids));
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(todayProvider);
            await ref.read(todayProvider.future);
          },
          child: today.when(
            loading: () => ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 280),
                Center(child: CircularProgressIndicator()),
              ],
            ),
            error: (_, _) => ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 120),
                FamilyMedLoadError(
                  onRetry: () => ref.invalidate(todayProvider),
                ),
              ],
            ),
            data: _day,
          ),
        ),
      ),
    );
  }

  Widget _day(TodayLoadResult result) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();
    final members = [
      for (final group in result.groups) _MemberDay(group, now, _justTaken),
    ];
    final due = members.where((member) => member.due.isNotEmpty).toList();
    final next = [for (final member in members) ...member.later]
      ..sort((a, b) => a.effectiveReminderAt.compareTo(b.effectiveReminderAt));

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    greetingForTime(l10n, now),
                    key: const Key('todayGreeting'),
                    style: text.headlineMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    MaterialLocalizations.of(context).formatFullDate(now),
                    key: const Key('todayDateLine'),
                    style: text.bodyMedium?.copyWith(
                      color: FamilyMedColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FamilyMedPill(label: l10n.familyCare),
          ],
        ),
        const SizedBox(height: 20),
        if (result.isOffline) ...[
          _Notice(
            icon: Icons.cloud_off_outlined,
            color: FamilyMedColors.surface,
            title: l10n.offlineSavedDoses,
          ),
          const SizedBox(height: 14),
        ],
        if (result.groups.isEmpty)
          const _EmptyDay()
        else ...[
          for (final member in due) ...[
            _DueCard(member: member, onTaken: _take),
            const SizedBox(height: 14),
          ],
          if (due.isEmpty && next.isNotEmpty) ...[
            _Notice(
              key: const Key('nextDose'),
              icon: Icons.schedule_rounded,
              title: l10n.nextDose(
                formatInstantInTimezone12h(
                  context,
                  next.first.effectiveReminderAt,
                  next.first.timezone,
                ),
                next.first.familyMemberName ??
                    members
                        .firstWhere((m) => m.later.contains(next.first))
                        .group
                        .name,
              ),
            ),
            const SizedBox(height: 14),
          ] else if (due.isEmpty && members.any((m) => m.total > 0)) ...[
            _Notice(
              key: const Key('allDone'),
              icon: Icons.task_alt_rounded,
              color: FamilyMedColors.successSoft,
              foreground: FamilyMedColors.success,
              title: l10n.allDoneToday,
              body: l10n.allDoneTodayBody,
            ),
            const SizedBox(height: 14),
          ],
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 12),
            child: Text(l10n.todaysCare, style: text.titleMedium),
          ),
          for (final member in members) ...[
            _MemberCard(member: member),
            const SizedBox(height: 14),
          ],
        ],
      ],
    );
  }
}

/// One person's doses, sorted by what they need from the reader.
class _MemberDay {
  _MemberDay(this.group, DateTime now, Set<String> justTaken) {
    for (final dose in group.doses) {
      final status = justTaken.contains(dose.id) ? 'taken' : dose.statusAt(now);
      switch (status) {
        case 'taken':
          taken.add(dose);
        case 'skipped' || 'missed':
          unusual.add(dose);
        case 'pending' when !(dose.snoozedUntil?.isAfter(now) ?? false):
          due.add(dose);
        default:
          later.add(dose);
      }
    }
  }

  final TodayMemberGroup group;
  final List<DoseProjection> taken = [];
  final List<DoseProjection> unusual = [];
  final List<DoseProjection> due = [];
  final List<DoseProjection> later = [];

  int get total => group.doses.length;
}

/// What needs an answer right now, above everything else.
class _DueCard extends StatelessWidget {
  const _DueCard({required this.member, required this.onTaken});

  final _MemberDay member;
  final ValueChanged<List<DoseProjection>> onTaken;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final single = member.due.length == 1;
    // The same medicine still open from an earlier time: one tap must not
    // record several doses of it, so each one is answered on its own.
    final repeated =
        {for (final dose in member.due) dose.memberMedicationId}.length <
        member.due.length;
    return FamilyMedSoftCard(
      key: Key('dueCard-${member.group.memberId}'),
      color: FamilyMedColors.surface,
      borderColor: FamilyMedColors.primary,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FamilyMedAvatar(name: member.group.name),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.dueNow,
                      style: text.labelMedium?.copyWith(
                        color: FamilyMedColors.primary,
                      ),
                    ),
                    Text(member.group.name, style: text.titleLarge),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (final dose in member.due) ...[
            DoseCard(
              dose: dose,
              onTaken: single ? null : () => onTaken([dose]),
            ),
            const SizedBox(height: 10),
          ],
          if (!repeated) ...[
            const SizedBox(height: 2),
            FilledButton.icon(
              key: Key('takeDue-${member.group.memberId}'),
              onPressed: () => onTaken(member.due),
              icon: const Icon(Icons.check_rounded),
              label: Text(single ? l10n.markAsTaken : l10n.allTaken),
            ),
          ],
        ],
      ),
    );
  }
}

class _MemberCard extends StatelessWidget {
  const _MemberCard({required this.member});

  final _MemberDay member;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final blocks = <Widget>[
      if (member.taken.isNotEmpty) TakenDoses(doses: member.taken),
      for (final dose in [...member.unusual, ...member.later])
        DoseCard(dose: dose),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                FamilyMedAvatar(name: member.group.name, size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    member.group.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const SizedBox(width: 8),
                FamilyMedPill(
                  label: l10n.markedTakenSummary(
                    member.taken.length,
                    member.total,
                  ),
                  backgroundColor: FamilyMedColors.successSoft,
                  foregroundColor: FamilyMedColors.success,
                ),
              ],
            ),
            if (member.total > 0) ...[
              const SizedBox(height: 12),
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: member.taken.length / member.total,
                    minHeight: 6,
                    color: FamilyMedColors.success,
                    backgroundColor: FamilyMedColors.successSoft,
                  ),
                ),
              ),
            ],
            for (final block in blocks) ...[const SizedBox(height: 10), block],
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.color = FamilyMedColors.primarySoft,
    this.foreground = FamilyMedColors.primary,
  });

  final IconData icon;
  final String title;
  final String? body;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FamilyMedSoftCard(
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(icon, color: foreground),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (body != null) Text(body!, style: text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyDay extends StatelessWidget {
  const _EmptyDay();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Image.asset('assets/brand/logo_mark.png', height: 88),
          const SizedBox(height: 20),
          Text(
            l10n.noDosesToday,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            key: const Key('openFamilyButton'),
            onPressed: () => context.go('/family'),
            icon: const Icon(Icons.family_restroom),
            label: Text(l10n.familyTab),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('addFamilyMemberFromTodayButton'),
            onPressed: () => context.push('/family/new'),
            icon: const Icon(Icons.person_add_alt_1),
            label: Text(l10n.addFamilyMember),
          ),
        ],
      ),
    );
  }
}

/// Time-of-day greeting for the Today header.
String greetingForTime(AppLocalizations l10n, DateTime now) {
  // At 2 am the evening is not over yet for whoever is still up.
  if (now.hour < 4) return l10n.ctGreetingEvening;
  if (now.hour < 12) return l10n.ctGreetingMorning;
  if (now.hour < 17) return l10n.ctGreetingAfternoon;
  return l10n.ctGreetingEvening;
}
