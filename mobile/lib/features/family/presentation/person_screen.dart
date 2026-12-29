import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/time/local_time_format.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/core/widgets/foil_strip.dart';
import 'package:familymed/core/widgets/medicine_mark.dart';
import 'package:familymed/features/doses/data/dose_answers.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/history/data/history_repository.dart';
import 'package:familymed/features/history/domain/week.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/medications/presentation/medicine_detail.dart';
import 'package:familymed/features/medications/presentation/medicine_sheet.dart';
import 'package:familymed/features/medications/presentation/stock_part.dart';
import 'package:familymed/features/today/data/screen_choice.dart';
import 'package:familymed/features/today/presentation/day_pockets.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/features/today/presentation/dose_text.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

/// One person: their week, their medicines, and nothing else to manage.
class PersonScreen extends ConsumerStatefulWidget {
  const PersonScreen({super.key, required this.memberId, this.medicationId});

  final String memberId;

  /// Opens this medicine at once.
  final String? medicationId;

  @override
  ConsumerState<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends ConsumerState<PersonScreen> {
  @override
  void initState() {
    super.initState();
    final medicine = widget.medicationId;
    if (medicine == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _open(medicine);
    });
  }

  Future<void> _open(String medicationId) async {
    await showMedicineSheet(
      context,
      memberId: widget.memberId,
      medicationId: medicationId,
    );
    if (mounted) ref.invalidate(memberHistoryProvider(widget.memberId));
  }

