import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/family/presentation/family_relationship_label.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class FamilyListScreen extends ConsumerWidget {
  const FamilyListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final members = ref.watch(familyMembersProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.yourFamily)),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: members.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => FamilyMedLoadError(
                  onRetry: () => ref.invalidate(familyMembersProvider),
                ),
                data: (items) => items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            l10n.noFamilyMembersYet,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => Future.wait([
                          ref.refresh(familyMembersProvider.future),
                          ref.refresh(todayProvider.future),
                        ]).then((_) {}, onError: (Object _) {}),
                        child: ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                          itemCount: items.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (_, index) =>
                              _MemberRow(member: items[index]),
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: FilledButton.icon(
                onPressed: () => context.push('/family/new'),
                icon: const Icon(Icons.person_add_alt_1),
                label: Text(l10n.addFamilyMember),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MemberRow extends ConsumerWidget {
  const _MemberRow({required this.member});

  final FamilyMember member;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    // A bonus when it is there; the list works without it.
    final groups = ref.watch(todayProvider).valueOrNull?.groups;
    final day = groups
        ?.where((group) => group.memberId == member.id)
        .firstOrNull;
    final done =
        day != null && day.totalCount > 0 && day.takenCount == day.totalCount;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/family/${member.id}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
          child: Row(
            children: [
              FamilyMedAvatar(name: member.name, size: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(member.name, style: text.titleMedium),
                    Text(
                      familyRelationshipLabel(l10n, member.relationship),
                      style: text.bodySmall,
                    ),
                    if (groups != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        day == null || day.totalCount == 0
                            ? l10n.nothingToday
                            : l10n.todayProgress(
                                day.takenCount,
                                day.totalCount,
                              ),
                        style: text.bodySmall?.copyWith(
                          color: done
                              ? FamilyMedColors.success
                              : day == null || day.totalCount == 0
                              ? FamilyMedColors.textSecondary
                              : FamilyMedColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: FamilyMedColors.primary),
            ],
          ),
        ),
      ),
    );
  }
}
