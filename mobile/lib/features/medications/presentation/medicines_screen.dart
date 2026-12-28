import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/core/widgets/medicine_mark.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/presentation/medicine_detail.dart';
import 'package:familymed/features/medications/presentation/medicine_sheet.dart';
import 'package:familymed/features/medications/presentation/stock_part.dart';
import 'package:familymed/features/today/data/screen_choice.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/home_picture.dart';
import 'package:familymed/features/today/presentation/dose_text.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Every medicine in use, by person.
class MedicinesScreen extends ConsumerWidget {
  const MedicinesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final members = ref.watch(familyMembersProvider);

    Future<void> refresh() async {
      ref
        ..invalidate(todayProvider)
        ..invalidate(memberMedicationsProvider)
        ..invalidate(familyMembersProvider);
      try {
        await ref.read(familyMembersProvider.future);
      } on Object {
        // Shown on the page.
      }
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.tabMedicines)),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: members.when(
          skipLoadingOnRefresh: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => ListView(
            children: [
              FamilyMedLoadError(
                onRetry: () => ref.invalidate(familyMembersProvider),
              ),
            ],
          ),
          data: (people) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              if (people.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      Text(
                        l10n.noMedicinesYet,
                        key: const Key('medicinesEmpty'),
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      FilledButton(
                        key: const Key('medicinesAddFirst'),
                        onPressed: () => context.push('/add'),
                        child: Text(l10n.addMedicine),
                      ),
                    ],
                  ),
                ),
              for (final person in people) _PersonMedicines(person),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonMedicines extends ConsumerWidget {
  const _PersonMedicines(this.person);

  final FamilyMember person;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    final group = ref
        .watch(todayProvider)
        .valueOrNull
        ?.groups
        .where((group) => group.memberId == person.id)
        .firstOrNull;
    final day = group == null ? null : PersonDay(group, now: now);
    final next = nextDoses(
      ref.watch(savedRemindersProvider).valueOrNull ?? const [],
      now: now,
    );
    final medicines = ref.watch(memberMedicationsProvider(person.id));
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: person.name,
            action: ref.watch(canChangeProvider(person.id))
                ? l10n.addShort
                : null,
            actionKey: Key('add-for-${person.id}'),
            onAction: () => context.push('/add?person=${person.id}'),
          ),
          ...medicines.when(
            skipLoadingOnRefresh: true,
            loading: () => const [
              Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
            error: (_, _) => [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(l10n.networkError),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(memberMedicationsProvider(person.id)),
                    child: Text(l10n.retry),
                  ),
                ],
              ),
            ],
            data: (items) {
              final current = items
                  .where((item) => !isPastMedicine(item))
                  .toList();
              return [
                if (current.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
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
                    onTap: () => showMedicineSheet(
                      context,
                      memberId: person.id,
                      medicationId: item.id,
                    ),
                  ),
                ],
              ];
            },
          ),
        ],
      ),
    );
  }
}