  Future<void> _refresh() async {
    ref
      ..invalidate(todayProvider)
      ..invalidate(memberHistoryProvider(widget.memberId))
      ..invalidate(memberMedicationsProvider(widget.memberId));
    try {
      await ref.read(memberMedicationsProvider(widget.memberId).future);
    } on Object {
      // Shown on the page.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final id = widget.memberId;
    final now = DateTime.now();
    final group = ref
        .watch(todayProvider)
        .valueOrNull
        ?.groups
        .where((group) => group.memberId == id)
        .firstOrNull;
    final day = group == null
        ? null
        : PersonDay(group, now: now, answers: ref.watch(doseAnswersProvider));
    final name =
        ref.watch(familyMemberProvider(id)).valueOrNull?.name ??
        group?.name ??
        '';
    final medicines = ref.watch(memberMedicationsProvider(id));
    final next = nextDoses(
      ref.watch(savedRemindersProvider).valueOrNull ?? const [],
      now: now,
    );
    final mayChange = ref.watch(canChangeProvider(id));
    final myId = ref.watch(authControllerProvider.select((a) => a.user?.id));

    return Scaffold(
      appBar: AppBar(
        title: Text(name),
        actions: [
          if (mayChange)
            IconButton(
              key: const Key('editPerson'),
              tooltip: l10n.editDetails,
              onPressed: () => context.push('/family/$id/edit'),
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              if (day != null && day.doses.isNotEmpty) ...[
                FoilStrip(dayPockets(context, day, myId: myId)),
                const SizedBox(height: 14),
              ],
              _Week(memberId: id),
              const SizedBox(height: 6),
              SectionHeader(
                title: l10n.medicinesTitle,
                action: mayChange ? l10n.addShort : null,
                actionKey: const Key('personAddMedicine'),
                onAction: () => context.push('/add?person=$id'),
              ),
              ...medicines.when(
                skipLoadingOnRefresh: true,
                loading: () => [
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
                error: (_, _) => [
                  FamilyMedLoadError(
                    onRetry: () =>
                        ref.invalidate(memberMedicationsProvider(id)),
                  ),
                ],
                data: (items) => _medicines(items, day, next, now),
              ),
              const SizedBox(height: 14),
              const Divider(height: 1),
              _PageLink(
                key: const Key('openDoctorPage'),
                label: l10n.doctorPage,
                onTap: () => context.push('/family/$id/doctor'),
              ),
              const Divider(height: 1),
              _PageLink(
                key: const Key('openPrescriptions'),
                label: l10n.prescriptionsTitle,
                onTap: () => context.push('/family/$id/prescriptions'),
              ),
              const Divider(height: 1),
              _PageLink(
                key: const Key('openRecords'),
                label: l10n.allRecords,
                onTap: () => context.push('/family/$id/history'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _medicines(
    List<MemberMedication> items,
    PersonDay? day,
    Map<String, DoseProjection> next,
    DateTime now,
  ) {
    final l10n = AppLocalizations.of(context);
    final current = items.where((item) => !isPastMedicine(item)).toList();
    final past = items.where(isPastMedicine).toList();
    return [
      if (current.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(l10n.noMedicinesFor),
        ),
      for (final (index, item) in current.indexed) ...[
        if (index > 0) const Divider(height: 1),
        MedicineLine(
          key: Key('medicine-${item.id}'),
          name: nameWithStrength(item.displayName, item.strength),
          warning: buySoonLine(context, item.stock),
          detail: medicineDetail(
            context,
            item,
            day: day,
            next: next[item.id],
            now: now,
          ),
          trailing: _TodayTimes(
            day: day,
            doses:
                day?.doses
                    .where((dose) => dose.memberMedicationId == item.id)
                    .toList() ??
                const [],
          ),
          onTap: () => _open(item.id),
        ),
      ],
      if (past.isNotEmpty)
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const Key('pastMedicines'),
            tilePadding: EdgeInsets.zero,
            title: Text(
              l10n.pastMedicines,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: FamilyMedColors.textSecondary,
              ),
            ),
            children: [
              for (final item in past)
                MedicineLine(
                  name: nameWithStrength(item.displayName, item.strength),
                ),
            ],
          ),
        ),
    ];
  }
}

class _TodayTimes extends ConsumerWidget {
  const _TodayTimes({required this.day, required this.doses});

  final PersonDay? day;
  final List<DoseProjection> doses;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final myId = ref.watch(authControllerProvider.select((a) => a.user?.id));
    final style = Theme.of(context).textTheme.bodySmall;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * .42,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final dose in doses)
            Text.rich(
              TextSpan(
                text: '${formatShortTime(context, dose.scheduledLocalTime)}  ',
                children: [
                  switch (day!.momentOf(dose)) {
                    DoseMoment.taken => TextSpan(
                      text:
                          answeredBy(context, dose, myId: myId) ??
                          l10n.takenButton,
                      style: const TextStyle(
                        color: FamilyMedColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    DoseMoment.missed => _attention(
                      dose.status == 'missed'
                          ? l10n.pocketNotMarked
                          : l10n.missedShort,
                    ),
                    DoseMoment.due => _attention(l10n.momentNow),
                    DoseMoment.late => _attention(l10n.momentLate),
                    DoseMoment.later => TextSpan(text: l10n.momentLater),
                  },
                ],
              ),
              textAlign: TextAlign.end,
              style: style,
            ),
        ],
      ),
    );
  }

  static TextSpan _attention(String text) => TextSpan(
    text: text,
    style: const TextStyle(
      color: FamilyMedColors.warning,
      fontWeight: FontWeight.w600,
    ),
  );
}

/// How the last seven days went. Quiet when there is nothing to say yet.
class _Week extends ConsumerWidget {
  const _Week({required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(memberHistoryProvider(memberId)).valueOrNull;
    if (history == null) return const SizedBox.shrink();
    final week = lastWeek(history, now: DateTime.now());
    if (week.every((day) => day.total == 0)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();
    return InkWell(
      key: const Key('week'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => context.push('/family/$memberId/history'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 5,
          children: [
            for (final day in week)
              Expanded(
                child: Semantics(
                  label: l10n.dayTaken(
                    DateFormat.EEEE(locale).format(day.date),
                    day.taken,
                    day.total,
                  ),
                  excludeSemantics: true,
                  child: Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: day.share ?? 0,
                          minHeight: 26,
                          color: FamilyMedColors.primary,
                          backgroundColor: day.share == null
                              ? FamilyMedColors.primarySoft
                              : const Color(0xFFCFE3DC),
                        ),
                      ),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          DateFormat.E(locale).format(day.date),
                          maxLines: 1,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PageLink extends StatelessWidget {
  const _PageLink({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodyLarge),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            color: FamilyMedColors.textSecondary,
          ),
        ],
      ),
    ),
  );
}
