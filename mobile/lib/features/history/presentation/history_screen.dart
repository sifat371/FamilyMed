import 'package:familymed/core/widgets/familymed_ui.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/history/data/history_repository.dart';
import 'package:familymed/features/history/domain/member_history.dart';
import 'package:familymed/features/history/presentation/member_history_screen.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final familyHistoryProvider = FutureProvider.autoDispose<List<MemberHistory>>((
  ref,
) async {
  final members = await ref.watch(familyRepositoryProvider).listMembers();
  final repository = ref.watch(historyRepositoryProvider);
  return Future.wait(members.map((member) => repository.load(member.id)));
});

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final history = ref.watch(familyHistoryProvider);
    Future<void> refresh() async {
      ref.invalidate(familyHistoryProvider);
      try {
        await ref.read(familyHistoryProvider.future);
      } on Object {
        // The provider renders the error and Retry control. Do not let the
        // awaited navigation/refresh callback surface an uncaught exception.
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.historyTitle),
        actions: [
          IconButton(
            onPressed: () => ref.invalidate(familyHistoryProvider),
            tooltip: l10n.retry,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: history.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => FamilyMedLoadError(
            onRetry: () => ref.invalidate(familyHistoryProvider),
          ),
          data: (members) => RefreshIndicator(
            onRefresh: refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              children: [
                if (members.isEmpty) Text(l10n.noFamilyMembersYet),
                for (final member in members) ...[
                  Row(
                    children: [
                      FamilyMedAvatar(name: member.memberName),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          member.memberName,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ...historyDays(context, member, onChanged: refresh),
                  const SizedBox(height: 20),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
